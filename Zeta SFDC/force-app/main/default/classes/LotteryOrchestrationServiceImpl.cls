/**
 * Implementation of {@link LotteryOrchestrationService}.
 *
 * Security model: Uses `with sharing` for row-level access control with
 * `SystemModeDatabaseRepo` for field-level writes. This is intentional because
 * lottery execution is admin-only and requires updating standard objects
 * (AcademicInterest) that may have restrictive FLS for regular users.
 *
 * Orchestrates the lottery execution by:
 * 1. Querying eligible AcademicInterest records for the given capacities
 * 2. Assigning randomized sort keys
 * 3. Sorting by priority group and lottery number
 * 4. Assigning Pre-Offer status to students within capacity
 * 5. Optimizing offers (one per student)
 * 6. Transitioning remaining eligible to Waitlisted
 * 7. Publishing waitlist recalculation events
 */
public with sharing class LotteryOrchestrationServiceImpl implements LotteryOrchestrationService {
  private final LotterySortService sortService;
  private final OfferOptimizerService optimizerService;
  private final SeatOfferWithdrawalService withdrawalService;
  private final DatabaseRepo databaseRepo;
  private final EventBusRepo eventBusRepo;
  private final LotteryCapacityRollupService rollupService;
  private final DynamicSiblingPriorityService siblingPriorityService;

  private static final String STATUS_ELIGIBLE = LotteryConstants.STATUS_ELIGIBLE;
  private static final String STATUS_PRE_OFFER = LotteryConstants.STATUS_PRE_OFFER;
  private static final String STATUS_WAITLISTED = LotteryConstants.STATUS_WAITLISTED;
  private static final String STATUS_WITHDRAWN_DECLINED = LotteryConstants.STATUS_WITHDRAWN_DECLINED;

  public LotteryOrchestrationServiceImpl() {
    this(
      new LotterySortServiceImpl(),
      new OfferOptimizerServiceImpl(),
      new SeatOfferWithdrawalServiceImpl(),
      new SystemModeDatabaseRepo(),
      new EventBusRepoImpl(),
      new LotteryCapacityRollupServiceImpl(),
      new DynamicSiblingPriorityServiceImpl()
    );
  }

  @TestVisible
  private LotteryOrchestrationServiceImpl(
    LotterySortService sortService,
    OfferOptimizerService optimizerService,
    SeatOfferWithdrawalService withdrawalService,
    DatabaseRepo databaseRepo,
    EventBusRepo eventBusRepo,
    LotteryCapacityRollupService rollupService,
    DynamicSiblingPriorityService siblingPriorityService
  ) {
    this.sortService = sortService;
    this.optimizerService = optimizerService;
    this.withdrawalService = withdrawalService;
    this.databaseRepo = databaseRepo;
    this.eventBusRepo = eventBusRepo;
    this.rollupService = rollupService;
    this.siblingPriorityService = siblingPriorityService;
  }

  public LotteryRunResult runLottery(Set<Id> lotteryCapacityIds) {
    return runLottery(lotteryCapacityIds, null, null);
  }

  public LotteryRunResult runLottery(Set<Id> lotteryCapacityIds, Date startDate, Date endDate) {
    LotteryRunResult result = new LotteryRunResult();

    if (lotteryCapacityIds == null || lotteryCapacityIds.isEmpty()) {
      return result;
    }

    try {
      List<LotteryStatusChange> transitions = new List<LotteryStatusChange>();
      Map<Id, Lottery_Capacity__c> capacitiesById = queryCapacities(lotteryCapacityIds);
      List<AcademicInterest> eligibleRecords = queryEligibleRecords(
        lotteryCapacityIds,
        startDate,
        endDate
      );

      result.totalEligible = eligibleRecords.size();

      if (eligibleRecords.isEmpty()) {
        result.capacitiesProcessed = new List<Id>(lotteryCapacityIds);
        return result;
      }

      // Stamp original priority group before any processing for waitlist fairness tracking
      for (AcademicInterest ai : eligibleRecords) {
        ai.Original_Priority_Group__c = ai.Current_Priority_Group__c;
      }

      sortService.assignRandomizedSortKeys(eligibleRecords);

      Map<Id, List<AcademicInterest>> recordsByCapacity = groupByCapacity(eligibleRecords);
      List<AcademicInterest> recordsToUpdate = new List<AcademicInterest>();

      for (Id capacityId : recordsByCapacity.keySet()) {
        Lottery_Capacity__c capacity = capacitiesById.get(capacityId);
        if (capacity == null) {
          continue;
        }

        List<AcademicInterest> capacityRecords = recordsByCapacity.get(capacityId);
        Integer availableSeats = getAvailableSeats(capacity);

        List<AcademicInterest> sortedRecords = sortService.sortByLotteryOrder(capacityRecords);
        Integer offersAssigned = assignPreOffers(sortedRecords, availableSeats, transitions);
        result.preOffersAssigned += offersAssigned;

        recordsToUpdate.addAll(sortedRecords);
        result.capacitiesProcessed.add(capacityId);
      }

      List<AcademicInterest> rescindedRecords = optimizerService.optimizeOffers(
        recordsToUpdate,
        transitions
      );
      result.offersRescinded = rescindedRecords.size();

      // Withdraw lower-ranked in-memory applications
      Integer withdrawnCount = withdrawLowerRankedFromList(recordsToUpdate, transitions);
      // Withdraw cross-capacity applications
      Set<Id> inMemoryIds = new Map<Id, AcademicInterest>(recordsToUpdate).keySet();
      List<AcademicInterest> preOfferRecords = filterByStatus(recordsToUpdate, STATUS_PRE_OFFER);
      List<AcademicInterest> crossCapacityWithdrawn = withdrawalService.withdrawLowerRankedApplications(
        preOfferRecords,
        inMemoryIds,
        transitions
      );
      recordsToUpdate.addAll(crossCapacityWithdrawn);
      result.withdrawnCount = withdrawnCount + crossCapacityWithdrawn.size();

      Integer waitlistedCount = assignWaitlistStatus(recordsToUpdate, transitions);
      result.waitlisted = waitlistedCount;

      result.transitions = transitions;
      databaseRepo.updateSObjects(recordsToUpdate);
      publishWaitlistEvents(lotteryCapacityIds);
    } catch (Exception e) {
      result.isSuccess = false;
      result.errorMessage = e.getMessage() + '\n' + e.getStackTraceString();
    }

    return result;
  }

  private Map<Id, Lottery_Capacity__c> queryCapacities(Set<Id> capacityIds) {
    String query =
      'SELECT Id, Grade__c, Total_Available_Seats__c, Remaining_Available_Seats__c ' +
      'FROM Lottery_Capacity__c ' +
      'WHERE Id IN :capacityIds ' +
      'ORDER BY Grade__c ASC';
    List<Lottery_Capacity__c> capacities = (List<Lottery_Capacity__c>) databaseRepo.queryWithBinds(
      query,
      new Map<String, Object>{ 'capacityIds' => capacityIds }
    );
    return new Map<Id, Lottery_Capacity__c>(capacities);
  }

  private List<AcademicInterest> queryEligibleRecords(
    Set<Id> capacityIds,
    Date startDate,
    Date endDate
  ) {
    String query =
      'SELECT Id, Status, IndividualApplicationId, Lottery_Capacity__c, School_Rank__c, ' +
      'Current_Priority_Group__c, Date_of_Current_Priority_Change__c, Randomized_Sort_Key__c, CreatedDate, ' +
      'Application_Submitted_Date__c, Original_Priority_Group__c ' +
      'FROM AcademicInterest ' +
      'WHERE Lottery_Capacity__c IN :capacityIds AND Status = :status';

    Map<String, Object> binds = new Map<String, Object>{
      'capacityIds' => capacityIds,
      'status' => STATUS_ELIGIBLE
    };

    if (startDate != null) {
      query += ' AND Application_Submitted_Date__c >= :startDate';
      binds.put('startDate', startDate);
    }
    if (endDate != null) {
      query += ' AND Application_Submitted_Date__c <= :endDate';
      binds.put('endDate', endDate);
    }

    return (List<AcademicInterest>) databaseRepo.queryWithBinds(query, binds);
  }

  private static Map<Id, List<AcademicInterest>> groupByCapacity(List<AcademicInterest> records) {
    Map<Id, List<AcademicInterest>> result = new Map<Id, List<AcademicInterest>>();
    for (AcademicInterest record : records) {
      Id capacityId = record.Lottery_Capacity__c;
      if (!result.containsKey(capacityId)) {
        result.put(capacityId, new List<AcademicInterest>());
      }
      result.get(capacityId).add(record);
    }
    return result;
  }

  private static Integer getAvailableSeats(Lottery_Capacity__c capacity) {
    Decimal remaining = capacity.Remaining_Available_Seats__c;
    if (remaining == null || remaining < 0) {
      return 0;
    }
    return remaining.intValue();
  }

  private static Integer assignPreOffers(
    List<AcademicInterest> sortedRecords,
    Integer availableSeats,
    List<LotteryStatusChange> transitions
  ) {
    Integer offersAssigned = 0;
    for (Integer i = 0; i < sortedRecords.size() && offersAssigned < availableSeats; i++) {
      AcademicInterest record = sortedRecords[i];
      if (record.Status == STATUS_ELIGIBLE) {
        transitions.add(
          new LotteryStatusChange(
            record.Id,
            record.Status,
            STATUS_PRE_OFFER,
            LotteryConstants.TRANSITION_REASON_LOTTERY_OFFER,
            record.Current_Priority_Group__c
          )
        );
        record.Status = STATUS_PRE_OFFER;
        offersAssigned++;
      }
    }
    return offersAssigned;
  }

  private static Integer assignWaitlistStatus(
    List<AcademicInterest> records,
    List<LotteryStatusChange> transitions
  ) {
    Integer waitlistedCount = 0;
    for (AcademicInterest record : records) {
      if (record.Status == STATUS_ELIGIBLE) {
        transitions.add(
          new LotteryStatusChange(
            record.Id,
            record.Status,
            STATUS_WAITLISTED,
            LotteryConstants.TRANSITION_REASON_NO_SEATS,
            record.Current_Priority_Group__c
          )
        );
        record.Status = STATUS_WAITLISTED;
        waitlistedCount++;
      }
    }
    return waitlistedCount;
  }

  /**
   * Flags the capacities as awaiting a waitlist refill in the same transaction that publishes the
   * events, so Publish cannot slip through before the event handler runs.
   */
  private void markCapacitiesQueued(Set<Id> capacityIds) {
    List<Lottery_Capacity__c> capacities = new List<Lottery_Capacity__c>();
    Datetime queuedAt = Datetime.now();
    for (Id capacityId : capacityIds) {
      capacities.add(
        new Lottery_Capacity__c(
          Id = capacityId,
          Last_Recalculation_Status__c = LotteryConstants.RECALCULATION_STATUS_QUEUED,
          Last_Recalculation_Date__c = queuedAt,
          Last_Recalculation_Error__c = null
        )
      );
    }
    databaseRepo.updateSObjects(capacities);
  }

  private void publishWaitlistEvents(Set<Id> capacityIds) {
    List<Waitlist_Recalculation_Event__e> events = new List<Waitlist_Recalculation_Event__e>();
    for (Id capacityId : capacityIds) {
      events.add(
        new Waitlist_Recalculation_Event__e(Lottery_Capacity_Id__c = String.valueOf(capacityId))
      );
    }
    if (!events.isEmpty()) {
      markCapacitiesQueued(capacityIds);
      this.eventBusRepo.publish(events);
    }
  }

  public Integer randomizeApplications(Set<Id> lotteryCapacityIds, Date startDate, Date endDate) {
    if (lotteryCapacityIds == null || lotteryCapacityIds.isEmpty()) {
      return 0;
    }

    List<AcademicInterest> eligibleRecords = queryEligibleRecords(
      lotteryCapacityIds,
      startDate,
      endDate
    );

    if (eligibleRecords.isEmpty()) {
      return 0;
    }

    // Stamp original priority group before any processing
    for (AcademicInterest ai : eligibleRecords) {
      ai.Original_Priority_Group__c = ai.Current_Priority_Group__c;
    }

    sortService.assignRandomizedSortKeys(eligibleRecords);
    databaseRepo.updateSObjects(eligibleRecords);

    return eligibleRecords.size();
  }

  public AssignPreOffersResult assignPreOffers(
    Set<Id> lotteryCapacityIds,
    Date startDate,
    Date endDate
  ) {
    AssignPreOffersResult result = new AssignPreOffersResult();

    if (lotteryCapacityIds == null || lotteryCapacityIds.isEmpty()) {
      return result;
    }

    try {
      Map<Id, Lottery_Capacity__c> capacitiesById = queryCapacities(lotteryCapacityIds);
      List<AcademicInterest> eligibleRecords = queryEligibleRecords(
        lotteryCapacityIds,
        startDate,
        endDate
      );

      if (eligibleRecords.isEmpty()) {
        return result;
      }

      Map<Id, List<AcademicInterest>> recordsByCapacity = groupByCapacity(eligibleRecords);
      List<AcademicInterest> recordsToUpdate = new List<AcademicInterest>();
      List<LotteryStatusChange> transitions = new List<LotteryStatusChange>();

      for (Id capacityId : recordsByCapacity.keySet()) {
        Lottery_Capacity__c capacity = capacitiesById.get(capacityId);
        if (capacity == null) {
          continue;
        }

        List<AcademicInterest> capacityRecords = recordsByCapacity.get(capacityId);
        Integer availableSeats = getAvailableSeats(capacity);

        List<AcademicInterest> sortedRecords = sortService.sortByLotteryOrder(capacityRecords);
        Integer offersAssigned = assignPreOffers(sortedRecords, availableSeats, transitions);
        result.preOfferCount += offersAssigned;

        recordsToUpdate.addAll(sortedRecords);
      }

      databaseRepo.updateSObjects(recordsToUpdate);
    } catch (Exception e) {
      result.isSuccess = false;
      result.errorMessage = e.getMessage() + '\n' + e.getStackTraceString();
    }

    return result;
  }

  public OptimizeOffersResult optimizeOffers(Id runLogId) {
    OptimizeOffersResult result = new OptimizeOffersResult();

    if (runLogId == null) {
      return result;
    }

    try {
      String capacityQuery = 'SELECT Id FROM Lottery_Capacity__c WHERE Lottery_Run_Log__c = :runLogId';
      List<Lottery_Capacity__c> capacities = (List<Lottery_Capacity__c>) databaseRepo.queryWithBinds(
        capacityQuery,
        new Map<String, Object>{ 'runLogId' => runLogId }
      );

      if (capacities.isEmpty()) {
        return result;
      }

      Set<Id> capacityIds = new Map<Id, Lottery_Capacity__c>(capacities).keySet();
      String query =
        'SELECT Id, Status, IndividualApplicationId, Lottery_Capacity__c, School_Rank__c, ' +
        'Current_Priority_Group__c, Date_of_Current_Priority_Change__c, Randomized_Sort_Key__c, CreatedDate, ' +
        'Application_Submitted_Date__c, Original_Priority_Group__c ' +
        'FROM AcademicInterest ' +
        'WHERE Lottery_Capacity__c IN :capacityIds AND Status = :status';

      List<AcademicInterest> preOfferRecords = (List<AcademicInterest>) databaseRepo.queryWithBinds(
        query,
        new Map<String, Object>{ 'capacityIds' => capacityIds, 'status' => STATUS_PRE_OFFER }
      );

      if (preOfferRecords.isEmpty()) {
        return result;
      }

      List<LotteryStatusChange> transitions = new List<LotteryStatusChange>();
      List<AcademicInterest> rescindedRecords = optimizerService.optimizeOffers(
        preOfferRecords,
        transitions
      );
      result.rescindedCount = rescindedRecords.size();

      // Withdraw lower-ranked applications for remaining offered students
      List<AcademicInterest> remainingOffers = filterByStatus(preOfferRecords, STATUS_PRE_OFFER);
      Set<Id> excludeIds = new Map<Id, AcademicInterest>(preOfferRecords).keySet();
      List<AcademicInterest> withdrawn = withdrawalService.withdrawLowerRankedApplications(
        remainingOffers,
        excludeIds,
        transitions
      );
      result.withdrawnCount = withdrawn.size();
      List<AcademicInterest> allToUpdate = new List<AcademicInterest>(preOfferRecords);
      allToUpdate.addAll(withdrawn);
      databaseRepo.updateSObjects(allToUpdate);
    } catch (Exception e) {
      result.isSuccess = false;
      result.errorMessage = e.getMessage() + '\n' + e.getStackTraceString();
    }

    return result;
  }

  public FinalizeResult finalizeLottery(Set<Id> lotteryCapacityIds, Id runLogId) {
    FinalizeResult result = new FinalizeResult();

    if (lotteryCapacityIds == null || lotteryCapacityIds.isEmpty()) {
      return result;
    }

    try {
      List<AcademicInterest> eligibleRecords = queryEligibleRecords(lotteryCapacityIds, null, null);

      if (!eligibleRecords.isEmpty()) {
        List<LotteryStatusChange> transitions = new List<LotteryStatusChange>();
        result.waitlistCount = assignWaitlistStatus(eligibleRecords, transitions);
        databaseRepo.updateSObjects(eligibleRecords);
      }

      publishWaitlistEvents(lotteryCapacityIds);
      result.eventsPublished = lotteryCapacityIds.size();
    } catch (Exception e) {
      result.isSuccess = false;
      result.errorMessage = e.getMessage() + '\n' + e.getStackTraceString();
    }

    return result;
  }

  // ==================== Batched Methods (for large datasets) ====================

  public RandomizeBatchResult randomizeApplicationsBatch(
    Set<Id> lotteryCapacityIds,
    Date startDate,
    Date endDate,
    Id lastRecordId,
    Integer batchSize
  ) {
    RandomizeBatchResult result = new RandomizeBatchResult();

    if (lotteryCapacityIds == null || lotteryCapacityIds.isEmpty()) {
      return result;
    }

    try {
      List<AcademicInterest> records = queryEligibleRecordsBatch(
        lotteryCapacityIds,
        startDate,
        endDate,
        lastRecordId,
        batchSize
      );

      if (records.isEmpty()) {
        result.hasMore = false;
        return result;
      }

      // Stamp original priority group before any processing
      for (AcademicInterest ai : records) {
        ai.Original_Priority_Group__c = ai.Current_Priority_Group__c;
      }

      sortService.assignRandomizedSortKeys(records);
      databaseRepo.updateSObjects(records);

      result.processedCount = records.size();
      result.lastRecordId = records[records.size() - 1].Id;
      result.hasMore = records.size() == batchSize;
    } catch (Exception e) {
      result.isSuccess = false;
      result.errorMessage = e.getMessage() + '\n' + e.getStackTraceString();
    }

    return result;
  }

  public AssignPreOffersResult assignPreOffersBatch(
    Set<Id> lotteryCapacityIds,
    Date startDate,
    Date endDate,
    Id lastRecordId,
    Integer batchSize
  ) {
    AssignPreOffersResult result = new AssignPreOffersResult();

    if (lotteryCapacityIds == null || lotteryCapacityIds.isEmpty()) {
      return result;
    }

    try {
      // The bypassed trigger leaves the seat rollup stale after each batch's offers.
      rollupService.recalculate(lotteryCapacityIds);
      Map<Id, Lottery_Capacity__c> capacitiesById = queryCapacities(lotteryCapacityIds);

      // Query randomized records (those with sort keys) in batch
      List<AcademicInterest> records = queryRandomizedRecordsBatch(
        lotteryCapacityIds,
        startDate,
        endDate,
        lastRecordId,
        batchSize
      );

      if (records.isEmpty()) {
        result.hasMore = false;
        upgradeSiblingsOfOfferedApplicants(lotteryCapacityIds);
        return result;
      }

      Set<Id> seatWinnerIds = selectSeatWinners(
        capacitiesById,
        queryRandomizedRecordsBatch(
          lotteryCapacityIds,
          startDate,
          endDate,
          null,
          Limits.getLimitQueryRows() - Limits.getQueryRows()
        )
      );
      Map<Id, List<AcademicInterest>> recordsByCapacity = groupByCapacity(records);
      List<AcademicInterest> recordsToUpdate = new List<AcademicInterest>();
      List<LotteryStatusChange> transitions = new List<LotteryStatusChange>();

      for (Id capacityId : recordsByCapacity.keySet()) {
        Lottery_Capacity__c capacity = capacitiesById.get(capacityId);
        if (capacity == null) {
          continue;
        }

        List<AcademicInterest> capacityRecords = recordsByCapacity.get(capacityId);
        List<AcademicInterest> sortedRecords = sortService.sortByLotteryOrder(capacityRecords);
        List<AcademicInterest> batchWinners = new List<AcademicInterest>();
        for (AcademicInterest record : sortedRecords) {
          if (seatWinnerIds.contains(record.Id)) {
            batchWinners.add(record);
          }
        }
        Integer offersAssigned = assignPreOffers(batchWinners, batchWinners.size(), transitions);
        result.preOfferCount += offersAssigned;

        recordsToUpdate.addAll(sortedRecords);
      }

      AcademicInterestTriggerHandler.enableBypass();
      try {
        databaseRepo.updateSObjects(recordsToUpdate);
      } finally {
        AcademicInterestTriggerHandler.disableBypass();
      }

      result.lastRecordId = records[records.size() - 1].Id;
      result.hasMore = records.size() == batchSize;
      if (!result.hasMore) {
        upgradeSiblingsOfOfferedApplicants(lotteryCapacityIds);
      }
    } catch (Exception e) {
      result.isSuccess = false;
      result.errorMessage = e.getMessage() + '\n' + e.getStackTraceString();
    }

    return result;
  }

  /**
   * Lifts the siblings of the grade's Pre-Offer applicants to Sibling Attending before the next grade
   * is drawn. The run saves offers with the School Application after-trigger bypassed, which skips
   * the upgrade that trigger would make.
   */
  private void upgradeSiblingsOfOfferedApplicants(Set<Id> lotteryCapacityIds) {
    List<AcademicInterest> preOffers = (List<AcademicInterest>) databaseRepo.queryWithBinds(
      'SELECT IndividualApplicationId FROM AcademicInterest ' +
      'WHERE Lottery_Capacity__c IN :capacityIds AND Status = :status',
      new Map<String, Object>{ 'capacityIds' => lotteryCapacityIds, 'status' => STATUS_PRE_OFFER }
    );
    Set<Id> applicationIds = new Set<Id>();
    for (AcademicInterest record : preOffers) {
      if (record.IndividualApplicationId != null) {
        applicationIds.add(record.IndividualApplicationId);
      }
    }
    if (applicationIds.isEmpty()) {
      return;
    }

    AcademicInterestTriggerHandler.enableBypass();
    try {
      siblingPriorityService.handleUpgrade(applicationIds);
    } finally {
      AcademicInterestTriggerHandler.disableBypass();
    }
  }

  public OptimizeOffersResult optimizeOffersBatch(Id runLogId, Id lastRecordId, Integer batchSize) {
    OptimizeOffersResult result = new OptimizeOffersResult();

    if (runLogId == null) {
      return result;
    }

    try {
      String capacityQuery = 'SELECT Id FROM Lottery_Capacity__c WHERE Lottery_Run_Log__c = :runLogId';
      List<Lottery_Capacity__c> capacities = (List<Lottery_Capacity__c>) databaseRepo.queryWithBinds(
        capacityQuery,
        new Map<String, Object>{ 'runLogId' => runLogId }
      );

      if (capacities.isEmpty()) {
        return result;
      }

      Set<Id> capacityIds = new Map<Id, Lottery_Capacity__c>(capacities).keySet();

      // Query PRE_OFFER records in batch with keyset pagination
      List<AcademicInterest> preOfferRecords = queryPreOfferRecordsBatch(
        capacityIds,
        lastRecordId,
        batchSize
      );

      if (preOfferRecords.isEmpty()) {
        result.hasMore = false;
        return result;
      }

      List<AcademicInterest> studentOffers = addSameStudentPreOffers(preOfferRecords, capacityIds);
      List<LotteryStatusChange> transitions = new List<LotteryStatusChange>();
      List<AcademicInterest> rescindedRecords = optimizerService.optimizeOffers(
        studentOffers,
        transitions
      );
      result.rescindedCount = rescindedRecords.size();

      // Withdraw lower-ranked applications for remaining offered students
      List<AcademicInterest> remainingOffers = filterByStatus(studentOffers, STATUS_PRE_OFFER);
      Set<Id> excludeIds = new Map<Id, AcademicInterest>(studentOffers).keySet();
      List<AcademicInterest> withdrawn = withdrawalService.withdrawLowerRankedApplications(
        remainingOffers,
        excludeIds,
        transitions
      );
      result.withdrawnCount = withdrawn.size();
      List<AcademicInterest> allToUpdate = new List<AcademicInterest>(preOfferRecords);
      Set<Id> batchIds = new Map<Id, AcademicInterest>(preOfferRecords).keySet();
      for (AcademicInterest rescinded : rescindedRecords) {
        if (!batchIds.contains(rescinded.Id)) {
          allToUpdate.add(rescinded);
        }
      }
      allToUpdate.addAll(withdrawn);

      AcademicInterestTriggerHandler.enableBypass();
      try {
        databaseRepo.updateSObjects(allToUpdate);
      } finally {
        AcademicInterestTriggerHandler.disableBypass();
      }

      result.lastRecordId = preOfferRecords[preOfferRecords.size() - 1].Id;
      result.hasMore = preOfferRecords.size() == batchSize;
    } catch (Exception e) {
      result.isSuccess = false;
      result.errorMessage = e.getMessage() + '\n' + e.getStackTraceString();
    }

    return result;
  }

  public FinalizeResult finalizeLotteryBatch(
    Set<Id> lotteryCapacityIds,
    Id runLogId,
    Id lastRecordId,
    Integer batchSize
  ) {
    FinalizeResult result = new FinalizeResult();

    if (lotteryCapacityIds == null || lotteryCapacityIds.isEmpty()) {
      return result;
    }

    try {
      List<AcademicInterest> eligibleRecords = queryEligibleRecordsBatch(
        lotteryCapacityIds,
        null, // no date filter for finalize
        null,
        lastRecordId,
        batchSize
      );

      if (eligibleRecords.isEmpty()) {
        // No more records - perform final rollup and publish events
        rollupService.recalculate(lotteryCapacityIds);
        publishWaitlistEvents(lotteryCapacityIds);
        result.eventsPublished = lotteryCapacityIds.size();
        result.hasMore = false;
        return result;
      }

      List<LotteryStatusChange> transitions = new List<LotteryStatusChange>();
      result.waitlistCount = assignWaitlistStatus(eligibleRecords, transitions);

      // Bypass trigger to prevent cross-transaction UNABLE_TO_LOCK_ROW from
      // platform events and cascading DML during batch operations.
      // Rollups and waitlist events are handled explicitly on the last batch.
      AcademicInterestTriggerHandler.enableBypass();
      try {
        databaseRepo.updateSObjects(eligibleRecords);
      } finally {
        AcademicInterestTriggerHandler.disableBypass();
      }

      result.lastRecordId = eligibleRecords[eligibleRecords.size() - 1].Id;
      result.hasMore = eligibleRecords.size() == batchSize;

      // Only perform rollup and publish events when there are no more records
      if (!result.hasMore) {
        rollupService.recalculate(lotteryCapacityIds);
        publishWaitlistEvents(lotteryCapacityIds);
        result.eventsPublished = lotteryCapacityIds.size();
      }
    } catch (Exception e) {
      result.isSuccess = false;
      result.errorMessage = e.getMessage() + '\n' + e.getStackTraceString();
    }

    return result;
  }

  // ==================== Batch Query Helpers ====================

  private List<AcademicInterest> queryEligibleRecordsBatch(
    Set<Id> capacityIds,
    Date startDate,
    Date endDate,
    Id lastRecordId,
    Integer batchSize
  ) {
    String query =
      'SELECT Id, Status, IndividualApplicationId, Lottery_Capacity__c, School_Rank__c, ' +
      'Current_Priority_Group__c, Date_of_Current_Priority_Change__c, Randomized_Sort_Key__c, CreatedDate, ' +
      'Application_Submitted_Date__c, Original_Priority_Group__c ' +
      'FROM AcademicInterest ' +
      'WHERE Lottery_Capacity__c IN :capacityIds AND Status = :status';

    Map<String, Object> binds = new Map<String, Object>{
      'capacityIds' => capacityIds,
      'status' => STATUS_ELIGIBLE
    };

    if (lastRecordId != null) {
      query += ' AND Id > :lastRecordId';
      binds.put('lastRecordId', lastRecordId);
    }

    if (startDate != null) {
      query += ' AND Application_Submitted_Date__c >= :startDate';
      binds.put('startDate', startDate);
    }
    if (endDate != null) {
      query += ' AND Application_Submitted_Date__c <= :endDate';
      binds.put('endDate', endDate);
    }

    query += ' ORDER BY Id ASC LIMIT :batchSize';
    binds.put('batchSize', batchSize);

    return (List<AcademicInterest>) databaseRepo.queryWithBinds(query, binds);
  }

  private List<AcademicInterest> queryRandomizedRecordsBatch(
    Set<Id> capacityIds,
    Date startDate,
    Date endDate,
    Id lastRecordId,
    Integer batchSize
  ) {
    // Query eligible records that have been randomized (have sort key)
    String query =
      'SELECT Id, Status, IndividualApplicationId, Lottery_Capacity__c, School_Rank__c, ' +
      'Current_Priority_Group__c, Date_of_Current_Priority_Change__c, Randomized_Sort_Key__c, CreatedDate, ' +
      'Application_Submitted_Date__c, Original_Priority_Group__c ' +
      'FROM AcademicInterest ' +
      'WHERE Lottery_Capacity__c IN :capacityIds AND Status = :status ' +
      'AND Randomized_Sort_Key__c != null';

    Map<String, Object> binds = new Map<String, Object>{
      'capacityIds' => capacityIds,
      'status' => STATUS_ELIGIBLE
    };

    if (lastRecordId != null) {
      query += ' AND Id > :lastRecordId';
      binds.put('lastRecordId', lastRecordId);
    }

    if (startDate != null) {
      query += ' AND Application_Submitted_Date__c >= :startDate';
      binds.put('startDate', startDate);
    }
    if (endDate != null) {
      query += ' AND Application_Submitted_Date__c <= :endDate';
      binds.put('endDate', endDate);
    }

    query += ' ORDER BY Id ASC LIMIT :batchSize';
    binds.put('batchSize', batchSize);

    return (List<AcademicInterest>) databaseRepo.queryWithBinds(query, binds);
  }

  private List<AcademicInterest> queryPreOfferRecordsBatch(
    Set<Id> capacityIds,
    Id lastRecordId,
    Integer batchSize
  ) {
    String query =
      'SELECT Id, Status, IndividualApplicationId, Lottery_Capacity__c, School_Rank__c, ' +
      'Current_Priority_Group__c, Date_of_Current_Priority_Change__c, Randomized_Sort_Key__c, CreatedDate, ' +
      'Application_Submitted_Date__c, Original_Priority_Group__c ' +
      'FROM AcademicInterest ' +
      'WHERE Lottery_Capacity__c IN :capacityIds AND Status = :status';

    Map<String, Object> binds = new Map<String, Object>{
      'capacityIds' => capacityIds,
      'status' => STATUS_PRE_OFFER
    };

    if (lastRecordId != null) {
      query += ' AND Id > :lastRecordId';
      binds.put('lastRecordId', lastRecordId);
    }

    query += ' ORDER BY Id ASC LIMIT :batchSize';
    binds.put('batchSize', batchSize);

    return (List<AcademicInterest>) databaseRepo.queryWithBinds(query, binds);
  }

  /**
   * Returns the Ids of the records that win a seat when each capacity's whole pool is drawn in lottery
   * order, so a batch cut by record Id offers only the seats the full draw would give it.
   */
  private Set<Id> selectSeatWinners(
    Map<Id, Lottery_Capacity__c> capacitiesById,
    List<AcademicInterest> candidates
  ) {
    Set<Id> winnerIds = new Set<Id>();
    Map<Id, List<AcademicInterest>> candidatesByCapacity = groupByCapacity(candidates);
    for (Id capacityId : candidatesByCapacity.keySet()) {
      Lottery_Capacity__c capacity = capacitiesById.get(capacityId);
      if (capacity == null) {
        continue;
      }
      List<AcademicInterest> sortedCandidates = sortService.sortByLotteryOrder(
        candidatesByCapacity.get(capacityId)
      );
      Integer seats = Math.min(getAvailableSeats(capacity), sortedCandidates.size());
      for (Integer i = 0; i < seats; i++) {
        winnerIds.add(sortedCandidates[i].Id);
      }
    }
    return winnerIds;
  }

  /**
   * Adds the batch's students' other Pre-Offers in the run, because the optimizer keeps one
   * offer per student only among the records it is given and batches are cut by record Id.
   */
  private List<AcademicInterest> addSameStudentPreOffers(
    List<AcademicInterest> batchRecords,
    Set<Id> capacityIds
  ) {
    Map<Id, AcademicInterest> recordsById = new Map<Id, AcademicInterest>(batchRecords);
    Set<Id> applicationIds = new Set<Id>();
    for (AcademicInterest record : batchRecords) {
      if (record.IndividualApplicationId != null) {
        applicationIds.add(record.IndividualApplicationId);
      }
    }
    if (applicationIds.isEmpty()) {
      return batchRecords;
    }

    String query =
      'SELECT Id, Status, IndividualApplicationId, Lottery_Capacity__c, School_Rank__c, ' +
      'Current_Priority_Group__c, Date_of_Current_Priority_Change__c, Randomized_Sort_Key__c, CreatedDate ' +
      'FROM AcademicInterest ' +
      'WHERE Lottery_Capacity__c IN :capacityIds AND Status = :status ' +
      'AND IndividualApplicationId IN :applicationIds';
    List<AcademicInterest> studentOffers = (List<AcademicInterest>) databaseRepo.queryWithBinds(
      query,
      new Map<String, Object>{
        'capacityIds' => capacityIds,
        'status' => STATUS_PRE_OFFER,
        'applicationIds' => applicationIds
      }
    );

    List<AcademicInterest> result = new List<AcademicInterest>(batchRecords);
    for (AcademicInterest record : studentOffers) {
      if (!recordsById.containsKey(record.Id)) {
        result.add(record);
      }
    }
    return result;
  }

  private static Integer withdrawLowerRankedFromList(
    List<AcademicInterest> records,
    List<LotteryStatusChange> transitions
  ) {
    Map<Id, Decimal> bestRankByApp = new Map<Id, Decimal>();
    for (AcademicInterest record : records) {
      if (record.IndividualApplicationId == null || record.Status != STATUS_PRE_OFFER) {
        continue;
      }
      Decimal currentBest = bestRankByApp.get(record.IndividualApplicationId);
      if (
        record.School_Rank__c != null &&
        (currentBest == null ||
        record.School_Rank__c < currentBest)
      ) {
        bestRankByApp.put(record.IndividualApplicationId, record.School_Rank__c);
      }
    }

    Integer withdrawnCount = 0;
    for (AcademicInterest record : records) {
      if (record.IndividualApplicationId == null || record.Status != STATUS_ELIGIBLE) {
        continue;
      }
      Decimal bestRank = bestRankByApp.get(record.IndividualApplicationId);
      if (bestRank != null && (record.School_Rank__c == null || record.School_Rank__c > bestRank)) {
        transitions.add(
          new LotteryStatusChange(
            record.Id,
            record.Status,
            STATUS_WITHDRAWN_DECLINED,
            LotteryConstants.TRANSITION_REASON_SEAT_OFFER_WITHDRAWAL,
            record.Current_Priority_Group__c
          )
        );
        record.Status = STATUS_WITHDRAWN_DECLINED;
        record.Withdrawn_Declined_Reason_Picklist__c = LotteryConstants.WITHDRAWN_REASON_PICKLIST_HIGHER_CHOICE;
        record.Declined_Withdrawn_Reason__c = LotteryConstants.WITHDRAWN_REASON_SEAT_OFFER;
        withdrawnCount++;
      }
    }
    return withdrawnCount;
  }

  private static List<AcademicInterest> filterByStatus(
    List<AcademicInterest> records,
    String status
  ) {
    List<AcademicInterest> filtered = new List<AcademicInterest>();
    for (AcademicInterest record : records) {
      if (record.Status == status) {
        filtered.add(record);
      }
    }
    return filtered;
  }
}