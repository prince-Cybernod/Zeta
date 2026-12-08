/**
 * Tests for {@link WaitlistRecalcQueueable}.
 */
@IsTest(IsParallel=true)
private class WaitlistRecalcQueueableTest {
  private static final WaitlistRecalcServiceMock RECALC_SERVICE_MOCK;
  private static final OfferOptimizerServiceMock OPTIMIZER_SERVICE_MOCK;
  private static final SeatOfferWithdrawalServiceMock WITHDRAWAL_SERVICE_MOCK;
  private static final DatabaseRepoMock DATABASE_REPO_MOCK;
  private static final LotteryCapacityRollupServiceMock ROLLUP_SERVICE_MOCK;
  private static final WaitlistHistoryServiceMock HISTORY_SERVICE_MOCK;

  static {
    RECALC_SERVICE_MOCK = new WaitlistRecalcServiceMock();
    OPTIMIZER_SERVICE_MOCK = new OfferOptimizerServiceMock();
    WITHDRAWAL_SERVICE_MOCK = new SeatOfferWithdrawalServiceMock();
    DATABASE_REPO_MOCK = new DatabaseRepoMock();
    ROLLUP_SERVICE_MOCK = new LotteryCapacityRollupServiceMock();
    HISTORY_SERVICE_MOCK = new WaitlistHistoryServiceMock();
  }

