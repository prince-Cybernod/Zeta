/**
 * Tests for {@link LotteryOrchestrationServiceImpl}.
 */
@IsTest(IsParallel=true)
private class LotteryOrchestrationServiceImplTest {
  private static final LotteryOrchestrationServiceImpl SERVICE;
  private static final LotterySortServiceMock SORT_MOCK;
  private static final OfferOptimizerServiceMock OPTIMIZER_MOCK;
  private static final SeatOfferWithdrawalServiceMock WITHDRAWAL_MOCK;
  private static final DatabaseRepoMock DB_MOCK;
  private static final EventBusRepoMock EVENT_BUS_MOCK;
  private static final LotteryCapacityRollupServiceMock ROLLUP_MOCK;
  private static final DynamicSiblingPriorityServiceMock SIBLING_MOCK;

  static {
    SORT_MOCK = new LotterySortServiceMock();
    OPTIMIZER_MOCK = new OfferOptimizerServiceMock();
    WITHDRAWAL_MOCK = new SeatOfferWithdrawalServiceMock();
    DB_MOCK = new DatabaseRepoMock();
    EVENT_BUS_MOCK = new EventBusRepoMock();
    ROLLUP_MOCK = new LotteryCapacityRollupServiceMock();
    SIBLING_MOCK = new DynamicSiblingPriorityServiceMock();
    SERVICE = new LotteryOrchestrationServiceImpl(
      SORT_MOCK,
      OPTIMIZER_MOCK,
      WITHDRAWAL_MOCK,
      DB_MOCK,
      EVENT_BUS_MOCK,
      ROLLUP_MOCK,
      SIBLING_MOCK
    );
  }

  @IsTest
  private static void runLottery_withNullInput_returnsEmptyResult() {
    LotteryRunResult result = SERVICE.runLottery(null);

    Assert.isNotNull(result, 'Result should not be null');
    Assert.areEqual(0, result.totalEligible, 'Total eligible should be 0');
    Assert.areEqual(0, result.preOffersAssigned, 'Pre-offers assigned should be 0');
    Assert.areEqual(0, result.offersRescinded, 'Offers rescinded should be 0');
    Assert.areEqual(0, result.waitlisted, 'Waitlisted should be 0');
    Assert.isTrue(result.isSuccess, 'Should be success');
  }

  @IsTest
  private static void runLottery_withEmptySet_returnsEmptyResult() {
    LotteryRunResult result = SERVICE.runLottery(new Set<Id>());

    Assert.isNotNull(result, 'Result should not be null');
    Assert.areEqual(0, result.totalEligible, 'Total eligible should be 0');
    Assert.isTrue(result.isSuccess, 'Should be success');
  }

  @IsTest
  private static void lotteryRunResult_defaultValues_areCorrect() {
    LotteryRunResult result = new LotteryRunResult();

    Assert.areEqual(0, result.totalEligible, 'Default totalEligible should be 0');
    Assert.areEqual(0, result.preOffersAssigned, 'Default preOffersAssigned should be 0');
    Assert.areEqual(0, result.offersRescinded, 'Default offersRescinded should be 0');
    Assert.areEqual(0, result.waitlisted, 'Default waitlisted should be 0');
    Assert.isNotNull(result.capacitiesProcessed, 'capacitiesProcessed should not be null');
    Assert.isTrue(result.capacitiesProcessed.isEmpty(), 'capacitiesProcessed should be empty');
    Assert.isTrue(result.isSuccess, 'Default isSuccess should be true');
    Assert.isNull(result.errorMessage, 'Default errorMessage should be null');
    Assert.areEqual(0, result.withdrawnCount, 'Default withdrawnCount should be 0');
  }

  @IsTest
  private static void constructor_default_canBeInstantiated() {
    LotteryOrchestrationServiceImpl instance = new LotteryOrchestrationServiceImpl();

    Assert.isNotNull(instance, 'Service should be instantiable');
  }

  @IsTest
  private static void runLottery_withNoMatchingCapacities_returnsEmptyResult() {
    Id fakeCapacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>())
      .thenReturn(new List<AcademicInterest>());

    LotteryRunResult result = SERVICE.runLottery(new Set<Id>{ fakeCapacityId });

