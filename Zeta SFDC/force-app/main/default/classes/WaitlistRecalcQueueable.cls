/**
 * Queueable job for async waitlist recalculation and offer-making.
 *
 * Uses FOR UPDATE locking on Lottery_Capacity__c to prevent concurrent
 * recalculations on the same capacity.
 *
 * When available seats exist (via formula or override), promotes top
 * waitlisted students through a two-DML flow to satisfy the
 * Status_Progression_Lottery_Validation rule (Waitlisted -> Pre-Offer -> Seat Offered).
 *
 * When the offer optimizer rescinds an offer on a capacity in the pull, the seat it
 * frees goes to the next family on that queue in the same pull, settling again until
 * no released seat has a candidate. Offers move to Seat Offered once, after settling.
 *
 * Bypasses the AcademicInterest after-trigger during DML to prevent cascading
 * DML and platform event lock contention. Explicitly calls rollup, history and
 * sibling priority services after bypass-protected DML.
 *
 * In a grade-by-grade run each job recalculates one grade and then enqueues the next, so the
 * sibling priority a lower grade's offers grant is committed before the next grade ranks.
 */
public with sharing class WaitlistRecalcQueueable implements Queueable {
  @TestVisible
  private static final Integer LOCK_TIMEOUT_MINUTES = 30;
  /**
   * Passes per pull, the first included, before a released seat is left open for the next pull.
   */
  @TestVisible
  private static final Integer MAX_REFILL_PASSES = 10;
  /**
   * Share of each governor limit a refill pass may run into; the rest is kept for finalizing,
   * whose Seat Offered update runs the record-triggered flows on every surviving offer.
   */
  @TestVisible
  private static Decimal refillLimitsShare = 0.5;
  @TestVisible
  private static List<LimitsUsage> refillPassCosts = new List<LimitsUsage>();
  @TestVisible
  private static LimitsUsage usageBeforeFinalize;
  private static final String QUEUE_FIELDS =
    'SELECT Id, Lottery_Capacity__c, Status, Current_Priority_Group__c, ' +
    'Date_of_Current_Priority_Change__c, Randomized_Sort_Key__c, Waitlist_Position__c, ' +
    'IndividualApplicationId, School_Rank__c, CreatedDate, Application_Submitted_Date__c, ' +
    'Original_Priority_Group__c ' +
    'FROM AcademicInterest ';
  private static final Set<String> QUEUE_STATUSES = new Set<String>{
    WaitlistConstants.STATUS_WAITLISTED,
    LotteryConstants.STATUS_ELIGIBLE
  };

  @TestVisible
  private final Set<Id> capacityIds;
  /**
   * Capacity ids of the grades still to run after this one, lowest grade first.
   */
  @TestVisible
  private final List<Set<Id>> remainingGrades;
  private final WaitlistRecalcService recalcService;
  private final OfferOptimizerService optimizerService;
  private final DatabaseRepo databaseRepo;
  private final Map<Id, Integer> seatsOverrideByCapacity;
  private final SeatOfferWithdrawalService withdrawalService;
  private final LotteryCapacityRollupService rollupService;
  private final WaitlistHistoryService historyService;
  private final DynamicSiblingPriorityService siblingPriorityService;
  private final QueueableEnqueuer enqueuer;

  public WaitlistRecalcQueueable(Set<Id> capacityIds) {
    this(
      capacityIds,
      new WaitlistRecalcServiceImpl(),
      new OfferOptimizerServiceImpl(),
      new SeatOfferWithdrawalServiceImpl(),
      new SystemModeDatabaseRepo(),
      new Map<Id, Integer>(),
      new LotteryCapacityRollupServiceImpl(),
      new WaitlistHistoryServiceImpl()
    );
  }

  public WaitlistRecalcQueueable(Set<Id> capacityIds, Map<Id, Integer> seatsOverride) {
    this(
      capacityIds,
      new WaitlistRecalcServiceImpl(),
      new OfferOptimizerServiceImpl(),
      new SeatOfferWithdrawalServiceImpl(),
      new SystemModeDatabaseRepo(),
      seatsOverride != null ? seatsOverride : new Map<Id, Integer>(),
      new LotteryCapacityRollupServiceImpl(),
      new WaitlistHistoryServiceImpl()
    );
  }

  /**
   * One grade of a grade-by-grade run: recalculates the first grade's capacities, then enqueues
   * the next grade's job with the rest.
   * @param capacityIdsByGrade capacity ids per grade, lowest grade first
   */
  public WaitlistRecalcQueueable(
    List<Set<Id>> capacityIdsByGrade,
    Map<Id, Integer> seatsOverride,
    QueueableEnqueuer enqueuer
  ) {
    this(
      capacityIdsByGrade,
      new WaitlistRecalcServiceImpl(),
      new OfferOptimizerServiceImpl(),
      new SeatOfferWithdrawalServiceImpl(),
      new SystemModeDatabaseRepo(),
      seatsOverride,
      new LotteryCapacityRollupServiceImpl(),
      new WaitlistHistoryServiceImpl(),
      new DynamicSiblingPriorityServiceImpl(),
      enqueuer
    );
  }

  @TestVisible
  private WaitlistRecalcQueueable(
    Set<Id> capacityIds,
    WaitlistRecalcService recalcService,
    OfferOptimizerService optimizerService,
    SeatOfferWithdrawalService withdrawalService,
    DatabaseRepo databaseRepo,
    Map<Id, Integer> seatsOverride,
    LotteryCapacityRollupService rollupService,
    WaitlistHistoryService historyService
  ) {
    this(
      new List<Set<Id>>{ capacityIds },
      recalcService,
      optimizerService,
      withdrawalService,
      databaseRepo,
      seatsOverride,
      rollupService,
      historyService,
      new DynamicSiblingPriorityServiceImpl(),
      new SystemQueueableEnqueuer()
    );
  }

  @TestVisible
  private WaitlistRecalcQueueable(
    List<Set<Id>> capacityIdsByGrade,
    WaitlistRecalcService recalcService,
    OfferOptimizerService optimizerService,
    SeatOfferWithdrawalService withdrawalService,
    DatabaseRepo databaseRepo,
    Map<Id, Integer> seatsOverride,
    LotteryCapacityRollupService rollupService,
    WaitlistHistoryService historyService,
    DynamicSiblingPriorityService siblingPriorityService,
    QueueableEnqueuer enqueuer
  ) {
    List<Set<Id>> grades = new List<Set<Id>>(capacityIdsByGrade);
    this.capacityIds = grades.remove(0);
    this.remainingGrades = grades;
    this.recalcService = recalcService;
    this.optimizerService = optimizerService;
    this.withdrawalService = withdrawalService;
    this.databaseRepo = databaseRepo;
    this.seatsOverrideByCapacity = seatsOverride != null ? seatsOverride : new Map<Id, Integer>();
    this.rollupService = rollupService;
    this.historyService = historyService;
    this.siblingPriorityService = siblingPriorityService;
    this.enqueuer = enqueuer;
  }

  public void execute(QueueableContext context) {
    enqueuer.attachFinalizer(new FailureFinalizer(this));
    if (capacityIds != null && !capacityIds.isEmpty()) {
      Savepoint sp = databaseRepo.setSavepoint();
      try {
        executeRecalculation();
      } catch (Exception e) {
        databaseRepo.rollback(sp);
        reportError(e);
      }
    }
    if (!remainingGrades.isEmpty()) {
      enqueuer.enqueue(
        new WaitlistRecalcQueueable(remainingGrades, seatsOverrideByCapacity, enqueuer)
      );
    }
  }

  /**
   * Reports a job that died uncaught as Failed and hands the chain on. Its own enqueue was rolled
   * back with it.
   * @param failure the uncaught exception, or null when the job succeeded
   */
  @TestVisible
  private void finish(Exception failure) {
    if (failure == null) {
      return;
    }
    reportError(failure);
    if (!remainingGrades.isEmpty()) {
      enqueuer.enqueue(
        new WaitlistRecalcQueueable(remainingGrades, seatsOverrideByCapacity, enqueuer)
      );
    }
  }

  private class FailureFinalizer implements Finalizer {
    private final WaitlistRecalcQueueable job;

    private FailureFinalizer(WaitlistRecalcQueueable job) {
      this.job = job;
    }

    public void execute(FinalizerContext context) {
      job.finish(
        context.getResult() == ParentJobResult.UNHANDLED_EXCEPTION ? context.getException() : null
      );
    }
  }

  private void executeRecalculation() {
    List<Lottery_Capacity__c> lockedCapacities = excludeRunInProgress(
      (List<Lottery_Capacity__c>) databaseRepo.queryWithBinds(
        'SELECT Id, Remaining_Available_Seats__c, Is_Processing__c, Lock_Acquired_At__c ' +
        'FROM Lottery_Capacity__c WHERE Id IN :capacityIds FOR UPDATE',
        new Map<String, Object>{ 'capacityIds' => capacityIds }
      )
    );

    if (lockedCapacities.isEmpty()) {
      return;
    }
    Set<Id> recalcCapacityIds = new Map<Id, Lottery_Capacity__c>(lockedCapacities).keySet();

    // Set status to Processing after lock acquired
    for (Lottery_Capacity__c cap : lockedCapacities) {
      cap.Last_Recalculation_Status__c = 'Processing';
      cap.Last_Recalculation_Date__c = Datetime.now();
      cap.Last_Recalculation_Error__c = null;
    }
    databaseRepo.updateSObjects(lockedCapacities);

    Map<Id, Lottery_Capacity__c> capacitiesById = new Map<Id, Lottery_Capacity__c>(
      lockedCapacities
    );

    LimitsUsage firstPassStart = limitsUsed();
    List<AcademicInterest> waitlistedRecords = (List<AcademicInterest>) databaseRepo.queryWithBinds(
      QUEUE_FIELDS + 'WHERE Lottery_Capacity__c IN :capacityIds AND Status IN :statuses',
      new Map<String, Object>{ 'capacityIds' => recalcCapacityIds, 'statuses' => QUEUE_STATUSES }
    );

    if (waitlistedRecords.isEmpty()) {
      setCompleted(lockedCapacities);
      return;
    }

    // Capture old positions for WMH diff
    Map<Id, AcademicInterest> oldRecordsById = new Map<Id, AcademicInterest>();
    for (AcademicInterest record : waitlistedRecords) {
      oldRecordsById.put(
        record.Id,
        new AcademicInterest(
          Id = record.Id,
          Status = record.Status,
          Waitlist_Position__c = record.Waitlist_Position__c,
          Current_Priority_Group__c = record.Current_Priority_Group__c,
          Randomized_Sort_Key__c = record.Randomized_Sort_Key__c
        )
      );
    }

    List<AcademicInterest> changedRecords = recalcService.recalculatePositionsByCapacity(
      waitlistedRecords
    );

    Set<Id> changedRecordIds = new Set<Id>();
    for (AcademicInterest record : changedRecords) {
      changedRecordIds.add(record.Id);
    }

    Map<Id, List<AcademicInterest>> recordsByCapacity = groupByCapacity(waitlistedRecords);
    Map<Id, Integer> seatsByCapacity = new Map<Id, Integer>();
    for (Id capacityId : recordsByCapacity.keySet()) {
      seatsByCapacity.put(capacityId, determineAvailableSeats(capacityId, capacitiesById));
    }
    Pull pull = new Pull(capacitiesById);
    List<AcademicInterest> allRecordsToUpdate = promoteIntoSeats(
      recordsByCapacity,
      seatsByCapacity,
      changedRecordIds,
      pull
    );
    updateBypassingTrigger(allRecordsToUpdate);
    pull.queueById.putAll(allRecordsToUpdate);

    if (!pull.applicationIds.isEmpty()) {
      Map<Id, Integer> releasedByCapacity = settleOffers(pull, pull.applicationIds);
      refillReleasedSeats(pull, releasedByCapacity, limitsUsed().since(firstPassStart));
      finalizeOffers(pull);
      applySiblingPriority(pull);
    }

    // Explicitly call side effects skipped by bypass
    rollupService.recalculate(recalcCapacityIds);

    List<AcademicInterest> remainingWaitlisted = new List<AcademicInterest>();
    for (AcademicInterest record : pull.queueById.values()) {
      if (
        (record.Status == WaitlistConstants.STATUS_WAITLISTED ||
        record.Status == LotteryConstants.STATUS_ELIGIBLE) && record.Waitlist_Position__c != null
      ) {
        remainingWaitlisted.add(record);
      }
    }
    if (!remainingWaitlisted.isEmpty()) {
      historyService.createHistoryRecords(oldRecordsById, remainingWaitlisted);
    }

    setCompleted(lockedCapacities);
  }

  /**
   * Promotes the top of each capacity's queue into its open seats and renumbers the rest. A
   * capacity with no open seat contributes only its records whose position changed.
   */
  private List<AcademicInterest> promoteIntoSeats(
    Map<Id, List<AcademicInterest>> recordsByCapacity,
    Map<Id, Integer> seatsByCapacity,
    Set<Id> changedRecordIds,
    Pull pull
  ) {
    List<AcademicInterest> recordsToUpdate = new List<AcademicInterest>();
    for (Id capacityId : recordsByCapacity.keySet()) {
      List<AcademicInterest> capacityRecords = recordsByCapacity.get(capacityId);
      Integer availableSeats = seatsByCapacity.get(capacityId);

      if (availableSeats != null && availableSeats > 0) {
        List<AcademicInterest> sorted = new List<AcademicInterest>(capacityRecords);
        sorted.sort(new WaitlistPositionComparator());
        List<AcademicInterest> toPromote = recalcService.getRecordsToPromote(
          sorted,
          availableSeats
        );

        for (AcademicInterest record : toPromote) {
          pull.transitions.add(
            new LotteryStatusChange(
              record.Id,
              record.Status,
              LotteryConstants.STATUS_PRE_OFFER,
              WaitlistConstants.TRANSITION_REASON_WAITLIST_PROMOTION,
              record.Current_Priority_Group__c
            )
          );
          record.Status = LotteryConstants.STATUS_PRE_OFFER;
          record.Waitlist_Position__c = null;
          if (record.IndividualApplicationId != null) {
            pull.applicationIds.add(record.IndividualApplicationId);
            pull.passApplicationIds.add(record.IndividualApplicationId);
          }
        }

        Integer position = 1;
        for (AcademicInterest record : sorted) {
          if (
            record.Status == WaitlistConstants.STATUS_WAITLISTED ||
            record.Status == LotteryConstants.STATUS_ELIGIBLE
          ) {
            record.Waitlist_Position__c = position;
            position++;
          }
        }

        recordsToUpdate.addAll(capacityRecords);
      } else {
        for (AcademicInterest record : capacityRecords) {
          if (changedRecordIds.contains(record.Id)) {
            recordsToUpdate.add(record);
          }
        }
      }
    }
    return recordsToUpdate;
  }

  /**
   * Offers each released seat to the next family on its queue and settles again, until no
   * released seat has a candidate. A pass starts only while the pass cap and the limits budget
   * allow it; otherwise the seat stays open and its capacity carries a note for staff.
   */
  private void refillReleasedSeats(
    Pull pull,
    Map<Id, Integer> releasedByCapacity,
    LimitsUsage firstPassCost
  ) {
    LimitsUsage maxPassCost = firstPassCost;
    Integer pass = 1;
    while (!releasedByCapacity.isEmpty()) {
      if (pass >= MAX_REFILL_PASSES) {
        noteOpenSeats(
          pull,
          releasedByCapacity.keySet(),
          'Refill stopped at the ' + MAX_REFILL_PASSES + '-pass cap.'
        );
        return;
      }
      String exhaustedLimit = exhaustedLimit(maxPassCost);
      if (exhaustedLimit != null) {
        noteOpenSeats(
          pull,
          releasedByCapacity.keySet(),
          'Refill stopped before pass ' +
            (pass + 1) +
            ': the ' +
            exhaustedLimit +
            ' budget is used.'
        );
        return;
      }
      pass++;
      LimitsUsage passStart = limitsUsed();
      releasedByCapacity = refillPass(pull, releasedByCapacity);
      LimitsUsage passCost = limitsUsed().since(passStart);
      refillPassCosts.add(passCost);
      maxPassCost = maxPassCost.max(passCost);
    }
  }

  /**
   * One refill pass: refreshes the released capacities' seat counts, promotes the next eligible
   * choices into min(released, remaining) seats, then settles them. Returns the seats this pass
   * released in turn.
   */
  private Map<Id, Integer> refillPass(Pull pull, Map<Id, Integer> releasedByCapacity) {
    Set<Id> releasedCapacityIds = releasedByCapacity.keySet();
    rollupService.recalculate(releasedCapacityIds);
    Map<Id, Lottery_Capacity__c> refreshedById = new Map<Id, Lottery_Capacity__c>(
      (List<Lottery_Capacity__c>) databaseRepo.queryWithBinds(
        'SELECT Id, Remaining_Available_Seats__c FROM Lottery_Capacity__c WHERE Id IN :capacityIds',
        new Map<String, Object>{ 'capacityIds' => releasedCapacityIds }
      )
    );
    List<AcademicInterest> queue = (List<AcademicInterest>) databaseRepo.queryWithBinds(
      QUEUE_FIELDS +
        'WHERE Lottery_Capacity__c IN :capacityIds AND Status IN :statuses ' +
        'AND Id NOT IN :rescindedIds',
      new Map<String, Object>{
        'capacityIds' => releasedCapacityIds,
        'statuses' => QUEUE_STATUSES,
        'rescindedIds' => pull.rescindedIds()
      }
    );

    Map<Id, Integer> seatsByCapacity = new Map<Id, Integer>();
    for (Id capacityId : releasedCapacityIds) {
      Integer remaining = determineAvailableSeats(capacityId, refreshedById, false);
      seatsByCapacity.put(capacityId, Math.min(releasedByCapacity.get(capacityId), remaining));
    }
    pull.passApplicationIds.clear();
    List<AcademicInterest> recordsToUpdate = promoteIntoSeats(
      groupByCapacity(queue),
      seatsByCapacity,
      new Set<Id>(),
      pull
    );
    updateBypassingTrigger(recordsToUpdate);
    pull.queueById.putAll(recordsToUpdate);

    if (pull.passApplicationIds.isEmpty()) {
      return new Map<Id, Integer>();
    }
    return settleOffers(pull, new Set<Id>(pull.passApplicationIds));
  }

  /**
   * Keeps each family's best-ranked live offer, rescinds the rest and withdraws their lower-ranked
   * queue choices. Returns the seats the rescinded offers free on capacities in the pull.
   */
  private Map<Id, Integer> settleOffers(Pull pull, Set<Id> applicationIds) {
    Map<Id, Integer> releasedByCapacity = new Map<Id, Integer>();
    List<AcademicInterest> activeOfferRecords = (List<AcademicInterest>) databaseRepo.queryWithBinds(
      'SELECT Id, Status, IndividualApplicationId, Lottery_Capacity__c, School_Rank__c, ' +
        'Current_Priority_Group__c, Randomized_Sort_Key__c, CreatedDate, ' +
        'Lottery_Capacity__r.Lottery_Run_Log__r.Status__c ' +
        'FROM AcademicInterest ' +
        'WHERE IndividualApplicationId IN :applicationIds AND Status IN :statuses',
      new Map<String, Object>{
        'applicationIds' => applicationIds,
        'statuses' => new Set<String>{
          LotteryConstants.STATUS_PRE_OFFER,
          LotteryConstants.STATUS_SEAT_OFFERED
        }
      }
    );

    if (activeOfferRecords.isEmpty()) {
      return releasedByCapacity;
    }

    List<AcademicInterest> rescinded = optimizerService.optimizeOffers(
      activeOfferRecords,
      pull.transitions
    );
    pull.offersById.putAll(activeOfferRecords);

    // Withdraw lower-ranked applications for offered students
    List<AcademicInterest> remainingOffers = new List<AcademicInterest>();
    for (AcademicInterest r : activeOfferRecords) {
      if (
        r.Status == LotteryConstants.STATUS_PRE_OFFER ||
        r.Status == LotteryConstants.STATUS_SEAT_OFFERED
      ) {
        remainingOffers.add(r);
      }
    }
    Set<Id> excludeIds = new Map<Id, AcademicInterest>(activeOfferRecords).keySet();
    List<LotteryStatusChange> withdrawTransitions = new List<LotteryStatusChange>();
    List<AcademicInterest> withdrawn = withdrawalService.withdrawLowerRankedApplications(
      remainingOffers,
      excludeIds,
      withdrawTransitions
    );

    List<AcademicInterest> recordsToUpdate = new List<AcademicInterest>(rescinded);
    recordsToUpdate.addAll(withdrawn);
    if (!recordsToUpdate.isEmpty()) {
      ensureRescindReasons(recordsToUpdate);
      updateBypassingTrigger(recordsToUpdate);
    }
    for (AcademicInterest record : recordsToUpdate) {
      if (record.IndividualApplicationId != null) {
        pull.lostOfferApplicationIds.add(record.IndividualApplicationId);
      }
    }

    for (AcademicInterest record : rescinded) {
      Id capacityId = record.Lottery_Capacity__c;
      if (pull.capacitiesById.containsKey(capacityId)) {
        Integer released = releasedByCapacity.get(capacityId);
        releasedByCapacity.put(capacityId, released == null ? 1 : released + 1);
      }
    }
    return releasedByCapacity;
  }

  /**
   * Moves the settled Pre-Offers to Seat Offered once, so no family is notified of an offer the
   * same pull rescinds, then points each application at its best offer.
   */
  private void finalizeOffers(Pull pull) {
    usageBeforeFinalize = limitsUsed();
    if (pull.offersById.isEmpty()) {
      return;
    }

    List<AcademicInterest> recordsToUpdate = new List<AcademicInterest>();
    for (AcademicInterest record : pull.offersById.values()) {
      if (record.Status == LotteryConstants.STATUS_PRE_OFFER && !isAwaitingPublish(record)) {
        pull.transitions.add(
          new LotteryStatusChange(
            record.Id,
            record.Status,
            LotteryConstants.STATUS_SEAT_OFFERED,
            WaitlistConstants.TRANSITION_REASON_WAITLIST_OFFER_FINALIZED,
            record.Current_Priority_Group__c
          )
        );
        record.Status = LotteryConstants.STATUS_SEAT_OFFERED;
        recordsToUpdate.add(record);
      }
    }
    updateBypassingTrigger(recordsToUpdate);

    repointCurrentOffers(pull.applicationIds);
  }

  /**
   * Lifts the siblings of the pull's offered applications to Sibling Attending, and drops those of
   * applications it took choices from that hold no offer. The pull saves with the School
   * Application after-trigger bypassed, which skips the change that trigger would make; it stays
   * bypassed here so the priority change publishes no second recalculation.
   */
  private void applySiblingPriority(Pull pull) {
    AcademicInterestTriggerHandler.enableBypass();
    try {
      siblingPriorityService.handleUpgrade(pull.applicationIds);
      if (!pull.lostOfferApplicationIds.isEmpty()) {
        siblingPriorityService.handleDowngrade(pull.lostOfferApplicationIds);
      }
    } finally {
      AcademicInterestTriggerHandler.disableBypass();
    }
  }

  private void updateBypassingTrigger(List<AcademicInterest> records) {
    if (records.isEmpty()) {
      return;
    }
    AcademicInterestTriggerHandler.enableBypass();
    try {
      databaseRepo.updateSObjects(records);
    } finally {
      AcademicInterestTriggerHandler.disableBypass();
    }
  }

  /**
   * Names the first governor limit the next refill pass could push past its share, assuming it
   * costs as much as the most expensive pass so far; null while every limit has room.
   */
  private static String exhaustedLimit(LimitsUsage passCost) {
    LimitsUsage used = limitsUsed();
    if (used.queries + passCost.queries >= Limits.getLimitQueries() * refillLimitsShare) {
      return 'SOQL query';
    }
    if (
      used.dmlStatements + passCost.dmlStatements >=
      Limits.getLimitDmlStatements() * refillLimitsShare
    ) {
      return 'DML statement';
    }
    if (used.dmlRows + passCost.dmlRows >= Limits.getLimitDmlRows() * refillLimitsShare) {
      return 'DML row';
    }
    if (used.cpuTime + passCost.cpuTime >= Limits.getLimitCpuTime() * refillLimitsShare) {
      return 'CPU time';
    }
    return null;
  }

  private static LimitsUsage limitsUsed() {
    return new LimitsUsage(
      Limits.getQueries(),
      Limits.getDmlStatements(),
      Limits.getDmlRows(),
      Limits.getCpuTime()
    );
  }

  private static void noteOpenSeats(Pull pull, Set<Id> capacityIds, String reason) {
    for (Id capacityId : capacityIds) {
      pull.capacitiesById.get(capacityId).Last_Recalculation_Error__c =
        reason + ' A released seat is still open: re-run this grade\'s waitlist pull to fill it.';
    }
  }

  /**
   * Points each promoted application's Current_School_Offer__c at its
   * best-ranked (lowest School_Rank__c) live offer once the optimizer and
   * withdrawals have settled. An unranked offer only wins when no ranked one is
   * left, and on equal rank Seat Offered beats a rescinded offer. The respond-by
   * date is deliberately not written.
   */
  private void repointCurrentOffers(Set<Id> applicationIds) {
    List<AcademicInterest> offers = (List<AcademicInterest>) databaseRepo.queryWithBinds(
      'SELECT Id, Status, IndividualApplicationId, School_Rank__c, ' +
        'IndividualApplication.Current_School_Offer__c ' +
        'FROM AcademicInterest ' +
        'WHERE IndividualApplicationId IN :applicationIds AND Status IN :statuses ' +
        'ORDER BY School_Rank__c ASC NULLS LAST, CreatedDate ASC',
      new Map<String, Object>{
        'applicationIds' => applicationIds,
        'statuses' => new Set<String>{
          LotteryConstants.STATUS_SEAT_OFFERED,
          LotteryConstants.STATUS_RESCINDED_OPTIMIZATION
        }
      }
    );

    Map<Id, AcademicInterest> bestByApplication = new Map<Id, AcademicInterest>();
    for (AcademicInterest offer : offers) {
      AcademicInterest best = bestByApplication.get(offer.IndividualApplicationId);
      if (outranks(offer, bestByApplication.get(offer.IndividualApplicationId))) {
        bestByApplication.put(offer.IndividualApplicationId, offer);
      }
    }

    List<IndividualApplication> applicationsToUpdate = new List<IndividualApplication>();
    for (AcademicInterest best : bestByApplication.values()) {
      if (best.IndividualApplication.Current_School_Offer__c != best.Id) {
        applicationsToUpdate.add(
          new IndividualApplication(
            Id = best.IndividualApplicationId,
            Current_School_Offer__c = best.Id
          )
        );
      }
    }
    if (!applicationsToUpdate.isEmpty()) {
      databaseRepo.updateSObjects(applicationsToUpdate);
    }
  }

  private static Boolean outranks(AcademicInterest candidate, AcademicInterest best) {
    if (best == null) {
      return true;
    }
    if (candidate.School_Rank__c == best.School_Rank__c) {
      return candidate.Status == LotteryConstants.STATUS_SEAT_OFFERED &&
        best.Status != LotteryConstants.STATUS_SEAT_OFFERED;
    }
    return candidate.School_Rank__c != null &&
      (best.School_Rank__c == null ||
      candidate.School_Rank__c < best.School_Rank__c);
  }

  /**
   * An offer on a lottery run that is not yet published stays at Pre-Offer, because Seat Offered
   * notifies the family and Publish moves the run's Pre-Offer records on together.
   */
  private static Boolean isAwaitingPublish(AcademicInterest record) {
    Lottery_Run_Log__c runLog = record.Lottery_Capacity__r?.Lottery_Run_Log__r;
    return runLog != null && runLog.Status__c != LotteryConstants.LOTTERY_RUN_STATUS_PUBLISHED;
  }

  /**
   * Safety check: ensures all records being set to a withdrawal status have
   * the correct reason field populated to satisfy the
   * Require_Withdraw_Rescind_Reason validation rule.
   *
   * Withdrawn/Declined requires Withdrawn_Declined_Reason_Picklist__c.
   * Rescinded requires Rescinded_Reason__c.
   */
  private static void ensureRescindReasons(List<AcademicInterest> records) {
    for (AcademicInterest record : records) {
      if (record.Status == LotteryConstants.STATUS_WITHDRAWN_DECLINED) {
        if (String.isBlank(record.Withdrawn_Declined_Reason_Picklist__c)) {
          record.Withdrawn_Declined_Reason_Picklist__c = LotteryConstants.WITHDRAWN_REASON_PICKLIST_OTHER;
        }
        if (String.isBlank(record.Declined_Withdrawn_Reason__c)) {
          record.Declined_Withdrawn_Reason__c = 'System: Waitlist Recalculation';
        }
      } else if (
        record.Status == LotteryConstants.STATUS_RESCINDED &&
        String.isBlank(record.Rescinded_Reason__c)
      ) {
        record.Rescinded_Reason__c = 'System: Waitlist Recalculation';
      }
    }
  }

  /**
   * Drops capacities a lottery run still holds: mid-run their Eligible records are undrawn and
   * their seat counts stale, and the run publishes its own recalculation when it finishes.
   * A lock older than the run lock's timeout is abandoned, as in {@link LotteryLockServiceImpl}.
   */
  private static List<Lottery_Capacity__c> excludeRunInProgress(
    List<Lottery_Capacity__c> capacities
  ) {
    Datetime staleBefore = Datetime.now().addMinutes(-LOCK_TIMEOUT_MINUTES);
    List<Lottery_Capacity__c> available = new List<Lottery_Capacity__c>();
    for (Lottery_Capacity__c capacity : capacities) {
      if (capacity.Is_Processing__c != true || capacity.Lock_Acquired_At__c < staleBefore) {
        available.add(capacity);
      }
    }
    return available;
  }

  private void setCompleted(List<Lottery_Capacity__c> lockedCapacities) {
    for (Lottery_Capacity__c cap : lockedCapacities) {
      cap.Last_Recalculation_Status__c = 'Completed';
      cap.Last_Recalculation_Date__c = Datetime.now();
    }
    databaseRepo.updateSObjects(lockedCapacities);
  }

  private void reportError(Exception e) {
    String errorMsg = e.getMessage() + '\n' + e.getStackTraceString();
    List<Lottery_Capacity__c> capsToUpdate = new List<Lottery_Capacity__c>();
    for (Id capId : capacityIds) {
      capsToUpdate.add(
        new Lottery_Capacity__c(
          Id = capId,
          Last_Recalculation_Status__c = 'Failed',
          Last_Recalculation_Date__c = Datetime.now(),
          Last_Recalculation_Error__c = errorMsg.left(32768)
        )
      );
    }
    try {
      databaseRepo.updateSObjects(capsToUpdate);
    } catch (Exception reportEx) {
      System.debug(LoggingLevel.ERROR, 'Failed to report recalc error: ' + reportEx.getMessage());
    }
  }

  private Integer determineAvailableSeats(
    Id capacityId,
    Map<Id, Lottery_Capacity__c> capacitiesById
  ) {
    return determineAvailableSeats(capacityId, capacitiesById, true);
  }

  private Integer determineAvailableSeats(
    Id capacityId,
    Map<Id, Lottery_Capacity__c> capacitiesById,
    Boolean applyOverride
  ) {
    Lottery_Capacity__c capacity = capacitiesById.get(capacityId);
    Decimal remaining = capacity?.Remaining_Available_Seats__c;
    Integer liveSeats = remaining != null && remaining > 0 ? remaining.intValue() : 0;
    if (applyOverride && seatsOverrideByCapacity.containsKey(capacityId)) {
      // The override is the count staff saw when they pressed; a run that has filled seats since
      // then must not have them offered again, so the count read under the lock caps it.
      Integer overrideVal = seatsOverrideByCapacity.get(capacityId);
      return overrideVal != null && overrideVal > 0 ? Math.min(overrideVal, liveSeats) : 0;
    }
    return liveSeats;
  }

  private static Map<Id, List<AcademicInterest>> groupByCapacity(List<AcademicInterest> records) {
    Map<Id, List<AcademicInterest>> result = new Map<Id, List<AcademicInterest>>();
    for (AcademicInterest record : records) {
      Id capacityId = record.Lottery_Capacity__c;
      if (capacityId == null) {
        continue;
      }
      if (!result.containsKey(capacityId)) {
        result.put(capacityId, new List<AcademicInterest>());
      }
      result.get(capacityId).add(record);
    }
    return result;
  }

  /**
   * State one pull carries across its passes.
   */
  private class Pull {
    private final Map<Id, Lottery_Capacity__c> capacitiesById;
    private final List<LotteryStatusChange> transitions = new List<LotteryStatusChange>();
    private final Set<Id> applicationIds = new Set<Id>();
    private final Set<Id> passApplicationIds = new Set<Id>();
    private final Set<Id> lostOfferApplicationIds = new Set<Id>();
    private final Map<Id, AcademicInterest> queueById = new Map<Id, AcademicInterest>();
    private final Map<Id, AcademicInterest> offersById = new Map<Id, AcademicInterest>();

    private Pull(Map<Id, Lottery_Capacity__c> capacitiesById) {
      this.capacitiesById = capacitiesById;
    }

    private Set<Id> rescindedIds() {
      Set<Id> ids = new Set<Id>();
      for (AcademicInterest offer : offersById.values()) {
        if (offer.Status == LotteryConstants.STATUS_RESCINDED_OPTIMIZATION) {
          ids.add(offer.Id);
        }
      }
      return ids;
    }
  }

  /**
   * Governor limits used, or the difference between two readings.
   */
  @TestVisible
  private class LimitsUsage {
    @TestVisible
    private final Integer queries;
    @TestVisible
    private final Integer dmlStatements;
    @TestVisible
    private final Integer dmlRows;
    @TestVisible
    private final Integer cpuTime;

    private LimitsUsage(Integer queries, Integer dmlStatements, Integer dmlRows, Integer cpuTime) {
      this.queries = queries;
      this.dmlStatements = dmlStatements;
      this.dmlRows = dmlRows;
      this.cpuTime = cpuTime;
    }

    private LimitsUsage since(LimitsUsage start) {
      return new LimitsUsage(
        queries - start.queries,
        dmlStatements - start.dmlStatements,
        dmlRows - start.dmlRows,
        cpuTime - start.cpuTime
      );
    }

    private LimitsUsage max(LimitsUsage other) {
      return new LimitsUsage(
        Math.max(queries, other.queries),
        Math.max(dmlStatements, other.dmlStatements),
        Math.max(dmlRows, other.dmlRows),
        Math.max(cpuTime, other.cpuTime)
      );
    }
  }
}