  private static void resetAllMocks() {
    RECALC_SERVICE_MOCK.reset();
    OPTIMIZER_SERVICE_MOCK.reset();
    WITHDRAWAL_SERVICE_MOCK.reset();
    DATABASE_REPO_MOCK.reset();
    ROLLUP_SERVICE_MOCK.reset();
    HISTORY_SERVICE_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.setSavepoint()).thenReturn(null);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.rollback()).thenReturnVoid();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects()).thenReturnVoid();
  }

  private static WaitlistRecalcQueueable buildQueueable(Set<Id> capacityIds) {
    return buildQueueable(capacityIds, new Map<Id, Integer>());
  }

  private static WaitlistRecalcQueueable buildQueueable(
    Set<Id> capacityIds,
    Map<Id, Integer> seatsOverride
  ) {
    return new WaitlistRecalcQueueable(
      capacityIds,
      RECALC_SERVICE_MOCK,
      OPTIMIZER_SERVICE_MOCK,
      WITHDRAWAL_SERVICE_MOCK,
      DATABASE_REPO_MOCK,
      seatsOverride,
      ROLLUP_SERVICE_MOCK,
      HISTORY_SERVICE_MOCK
    );
  }

  private static Lottery_Capacity__c buildCapacity(
    Integer remainingSeats,
    Datetime lockAcquiredAt
  ) {
    return (Lottery_Capacity__c) ReadOnlySObject.create(
      new Lottery_Capacity__c(
        Id = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType),
        Is_Processing__c = lockAcquiredAt != null,
        Lock_Acquired_At__c = lockAcquiredAt
      ),
      new Map<String, Object>{ 'Remaining_Available_Seats__c' => remainingSeats }
    );
  }

  /**
   * Stubs every call a promotion needs and returns the Eligible record it would promote.
   */
  private static AcademicInterest stubPromotionPath(Lottery_Capacity__c capacity) {
    Id appId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);
    AcademicInterest eligible = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacity.Id,
      Status = LotteryConstants.STATUS_ELIGIBLE,
      Waitlist_Position__c = 1,
      IndividualApplicationId = appId,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    AcademicInterest preOffer = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_PRE_OFFER,
      IndividualApplicationId = appId,
      Lottery_Capacity__c = capacity.Id,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ capacity })
      .thenReturn(new List<AcademicInterest>{ eligible })
      .thenReturn(new List<AcademicInterest>{ preOffer })
      .thenReturn(new List<AcademicInterest>());
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects())
      .thenReturnVoid()
      .thenReturnVoid()
      .thenReturnVoid()
      .thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(new List<AcademicInterest>{ eligible });
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.getRecordsToPromote())
      .thenReturn(new List<AcademicInterest>{ eligible });
    OPTIMIZER_SERVICE_MOCK.when(OPTIMIZER_SERVICE_MOCK.method.optimizeOffers())
      .thenReturn(new List<AcademicInterest>());
    WITHDRAWAL_SERVICE_MOCK.when(WITHDRAWAL_SERVICE_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());
    ROLLUP_SERVICE_MOCK.when(ROLLUP_SERVICE_MOCK.method.recalculate()).thenReturnVoid();
    return eligible;
  }

  @IsTest
  private static void execute_withNullCapacityIds_exitsEarly() {
    resetAllMocks();

    buildQueueable(null).execute(null);

    RECALC_SERVICE_MOCK.never(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity());
    DATABASE_REPO_MOCK.never(DATABASE_REPO_MOCK.method.updateSObjects());
  }

  @IsTest
  private static void execute_withEmptyCapacityIds_exitsEarly() {
    resetAllMocks();

    buildQueueable(new Set<Id>()).execute(null);

    RECALC_SERVICE_MOCK.never(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity());
    DATABASE_REPO_MOCK.never(DATABASE_REPO_MOCK.method.updateSObjects());
  }

  @IsTest
  private static void constructor_canBeInstantiated() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    WaitlistRecalcQueueable queueable = new WaitlistRecalcQueueable(new Set<Id>{ capacityId });

    Assert.isNotNull(queueable, 'Should be instantiable');
  }

  @IsTest
  private static void constructor_acceptsSeatsOverride() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    WaitlistRecalcQueueable queueable = new WaitlistRecalcQueueable(
      new Set<Id>{ capacityId },
      new Map<Id, Integer>{ capacityId => 5 }
    );

    Assert.isNotNull(queueable, 'Should be instantiable with seats override');
  }

  @IsTest
  private static void execute_withNoLockedCapacities_exitsEarly() {
    resetAllMocks();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>());
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.queryWithBinds(), 1);
    RECALC_SERVICE_MOCK.never(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity());
  }

  @IsTest
  private static void execute_withNoWaitlistedRecords_exitsAfterSecondQuery() {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ new Lottery_Capacity__c(Id = capacityId) })
      .thenReturn(new List<AcademicInterest>());

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.queryWithBinds(), 2);
    RECALC_SERVICE_MOCK.never(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity());
  }

  @IsTest
  private static void execute_withWaitlistedRecords_callsRecalcService() {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id academicInterestId = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);
    List<AcademicInterest> waitlistedRecords = new List<AcademicInterest>{
      new AcademicInterest(Id = academicInterestId, Lottery_Capacity__c = capacityId)
    };
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ new Lottery_Capacity__c(Id = capacityId) })
      .thenReturn(waitlistedRecords);
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(new List<AcademicInterest>());

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    RECALC_SERVICE_MOCK.verify(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity(), 1);
    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.updateSObjects(), 2);
  }

  @IsTest
  private static void execute_withChangedRecords_updatesDatabase() {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id academicInterestId = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);
    List<AcademicInterest> waitlistedRecords = new List<AcademicInterest>{
      new AcademicInterest(Id = academicInterestId, Lottery_Capacity__c = capacityId)
    };
    List<AcademicInterest> changedRecords = new List<AcademicInterest>{
      new AcademicInterest(Id = academicInterestId, Waitlist_Position__c = 1)
    };
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ new Lottery_Capacity__c(Id = capacityId) })
      .thenReturn(waitlistedRecords);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects()).thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(changedRecords);

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.updateSObjects(), 3);
    List<Map<String, Object>> calls = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.updateSObjects()
    );
    List<AcademicInterest> updatedRecords = (List<AcademicInterest>) calls[1].get('sobjects');
    Assert.areEqual(1, updatedRecords.size(), 'Should update one record');
    Assert.areEqual(academicInterestId, updatedRecords[0].Id, 'Should update correct record');
  }

  @IsTest
  private static void execute_withAvailableSeats_promotesToPreOfferThenSeatOffered() {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id appId1 = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);
    Id appId2 = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);

    AcademicInterest ai1 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 1,
      IndividualApplicationId = appId1,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    AcademicInterest ai2 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 2,
      IndividualApplicationId = appId2,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    AcademicInterest ai3 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 3,
      IndividualApplicationId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType),
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    List<AcademicInterest> waitlistedRecords = new List<AcademicInterest>{ ai1, ai2, ai3 };

    AcademicInterest preOffer1 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_PRE_OFFER,
      IndividualApplicationId = appId1,
      Lottery_Capacity__c = capacityId,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    AcademicInterest preOffer2 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_PRE_OFFER,
      IndividualApplicationId = appId2,
      Lottery_Capacity__c = capacityId,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Lottery_Capacity__c>{
          (Lottery_Capacity__c) ReadOnlySObject.create(
            new Lottery_Capacity__c(Id = capacityId),
            new Map<String, Object>{ 'Remaining_Available_Seats__c' => 2 }
          )
        }
      )
      .thenReturn(waitlistedRecords)
      .thenReturn(new List<AcademicInterest>{ preOffer1, preOffer2 })
      .thenReturn(new List<AcademicInterest>());
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects())
      .thenReturnVoid()
      .thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(waitlistedRecords);
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.getRecordsToPromote())
      .thenReturn(new List<AcademicInterest>{ ai1, ai2 });
    OPTIMIZER_SERVICE_MOCK.when(OPTIMIZER_SERVICE_MOCK.method.optimizeOffers())
      .thenReturn(new List<AcademicInterest>());
    WITHDRAWAL_SERVICE_MOCK.when(WITHDRAWAL_SERVICE_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    Assert.areEqual(LotteryConstants.STATUS_PRE_OFFER, ai1.Status, 'Should be Pre-Offer');
    Assert.areEqual(LotteryConstants.STATUS_PRE_OFFER, ai2.Status, 'Should be Pre-Offer');
    Assert.isNull(ai1.Waitlist_Position__c, 'Promoted should have null position');
    Assert.isNull(ai2.Waitlist_Position__c, 'Promoted should have null position');
    Assert.areEqual(WaitlistConstants.STATUS_WAITLISTED, ai3.Status, 'Should stay Waitlisted');
    Assert.areEqual(1, ai3.Waitlist_Position__c, 'Should be renumbered to position 1');
    Assert.areEqual(
      LotteryConstants.STATUS_SEAT_OFFERED,
      preOffer1.Status,
      'Should be Seat Offered'
    );
    Assert.areEqual(
      LotteryConstants.STATUS_SEAT_OFFERED,
      preOffer2.Status,
      'Should be Seat Offered'
    );
    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.updateSObjects(), 4);
  }

  @IsTest
  private static void execute_withNoAvailableSeats_onlyReordersPositions() {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    AcademicInterest ai = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 1
    );
    List<AcademicInterest> waitlistedRecords = new List<AcademicInterest>{ ai };

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Lottery_Capacity__c>{
          (Lottery_Capacity__c) ReadOnlySObject.create(
            new Lottery_Capacity__c(Id = capacityId),
            new Map<String, Object>{ 'Remaining_Available_Seats__c' => 0 }
          )
        }
      )
      .thenReturn(waitlistedRecords);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects()).thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(waitlistedRecords);

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.updateSObjects(), 3);
    OPTIMIZER_SERVICE_MOCK.never(OPTIMIZER_SERVICE_MOCK.method.optimizeOffers());
    RECALC_SERVICE_MOCK.never(RECALC_SERVICE_MOCK.method.getRecordsToPromote());
  }

  @IsTest
  private static void execute_withSeatsOverride_usesOverrideValue() {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id appId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);

    AcademicInterest ai1 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 1,
      IndividualApplicationId = appId,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    AcademicInterest ai2 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 2,
      IndividualApplicationId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType),
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    List<AcademicInterest> waitlistedRecords = new List<AcademicInterest>{ ai1, ai2 };

    AcademicInterest preOffer1 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_PRE_OFFER,
      IndividualApplicationId = appId,
      Lottery_Capacity__c = capacityId,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Lottery_Capacity__c>{
          (Lottery_Capacity__c) ReadOnlySObject.create(
            new Lottery_Capacity__c(Id = capacityId),
            new Map<String, Object>{ 'Remaining_Available_Seats__c' => 3 }
          )
        }
      )
      .thenReturn(waitlistedRecords)
      .thenReturn(new List<AcademicInterest>{ preOffer1 })
      .thenReturn(new List<AcademicInterest>());
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects())
      .thenReturnVoid()
      .thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(waitlistedRecords);
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.getRecordsToPromote())
      .thenReturn(new List<AcademicInterest>{ ai1 });
    OPTIMIZER_SERVICE_MOCK.when(OPTIMIZER_SERVICE_MOCK.method.optimizeOffers())
      .thenReturn(new List<AcademicInterest>());
    WITHDRAWAL_SERVICE_MOCK.when(WITHDRAWAL_SERVICE_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());

    buildQueueable(new Set<Id>{ capacityId }, new Map<Id, Integer>{ capacityId => 1 })
      .execute(null);

    Assert.areEqual(
      LotteryConstants.STATUS_PRE_OFFER,
      ai1.Status,
      'Should be promoted via override'
    );
    Assert.isNull(ai1.Waitlist_Position__c, 'Promoted should have null position');
    Assert.areEqual(WaitlistConstants.STATUS_WAITLISTED, ai2.Status, 'Should remain Waitlisted');
    Assert.areEqual(1, ai2.Waitlist_Position__c, 'Should be renumbered to position 1');
    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.updateSObjects(), 4);
  }

  @IsTest
  private static void execute_callsOptimizerAfterPromotion() {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id appId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);

    AcademicInterest ai1 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 1,
      IndividualApplicationId = appId,
      School_Rank__c = 2,
      Current_Priority_Group__c = 1
    );
    List<AcademicInterest> waitlistedRecords = new List<AcademicInterest>{ ai1 };

    AcademicInterest preOffer1 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_PRE_OFFER,
      IndividualApplicationId = appId,
      Lottery_Capacity__c = capacityId,
      School_Rank__c = 2,
      Current_Priority_Group__c = 1
    );
    AcademicInterest preOffer2 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_PRE_OFFER,
      IndividualApplicationId = appId,
      Lottery_Capacity__c = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType),
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Lottery_Capacity__c>{
          (Lottery_Capacity__c) ReadOnlySObject.create(
            new Lottery_Capacity__c(Id = capacityId),
            new Map<String, Object>{ 'Remaining_Available_Seats__c' => 1 }
          )
        }
      )
      .thenReturn(waitlistedRecords)
      .thenReturn(new List<AcademicInterest>{ preOffer1, preOffer2 })
      .thenReturn(new List<AcademicInterest>());
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects())
      .thenReturnVoid()
      .thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(waitlistedRecords);
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.getRecordsToPromote())
      .thenReturn(new List<AcademicInterest>{ ai1 });
    OPTIMIZER_SERVICE_MOCK.when(OPTIMIZER_SERVICE_MOCK.method.optimizeOffers())
      .thenReturn(new List<AcademicInterest>());
    WITHDRAWAL_SERVICE_MOCK.when(WITHDRAWAL_SERVICE_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    OPTIMIZER_SERVICE_MOCK.verify(OPTIMIZER_SERVICE_MOCK.method.optimizeOffers(), 1);
    List<Map<String, Object>> optimizerCalls = OPTIMIZER_SERVICE_MOCK.getCalls(
      OPTIMIZER_SERVICE_MOCK.method.optimizeOffers()
    );
    List<AcademicInterest> optimizerRecords = (List<AcademicInterest>) optimizerCalls[0]
      .get('records');
    Assert.areEqual(2, optimizerRecords.size(), 'Should receive cross-capacity Pre-Offer records');
  }

  @IsTest
  private static void execute_renumbersRemainingAfterPromotion() {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    AcademicInterest ai1 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 1,
      IndividualApplicationId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType),
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    AcademicInterest ai2 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 2,
      IndividualApplicationId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType),
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    AcademicInterest ai3 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 3,
      IndividualApplicationId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType),
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    AcademicInterest ai4 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 4,
      IndividualApplicationId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType),
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    List<AcademicInterest> waitlistedRecords = new List<AcademicInterest>{ ai1, ai2, ai3, ai4 };

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Lottery_Capacity__c>{
          (Lottery_Capacity__c) ReadOnlySObject.create(
            new Lottery_Capacity__c(Id = capacityId),
            new Map<String, Object>{ 'Remaining_Available_Seats__c' => 2 }
          )
        }
      )
      .thenReturn(waitlistedRecords)
      .thenReturn(new List<AcademicInterest>());
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects()).thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(waitlistedRecords);
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.getRecordsToPromote())
      .thenReturn(new List<AcademicInterest>{ ai1, ai2 });

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    Assert.isNull(ai1.Waitlist_Position__c, 'Promoted should have null position');
    Assert.isNull(ai2.Waitlist_Position__c, 'Promoted should have null position');
    Assert.areEqual(1, ai3.Waitlist_Position__c, 'First remaining should be position 1');
    Assert.areEqual(2, ai4.Waitlist_Position__c, 'Second remaining should be position 2');
  }

  @IsTest
  private static void execute_eligibleRecordsAreIncludedInRecalc() {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id aiId1 = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);
    Id aiId2 = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);
    AcademicInterest waitlistedAi = new AcademicInterest(
      Id = aiId1,
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 1
    );
    AcademicInterest eligibleAi = new AcademicInterest(
      Id = aiId2,
      Lottery_Capacity__c = capacityId,
      Status = LotteryConstants.STATUS_ELIGIBLE,
      Waitlist_Position__c = 2
    );
    List<AcademicInterest> allRecords = new List<AcademicInterest>{ waitlistedAi, eligibleAi };

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ new Lottery_Capacity__c(Id = capacityId) })
      .thenReturn(allRecords);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects()).thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(allRecords);

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    RECALC_SERVICE_MOCK.verify(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity(), 1);
    List<Map<String, Object>> calls = RECALC_SERVICE_MOCK.getCalls(
      RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity()
    );
    List<AcademicInterest> capturedRecords = (List<AcademicInterest>) calls[0].get('records');
    Assert.areEqual(
      2,
      capturedRecords.size(),
      'Should include both Waitlisted and Eligible records'
    );
  }

  @IsTest
  private static void execute_eligibleRecordsPromotedWhenSeatsAvailable() {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id appId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);

    AcademicInterest eligibleAi = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = LotteryConstants.STATUS_ELIGIBLE,
      Waitlist_Position__c = 1,
      IndividualApplicationId = appId,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    List<AcademicInterest> waitlistedRecords = new List<AcademicInterest>{ eligibleAi };

    AcademicInterest preOffer = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_PRE_OFFER,
      IndividualApplicationId = appId,
      Lottery_Capacity__c = capacityId,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Lottery_Capacity__c>{
          (Lottery_Capacity__c) ReadOnlySObject.create(
            new Lottery_Capacity__c(Id = capacityId),
            new Map<String, Object>{ 'Remaining_Available_Seats__c' => 1 }
          )
        }
      )
      .thenReturn(waitlistedRecords)
      .thenReturn(new List<AcademicInterest>{ preOffer })
      .thenReturn(new List<AcademicInterest>());
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects())
      .thenReturnVoid()
      .thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(waitlistedRecords);
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.getRecordsToPromote())
      .thenReturn(new List<AcademicInterest>{ eligibleAi });
    OPTIMIZER_SERVICE_MOCK.when(OPTIMIZER_SERVICE_MOCK.method.optimizeOffers())
      .thenReturn(new List<AcademicInterest>());
    WITHDRAWAL_SERVICE_MOCK.when(WITHDRAWAL_SERVICE_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    Assert.areEqual(
      LotteryConstants.STATUS_PRE_OFFER,
      eligibleAi.Status,
      'Eligible record should be promoted to Pre-Offer'
    );
    Assert.isNull(eligibleAi.Waitlist_Position__c, 'Promoted should have null position');
    Assert.areEqual(
      LotteryConstants.STATUS_SEAT_OFFERED,
      preOffer.Status,
      'Should be finalized to Seat Offered'
    );
  }

  @IsTest
  private static void execute_existingSeatOfferedOptimized() {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id appId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);

    AcademicInterest ai1 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 1,
      IndividualApplicationId = appId,
      School_Rank__c = 2,
      Current_Priority_Group__c = 1
    );
    List<AcademicInterest> waitlistedRecords = new List<AcademicInterest>{ ai1 };

    AcademicInterest newPreOffer = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_PRE_OFFER,
      IndividualApplicationId = appId,
      Lottery_Capacity__c = capacityId,
      School_Rank__c = 2,
      Current_Priority_Group__c = 1
    );
    AcademicInterest existingSeatOffered = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_SEAT_OFFERED,
      IndividualApplicationId = appId,
      Lottery_Capacity__c = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType),
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Lottery_Capacity__c>{
          (Lottery_Capacity__c) ReadOnlySObject.create(
            new Lottery_Capacity__c(Id = capacityId),
            new Map<String, Object>{ 'Remaining_Available_Seats__c' => 1 }
          )
        }
      )
      .thenReturn(waitlistedRecords)
      .thenReturn(new List<AcademicInterest>{ newPreOffer, existingSeatOffered })
      .thenReturn(new List<AcademicInterest>());
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects())
      .thenReturnVoid()
      .thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(waitlistedRecords);
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.getRecordsToPromote())
      .thenReturn(new List<AcademicInterest>{ ai1 });
    OPTIMIZER_SERVICE_MOCK.when(OPTIMIZER_SERVICE_MOCK.method.optimizeOffers())
      .thenReturn(new List<AcademicInterest>());
    WITHDRAWAL_SERVICE_MOCK.when(WITHDRAWAL_SERVICE_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    OPTIMIZER_SERVICE_MOCK.verify(OPTIMIZER_SERVICE_MOCK.method.optimizeOffers(), 1);
    List<Map<String, Object>> optimizerCalls = OPTIMIZER_SERVICE_MOCK.getCalls(
      OPTIMIZER_SERVICE_MOCK.method.optimizeOffers()
    );
    List<AcademicInterest> optimizerRecords = (List<AcademicInterest>) optimizerCalls[0]
      .get('records');
    Assert.areEqual(
      2,
      optimizerRecords.size(),
      'Should pass both Pre-Offer and existing Seat Offered to optimizer'
    );
  }

  @IsTest
  private static void execute_rescindReasonAlwaysPopulated() {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id appId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);

    AcademicInterest ai1 = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 1,
      IndividualApplicationId = appId,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    List<AcademicInterest> waitlistedRecords = new List<AcademicInterest>{ ai1 };

    AcademicInterest preOffer = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_PRE_OFFER,
      IndividualApplicationId = appId,
      Lottery_Capacity__c = capacityId,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    // Simulate a withdrawn record with blank reason
    AcademicInterest withdrawnRecord = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_WITHDRAWN_DECLINED,
      IndividualApplicationId = appId,
      Lottery_Capacity__c = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType),
      School_Rank__c = 2,
      Current_Priority_Group__c = 1,
      Declined_Withdrawn_Reason__c = null
    );
    AcademicInterest seatOfferWithdrawn = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_WITHDRAWN_DECLINED,
      IndividualApplicationId = appId,
      Lottery_Capacity__c = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType),
      School_Rank__c = 3,
      Current_Priority_Group__c = 1,
      Declined_Withdrawn_Reason__c = LotteryConstants.WITHDRAWN_REASON_SEAT_OFFER
    );

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Lottery_Capacity__c>{
          (Lottery_Capacity__c) ReadOnlySObject.create(
            new Lottery_Capacity__c(Id = capacityId),
            new Map<String, Object>{ 'Remaining_Available_Seats__c' => 1 }
          )
        }
      )
      .thenReturn(waitlistedRecords)
      .thenReturn(new List<AcademicInterest>{ preOffer })
      .thenReturn(new List<AcademicInterest>());
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects())
      .thenReturnVoid()
      .thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(waitlistedRecords);
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.getRecordsToPromote())
      .thenReturn(new List<AcademicInterest>{ ai1 });
    OPTIMIZER_SERVICE_MOCK.when(OPTIMIZER_SERVICE_MOCK.method.optimizeOffers())
      .thenReturn(new List<AcademicInterest>());
    WITHDRAWAL_SERVICE_MOCK.when(WITHDRAWAL_SERVICE_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>{ withdrawnRecord, seatOfferWithdrawn });

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    Assert.areEqual(
      'System: Waitlist Recalculation',
      withdrawnRecord.Declined_Withdrawn_Reason__c,
      'Withdrawn/Declined record with blank reason should have default reason populated'
    );
    Assert.areEqual(
      'Other',
      withdrawnRecord.Withdrawn_Declined_Reason_Picklist__c,
      'Withdrawn/Declined record should have the reason picklist populated'
    );
    Assert.areEqual(
      'Other',
      seatOfferWithdrawn.Withdrawn_Declined_Reason_Picklist__c,
      'Seat offer withdrawal should have the reason picklist populated'
    );
    Assert.areEqual(
      LotteryConstants.WITHDRAWN_REASON_SEAT_OFFER,
      seatOfferWithdrawn.Declined_Withdrawn_Reason__c,
      'Existing withdrawal detail should be kept'
    );
  }

  @IsTest
  private static void execute_withNoPromotions_skipsOptimizerAndSecondDml() {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    AcademicInterest ai = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 1
    );
    List<AcademicInterest> waitlistedRecords = new List<AcademicInterest>{ ai };

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ new Lottery_Capacity__c(Id = capacityId) })
      .thenReturn(waitlistedRecords);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects()).thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(waitlistedRecords);

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.updateSObjects(), 3);
    OPTIMIZER_SERVICE_MOCK.never(OPTIMIZER_SERVICE_MOCK.method.optimizeOffers());
    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.queryWithBinds(), 2);
  }

  @IsTest
  private static void execute_whileLotteryRunHoldsCapacity_leavesItUntouched() {
    resetAllMocks();
    Lottery_Capacity__c capacity = buildCapacity(5, Datetime.now().addMinutes(-5));
    AcademicInterest eligible = stubPromotionPath(capacity);

    buildQueueable(new Set<Id>{ capacity.Id }).execute(null);

    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.queryWithBinds(), 1);
    DATABASE_REPO_MOCK.never(DATABASE_REPO_MOCK.method.updateSObjects());
    RECALC_SERVICE_MOCK.never(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity());
    Assert.areEqual(
      LotteryConstants.STATUS_ELIGIBLE,
      eligible.Status,
      'Should stay Eligible until the run draws it'
    );
  }

  @IsTest
  private static void execute_withAbandonedRunLock_recalculates() {
    resetAllMocks();
    Lottery_Capacity__c capacity = buildCapacity(5, Datetime.now().addMinutes(-31));
    AcademicInterest eligible = stubPromotionPath(capacity);

    buildQueueable(new Set<Id>{ capacity.Id }).execute(null);

    RECALC_SERVICE_MOCK.verify(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity(), 1);
    Assert.areEqual(
      LotteryConstants.STATUS_PRE_OFFER,
      eligible.Status,
      'Should promote past a lock older than the timeout'
    );
    Assert.areEqual(
      'Completed',
      capacity.Last_Recalculation_Status__c,
      'Should finish the recalculation'
    );
  }

  @IsTest
  private static void execute_withOneCapacityHeldByRun_recalculatesOnlyTheOther() {
    resetAllMocks();
    Lottery_Capacity__c held = buildCapacity(5, Datetime.now().addMinutes(-5));
    Lottery_Capacity__c free = buildCapacity(0, null);
    AcademicInterest waitlisted = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = free.Id,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 1
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ held, free })
      .thenReturn(new List<AcademicInterest>{ waitlisted });
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects())
      .thenReturnVoid()
      .thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(new List<AcademicInterest>{ waitlisted });
    ROLLUP_SERVICE_MOCK.when(ROLLUP_SERVICE_MOCK.method.recalculate()).thenReturnVoid();
    HISTORY_SERVICE_MOCK.when(HISTORY_SERVICE_MOCK.method.createHistoryRecords()).thenReturnVoid();

    buildQueueable(new Set<Id>{ held.Id, free.Id }).execute(null);

    List<Map<String, Object>> queryCalls = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.queryWithBinds()
    );
    Map<String, Object> interestBinds = (Map<String, Object>) queryCalls[1].get('bindMap');
    Assert.areEqual(
      new Set<Id>{ free.Id },
      (Set<Id>) interestBinds.get('capacityIds'),
      'Should query interests of the free capacity only'
    );
    List<Map<String, Object>> rollupCalls = ROLLUP_SERVICE_MOCK.getCalls(
      ROLLUP_SERVICE_MOCK.method.recalculate()
    );
    Assert.areEqual(1, rollupCalls.size(), 'Should roll up once');
    Assert.areEqual(
      new Set<Id>{ free.Id },
      (Set<Id>) rollupCalls[0].get('lotteryCapacityIds'),
      'Should roll up the free capacity only'
    );
    Assert.areEqual(
      'Completed',
      free.Last_Recalculation_Status__c,
      'Should finish the free capacity'
    );
  }

  // The parent relationship fields the SObject constructor can't set are built
  // via JSON.deserialize (same convention as SchoolApplicationDecisionControllerTest).
  private static AcademicInterest buildOffer(
    Id aiId,
    Id appId,
    String status,
    Decimal rank,
    Id currentSchoolOfferId
  ) {
    return (AcademicInterest) JSON.deserialize(
      '{"Id":"' +
        aiId +
        '","Status":"' +
        status +
        '","School_Rank__c":' +
        (rank == null ? 'null' : String.valueOf(rank)) +
        ',"IndividualApplicationId":"' +
        appId +
        '","IndividualApplication":{"Id":"' +
        appId +
        '","Current_School_Offer__c":' +
        (currentSchoolOfferId == null ? 'null' : '"' + currentSchoolOfferId + '"') +
        '}}',
      AcademicInterest.class
    );
  }

  // Promotes one waitlisted row on appId, then answers the post-save offer
  // lookup with offersAfterSave. Returns every IndividualApplication written.
  private static List<IndividualApplication> promoteAndCollectApplicationUpdates(
    Id appId,
    List<AcademicInterest> offersAfterSave
  ) {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    AcademicInterest waitlisted = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 1,
      IndividualApplicationId = appId,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    AcademicInterest preOffer = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_PRE_OFFER,
      IndividualApplicationId = appId,
      Lottery_Capacity__c = capacityId,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Lottery_Capacity__c>{
          (Lottery_Capacity__c) ReadOnlySObject.create(
            new Lottery_Capacity__c(Id = capacityId),
            new Map<String, Object>{ 'Remaining_Available_Seats__c' => 1 }
          )
        }
      )
      .thenReturn(new List<AcademicInterest>{ waitlisted })
      .thenReturn(new List<AcademicInterest>{ preOffer })
      .thenReturn(offersAfterSave);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects())
      .thenReturnVoid()
      .thenReturnVoid()
      .thenReturnVoid()
      .thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(new List<AcademicInterest>{ waitlisted });
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.getRecordsToPromote())
      .thenReturn(new List<AcademicInterest>{ waitlisted });
    OPTIMIZER_SERVICE_MOCK.when(OPTIMIZER_SERVICE_MOCK.method.optimizeOffers())
      .thenReturn(new List<AcademicInterest>());
    WITHDRAWAL_SERVICE_MOCK.when(WITHDRAWAL_SERVICE_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());
    ROLLUP_SERVICE_MOCK.when(ROLLUP_SERVICE_MOCK.method.recalculate()).thenReturnVoid();

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    // execute() swallows exceptions and reports them on the capacity, so a
    // run that failed partway would otherwise look like "nothing to update".
    List<IndividualApplication> written = new List<IndividualApplication>();
    Lottery_Capacity__c lastCapacityWrite = null;
    for (
      Map<String, Object> call : DATABASE_REPO_MOCK.getCalls(
        DATABASE_REPO_MOCK.method.updateSObjects()
      )
    ) {
      for (SObject sObj : (List<SObject>) call.get('sobjects')) {
        if (sObj.getSObjectType() == IndividualApplication.SObjectType) {
          written.add((IndividualApplication) sObj);
        } else if (sObj.getSObjectType() == Lottery_Capacity__c.SObjectType) {
          lastCapacityWrite = (Lottery_Capacity__c) sObj;
        }
      }
    }
    Assert.isNotNull(lastCapacityWrite, 'Expected the capacity to be written');
    Assert.areEqual(
      'Completed',
      lastCapacityWrite.Last_Recalculation_Status__c,
      'The recalculation must finish: ' + lastCapacityWrite.Last_Recalculation_Error__c
    );
    return written;
  }

  // An unranked offer only wins when no ranked one is left.
  @IsTest
  private static void execute_promotedApplicationWithPriorOffer_movesPointerToBestOffer() {
    Id appId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);
    Id priorId = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);
    Id bestId = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);

    List<IndividualApplication> written = promoteAndCollectApplicationUpdates(
      appId,
      new List<AcademicInterest>{
        buildOffer(priorId, appId, LotteryConstants.STATUS_SEAT_OFFERED, 3, priorId),
        buildOffer(
          SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          appId,
          LotteryConstants.STATUS_SEAT_OFFERED,
          null,
          priorId
        ),
        buildOffer(bestId, appId, LotteryConstants.STATUS_RESCINDED_OPTIMIZATION, 2, priorId)
      }
    );

    Assert.areEqual(1, written.size(), 'Expected exactly one application update');
    Assert.areEqual(appId, written[0].Id);
    Assert.areEqual(bestId, written[0].Current_School_Offer__c);
    Assert.isFalse(
      written[0].isSet('Offer_Expiration_Date__c'),
      'The respond-by date must be left alone'
    );
  }

  @IsTest
  private static void execute_promotedApplicationEqualRank_prefersSeatOfferedOverRescinded() {
    Id appId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);
    Id rescindedId = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);
    Id offeredId = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);

    List<IndividualApplication> written = promoteAndCollectApplicationUpdates(
      appId,
      new List<AcademicInterest>{
        buildOffer(rescindedId, appId, LotteryConstants.STATUS_RESCINDED_OPTIMIZATION, 2, null),
        buildOffer(offeredId, appId, LotteryConstants.STATUS_SEAT_OFFERED, 2, null)
      }
    );

    Assert.areEqual(1, written.size(), 'Expected exactly one application update');
    Assert.areEqual(offeredId, written[0].Current_School_Offer__c);
  }

  @IsTest
  private static void execute_promotedApplicationNeverOffered_setsPointerWithoutDate() {
    Id appId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);
    Id offerId = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);

    List<IndividualApplication> written = promoteAndCollectApplicationUpdates(
      appId,
      new List<AcademicInterest>{
        buildOffer(offerId, appId, LotteryConstants.STATUS_SEAT_OFFERED, 1, null)
      }
    );

    Assert.areEqual(1, written.size(), 'Expected exactly one application update');
    Assert.areEqual(offerId, written[0].Current_School_Offer__c);
    Assert.isFalse(
      written[0].isSet('Offer_Expiration_Date__c'),
      'A never-offered application must not get a respond-by date'
    );
  }

  @IsTest
  private static void execute_promotedApplicationPointerAlreadyBest_writesNoApplication() {
    Id appId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);
    Id bestId = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);

    List<IndividualApplication> written = promoteAndCollectApplicationUpdates(
      appId,
      new List<AcademicInterest>{
        buildOffer(bestId, appId, LotteryConstants.STATUS_SEAT_OFFERED, 1, bestId),
        buildOffer(
          SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
          appId,
          LotteryConstants.STATUS_RESCINDED_OPTIMIZATION,
          2,
          bestId
        )
      }
    );

    Assert.areEqual(0, written.size(), 'A correct pointer must not be rewritten');
  }

  @IsTest
  private static void execute_unpublishedRun_holdsPromotedOfferAtPreOffer() {
    AcademicInterest offer = promoteOneOnRunWithStatus('Not Published');

    Assert.areEqual(
      LotteryConstants.STATUS_PRE_OFFER,
      offer.Status,
      'An unpublished run should hold the offer at Pre-Offer for Publish'
    );
  }

  @IsTest
  private static void execute_publishedRun_finalizesOfferToSeatOffered() {
    AcademicInterest offer = promoteOneOnRunWithStatus(
      LotteryConstants.LOTTERY_RUN_STATUS_PUBLISHED
    );

    Assert.areEqual(
      LotteryConstants.STATUS_SEAT_OFFERED,
      offer.Status,
      'A published run should finalize the offer to Seat Offered'
    );
  }

  @IsTest
  private static void execute_capacityWithoutRun_finalizesOfferToSeatOffered() {
    AcademicInterest offer = promoteOneOnRunWithStatus(null);

    Assert.areEqual(
      LotteryConstants.STATUS_SEAT_OFFERED,
      offer.Status,
      'A capacity with no lottery run should finalize the offer to Seat Offered'
    );
  }

  private static AcademicInterest promoteOneOnRunWithStatus(String runStatus) {
    resetAllMocks();
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id appId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);

    AcademicInterest waitlisted = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = 1,
      IndividualApplicationId = appId,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    Lottery_Capacity__c offerCapacity = new Lottery_Capacity__c(Id = capacityId);
    if (runStatus != null) {
      offerCapacity.Lottery_Run_Log__r = new Lottery_Run_Log__c(Status__c = runStatus);
    }
    AcademicInterest preOffer = new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Status = LotteryConstants.STATUS_PRE_OFFER,
      IndividualApplicationId = appId,
      Lottery_Capacity__c = capacityId,
      Lottery_Capacity__r = offerCapacity,
      School_Rank__c = 1,
      Current_Priority_Group__c = 1
    );
    // The post-save offer lookup in repointCurrentOffers only returns Seat Offered and rescinded
    // rows, so a held Pre-Offer is absent from it and gets no pointer write.
    Boolean held = runStatus != null && runStatus != LotteryConstants.LOTTERY_RUN_STATUS_PUBLISHED;
    List<AcademicInterest> offersAfterSave = new List<AcademicInterest>{
      buildOffer(preOffer.Id, appId, LotteryConstants.STATUS_SEAT_OFFERED, 1, null)
    };

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Lottery_Capacity__c>{
          (Lottery_Capacity__c) ReadOnlySObject.create(
            new Lottery_Capacity__c(Id = capacityId),
            new Map<String, Object>{ 'Remaining_Available_Seats__c' => 1 }
          )
        }
      )
      .thenReturn(new List<AcademicInterest>{ waitlisted })
      .thenReturn(new List<AcademicInterest>{ preOffer })
      .thenReturn(held ? new List<AcademicInterest>() : offersAfterSave);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects())
      .thenReturnVoid()
      .thenReturnVoid()
      .thenReturnVoid()
      .thenReturnVoid();
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.recalculatePositionsByCapacity())
      .thenReturn(new List<AcademicInterest>{ waitlisted });
    RECALC_SERVICE_MOCK.when(RECALC_SERVICE_MOCK.method.getRecordsToPromote())
      .thenReturn(new List<AcademicInterest>{ waitlisted });
    OPTIMIZER_SERVICE_MOCK.when(OPTIMIZER_SERVICE_MOCK.method.optimizeOffers())
      .thenReturn(new List<AcademicInterest>());
    WITHDRAWAL_SERVICE_MOCK.when(WITHDRAWAL_SERVICE_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(new List<AcademicInterest>());
    ROLLUP_SERVICE_MOCK.when(ROLLUP_SERVICE_MOCK.method.recalculate()).thenReturnVoid();

    buildQueueable(new Set<Id>{ capacityId }).execute(null);

    // execute() swallows exceptions and reports them on the capacity, so check the run finished.
    List<Map<String, Object>> updateCalls = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.updateSObjects()
    );
    List<SObject> lastWrite = (List<SObject>) updateCalls[updateCalls.size() - 1].get('sobjects');
    Lottery_Capacity__c finalCapacity = (Lottery_Capacity__c) lastWrite[0];
    Assert.areEqual(
      'Completed',
      finalCapacity.Last_Recalculation_Status__c,
      'The recalculation must finish: ' + finalCapacity.Last_Recalculation_Error__c
    );
    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.updateSObjects(), held ? 3 : 5);
    return preOffer;
  }

  private static final Integer STUBBED_CALLS = 40;

  /**
   * Builds the job on the real recalc and optimizer services, so promotion order and duplicate
   * offers are decided as in production while the database stays mocked.
   */
  private static WaitlistRecalcQueueable buildRefillQueueable(
    Set<Id> capacityIds,
    Map<Id, Integer> seatsOverride
  ) {
    return new WaitlistRecalcQueueable(
      capacityIds,
      new WaitlistRecalcServiceImpl(),
      new OfferOptimizerServiceImpl(),
      WITHDRAWAL_SERVICE_MOCK,
      DATABASE_REPO_MOCK,
      seatsOverride,
      ROLLUP_SERVICE_MOCK,
      HISTORY_SERVICE_MOCK
    );
  }

  private static void stubRefillCollaborators() {
    resetAllMocks();
    for (Integer i = 0; i < STUBBED_CALLS; i++) {
      DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects()).thenReturnVoid();
      ROLLUP_SERVICE_MOCK.when(ROLLUP_SERVICE_MOCK.method.recalculate()).thenReturnVoid();
      WITHDRAWAL_SERVICE_MOCK.when(WITHDRAWAL_SERVICE_MOCK.method.withdrawLowerRankedApplications())
        .thenReturn(new List<AcademicInterest>());
      HISTORY_SERVICE_MOCK.when(HISTORY_SERVICE_MOCK.method.createHistoryRecords())
        .thenReturnVoid();
    }
  }

  private static void stubQueries(List<List<SObject>> results) {
    Mock.ResultContainer container = DATABASE_REPO_MOCK.when(
      DATABASE_REPO_MOCK.method.queryWithBinds()
    );
    for (List<SObject> result : results) {
      container.thenReturn(result);
    }
  }

  private static Id fakeCapacityId() {
    return SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
  }

  private static Id fakeApplicationId() {
    return SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);
  }

  private static List<Lottery_Capacity__c> seats(Id capacityId, Integer remaining) {
    return new List<Lottery_Capacity__c>{
      (Lottery_Capacity__c) ReadOnlySObject.create(
        new Lottery_Capacity__c(Id = capacityId),
        new Map<String, Object>{ 'Remaining_Available_Seats__c' => remaining }
      )
    };
  }

  private static AcademicInterest queued(Id capacityId, Id appId, Decimal rank, Integer position) {
    return new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = capacityId,
      Status = WaitlistConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = position,
      IndividualApplicationId = appId,
      School_Rank__c = rank,
      Current_Priority_Group__c = 1,
      Randomized_Sort_Key__c = position
    );
  }

  /**
   * The same row as a later query returns it, once the job has saved it at the given status.
   */
  private static AcademicInterest requeried(AcademicInterest record, String status) {
    AcademicInterest copy = record.clone(true, true, false, false);
    copy.Status = status;
    if (status != WaitlistConstants.STATUS_WAITLISTED) {
      copy.Waitlist_Position__c = null;
    }
    return copy;
  }

  private static AcademicInterest seatOfferedElsewhere(Id appId, Decimal rank) {
    return new AcademicInterest(
      Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
      Lottery_Capacity__c = fakeCapacityId(),
      Status = LotteryConstants.STATUS_SEAT_OFFERED,
      IndividualApplicationId = appId,
      School_Rank__c = rank,
      Current_Priority_Group__c = 1
    );
  }

  /**
   * Asserts the job ran to Completed rather than failing into its error handler, and returns the
   * final capacity writes by Id.
   */
  private static Map<Id, Lottery_Capacity__c> assertCompleted() {
    List<Map<String, Object>> updateCalls = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.updateSObjects()
    );
    List<SObject> lastWrite = (List<SObject>) updateCalls[updateCalls.size() - 1].get('sobjects');
    Map<Id, Lottery_Capacity__c> capacitiesById = new Map<Id, Lottery_Capacity__c>();
    for (SObject record : lastWrite) {
      Lottery_Capacity__c capacity = (Lottery_Capacity__c) record;
      Assert.areEqual(
        'Completed',
        capacity.Last_Recalculation_Status__c,
        'The recalculation must finish: ' + capacity.Last_Recalculation_Error__c
      );
      capacitiesById.put(capacity.Id, capacity);
    }
    return capacitiesById;
  }

  private static List<List<SObject>> academicInterestWrites() {
    List<List<SObject>> writes = new List<List<SObject>>();
    for (
      Map<String, Object> call : DATABASE_REPO_MOCK.getCalls(
        DATABASE_REPO_MOCK.method.updateSObjects()
      )
    ) {
      List<SObject> records = (List<SObject>) call.get('sobjects');
      if (!records.isEmpty() && records[0].getSObjectType() == AcademicInterest.SObjectType) {
        writes.add(records);
      }
    }
    return writes;
  }

  private static Integer indexOfWriteContaining(List<List<SObject>> writes, Id recordId) {
    for (Integer i = 0; i < writes.size(); i++) {
      for (SObject record : writes[i]) {
        if (record.Id == recordId) {
          return i;
        }
      }
    }
    return -1;
  }

  /**
   * The WL-05 pull: the family's rank 2 and rank 3 choices both reach the top of their queues,
   * each pulled capacity has one opening, and each queue has one backup behind the family.
   */
  private class Wl05Pull {
    final Id queens = fakeCapacityId();
    final Id bronx = fakeCapacityId();
    final Id family = fakeApplicationId();
    final AcademicInterest familyQueens = queued(queens, family, 2, 1);
    final AcademicInterest queensBackup = queued(queens, fakeApplicationId(), 1, 2);
    final AcademicInterest familyBronx = queued(bronx, family, 3, 1);
    final AcademicInterest bronxBackup = queued(bronx, fakeApplicationId(), 1, 2);
    final AcademicInterest familyQueensOffer = requeried(
      familyQueens,
      LotteryConstants.STATUS_PRE_OFFER
    );
    final AcademicInterest familyBronxOffer = requeried(
      familyBronx,
      LotteryConstants.STATUS_PRE_OFFER
    );
    final AcademicInterest bronxBackupInQueue = requeried(
      bronxBackup,
      WaitlistConstants.STATUS_WAITLISTED
    );
    final AcademicInterest bronxBackupOffer = requeried(
      bronxBackup,
      LotteryConstants.STATUS_PRE_OFFER
    );

    Wl05Pull() {
      bronxBackupInQueue.Waitlist_Position__c = 1;
    }

    List<List<SObject>> firstPass() {
      return new List<List<SObject>>{
        new List<Lottery_Capacity__c>{ seats(queens, 1)[0], seats(bronx, 1)[0] },
        new List<AcademicInterest>{ familyQueens, queensBackup, familyBronx, bronxBackup },
        new List<AcademicInterest>{ familyQueensOffer, familyBronxOffer }
      };
    }

    List<List<SObject>> wholePull() {
      List<List<SObject>> results = firstPass();
      results.add(seats(bronx, 1));
      results.add(new List<AcademicInterest>{ bronxBackupInQueue });
      results.add(new List<AcademicInterest>{ bronxBackupOffer });
      results.add(new List<AcademicInterest>());
      return results;
    }

    void run() {
      buildRefillQueueable(new Set<Id>{ queens, bronx }, null).execute(null);
    }
  }

  @IsTest
  private static void execute_refill_releasedSeatGoesToNextInQueue() {
    stubRefillCollaborators();
    Wl05Pull pull = new Wl05Pull();
    stubQueries(pull.wholePull());

    pull.run();

    Assert.areEqual(
      LotteryConstants.STATUS_PRE_OFFER,
      pull.bronxBackupInQueue.Status,
      'The South Bronx backup should be promoted into the seat the optimizer released'
    );
    assertCompleted();
    Assert.areEqual(
      LotteryConstants.STATUS_RESCINDED_OPTIMIZATION,
      pull.familyBronxOffer.Status,
      'The family\'s lower-ranked South Bronx offer should be rescinded'
    );
    Assert.areEqual(
      LotteryConstants.STATUS_SEAT_OFFERED,
      pull.familyQueensOffer.Status,
      'The family should keep Queens Elmhurst'
    );
    Assert.areEqual(
      LotteryConstants.STATUS_SEAT_OFFERED,
      pull.bronxBackupOffer.Status,
      'The South Bronx backup should end at Seat Offered'
    );
    Assert.areEqual(
      WaitlistConstants.STATUS_WAITLISTED,
      pull.queensBackup.Status,
      'The Queens backup should stay waitlisted'
    );
    Assert.areEqual(1, pull.queensBackup.Waitlist_Position__c, 'Queens backup moves up to 1');

    List<Map<String, Object>> queries = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.queryWithBinds()
    );
    Map<String, Object> refillQueueBinds = (Map<String, Object>) queries[4].get('bindMap');
    Assert.areEqual(
      new Set<Id>{ pull.bronx },
      refillQueueBinds.get('capacityIds'),
      'The refill should re-read only the queue whose seat was released'
    );
    Assert.isTrue(
      ((Set<Id>) refillQueueBinds.get('rescindedIds')).contains(pull.familyBronxOffer.Id),
      'The refill should exclude choices the optimizer already rescinded'
    );
  }

  @IsTest
  private static void execute_refill_chainedDuplicate_optimizesAgain() {
    stubRefillCollaborators();
    Wl05Pull pull = new Wl05Pull();
    Id nextFamily = fakeApplicationId();
    AcademicInterest heldElsewhere = queued(pull.bronx, nextFamily, 2, 1);
    AcademicInterest lastBackup = queued(pull.bronx, fakeApplicationId(), 1, 2);
    AcademicInterest heldElsewhereOffer = requeried(
      heldElsewhere,
      LotteryConstants.STATUS_PRE_OFFER
    );
    AcademicInterest betterOffer = seatOfferedElsewhere(nextFamily, 1);
    AcademicInterest lastBackupInQueue = requeried(lastBackup, WaitlistConstants.STATUS_WAITLISTED);
    lastBackupInQueue.Waitlist_Position__c = 1;
    AcademicInterest lastBackupOffer = requeried(lastBackup, LotteryConstants.STATUS_PRE_OFFER);

    List<List<SObject>> results = pull.firstPass();
    results.add(seats(pull.bronx, 1));
    results.add(new List<AcademicInterest>{ heldElsewhere, lastBackup });
    results.add(new List<AcademicInterest>{ heldElsewhereOffer, betterOffer });
    results.add(seats(pull.bronx, 1));
    results.add(new List<AcademicInterest>{ lastBackupInQueue });
    results.add(new List<AcademicInterest>{ lastBackupOffer });
    results.add(new List<AcademicInterest>());
    stubQueries(results);

    buildRefillQueueable(new Set<Id>{ pull.queens, pull.bronx }, null).execute(null);

    assertCompleted();
    Assert.areEqual(
      LotteryConstants.STATUS_RESCINDED_OPTIMIZATION,
      heldElsewhereOffer.Status,
      'Pass 2\'s candidate already holds a better offer, so the new one is rescinded'
    );
    Assert.areEqual(
      LotteryConstants.STATUS_SEAT_OFFERED,
      betterOffer.Status,
      'The candidate keeps the better offer they already held'
    );
    Assert.areEqual(
      LotteryConstants.STATUS_SEAT_OFFERED,
      lastBackupOffer.Status,
      'Pass 3 offers the seat to the next family'
    );
    Assert.areEqual(
      LotteryConstants.STATUS_SEAT_OFFERED,
      pull.familyQueensOffer.Status,
      'The family keeps its best offer'
    );

    Map<Id, Integer> liveOffersByApplication = new Map<Id, Integer>();
    Integer liveOffersAtBronx = 0;
    for (
      AcademicInterest offer : new List<AcademicInterest>{
        pull.familyQueensOffer,
        pull.familyBronxOffer,
        heldElsewhereOffer,
        betterOffer,
        lastBackupOffer
      }
    ) {
      if (offer.Status == LotteryConstants.STATUS_SEAT_OFFERED) {
        Integer count = liveOffersByApplication.get(offer.IndividualApplicationId);
        liveOffersByApplication.put(offer.IndividualApplicationId, count == null ? 1 : count + 1);
        if (offer.Lottery_Capacity__c == pull.bronx) {
          liveOffersAtBronx++;
        }
      }
    }
    for (Integer count : liveOffersByApplication.values()) {
      Assert.areEqual(1, count, 'No family should hold two live offers');
    }
    Assert.areEqual(1, liveOffersAtBronx, 'South Bronx should not exceed its one opening');

    List<Map<String, Object>> queries = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.queryWithBinds()
    );
    Set<Id> excluded = (Set<Id>) ((Map<String, Object>) queries[7].get('bindMap'))
      .get('rescindedIds');
    Assert.isTrue(
      excluded.contains(heldElsewhereOffer.Id) && excluded.contains(pull.familyBronxOffer.Id),
      'Pass 3 should exclude every choice rescinded earlier in the pull'
    );
  }

  @IsTest
  private static void execute_refill_noCandidate_completesWithSeatOpen() {
    stubRefillCollaborators();
    Wl05Pull pull = new Wl05Pull();
    stubQueries(
      new List<List<SObject>>{
        new List<Lottery_Capacity__c>{ seats(pull.queens, 1)[0], seats(pull.bronx, 1)[0] },
        new List<AcademicInterest>{ pull.familyQueens, pull.familyBronx },
        new List<AcademicInterest>{ pull.familyQueensOffer, pull.familyBronxOffer },
        seats(pull.bronx, 1),
        new List<AcademicInterest>(),
        new List<AcademicInterest>()
      }
    );

    pull.run();

    Map<Id, Lottery_Capacity__c> capacities = assertCompleted();
    Assert.isNull(
      capacities.get(pull.bronx).Last_Recalculation_Error__c,
      'An empty queue is not an error: the seat simply stays open'
    );
    Assert.areEqual(
      LotteryConstants.STATUS_RESCINDED_OPTIMIZATION,
      pull.familyBronxOffer.Status,
      'The duplicate is still rescinded'
    );
    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.queryWithBinds(), 6);
  }

  @IsTest
  private static void execute_refill_rescindOutsidePull_noRefill() {
    stubRefillCollaborators();
    Id queens = fakeCapacityId();
    Id family = fakeApplicationId();
    AcademicInterest familyQueens = queued(queens, family, 1, 1);
    AcademicInterest familyQueensOffer = requeried(familyQueens, LotteryConstants.STATUS_PRE_OFFER);
    AcademicInterest outsideOffer = seatOfferedElsewhere(family, 2);
    stubQueries(
      new List<List<SObject>>{
        seats(queens, 1),
        new List<AcademicInterest>{ familyQueens },
        new List<AcademicInterest>{ familyQueensOffer, outsideOffer },
        new List<AcademicInterest>()
      }
    );

    buildRefillQueueable(new Set<Id>{ queens }, null).execute(null);

    assertCompleted();
    Assert.areEqual(
      LotteryConstants.STATUS_RESCINDED_OPTIMIZATION,
      outsideOffer.Status,
      'The lower-ranked offer outside the pull is rescinded'
    );
    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.queryWithBinds(), 4);
    ROLLUP_SERVICE_MOCK.verify(ROLLUP_SERVICE_MOCK.method.recalculate(), 1);
  }

  @IsTest
  private static void execute_refill_stopsAtPassCap() {
    stubRefillCollaborators();
    Wl05Pull pull = new Wl05Pull();
    List<List<SObject>> results = pull.firstPass();
    for (Integer pass = 2; pass <= WaitlistRecalcQueueable.MAX_REFILL_PASSES; pass++) {
      Id candidate = fakeApplicationId();
      AcademicInterest choice = queued(pull.bronx, candidate, 2, 1);
      results.add(seats(pull.bronx, 1));
      results.add(new List<AcademicInterest>{ choice });
      results.add(
        new List<AcademicInterest>{
          requeried(choice, LotteryConstants.STATUS_PRE_OFFER),
          seatOfferedElsewhere(candidate, 1)
        }
      );
    }
    results.add(new List<AcademicInterest>());
    stubQueries(results);

    pull.run();

    Map<Id, Lottery_Capacity__c> capacities = assertCompleted();
    Assert.isTrue(
      capacities.get(pull.bronx).Last_Recalculation_Error__c.contains('10-pass cap'),
      'The capped capacity should say why its released seat is still open'
    );
    Assert.isNull(
      capacities.get(pull.queens).Last_Recalculation_Error__c,
      'A capacity with no open released seat gets no note'
    );
    Assert.areEqual(
      WaitlistRecalcQueueable.MAX_REFILL_PASSES - 1,
      WaitlistRecalcQueueable.refillPassCosts.size(),
      'Pass 1 plus nine refill passes reach the cap'
    );
    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.queryWithBinds(), results.size());
  }

  @IsTest
  private static void execute_refill_seatsAreReleasedCappedByRemaining() {
    stubRefillCollaborators();
    Id queens = fakeCapacityId();
    Id bronx = fakeCapacityId();
    Id familyA = fakeApplicationId();
    Id familyB = fakeApplicationId();
    AcademicInterest aQueens = queued(queens, familyA, 2, 1);
    AcademicInterest bQueens = queued(queens, familyB, 2, 2);
    AcademicInterest aBronx = queued(bronx, familyA, 3, 1);
    AcademicInterest bBronx = queued(bronx, familyB, 3, 2);
    AcademicInterest first = queued(bronx, fakeApplicationId(), 1, 1);
    AcademicInterest second = queued(bronx, fakeApplicationId(), 1, 2);
    AcademicInterest firstOffer = requeried(first, LotteryConstants.STATUS_PRE_OFFER);
    stubQueries(
      new List<List<SObject>>{
        new List<Lottery_Capacity__c>{ seats(queens, 2)[0], seats(bronx, 2)[0] },
        new List<AcademicInterest>{ aQueens, bQueens, aBronx, bBronx },
        new List<AcademicInterest>{
          requeried(aQueens, LotteryConstants.STATUS_PRE_OFFER),
          requeried(bQueens, LotteryConstants.STATUS_PRE_OFFER),
          requeried(aBronx, LotteryConstants.STATUS_PRE_OFFER),
          requeried(bBronx, LotteryConstants.STATUS_PRE_OFFER)
        },
        seats(bronx, 1),
        new List<AcademicInterest>{ first, second },
        new List<AcademicInterest>{ firstOffer },
        new List<AcademicInterest>()
      }
    );

    buildRefillQueueable(new Set<Id>{ queens, bronx }, null).execute(null);

    assertCompleted();
    Assert.areEqual(
      LotteryConstants.STATUS_PRE_OFFER,
      first.Status,
      'Two seats were released but only one is still open, so one family is promoted'
    );
    Assert.areEqual(WaitlistConstants.STATUS_WAITLISTED, second.Status, 'No seat for the second');
    Assert.areEqual(1, second.Waitlist_Position__c, 'The second moves up to position 1');
  }

  @IsTest
  private static void execute_refill_overrideAppliesToFirstPassOnly() {
    stubRefillCollaborators();
    Id queens = fakeCapacityId();
    Id bronx = fakeCapacityId();
    Id family = fakeApplicationId();
    AcademicInterest familyQueens = queued(queens, family, 2, 1);
    AcademicInterest familyBronx = queued(bronx, family, 3, 1);
    AcademicInterest overrideSeat = queued(bronx, fakeApplicationId(), 1, 2);
    AcademicInterest waiting = queued(bronx, fakeApplicationId(), 1, 3);
    AcademicInterest waitingInQueue = requeried(waiting, WaitlistConstants.STATUS_WAITLISTED);
    waitingInQueue.Waitlist_Position__c = 1;
    stubQueries(
      new List<List<SObject>>{
        new List<Lottery_Capacity__c>{ seats(queens, 1)[0], seats(bronx, 2)[0] },
        new List<AcademicInterest>{ familyQueens, familyBronx, overrideSeat, waiting },
        new List<AcademicInterest>{
          requeried(familyQueens, LotteryConstants.STATUS_PRE_OFFER),
          requeried(familyBronx, LotteryConstants.STATUS_PRE_OFFER),
          requeried(overrideSeat, LotteryConstants.STATUS_PRE_OFFER)
        },
        seats(bronx, 0),
        new List<AcademicInterest>{ waitingInQueue },
        new List<AcademicInterest>()
      }
    );

    buildRefillQueueable(new Set<Id>{ queens, bronx }, new Map<Id, Integer>{ bronx => 2 })
      .execute(null);

    assertCompleted();
    Assert.areEqual(
      LotteryConstants.STATUS_PRE_OFFER,
      overrideSeat.Status,
      'Pass 1 fills the staff override of two seats'
    );
    Assert.areEqual(
      WaitlistConstants.STATUS_WAITLISTED,
      waitingInQueue.Status,
      'The refill uses the refreshed vacancy, which is zero, not the override'
    );
    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.queryWithBinds(), 6);
  }

  @IsTest
  private static void execute_refill_offerFinalizedOnceAfterSettling() {
    stubRefillCollaborators();
    Wl05Pull pull = new Wl05Pull();
    stubQueries(pull.wholePull());

    pull.run();

    assertCompleted();
    List<List<SObject>> writes = academicInterestWrites();
    Integer finalizeWrite = writes.size() - 1;
    List<SObject> finalWrite = writes[finalizeWrite];
    Assert.isTrue(
      finalWrite.contains(pull.familyQueensOffer) && finalWrite.contains(pull.bronxBackupOffer),
      'The kept and the refilled offers reach Seat Offered in the final write'
    );
    for (SObject record : finalWrite) {
      Assert.areEqual(
        LotteryConstants.STATUS_SEAT_OFFERED,
        ((AcademicInterest) record).Status,
        'The final write holds only Seat Offered flips'
      );
    }
    Integer rescindWrite = indexOfWriteContaining(writes, pull.familyBronxOffer.Id);
    Assert.isTrue(
      rescindWrite >= 0 && rescindWrite < finalizeWrite,
      'The duplicate is rescinded before anything reaches Seat Offered'
    );
    for (Integer i = 0; i < finalizeWrite; i++) {
      for (SObject record : writes[i]) {
        Assert.areNotEqual(
          LotteryConstants.STATUS_SEAT_OFFERED,
          ((AcademicInterest) record).Status,
          'Nothing reaches Seat Offered while the pull is still settling'
        );
      }
    }
  }

  @IsTest
  private static void execute_refill_unpublishedRun_holdsAtPreOffer() {
    stubRefillCollaborators();
    Wl05Pull pull = new Wl05Pull();
    Lottery_Capacity__c unpublished = new Lottery_Capacity__c(
      Lottery_Run_Log__r = new Lottery_Run_Log__c(Status__c = 'Not Published')
    );
    for (
      AcademicInterest offer : new List<AcademicInterest>{
        pull.familyQueensOffer,
        pull.familyBronxOffer,
        pull.bronxBackupOffer
      }
    ) {
      offer.Lottery_Capacity__r = unpublished;
    }
    stubQueries(pull.wholePull());

    pull.run();

    assertCompleted();
    Assert.areEqual(
      LotteryConstants.STATUS_PRE_OFFER,
      pull.bronxBackupOffer.Status,
      'A refilled offer on an unpublished run waits at Pre-Offer for Publish'
    );
    Assert.areEqual(
      LotteryConstants.STATUS_PRE_OFFER,
      pull.familyQueensOffer.Status,
      'The kept offer on an unpublished run waits at Pre-Offer for Publish'
    );
    Assert.areEqual(
      LotteryConstants.STATUS_RESCINDED_OPTIMIZATION,
      pull.familyBronxOffer.Status,
      'The duplicate is still rescinded'
    );
  }

  @IsTest
  private static void execute_refill_historyFromOriginalSnapshot() {
    stubRefillCollaborators();
    Wl05Pull pull = new Wl05Pull();
    stubQueries(pull.wholePull());

    pull.run();

    assertCompleted();
    HISTORY_SERVICE_MOCK.verify(HISTORY_SERVICE_MOCK.method.createHistoryRecords(), 1);
    Map<String, Object> call = HISTORY_SERVICE_MOCK.getCalls(
      HISTORY_SERVICE_MOCK.method.createHistoryRecords()
    )[0];
    Map<Id, AcademicInterest> oldRecordsById = (Map<Id, AcademicInterest>) call.get(
      'oldRecordsById'
    );
    Assert.areEqual(
      2,
      oldRecordsById.get(pull.queensBackup.Id).Waitlist_Position__c,
      'History compares against the position before the pull'
    );
    Map<Id, AcademicInterest> newById = new Map<Id, AcademicInterest>(
      (List<AcademicInterest>) call.get('newRecords')
    );
    Assert.areEqual(
      1,
      newById.get(pull.queensBackup.Id).Waitlist_Position__c,
      'History records the final position'
    );
    Assert.isFalse(
      newById.containsKey(pull.bronxBackup.Id),
      'A backup promoted by the refill has left the queue and gets no movement row'
    );
  }

  @IsTest
  private static void execute_refill_stopsAtLimitsBudget() {
    stubRefillCollaborators();
    Wl05Pull pull = new Wl05Pull();
    List<List<SObject>> results = pull.firstPass();
    results.add(new List<AcademicInterest>());
    stubQueries(results);
    WaitlistRecalcQueueable.refillLimitsShare = 0;

    pull.run();

    Map<Id, Lottery_Capacity__c> capacities = assertCompleted();
    String note = capacities.get(pull.bronx).Last_Recalculation_Error__c;
    Assert.isTrue(
      note.contains('SOQL query budget') && note.contains('re-run'),
      'The capacity should name the limit and say to re-run the pull: ' + note
    );
    Assert.areEqual(
      WaitlistConstants.STATUS_WAITLISTED,
      pull.bronxBackup.Status,
      'No refill pass runs once the budget is used'
    );
    Assert.areEqual(
      LotteryConstants.STATUS_SEAT_OFFERED,
      pull.familyQueensOffer.Status,
      'The job still finalizes what pass 1 settled'
    );
    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.queryWithBinds(), 4);
  }

  @IsTest
  private static void execute_refill_budgetRoom_runsNextPass() {
    stubRefillCollaborators();
    Wl05Pull pull = new Wl05Pull();
    stubQueries(pull.wholePull());
    WaitlistRecalcQueueable.refillLimitsShare = 0.5;

    pull.run();

    Map<Id, Lottery_Capacity__c> capacities = assertCompleted();
    Assert.areEqual(1, WaitlistRecalcQueueable.refillPassCosts.size(), 'One refill pass runs');
    Assert.isNull(capacities.get(pull.bronx).Last_Recalculation_Error__c, 'No note when it fits');
    Assert.areEqual(
      LotteryConstants.STATUS_SEAT_OFFERED,
      pull.bronxBackupOffer.Status,
      'The refill pass fills the released seat'
    );
  }

  @IsTest
  private static void execute_gradeChain_locksOwnGradeAndEnqueuesNext() {
    resetAllMocks();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>());
    Id kindergarten = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id gradeOneA = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id gradeOneB = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id gradeTwo = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    RecordingEnqueuer enqueuer = new RecordingEnqueuer();

    buildGradeJob(
        new List<Set<Id>>{
          new Set<Id>{ kindergarten },
          new Set<Id>{ gradeOneA, gradeOneB },
          new Set<Id>{ gradeTwo }
        },
        new SiblingPriorityFake(),
        enqueuer
      )
      .execute(null);

    Map<String, Object> lockBinds = (Map<String, Object>) DATABASE_REPO_MOCK.getCalls(
        DATABASE_REPO_MOCK.method.queryWithBinds()
      )[0]
      .get('bindMap');
    Assert.areEqual(
      new Set<Id>{ kindergarten },
      lockBinds.get('capacityIds'),
      'The K job should lock only the K capacities'
    );
    Assert.areEqual(1, enqueuer.jobs.size(), 'The K job should enqueue the next grade');
    Assert.areEqual(
      new Set<Id>{ gradeOneA, gradeOneB },
      enqueuer.jobs[0].capacityIds,
      'The next job should run grade 1'
    );
    Assert.areEqual(
      new List<Set<Id>>{ new Set<Id>{ gradeTwo } },
      enqueuer.jobs[0].remainingGrades,
      'The next job should carry grade 2'
    );
  }

  @IsTest
  private static void execute_lastGrade_enqueuesNothing() {
    resetAllMocks();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>());
    RecordingEnqueuer enqueuer = new RecordingEnqueuer();

    buildGradeJob(
        new List<Set<Id>>{
          new Set<Id>{ SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType) }
        },
        new SiblingPriorityFake(),
        enqueuer
      )
      .execute(null);

    Assert.isTrue(enqueuer.jobs.isEmpty(), 'The last grade should enqueue nothing');
  }

  @IsTest
  private static void execute_gradeFails_rollsBackAloneAndChainCarriesOn() {
    resetAllMocks();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenThrow(new QueryException('lock failed'));
    Id kindergarten = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id gradeOne = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    RecordingEnqueuer enqueuer = new RecordingEnqueuer();

    buildGradeJob(
        new List<Set<Id>>{ new Set<Id>{ kindergarten }, new Set<Id>{ gradeOne } },
        new SiblingPriorityFake(),
        enqueuer
      )
      .execute(null);

    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.rollback(), 1);
    List<Lottery_Capacity__c> reported = (List<Lottery_Capacity__c>) DATABASE_REPO_MOCK.getCalls(
        DATABASE_REPO_MOCK.method.updateSObjects()
      )[0]
      .get('sobjects');
    Assert.areEqual(1, reported.size(), 'Only the failed grade should be reported');
    Assert.areEqual(kindergarten, reported[0].Id, 'The K capacity should carry the failure');
    Assert.areEqual('Failed', reported[0].Last_Recalculation_Status__c);
    Assert.areEqual(1, enqueuer.jobs.size(), 'The chain should carry on after a failed grade');
    Assert.areEqual(new Set<Id>{ gradeOne }, enqueuer.jobs[0].capacityIds);
  }

  @IsTest
  private static void execute_attachesAFinalizer() {
    resetAllMocks();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>());
    RecordingEnqueuer enqueuer = new RecordingEnqueuer();
    WaitlistRecalcQueueable job = buildGradeJob(
      new List<Set<Id>>{
        new Set<Id>{ SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType) }
      },
      new SiblingPriorityFake(),
      enqueuer
    );

    job.execute(null);

    Assert.areEqual(1, enqueuer.finalizers.size(), 'The job should attach one finalizer');
  }

  @IsTest
  private static void finish_afterUncaughtFailure_marksGradeFailedAndEnqueuesNext() {
    resetAllMocks();
    Id kindergarten = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id gradeOne = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id gradeTwo = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    RecordingEnqueuer enqueuer = new RecordingEnqueuer();
    WaitlistRecalcQueueable job = buildGradeJob(
      new List<Set<Id>>{
        new Set<Id>{ kindergarten },
        new Set<Id>{ gradeOne },
        new Set<Id>{ gradeTwo }
      },
      new SiblingPriorityFake(),
      enqueuer
    );

    job.finish(new QueryException('Apex CPU time limit exceeded'));

    List<Lottery_Capacity__c> reported = (List<Lottery_Capacity__c>) DATABASE_REPO_MOCK.getCalls(
        DATABASE_REPO_MOCK.method.updateSObjects()
      )[0]
      .get('sobjects');
    Assert.areEqual(1, reported.size(), 'Only the dead grade should be reported');
    Assert.areEqual(kindergarten, reported[0].Id);
    Assert.areEqual('Failed', reported[0].Last_Recalculation_Status__c);
    Assert.isTrue(
      reported[0].Last_Recalculation_Error__c.startsWith('Apex CPU time limit exceeded'),
      'The failure should carry the uncaught error'
    );
    Assert.areEqual(1, enqueuer.jobs.size(), 'The chain should carry on after the job died');
    Assert.areEqual(new Set<Id>{ gradeOne }, enqueuer.jobs[0].capacityIds);
    Assert.areEqual(new List<Set<Id>>{ new Set<Id>{ gradeTwo } }, enqueuer.jobs[0].remainingGrades);
  }

  @IsTest
  private static void finish_afterSuccess_doesNothing() {
    resetAllMocks();
    RecordingEnqueuer enqueuer = new RecordingEnqueuer();
    WaitlistRecalcQueueable job = buildGradeJob(
      new List<Set<Id>>{
        new Set<Id>{ SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType) },
        new Set<Id>{ SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType) }
      },
      new SiblingPriorityFake(),
      enqueuer
    );

    job.finish(null);

    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.updateSObjects(), 0);
    Assert.isTrue(enqueuer.jobs.isEmpty(), 'A job that succeeded already enqueued the next grade');
  }

  @IsTest
  private static void execute_offerMade_liftsSiblingsWithTriggerBypassed() {
    resetAllMocks();
    Lottery_Capacity__c capacity = buildCapacity(1, null);
    AcademicInterest promoted = stubPromotionPath(capacity);
    SiblingPriorityFake siblings = new SiblingPriorityFake();

    buildGradeJob(
        new List<Set<Id>>{ new Set<Id>{ capacity.Id } },
        siblings,
        new RecordingEnqueuer()
      )
      .execute(null);

    Assert.areEqual(
      new List<String>{ 'upgrade ' + new Set<Id>{ promoted.IndividualApplicationId } },
      siblings.calls,
      'The offered application should lift its siblings once, and nothing should downgrade'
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
  private static void execute_choiceWithdrawn_downgradesAfterUpgrade() {
    resetAllMocks();
    Lottery_Capacity__c capacity = buildCapacity(1, null);
    AcademicInterest promoted = stubPromotionPath(capacity);
    Id withdrawnAppId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);
    WITHDRAWAL_SERVICE_MOCK.reset();
    WITHDRAWAL_SERVICE_MOCK.when(WITHDRAWAL_SERVICE_MOCK.method.withdrawLowerRankedApplications())
      .thenReturn(
        new List<AcademicInterest>{
          new AcademicInterest(
            Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
            IndividualApplicationId = withdrawnAppId,
            Lottery_Capacity__c = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType),
            Status = LotteryConstants.STATUS_WITHDRAWN_DECLINED
          )
        }
      );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects()).thenReturnVoid();
    SiblingPriorityFake siblings = new SiblingPriorityFake();

    buildGradeJob(
        new List<Set<Id>>{ new Set<Id>{ capacity.Id } },
        siblings,
        new RecordingEnqueuer()
      )
      .execute(null);

    Assert.areEqual(
      new List<String>{
        'upgrade ' + new Set<Id>{ promoted.IndividualApplicationId },
        'downgrade ' + new Set<Id>{ withdrawnAppId }
      },
      siblings.calls,
      'The withdrawn choice\'s application should be downgraded after the upgrade'
    );
    Assert.areEqual(new List<Boolean>{ true, true }, siblings.bypassDuringCalls);
  }

  private static WaitlistRecalcQueueable buildGradeJob(
    List<Set<Id>> capacityIdsByGrade,
    DynamicSiblingPriorityService siblingPriorityService,
    QueueableEnqueuer enqueuer
  ) {
    return new WaitlistRecalcQueueable(
      capacityIdsByGrade,
      RECALC_SERVICE_MOCK,
      OPTIMIZER_SERVICE_MOCK,
      WITHDRAWAL_SERVICE_MOCK,
      DATABASE_REPO_MOCK,
      new Map<Id, Integer>(),
      ROLLUP_SERVICE_MOCK,
      HISTORY_SERVICE_MOCK,
      siblingPriorityService,
      enqueuer
    );
  }

  private class RecordingEnqueuer implements QueueableEnqueuer {
    private final List<WaitlistRecalcQueueable> jobs = new List<WaitlistRecalcQueueable>();
    private final List<Finalizer> finalizers = new List<Finalizer>();

    public void enqueue(Queueable job) {
      jobs.add((WaitlistRecalcQueueable) job);
    }

    public void attachFinalizer(Finalizer finalizer) {
      finalizers.add(finalizer);
    }
  }

  private class SiblingPriorityFake implements DynamicSiblingPriorityService {
    private final List<String> calls = new List<String>();
    private final List<Boolean> bypassDuringCalls = new List<Boolean>();

    public void handleUpgrade(Set<Id> individualApplicationIds) {
      calls.add('upgrade ' + individualApplicationIds);
      bypassDuringCalls.add(AcademicInterestTriggerHandler.isBypassEnabled());
    }

    public void handleDowngrade(Set<Id> individualApplicationIds) {
      calls.add('downgrade ' + individualApplicationIds);
      bypassDuringCalls.add(AcademicInterestTriggerHandler.isBypassEnabled());
    }
  }
}