    Assert.isNotNull(result, 'Result should not be null');
    Assert.areEqual(0, result.totalEligible, 'Total eligible should be 0 (no matching records)');
    Assert.isTrue(result.isSuccess, 'Should be success even with no matches');
  }

  @IsTest
  private static void runLottery_withEligibleRecords_assignsPreOffers() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Lottery_Capacity__c capacity = (Lottery_Capacity__c) ReadOnlySObject.create(
      new Lottery_Capacity__c(Id = capacityId, Grade__c = 'K', Total_Available_Seats__c = 10),
      new Map<String, Object>{ 'Remaining_Available_Seats__c' => 3 }
    );

    List<AcademicInterest> eligibleRecords = new List<AcademicInterest>();
    for (Integer i = 0; i < 5; i++) {
      eligibleRecords.add(
        new AcademicInterest(
          Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          Status = LotteryConstants.STATUS_ELIGIBLE,
          Lottery_Capacity__c = capacityId,
          Current_Priority_Group__c = 1,
          Randomized_Sort_Key__c = i * 100
        )
      );
    }

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ capacity })
      .thenReturn(eligibleRecords);
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid().thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.assignRandomizedSortKeys()).thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.sortByLotteryOrder()).thenReturn(eligibleRecords);
    OPTIMIZER_MOCK.when(OPTIMIZER_MOCK.method.optimizeOffers())
      .thenReturn(new List<AcademicInterest>());
    WITHDRAWAL_MOCK.when(WITHDRAWAL_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());
    EVENT_BUS_MOCK.when(EVENT_BUS_MOCK.method.publishList())
      .thenReturn(new List<Database.SaveResult>());

    LotteryRunResult result = SERVICE.runLottery(new Set<Id>{ capacityId });

    Assert.isTrue(result.isSuccess, 'Lottery run should succeed');
    Assert.areEqual(5, result.totalEligible, 'Should have 5 eligible records');
    Assert.areEqual(
      3,
      result.preOffersAssigned,
      'Should assign 3 pre-offers (limited by capacity)'
    );
    Assert.areEqual(2, result.waitlisted, 'Should waitlist 2 remaining students');
    Assert.areEqual(0, result.offersRescinded, 'No offers should be rescinded');
    Assert.areEqual(1, result.capacitiesProcessed.size(), 'Should process 1 capacity');
    SORT_MOCK.verify(SORT_MOCK.method.assignRandomizedSortKeys());
    SORT_MOCK.verify(SORT_MOCK.method.sortByLotteryOrder());
    OPTIMIZER_MOCK.verify(OPTIMIZER_MOCK.method.optimizeOffers());
    DB_MOCK.verify(DB_MOCK.method.updateSObjects(), 2);
    EVENT_BUS_MOCK.verify(EVENT_BUS_MOCK.method.publishList());
  }

  @IsTest
  private static void runLottery_withLowerRankedEligible_withdrawsWithReason() {
    Id offeredCapacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id fullCapacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id appId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);

    List<Lottery_Capacity__c> capacities = new List<Lottery_Capacity__c>{
      (Lottery_Capacity__c) ReadOnlySObject.create(
        new Lottery_Capacity__c(
          Id = offeredCapacityId,
          Grade__c = 'K',
          Total_Available_Seats__c = 1
        ),
        new Map<String, Object>{ 'Remaining_Available_Seats__c' => 1 }
      ),
      (Lottery_Capacity__c) ReadOnlySObject.create(
        new Lottery_Capacity__c(Id = fullCapacityId, Grade__c = 'K', Total_Available_Seats__c = 1),
        new Map<String, Object>{ 'Remaining_Available_Seats__c' => 0 }
      )
    };

    AcademicInterest offered = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_ELIGIBLE,
      Lottery_Capacity__c = offeredCapacityId,
      IndividualApplicationId = appId,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    AcademicInterest lowerRanked = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_ELIGIBLE,
      Lottery_Capacity__c = fullCapacityId,
      IndividualApplicationId = appId,
      School_Rank__c = 2,
      Current_Priority_Group__c = 1
    );

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(capacities)
      .thenReturn(new List<AcademicInterest>{ offered, lowerRanked });
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid().thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.assignRandomizedSortKeys()).thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.sortByLotteryOrder())
      .thenReturn(new List<AcademicInterest>{ offered })
      .thenReturn(new List<AcademicInterest>{ lowerRanked });
    OPTIMIZER_MOCK.when(OPTIMIZER_MOCK.method.optimizeOffers())
      .thenReturn(new List<AcademicInterest>());
    WITHDRAWAL_MOCK.when(WITHDRAWAL_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());
    EVENT_BUS_MOCK.when(EVENT_BUS_MOCK.method.publishList())
      .thenReturn(new List<Database.SaveResult>());

    LotteryRunResult result = SERVICE.runLottery(new Set<Id>{ offeredCapacityId, fullCapacityId });

    Assert.isTrue(result.isSuccess, 'Lottery run should succeed');
    Assert.areEqual(1, result.withdrawnCount, 'Should withdraw the lower-ranked application');
    Assert.areEqual(
      LotteryConstants.STATUS_WITHDRAWN_DECLINED,
      lowerRanked.Status,
      'Status should be Withdrawn/Declined'
    );
    Assert.areEqual(
      'Higher choice offered',
      lowerRanked.Withdrawn_Declined_Reason_Picklist__c,
      'Withdrawn/Declined reason picklist should be set'
    );
    Assert.areEqual(
      LotteryConstants.WITHDRAWN_REASON_SEAT_OFFER,
      lowerRanked.Declined_Withdrawn_Reason__c,
      'Declined/Withdrawn reason should be set'
    );
  }

  @IsTest
  private static void runLottery_withMultipleCapacities_processesAll() {
    Id capacityId1 = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id capacityId2 = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    List<Lottery_Capacity__c> capacities = new List<Lottery_Capacity__c>{
      (Lottery_Capacity__c) ReadOnlySObject.create(
        new Lottery_Capacity__c(Id = capacityId1, Grade__c = 'K', Total_Available_Seats__c = 5),
        new Map<String, Object>{ 'Remaining_Available_Seats__c' => 2 }
      ),
      (Lottery_Capacity__c) ReadOnlySObject.create(
        new Lottery_Capacity__c(Id = capacityId2, Grade__c = '1', Total_Available_Seats__c = 5),
        new Map<String, Object>{ 'Remaining_Available_Seats__c' => 2 }
      )
    };

    List<AcademicInterest> eligibleRecords = new List<AcademicInterest>{
      new AcademicInterest(
        Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
        Status = LotteryConstants.STATUS_ELIGIBLE,
        Lottery_Capacity__c = capacityId1,
        Current_Priority_Group__c = 1,
        Randomized_Sort_Key__c = 100
      ),
      new AcademicInterest(
        Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
        Status = LotteryConstants.STATUS_ELIGIBLE,
        Lottery_Capacity__c = capacityId1,
        Current_Priority_Group__c = 1,
        Randomized_Sort_Key__c = 200
      ),
      new AcademicInterest(
        Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
        Status = LotteryConstants.STATUS_ELIGIBLE,
        Lottery_Capacity__c = capacityId1,
        Current_Priority_Group__c = 2,
        Randomized_Sort_Key__c = 300
      ),
      new AcademicInterest(
        Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
        Status = LotteryConstants.STATUS_ELIGIBLE,
        Lottery_Capacity__c = capacityId2,
        Current_Priority_Group__c = 1,
        Randomized_Sort_Key__c = 100
      )
    };

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(capacities)
      .thenReturn(eligibleRecords);
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid().thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.assignRandomizedSortKeys()).thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.sortByLotteryOrder())
      .thenReturn(
        new List<AcademicInterest>{ eligibleRecords[0], eligibleRecords[1], eligibleRecords[2] }
      )
      .thenReturn(new List<AcademicInterest>{ eligibleRecords[3] });
    OPTIMIZER_MOCK.when(OPTIMIZER_MOCK.method.optimizeOffers())
      .thenReturn(new List<AcademicInterest>());
    WITHDRAWAL_MOCK.when(WITHDRAWAL_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());
    EVENT_BUS_MOCK.when(EVENT_BUS_MOCK.method.publishList())
      .thenReturn(new List<Database.SaveResult>());

    LotteryRunResult result = SERVICE.runLottery(new Set<Id>{ capacityId1, capacityId2 });

    Assert.isTrue(result.isSuccess, 'Lottery run should succeed');
    Assert.areEqual(4, result.totalEligible, 'Should have 4 total eligible records');
    Assert.areEqual(3, result.preOffersAssigned, 'Should assign 3 pre-offers (2 + 1)');
    Assert.areEqual(1, result.waitlisted, 'Should waitlist 1 student');
    Assert.areEqual(2, result.capacitiesProcessed.size(), 'Should process 2 capacities');
  }

  @IsTest
  private static void runLottery_withOfferOptimization_reportsRescindedOffers() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Lottery_Capacity__c capacity = (Lottery_Capacity__c) ReadOnlySObject.create(
      new Lottery_Capacity__c(Id = capacityId, Grade__c = 'K', Total_Available_Seats__c = 5),
      new Map<String, Object>{ 'Remaining_Available_Seats__c' => 3 }
    );

    List<AcademicInterest> eligibleRecords = new List<AcademicInterest>();
    for (Integer i = 0; i < 3; i++) {
      eligibleRecords.add(
        new AcademicInterest(
          Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          Status = LotteryConstants.STATUS_ELIGIBLE,
          Lottery_Capacity__c = capacityId,
          Current_Priority_Group__c = 1,
          Randomized_Sort_Key__c = i * 100
        )
      );
    }

    List<AcademicInterest> rescindedOffers = new List<AcademicInterest>{
      new AcademicInterest(
        Id = eligibleRecords[0].Id,
        Status = LotteryConstants.STATUS_RESCINDED_OPTIMIZATION
      )
    };

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ capacity })
      .thenReturn(eligibleRecords);
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid().thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.assignRandomizedSortKeys()).thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.sortByLotteryOrder()).thenReturn(eligibleRecords);
    OPTIMIZER_MOCK.when(OPTIMIZER_MOCK.method.optimizeOffers()).thenReturn(rescindedOffers);
    WITHDRAWAL_MOCK.when(WITHDRAWAL_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());
    EVENT_BUS_MOCK.when(EVENT_BUS_MOCK.method.publishList())
      .thenReturn(new List<Database.SaveResult>());

    LotteryRunResult result = SERVICE.runLottery(new Set<Id>{ capacityId });

    Assert.isTrue(result.isSuccess, 'Lottery run should succeed');
    Assert.areEqual(3, result.totalEligible, 'Should have 3 eligible records');
    Assert.areEqual(3, result.preOffersAssigned, 'Should assign 3 pre-offers');
    Assert.areEqual(1, result.offersRescinded, 'Should report 1 rescinded offer');
    Assert.areEqual(0, result.waitlisted, 'No waitlisted (all got pre-offers initially)');
  }

  @IsTest
  private static void runLottery_withEligibleRecords_capturesTransitions() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Lottery_Capacity__c capacity = (Lottery_Capacity__c) ReadOnlySObject.create(
      new Lottery_Capacity__c(Id = capacityId, Grade__c = 'K', Total_Available_Seats__c = 10),
      new Map<String, Object>{ 'Remaining_Available_Seats__c' => 2 }
    );

    List<AcademicInterest> eligibleRecords = new List<AcademicInterest>();
    for (Integer i = 0; i < 4; i++) {
      eligibleRecords.add(
        new AcademicInterest(
          Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          Status = LotteryConstants.STATUS_ELIGIBLE,
          Lottery_Capacity__c = capacityId,
          Current_Priority_Group__c = 1,
          Randomized_Sort_Key__c = i * 100
        )
      );
    }

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ capacity })
      .thenReturn(eligibleRecords);
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid().thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.assignRandomizedSortKeys()).thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.sortByLotteryOrder()).thenReturn(eligibleRecords);
    OPTIMIZER_MOCK.when(OPTIMIZER_MOCK.method.optimizeOffers())
      .thenReturn(new List<AcademicInterest>());
    WITHDRAWAL_MOCK.when(WITHDRAWAL_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());
    EVENT_BUS_MOCK.when(EVENT_BUS_MOCK.method.publishList())
      .thenReturn(new List<Database.SaveResult>());

    LotteryRunResult result = SERVICE.runLottery(new Set<Id>{ capacityId });

    Assert.isTrue(result.isSuccess, 'Lottery run should succeed');
    Assert.isNotNull(result.transitions, 'Transitions should not be null');
    Assert.areEqual(
      4,
      result.transitions.size(),
      'Should capture 4 transitions (2 pre-offers + 2 waitlisted)'
    );

    // Verify pre-offer transitions
    Integer preOfferTransitions = 0;
    Integer waitlistTransitions = 0;
    for (LotteryStatusChange transition : result.transitions) {
      Assert.areEqual(
        LotteryConstants.STATUS_ELIGIBLE,
        transition.fromStatus,
        'All transitions should start from Eligible'
      );
      if (transition.toStatus == LotteryConstants.STATUS_PRE_OFFER) {
        preOfferTransitions++;
        Assert.areEqual(
          LotteryConstants.TRANSITION_REASON_LOTTERY_OFFER,
          transition.reason,
          'Pre-offer transition should have LOTTERY_OFFER reason'
        );
      } else if (transition.toStatus == LotteryConstants.STATUS_WAITLISTED) {
        waitlistTransitions++;
        Assert.areEqual(
          LotteryConstants.TRANSITION_REASON_NO_SEATS,
          transition.reason,
          'Waitlist transition should have NO_SEATS_AVAILABLE reason'
        );
      }
    }
    Assert.areEqual(2, preOfferTransitions, 'Should have 2 pre-offer transitions');
    Assert.areEqual(2, waitlistTransitions, 'Should have 2 waitlist transitions');
  }

  // ==================== Step Method Tests ====================

  @IsTest
  private static void randomizeApplications_withNullInput_returnsZero() {
    Integer count = SERVICE.randomizeApplications(null, null, null);

    Assert.areEqual(0, count, 'Should return 0 for null input');
  }

  @IsTest
  private static void randomizeApplications_withEmptySet_returnsZero() {
    Integer count = SERVICE.randomizeApplications(new Set<Id>(), null, null);

    Assert.areEqual(0, count, 'Should return 0 for empty set');
  }

  @IsTest
  private static void randomizeApplications_withEligibleRecords_assignsKeysAndCommits() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    List<AcademicInterest> eligibleRecords = new List<AcademicInterest>();
    for (Integer i = 0; i < 3; i++) {
      eligibleRecords.add(
        new AcademicInterest(
          Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          Status = LotteryConstants.STATUS_ELIGIBLE,
          Lottery_Capacity__c = capacityId,
          Current_Priority_Group__c = 1
        )
      );
    }

    DB_MOCK.when(DB_MOCK.method.queryWithBinds()).thenReturn(eligibleRecords);
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.assignRandomizedSortKeys()).thenReturnVoid();

    Integer count = SERVICE.randomizeApplications(new Set<Id>{ capacityId }, null, null);

    Assert.areEqual(3, count, 'Should return count of records processed');
    SORT_MOCK.verify(SORT_MOCK.method.assignRandomizedSortKeys());
    DB_MOCK.verify(DB_MOCK.method.updateSObjects());
  }

  @IsTest
  private static void assignPreOffers_withNullInput_returnsEmptyResult() {
    AssignPreOffersResult result = SERVICE.assignPreOffers(null, null, null);

    Assert.isNotNull(result, 'Result should not be null');
    Assert.areEqual(0, result.preOfferCount, 'preOfferCount should be 0');
    Assert.isTrue(result.isSuccess, 'Should be success');
  }

  @IsTest
  private static void assignPreOffers_withEligibleRecords_assignsOffersAndCommits() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Lottery_Capacity__c capacity = (Lottery_Capacity__c) ReadOnlySObject.create(
      new Lottery_Capacity__c(Id = capacityId, Grade__c = 'K', Total_Available_Seats__c = 5),
      new Map<String, Object>{ 'Remaining_Available_Seats__c' => 2 }
    );

    List<AcademicInterest> eligibleRecords = new List<AcademicInterest>();
    for (Integer i = 0; i < 4; i++) {
      eligibleRecords.add(
        new AcademicInterest(
          Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          Status = LotteryConstants.STATUS_ELIGIBLE,
          Lottery_Capacity__c = capacityId,
          Current_Priority_Group__c = 1,
          Randomized_Sort_Key__c = i * 100
        )
      );
    }

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ capacity })
      .thenReturn(eligibleRecords);
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.sortByLotteryOrder()).thenReturn(eligibleRecords);

    AssignPreOffersResult result = SERVICE.assignPreOffers(new Set<Id>{ capacityId }, null, null);

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(2, result.preOfferCount, 'Should assign 2 pre-offers (limited by capacity)');
    DB_MOCK.verify(DB_MOCK.method.updateSObjects());
  }

  @IsTest
  private static void optimizeOffers_withNullRunLogId_returnsEmptyResult() {
    OptimizeOffersResult result = SERVICE.optimizeOffers(null);

    Assert.isNotNull(result, 'Result should not be null');
    Assert.areEqual(0, result.rescindedCount, 'rescindedCount should be 0');
    Assert.isTrue(result.isSuccess, 'Should be success');
  }

  @IsTest
  private static void optimizeOffers_withPreOfferRecords_optimizesAndCommits() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    List<Lottery_Capacity__c> capacities = new List<Lottery_Capacity__c>{
      new Lottery_Capacity__c(Id = capacityId)
    };

    List<AcademicInterest> preOfferRecords = new List<AcademicInterest>();
    for (Integer i = 0; i < 3; i++) {
      preOfferRecords.add(
        new AcademicInterest(
          Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          Status = LotteryConstants.STATUS_PRE_OFFER,
          Lottery_Capacity__c = capacityId,
          Current_Priority_Group__c = 1
        )
      );
    }

    List<AcademicInterest> rescindedRecords = new List<AcademicInterest>{ preOfferRecords[0] };

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(capacities)
      .thenReturn(preOfferRecords);
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid();
    OPTIMIZER_MOCK.when(OPTIMIZER_MOCK.method.optimizeOffers()).thenReturn(rescindedRecords);
    WITHDRAWAL_MOCK.when(WITHDRAWAL_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());

    OptimizeOffersResult result = SERVICE.optimizeOffers(runLogId);

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(1, result.rescindedCount, 'Should rescind 1 offer');
    OPTIMIZER_MOCK.verify(OPTIMIZER_MOCK.method.optimizeOffers());
    DB_MOCK.verify(DB_MOCK.method.updateSObjects());
  }

  @IsTest
  private static void finalizeLottery_withNullInput_returnsEmptyResult() {
    FinalizeResult result = SERVICE.finalizeLottery(null, null);

    Assert.isNotNull(result, 'Result should not be null');
    Assert.areEqual(0, result.waitlistCount, 'waitlistCount should be 0');
    Assert.areEqual(0, result.eventsPublished, 'eventsPublished should be 0');
    Assert.isTrue(result.isSuccess, 'Should be success');
  }

  @IsTest
  private static void finalizeLottery_withEligibleRecords_waitlistsAndPublishesEvents() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    List<AcademicInterest> eligibleRecords = new List<AcademicInterest>();
    for (Integer i = 0; i < 3; i++) {
      eligibleRecords.add(
        new AcademicInterest(
          Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          Status = LotteryConstants.STATUS_ELIGIBLE,
          Lottery_Capacity__c = capacityId,
          Current_Priority_Group__c = 1
        )
      );
    }

    DB_MOCK.when(DB_MOCK.method.queryWithBinds()).thenReturn(eligibleRecords);
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid().thenReturnVoid();
    EVENT_BUS_MOCK.when(EVENT_BUS_MOCK.method.publishList())
      .thenReturn(new List<Database.SaveResult>());

    FinalizeResult result = SERVICE.finalizeLottery(new Set<Id>{ capacityId }, runLogId);

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(3, result.waitlistCount, 'Should waitlist 3 students');
    Assert.areEqual(1, result.eventsPublished, 'Should publish 1 event');
    DB_MOCK.verify(DB_MOCK.method.updateSObjects(), 2);
    EVENT_BUS_MOCK.verify(EVENT_BUS_MOCK.method.publishList());
  }

  // ==================== Batch Method Tests ====================

  // --- randomizeApplicationsBatch ---

  @IsTest
  private static void randomizeApplicationsBatch_withRecords_returnsProcessedResult() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    List<AcademicInterest> eligibleRecords = new List<AcademicInterest>();
    for (Integer i = 0; i < 3; i++) {
      eligibleRecords.add(
        new AcademicInterest(
          Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          Status = LotteryConstants.STATUS_ELIGIBLE,
          Lottery_Capacity__c = capacityId,
          Current_Priority_Group__c = 1
        )
      );
    }

    DB_MOCK.when(DB_MOCK.method.queryWithBinds()).thenReturn(eligibleRecords);
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.assignRandomizedSortKeys()).thenReturnVoid();

    RandomizeBatchResult result = SERVICE.randomizeApplicationsBatch(
      new Set<Id>{ capacityId },
      null,
      null,
      null,
      5
    );

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(3, result.processedCount, 'Should process 3 records');
    Assert.areEqual(
      eligibleRecords[2].Id,
      result.lastRecordId,
      'lastRecordId should be last record in batch'
    );
    Assert.isFalse(result.hasMore, 'hasMore should be false when records < batchSize');
    SORT_MOCK.verify(SORT_MOCK.method.assignRandomizedSortKeys());
    DB_MOCK.verify(DB_MOCK.method.updateSObjects());
  }

  @IsTest
  private static void randomizeApplicationsBatch_withFullBatch_setsHasMoreTrue() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Integer batchSize = 3;

    List<AcademicInterest> eligibleRecords = new List<AcademicInterest>();
    for (Integer i = 0; i < batchSize; i++) {
      eligibleRecords.add(
        new AcademicInterest(
          Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          Status = LotteryConstants.STATUS_ELIGIBLE,
          Lottery_Capacity__c = capacityId,
          Current_Priority_Group__c = 1
        )
      );
    }

    DB_MOCK.when(DB_MOCK.method.queryWithBinds()).thenReturn(eligibleRecords);
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.assignRandomizedSortKeys()).thenReturnVoid();

    RandomizeBatchResult result = SERVICE.randomizeApplicationsBatch(
      new Set<Id>{ capacityId },
      null,
      null,
      null,
      batchSize
    );

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.isTrue(result.hasMore, 'hasMore should be true when records == batchSize');
    Assert.areEqual(batchSize, result.processedCount, 'Should process batchSize records');
  }

  @IsTest
  private static void randomizeApplicationsBatch_withNoRecords_returnsEmptyResult() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    DB_MOCK.when(DB_MOCK.method.queryWithBinds()).thenReturn(new List<AcademicInterest>());

    RandomizeBatchResult result = SERVICE.randomizeApplicationsBatch(
      new Set<Id>{ capacityId },
      null,
      null,
      null,
      5
    );

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(0, result.processedCount, 'processedCount should be 0');
    Assert.isFalse(result.hasMore, 'hasMore should be false');
    Assert.isNull(result.lastRecordId, 'lastRecordId should be null');
  }

  @IsTest
  private static void randomizeApplicationsBatch_withNullInput_returnsEmptyResult() {
    RandomizeBatchResult result = SERVICE.randomizeApplicationsBatch(null, null, null, null, 5);

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(0, result.processedCount, 'processedCount should be 0');
    Assert.isFalse(result.hasMore, 'hasMore should be false');
  }

  // --- assignPreOffersBatch ---

  @IsTest
  private static void assignPreOffersBatch_withRecords_assignsOffersAndReturnsCursor() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Lottery_Capacity__c capacity = (Lottery_Capacity__c) ReadOnlySObject.create(
      new Lottery_Capacity__c(Id = capacityId, Grade__c = 'K', Total_Available_Seats__c = 10),
      new Map<String, Object>{ 'Remaining_Available_Seats__c' => 5 }
    );

    List<AcademicInterest> eligibleRecords = new List<AcademicInterest>();
    for (Integer i = 0; i < 3; i++) {
      eligibleRecords.add(
        new AcademicInterest(
          Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          Status = LotteryConstants.STATUS_ELIGIBLE,
          Lottery_Capacity__c = capacityId,
          Current_Priority_Group__c = 1,
          Randomized_Sort_Key__c = i * 100
        )
      );
    }

    ROLLUP_MOCK.when(ROLLUP_MOCK.method.recalculate()).thenReturnVoid();
    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ capacity })
      .thenReturn(eligibleRecords)
      .thenReturn(eligibleRecords)
      .thenReturn(new List<AcademicInterest>());
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid();
    SORT_MOCK.when(SORT_MOCK.method.sortByLotteryOrder())
      .thenReturn(eligibleRecords)
      .thenReturn(eligibleRecords);

    AssignPreOffersResult result = SERVICE.assignPreOffersBatch(
      new Set<Id>{ capacityId },
      null,
      null,
      null,
      5
    );

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(3, result.preOfferCount, 'Should assign 3 pre-offers (within capacity)');
    Assert.areEqual(
      eligibleRecords[2].Id,
      result.lastRecordId,
      'lastRecordId should be last record in batch'
    );
    Assert.isFalse(result.hasMore, 'hasMore should be false when records < batchSize');
    DB_MOCK.verify(DB_MOCK.method.updateSObjects());
  }

  @IsTest
  private static void assignPreOffersBatch_withNoRecords_returnsEmptyResult() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Lottery_Capacity__c capacity = (Lottery_Capacity__c) ReadOnlySObject.create(
      new Lottery_Capacity__c(Id = capacityId, Grade__c = 'K', Total_Available_Seats__c = 10),
      new Map<String, Object>{ 'Remaining_Available_Seats__c' => 5 }
    );

    ROLLUP_MOCK.when(ROLLUP_MOCK.method.recalculate()).thenReturnVoid();
    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ capacity })
      .thenReturn(new List<AcademicInterest>())
      .thenReturn(new List<AcademicInterest>());

    AssignPreOffersResult result = SERVICE.assignPreOffersBatch(
      new Set<Id>{ capacityId },
      null,
      null,
      null,
      5
    );

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(0, result.preOfferCount, 'preOfferCount should be 0');
    Assert.isFalse(result.hasMore, 'hasMore should be false');
    Assert.isNull(result.lastRecordId, 'lastRecordId should be null');
  }

  @IsTest
  private static void assignPreOffersBatch_withNullInput_returnsEmptyResult() {
    AssignPreOffersResult result = SERVICE.assignPreOffersBatch(null, null, null, null, 5);

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(0, result.preOfferCount, 'preOfferCount should be 0');
    Assert.isFalse(result.hasMore, 'hasMore should be false');
  }

  @IsTest
  private static void assignPreOffersBatch_overMoreThanOneBatch_offersOnlySeatsInWholeGradeLotteryOrder() {
    InMemoryLotteryDb db = new InMemoryLotteryDb();
    List<Id> capacityIds = new List<Id>{ db.addCapacity(20), db.addCapacity(20) };
    Integer recordCount = 450;
    Map<Id, Set<Id>> expectedWinnerIds = new Map<Id, Set<Id>>();
    Map<Id, Map<Decimal, Id>> secondGroupIdsByKey = new Map<Id, Map<Decimal, Id>>();
    for (Id capacityId : capacityIds) {
      expectedWinnerIds.put(capacityId, new Set<Id>());
      secondGroupIdsByKey.put(capacityId, new Map<Decimal, Id>());
    }

    // Keys scatter each capacity's best numbers over every Id slice; priority group 1 sits in the last slice.
    for (Integer i = 0; i < recordCount; i++) {
      Id capacityId = capacityIds[Math.mod(i, 2)];
      AcademicInterest record = new AcademicInterest(
        Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
        IndividualApplicationId = SObjectIds.generateFakeId(
          Schema.IndividualApplication.SObjectType
        ),
        Status = LotteryConstants.STATUS_ELIGIBLE,
        Lottery_Capacity__c = capacityId,
        Current_Priority_Group__c = i >= recordCount - 20 ? 1 : 2,
        Randomized_Sort_Key__c = Math.mod(i * 7919, recordCount) + 1
      );
      db.addInterest(record);
      if (record.Current_Priority_Group__c == 1) {
        expectedWinnerIds.get(capacityId).add(record.Id);
      } else {
        secondGroupIdsByKey.get(capacityId).put(record.Randomized_Sort_Key__c, record.Id);
      }
    }
    for (Id capacityId : capacityIds) {
      List<Decimal> keys = new List<Decimal>(secondGroupIdsByKey.get(capacityId).keySet());
      keys.sort();
      for (Integer i = 0; i < 10; i++) {
        expectedWinnerIds.get(capacityId).add(secondGroupIdsByKey.get(capacityId).get(keys[i]));
      }
    }

    LotteryOrchestrationServiceImpl service = newInMemoryService(db);
    Integer totalPreOffers = 0;
    Id lastRecordId = null;
    Boolean hasMore = true;
    while (hasMore) {
      AssignPreOffersResult result = service.assignPreOffersBatch(
        new Set<Id>(capacityIds),
        null,
        null,
        lastRecordId,
        200
      );
      Assert.isTrue(result.isSuccess, 'Each batch should succeed: ' + result.errorMessage);
      totalPreOffers += result.preOfferCount;
      lastRecordId = result.lastRecordId;
      hasMore = result.hasMore;
    }

    for (Id capacityId : capacityIds) {
      Set<Id> preOfferIds = db.idsWith(capacityId, LotteryConstants.STATUS_PRE_OFFER);
      Assert.areEqual(
        20,
        preOfferIds.size(),
        'Each capacity should get only its 20 seats across all batches'
      );
      Assert.areEqual(
        expectedWinnerIds.get(capacityId),
        preOfferIds,
        'Pre-Offers should go to the winners of the whole grade drawn in lottery order'
      );
    }
    Assert.areEqual(40, totalPreOffers, 'Batches should report 40 Pre-Offers in total');
  }

  @IsTest
  private static void assignPreOffersBatch_lastBatchOfGrade_siblingWinsNextGradeSeat() {
    InMemoryLotteryDb db = new InMemoryLotteryDb();
    Id kindergartenId = db.addCapacity(1);
    Id gradeOneId = db.addCapacity(1);
    AcademicInterest younger = db.addEligible(kindergartenId, 1, 1);
    AcademicInterest olderSibling = db.addEligible(gradeOneId, 4, 1);
    AcademicInterest districtApplicant = db.addEligible(gradeOneId, 3, 2);
    SiblingUpgradeFake siblings = new SiblingUpgradeFake(db);
    siblings.liftOnUpgrade(younger.IndividualApplicationId, olderSibling.Id);
    LotteryOrchestrationServiceImpl service = newInMemoryService(db, siblings);

    assignWholeGrade(service, kindergartenId, 200);
    assignWholeGrade(service, gradeOneId, 200);

    Assert.areEqual(
      new Set<Id>{ olderSibling.Id },
      db.idsWith(gradeOneId, LotteryConstants.STATUS_PRE_OFFER),
      'The sibling lifted to Group 1 should win the Grade 1 seat over the Group 3 applicant'
    );
    Assert.isTrue(
      db.idsWith(gradeOneId, LotteryConstants.STATUS_ELIGIBLE).contains(districtApplicant.Id),
      'The Group 3 applicant should not get the seat'
    );
    Assert.areEqual(
      new List<Set<Id>>{
        new Set<Id>{ younger.IndividualApplicationId },
        new Set<Id>{ olderSibling.IndividualApplicationId }
      },
      siblings.upgradeCalls,
      'Each grade\'s last batch should upgrade once, for exactly that grade\'s offered applications'
    );
  }

  @IsTest
  private static void assignPreOffersBatch_moreToCome_skipsSiblingUpgrade() {
    InMemoryLotteryDb db = new InMemoryLotteryDb();
    Id capacityId = db.addCapacity(3);
    for (Integer i = 1; i <= 3; i++) {
      db.addEligible(capacityId, 1, i);
    }
    SiblingUpgradeFake siblings = new SiblingUpgradeFake(db);

    AssignPreOffersResult result = newInMemoryService(db, siblings)
      .assignPreOffersBatch(new Set<Id>{ capacityId }, null, null, null, 2);

    Assert.isTrue(result.isSuccess, 'The batch should succeed: ' + result.errorMessage);
    Assert.isTrue(result.hasMore, 'A full batch should report more to come');
    Assert.isTrue(siblings.upgradeCalls.isEmpty(), 'No upgrade should run before the last batch');
  }

  @IsTest
  private static void assignPreOffersBatch_lastBatchWithRecords_runsSiblingUpgradeOnceInBypass() {
    InMemoryLotteryDb db = new InMemoryLotteryDb();
    Id capacityId = db.addCapacity(3);
    Set<Id> offeredApplicationIds = new Set<Id>();
    for (Integer i = 1; i <= 3; i++) {
      offeredApplicationIds.add(db.addEligible(capacityId, 1, i).IndividualApplicationId);
    }
    SiblingUpgradeFake siblings = new SiblingUpgradeFake(db);
    LotteryOrchestrationServiceImpl service = newInMemoryService(db, siblings);

    AssignPreOffersResult first = service.assignPreOffersBatch(
      new Set<Id>{ capacityId },
      null,
      null,
      null,
      2
    );
    AssignPreOffersResult last = service.assignPreOffersBatch(
      new Set<Id>{ capacityId },
      null,
      null,
      first.lastRecordId,
      2
    );

    Assert.isTrue(last.isSuccess, 'The last batch should succeed: ' + last.errorMessage);
    Assert.isFalse(last.hasMore, 'A short batch should be the last');
    Assert.areEqual(
      new List<Set<Id>>{ offeredApplicationIds },
      siblings.upgradeCalls,
      'The last batch should upgrade once, for every Pre-Offer in the grade'
    );
    Assert.areEqual(
      new List<Boolean>{ true },
      siblings.bypassDuringCalls,
      'The School Application after-trigger bypass should be on during the upgrade'
    );
    Assert.isFalse(
      AcademicInterestTriggerHandler.isBypassEnabled(),
      'The bypass should be off after the upgrade'
    );
  }

  @IsTest
  private static void assignPreOffersBatch_closingEmptyCall_runsSiblingUpgrade() {
    InMemoryLotteryDb db = new InMemoryLotteryDb();
    Id capacityId = db.addCapacity(2);
    Set<Id> offeredApplicationIds = new Set<Id>();
    for (Integer i = 1; i <= 2; i++) {
      offeredApplicationIds.add(db.addEligible(capacityId, 1, i).IndividualApplicationId);
    }
    SiblingUpgradeFake siblings = new SiblingUpgradeFake(db);
    LotteryOrchestrationServiceImpl service = newInMemoryService(db, siblings);

    AssignPreOffersResult full = service.assignPreOffersBatch(
      new Set<Id>{ capacityId },
      null,
      null,
      null,
      2
    );
    Assert.isTrue(full.hasMore, 'A full batch should report more to come');
    Assert.isTrue(siblings.upgradeCalls.isEmpty(), 'No upgrade should run on a full batch');

    AssignPreOffersResult closing = service.assignPreOffersBatch(
      new Set<Id>{ capacityId },
      null,
      null,
      full.lastRecordId,
      2
    );

    Assert.isTrue(closing.isSuccess, 'The closing call should succeed: ' + closing.errorMessage);
    Assert.isFalse(closing.hasMore, 'The closing call should end the grade');
    Assert.areEqual(
      new List<Set<Id>>{ offeredApplicationIds },
      siblings.upgradeCalls,
      'The closing empty call should run the upgrade for the grade'
    );
    Assert.areEqual(
      new List<Boolean>{ true },
      siblings.bypassDuringCalls,
      'The School Application after-trigger bypass should be on during the upgrade'
    );
  }

  @IsTest
  private static void assignPreOffersBatch_noPreOffers_skipsSiblingUpgrade() {
    InMemoryLotteryDb db = new InMemoryLotteryDb();
    Id capacityId = db.addCapacity(0);
    db.addEligible(capacityId, 1, 1);
    SiblingUpgradeFake siblings = new SiblingUpgradeFake(db);

    AssignPreOffersResult result = newInMemoryService(db, siblings)
      .assignPreOffersBatch(new Set<Id>{ capacityId }, null, null, null, 200);

    Assert.isTrue(result.isSuccess, 'The batch should succeed: ' + result.errorMessage);
    Assert.areEqual(0, result.preOfferCount, 'A grade with no seats should get no Pre-Offers');
    Assert.isTrue(
      siblings.upgradeCalls.isEmpty(),
      'No upgrade should run when the grade has no Pre-Offers'
    );
  }

  @IsTest
  private static void assignPreOffersBatch_upgradeThrows_returnsError() {
    InMemoryLotteryDb db = new InMemoryLotteryDb();
    Id capacityId = db.addCapacity(1);
    db.addEligible(capacityId, 1, 1);
    SiblingUpgradeFake siblings = new SiblingUpgradeFake(db);
    siblings.failure = new DmlException('sibling upgrade failed');

    AssignPreOffersResult result = newInMemoryService(db, siblings)
      .assignPreOffersBatch(new Set<Id>{ capacityId }, null, null, null, 200);

    Assert.isFalse(result.isSuccess, 'A failed upgrade should fail the Assign call');
    Assert.isTrue(
      result.errorMessage.contains('sibling upgrade failed'),
      'The error should carry the upgrade failure: ' + result.errorMessage
    );
    Assert.isFalse(
      AcademicInterestTriggerHandler.isBypassEnabled(),
      'The bypass should be off after a failed upgrade'
    );
  }

  // --- optimizeOffersBatch ---

  @IsTest
  private static void optimizeOffersBatch_withRecords_optimizesAndReturnsCursor() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    List<Lottery_Capacity__c> capacities = new List<Lottery_Capacity__c>{
      new Lottery_Capacity__c(Id = capacityId)
    };

    List<AcademicInterest> preOfferRecords = new List<AcademicInterest>();
    for (Integer i = 0; i < 3; i++) {
      preOfferRecords.add(
        new AcademicInterest(
          Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          Status = LotteryConstants.STATUS_PRE_OFFER,
          Lottery_Capacity__c = capacityId,
          Current_Priority_Group__c = 1
        )
      );
    }

    List<AcademicInterest> rescindedRecords = new List<AcademicInterest>{ preOfferRecords[0] };

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(capacities)
      .thenReturn(preOfferRecords);
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid();
    OPTIMIZER_MOCK.when(OPTIMIZER_MOCK.method.optimizeOffers()).thenReturn(rescindedRecords);
    WITHDRAWAL_MOCK.when(WITHDRAWAL_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());

    OptimizeOffersResult result = SERVICE.optimizeOffersBatch(runLogId, null, 5);

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(1, result.rescindedCount, 'Should rescind 1 offer');
    Assert.areEqual(
      preOfferRecords[2].Id,
      result.lastRecordId,
      'lastRecordId should be last record in batch'
    );
    Assert.isFalse(result.hasMore, 'hasMore should be false when records < batchSize');
    OPTIMIZER_MOCK.verify(OPTIMIZER_MOCK.method.optimizeOffers());
    DB_MOCK.verify(DB_MOCK.method.updateSObjects());
  }

  @IsTest
  private static void optimizeOffersBatch_withNoPreOfferRecords_returnsEmptyResult() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    List<Lottery_Capacity__c> capacities = new List<Lottery_Capacity__c>{
      new Lottery_Capacity__c(Id = capacityId)
    };

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(capacities)
      .thenReturn(new List<AcademicInterest>());

    OptimizeOffersResult result = SERVICE.optimizeOffersBatch(runLogId, null, 5);

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(0, result.rescindedCount, 'rescindedCount should be 0');
    Assert.isFalse(result.hasMore, 'hasMore should be false');
    Assert.isNull(result.lastRecordId, 'lastRecordId should be null');
  }

  @IsTest
  private static void optimizeOffersBatch_withNullRunLogId_returnsEmptyResult() {
    OptimizeOffersResult result = SERVICE.optimizeOffersBatch(null, null, 5);

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(0, result.rescindedCount, 'rescindedCount should be 0');
    Assert.isFalse(result.hasMore, 'hasMore should be false');
  }

  @IsTest
  private static void optimizeOffersBatch_studentOffersInDifferentBatches_keepsOneOfferPerStudent() {
    InMemoryLotteryDb db = new InMemoryLotteryDb();
    List<Id> applicationIds = newApplicationIds(150);
    Id rankOneCapacityId = db.addCapacity(applicationIds.size());
    Id rankTwoCapacityId = db.addCapacity(applicationIds.size());
    // Rank-1 rows get lower Ids, so a 200-row slice splits students 51-150 from their rank-2 row.
    db.addPreOffers(applicationIds, rankOneCapacityId, 1);
    db.addPreOffers(applicationIds, rankTwoCapacityId, 2);

    optimizeInBatches(db);

    assertOnlyRankOneOffersRemain(db, applicationIds, rankOneCapacityId, rankTwoCapacityId);
  }

  @IsTest
  private static void optimizeOffersBatch_rankOneOfferInLaterBatch_keepsRankOneOfferPerStudent() {
    InMemoryLotteryDb db = new InMemoryLotteryDb();
    List<Id> applicationIds = newApplicationIds(150);
    Id rankOneCapacityId = db.addCapacity(applicationIds.size());
    Id rankTwoCapacityId = db.addCapacity(applicationIds.size());
    // Rank-2 rows get lower Ids, so a 200-row slice splits students 51-150 from their rank-1 row.
    db.addPreOffers(applicationIds, rankTwoCapacityId, 2);
    db.addPreOffers(applicationIds, rankOneCapacityId, 1);

    optimizeInBatches(db);

    assertOnlyRankOneOffersRemain(db, applicationIds, rankOneCapacityId, rankTwoCapacityId);
  }

  // --- finalizeLotteryBatch ---

  @IsTest
  private static void finalizeLotteryBatch_withRecords_waitlistsAndReturnsCursor() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Integer batchSize = 5;

    List<AcademicInterest> eligibleRecords = new List<AcademicInterest>();
    for (Integer i = 0; i < 3; i++) {
      eligibleRecords.add(
        new AcademicInterest(
          Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          Status = LotteryConstants.STATUS_ELIGIBLE,
          Lottery_Capacity__c = capacityId,
          Current_Priority_Group__c = 1
        )
      );
    }

    DB_MOCK.when(DB_MOCK.method.queryWithBinds()).thenReturn(eligibleRecords);
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid().thenReturnVoid();
    ROLLUP_MOCK.when(ROLLUP_MOCK.method.recalculate()).thenReturnVoid();
    EVENT_BUS_MOCK.when(EVENT_BUS_MOCK.method.publishList())
      .thenReturn(new List<Database.SaveResult>());

    FinalizeResult result = SERVICE.finalizeLotteryBatch(
      new Set<Id>{ capacityId },
      runLogId,
      null,
      batchSize
    );

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(3, result.waitlistCount, 'Should waitlist 3 students');
    Assert.areEqual(
      eligibleRecords[2].Id,
      result.lastRecordId,
      'lastRecordId should be last record in batch'
    );
    Assert.isFalse(result.hasMore, 'hasMore should be false when records < batchSize');
    // When hasMore is false, events are published and rollup runs
    Assert.areEqual(1, result.eventsPublished, 'Should publish 1 event on final batch');
    DB_MOCK.verify(DB_MOCK.method.updateSObjects(), 2);
  }

  @IsTest
  private static void finalizeLotteryBatch_withNoRecords_publishesEventsAndReturnsEmpty() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    DB_MOCK.when(DB_MOCK.method.queryWithBinds()).thenReturn(new List<AcademicInterest>());
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid();
    ROLLUP_MOCK.when(ROLLUP_MOCK.method.recalculate()).thenReturnVoid();
    EVENT_BUS_MOCK.when(EVENT_BUS_MOCK.method.publishList())
      .thenReturn(new List<Database.SaveResult>());

    FinalizeResult result = SERVICE.finalizeLotteryBatch(
      new Set<Id>{ capacityId },
      runLogId,
      null,
      5
    );

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(0, result.waitlistCount, 'waitlistCount should be 0');
    Assert.isFalse(result.hasMore, 'hasMore should be false');
    Assert.areEqual(1, result.eventsPublished, 'Should publish events on empty (final) batch');
    EVENT_BUS_MOCK.verify(EVENT_BUS_MOCK.method.publishList());
  }

  @IsTest
  private static void finalizeLotteryBatch_lastBatch_marksCapacitiesQueued() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    DB_MOCK.when(DB_MOCK.method.queryWithBinds()).thenReturn(new List<AcademicInterest>());
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid();
    ROLLUP_MOCK.when(ROLLUP_MOCK.method.recalculate()).thenReturnVoid();
    EVENT_BUS_MOCK.when(EVENT_BUS_MOCK.method.publishList())
      .thenReturn(new List<Database.SaveResult>());

    FinalizeResult result = SERVICE.finalizeLotteryBatch(
      new Set<Id>{ capacityId },
      runLogId,
      null,
      5
    );

    Assert.isTrue(result.isSuccess, 'Should succeed');
    List<Map<String, Object>> calls = DB_MOCK.getCalls(DB_MOCK.method.updateSObjects());
    Assert.areEqual(1, calls.size(), 'Should update the capacities once');
    List<Lottery_Capacity__c> marked = (List<Lottery_Capacity__c>) calls[0].get('sobjects');
    Assert.areEqual(1, marked.size(), 'Should mark each capacity');
    Assert.areEqual(capacityId, marked[0].Id, 'Should mark the finalized capacity');
    Assert.areEqual('Queued', marked[0].Last_Recalculation_Status__c, 'Should be Queued');
    Assert.isNotNull(marked[0].Last_Recalculation_Date__c, 'Should stamp the queue time');
    Assert.isNull(marked[0].Last_Recalculation_Error__c, 'Should clear the error');
    EVENT_BUS_MOCK.verify(EVENT_BUS_MOCK.method.publishList());
  }

  @IsTest
  private static void finalizeLotteryBatch_withNullInput_returnsEmptyResult() {
    FinalizeResult result = SERVICE.finalizeLotteryBatch(null, null, null, 5);

    Assert.isTrue(result.isSuccess, 'Should succeed');
    Assert.areEqual(0, result.waitlistCount, 'waitlistCount should be 0');
    Assert.areEqual(0, result.eventsPublished, 'eventsPublished should be 0');
    Assert.isFalse(result.hasMore, 'hasMore should be false');
  }

  private static LotteryOrchestrationServiceImpl newInMemoryService(InMemoryLotteryDb db) {
    return newInMemoryService(db, new SiblingUpgradeFake(db));
  }

  private static LotteryOrchestrationServiceImpl newInMemoryService(
    InMemoryLotteryDb db,
    DynamicSiblingPriorityService siblingPriorityService
  ) {
    return new LotteryOrchestrationServiceImpl(
      new LotterySortServiceImpl(),
      new OfferOptimizerServiceImpl(),
      new NoWithdrawalService(),
      db,
      new EventBusRepoMock(),
      new InMemoryCapacityRollup(db),
      siblingPriorityService
    );
  }

  private static void assignWholeGrade(
    LotteryOrchestrationServiceImpl service,
    Id capacityId,
    Integer batchSize
  ) {
    Id lastRecordId = null;
    Boolean hasMore = true;
    while (hasMore) {
      AssignPreOffersResult result = service.assignPreOffersBatch(
        new Set<Id>{ capacityId },
        null,
        null,
        lastRecordId,
        batchSize
      );
      Assert.isTrue(result.isSuccess, 'Each batch should succeed: ' + result.errorMessage);
      lastRecordId = result.lastRecordId;
      hasMore = result.hasMore;
    }
  }

  private static List<Id> newApplicationIds(Integer count) {
    List<Id> applicationIds = new List<Id>();
    for (Integer i = 0; i < count; i++) {
      applicationIds.add(SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType));
    }
    return applicationIds;
  }

  private static void optimizeInBatches(InMemoryLotteryDb db) {
    LotteryOrchestrationServiceImpl service = newInMemoryService(db);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    Id lastRecordId = null;
    Boolean hasMore = true;
    while (hasMore) {
      OptimizeOffersResult result = service.optimizeOffersBatch(runLogId, lastRecordId, 200);
      Assert.isTrue(result.isSuccess, 'Each batch should succeed: ' + result.errorMessage);
      lastRecordId = result.lastRecordId;
      hasMore = result.hasMore;
    }
  }

  private static void assertOnlyRankOneOffersRemain(
    InMemoryLotteryDb db,
    List<Id> applicationIds,
    Id rankOneCapacityId,
    Id rankTwoCapacityId
  ) {
    Map<Id, List<Id>> offerCapacityIdsByApplication = new Map<Id, List<Id>>();
    for (AcademicInterest record : db.interests) {
      if (record.Status == LotteryConstants.STATUS_PRE_OFFER) {
        if (!offerCapacityIdsByApplication.containsKey(record.IndividualApplicationId)) {
          offerCapacityIdsByApplication.put(record.IndividualApplicationId, new List<Id>());
        }
        offerCapacityIdsByApplication.get(record.IndividualApplicationId)
          .add(record.Lottery_Capacity__c);
      }
    }
    Integer studentsWithOnlyRankOneOffer = 0;
    for (Id applicationId : applicationIds) {
      if (offerCapacityIdsByApplication.get(applicationId) == new List<Id>{ rankOneCapacityId }) {
        studentsWithOnlyRankOneOffer++;
      }
    }
    Assert.areEqual(
      applicationIds.size(),
      studentsWithOnlyRankOneOffer,
      'Every student should keep exactly one Pre-Offer, at rank 1'
    );
    Assert.areEqual(
      applicationIds.size(),
      db.idsWith(rankTwoCapacityId, LotteryConstants.STATUS_RESCINDED_OPTIMIZATION).size(),
      'Every rank-2 Pre-Offer should be rescinded'
    );
  }

  /**
   * Answers the service's lottery queries from in-memory rows, so successive batch calls see each
   * other's writes. Remaining seats come from the stored rollup fields only, as the formula does.
   */
  private class InMemoryLotteryDb implements DatabaseRepo {
    public final Map<Id, Lottery_Capacity__c> capacitiesById = new Map<Id, Lottery_Capacity__c>();
    public final List<AcademicInterest> interests = new List<AcademicInterest>();
    private final Map<Id, AcademicInterest> interestsById = new Map<Id, AcademicInterest>();

    public Id addCapacity(Integer totalSeats) {
      Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
      capacitiesById.put(
        capacityId,
        new Lottery_Capacity__c(
          Id = capacityId,
          Total_Available_Seats__c = totalSeats,
          Seats_Offered__c = 0,
          Seats_Accepted__c = 0
        )
      );
      return capacityId;
    }

    public void addInterest(AcademicInterest record) {
      interests.add(record);
      interestsById.put(record.Id, record);
    }

    public AcademicInterest addEligible(Id capacityId, Integer priorityGroup, Integer sortKey) {
      AcademicInterest record = new AcademicInterest(
        Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
        IndividualApplicationId = SObjectIds.generateFakeId(
          Schema.IndividualApplication.SObjectType
        ),
        Status = LotteryConstants.STATUS_ELIGIBLE,
        Lottery_Capacity__c = capacityId,
        Current_Priority_Group__c = priorityGroup,
        Randomized_Sort_Key__c = sortKey
      );
      addInterest(record);
      return record;
    }

    public void addPreOffers(List<Id> applicationIds, Id capacityId, Integer schoolRank) {
      for (Id applicationId : applicationIds) {
        addInterest(
          new AcademicInterest(
            Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
            IndividualApplicationId = applicationId,
            Status = LotteryConstants.STATUS_PRE_OFFER,
            Lottery_Capacity__c = capacityId,
            School_Rank__c = schoolRank,
            Current_Priority_Group__c = 1
          )
        );
      }
    }

    public Set<Id> idsWith(Id capacityId, String status) {
      Set<Id> ids = new Set<Id>();
      for (AcademicInterest record : interests) {
        if (record.Lottery_Capacity__c == capacityId && record.Status == status) {
          ids.add(record.Id);
        }
      }
      return ids;
    }

    public Integer countWith(Id capacityId, String status) {
      return idsWith(capacityId, status).size();
    }

    public List<SObject> queryWithBinds(String query, Map<String, Object> bindMap) {
      if (query.contains('FROM Lottery_Capacity__c')) {
        return queryCapacities(bindMap);
      }
      if (query.contains('FROM AcademicInterest')) {
        return queryInterests(query, bindMap);
      }
      throw new UnsupportedCallException(query);
    }

    private List<Lottery_Capacity__c> queryCapacities(Map<String, Object> bindMap) {
      Set<Id> capacityIds = bindMap.containsKey('runLogId')
        ? capacitiesById.keySet()
        : (Set<Id>) bindMap.get('capacityIds');
      List<Lottery_Capacity__c> capacities = new List<Lottery_Capacity__c>();
      for (Id capacityId : capacityIds) {
        Lottery_Capacity__c stored = capacitiesById.get(capacityId);
        capacities.add(
          (Lottery_Capacity__c) ReadOnlySObject.create(
            stored,
            new Map<String, Object>{
              'Remaining_Available_Seats__c' => stored.Total_Available_Seats__c -
              stored.Seats_Accepted__c -
              stored.Seats_Offered__c
            }
          )
        );
      }
      return capacities;
    }

    private List<AcademicInterest> queryInterests(String query, Map<String, Object> bindMap) {
      Set<Id> capacityIds = (Set<Id>) bindMap.get('capacityIds');
      String status = (String) bindMap.get('status');
      Set<Id> applicationIds = (Set<Id>) bindMap.get('applicationIds');
      String lastRecordId = query.contains('Id > :lastRecordId')
        ? String.valueOf(bindMap.get('lastRecordId'))
        : null;
      Boolean randomizedOnly = query.contains('Randomized_Sort_Key__c != null');

      Map<String, AcademicInterest> matchesById = new Map<String, AcademicInterest>();
      for (AcademicInterest record : interests) {
        if (
          (capacityIds == null || capacityIds.contains(record.Lottery_Capacity__c)) &&
          (status == null ||
          record.Status == status) &&
          (applicationIds == null || applicationIds.contains(record.IndividualApplicationId)) &&
          (lastRecordId == null ||
          String.valueOf(record.Id).compareTo(lastRecordId) > 0) &&
          (!randomizedOnly || record.Randomized_Sort_Key__c != null)
        ) {
          matchesById.put(String.valueOf(record.Id), record);
        }
      }

      List<String> ids = new List<String>(matchesById.keySet());
      Integer limitRows = ids.size();
      if (bindMap.containsKey('batchSize')) {
        ids.sort();
        limitRows = Math.min(limitRows, (Integer) bindMap.get('batchSize'));
      }
      List<AcademicInterest> rows = new List<AcademicInterest>();
      for (Integer i = 0; i < limitRows; i++) {
        rows.add(matchesById.get(ids[i]).clone(true));
      }
      return rows;
    }

    public void updateSObjects(List<SObject> sobjects) {
      Set<Id> updatedIds = new Set<Id>();
      for (SObject sobj : sobjects) {
        if (!updatedIds.add(sobj.Id)) {
          throw new ListException('Duplicate id in list: ' + sobj.Id);
        }
      }
      for (SObject sobj : sobjects) {
        if (!(sobj instanceof AcademicInterest)) {
          continue;
        }
        AcademicInterest updated = (AcademicInterest) sobj;
        AcademicInterest stored = interestsById.get(updated.Id);
        stored.Status = updated.Status;
        if (updated.Rescinded_Reason__c != null) {
          stored.Rescinded_Reason__c = updated.Rescinded_Reason__c;
        }
      }
    }

    public Savepoint setSavepoint() {
      throw new UnsupportedCallException('setSavepoint');
    }

    public void rollback(Savepoint savepoint) {
      throw new UnsupportedCallException('rollback');
    }

    public void insertSObjects(List<SObject> sobjects) {
      throw new UnsupportedCallException('insertSObjects');
    }

    public void upsertSObjects(List<SObject> sobjects, SObjectField field) {
      throw new UnsupportedCallException('upsertSObjects');
    }

    public void deleteSObjects(List<SObject> sobjects) {
      throw new UnsupportedCallException('deleteSObjects');
    }

    public void undeleteSObjects(List<SObject> sobjects) {
      throw new UnsupportedCallException('undeleteSObjects');
    }

    public List<SObject> query(String query) {
      throw new UnsupportedCallException('query');
    }

    public Integer countQuery(String query) {
      throw new UnsupportedCallException('countQuery');
    }

    public Integer countQueryWithBinds(String query, Map<String, Object> bindMap) {
      throw new UnsupportedCallException('countQueryWithBinds');
    }

    public Database.QueryLocator getQueryLocator(String query) {
      throw new UnsupportedCallException('getQueryLocator');
    }

    public Database.QueryLocator getQueryLocatorWithBinds(
      String query,
      Map<String, Object> bindMap
    ) {
      throw new UnsupportedCallException('getQueryLocatorWithBinds');
    }

    public List<Database.SaveResult> insertImmediate(List<SObject> sobjects) {
      throw new UnsupportedCallException('insertImmediate');
    }

    public Id executeBatch(Database.Batchable<SObject> batchable) {
      throw new UnsupportedCallException('executeBatch');
    }

    public Id executeBatch(Database.Batchable<SObject> batchable, Integer scope) {
      throw new UnsupportedCallException('executeBatch');
    }
  }

  private class InMemoryCapacityRollup implements LotteryCapacityRollupService {
    private final InMemoryLotteryDb db;

    public InMemoryCapacityRollup(InMemoryLotteryDb db) {
      this.db = db;
    }

    public void recalculate(Set<Id> lotteryCapacityIds) {
      for (Id capacityId : lotteryCapacityIds) {
        Lottery_Capacity__c capacity = db.capacitiesById.get(capacityId);
        capacity.Seats_Offered__c =
          db.countWith(capacityId, AcademicInterestConstants.STATUS_PRE_OFFER) +
          db.countWith(capacityId, AcademicInterestConstants.STATUS_SEAT_OFFERED);
        capacity.Seats_Accepted__c = db.countWith(
          capacityId,
          AcademicInterestConstants.STATUS_SEAT_ACCEPTED
        );
      }
    }
  }

  /**
   * Records each upgrade call and the trigger bypass at that moment, and lifts the mapped sibling
   * School Applications to Group 1 the way the Priority Item trigger chain does in the org.
   */
  private class SiblingUpgradeFake implements DynamicSiblingPriorityService {
    public final List<Set<Id>> upgradeCalls = new List<Set<Id>>();
    public final List<Boolean> bypassDuringCalls = new List<Boolean>();
    public Exception failure;
    private final InMemoryLotteryDb db;
    private final Map<Id, Id> siblingInterestIdByOfferedApplicationId = new Map<Id, Id>();

    public SiblingUpgradeFake(InMemoryLotteryDb db) {
      this.db = db;
    }

    public void liftOnUpgrade(Id offeredApplicationId, Id siblingInterestId) {
      siblingInterestIdByOfferedApplicationId.put(offeredApplicationId, siblingInterestId);
    }

    public void handleUpgrade(Set<Id> individualApplicationIds) {
      upgradeCalls.add(new Set<Id>(individualApplicationIds));
      bypassDuringCalls.add(AcademicInterestTriggerHandler.isBypassEnabled());
      if (failure != null) {
        throw failure;
      }
      for (AcademicInterest record : db.interests) {
        for (Id applicationId : individualApplicationIds) {
          if (siblingInterestIdByOfferedApplicationId.get(applicationId) == record.Id) {
            record.Current_Priority_Group__c = 1;
          }
        }
      }
    }

    public void handleDowngrade(Set<Id> individualApplicationIds) {
      throw new UnsupportedCallException('handleDowngrade');
    }
  }

  private class NoWithdrawalService implements SeatOfferWithdrawalService {
    public List<AcademicInterest> withdrawLowerRankedApplications(
      List<AcademicInterest> offeredRecords,
      Set<Id> excludeRecordIds,
      List<LotteryStatusChange> transitions
    ) {
      return new List<AcademicInterest>();
    }
  }

  private class UnsupportedCallException extends Exception {
  }
}