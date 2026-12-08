/**
 * Tests for {@link WaitlistRecalculationEventHandler}.
 */
@IsTest(IsParallel=true)
private class WaitlistRecalculationEventHandlerTest {
  private static final WaitlistRecalculationEventHandler HANDLER;
  private static final DatabaseRepoMock DATABASE_REPO_MOCK;

  static {
    DATABASE_REPO_MOCK = new DatabaseRepoMock();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects()).thenReturnVoid();
    HANDLER = new WaitlistRecalculationEventHandler(DATABASE_REPO_MOCK);
  }

  @IsTest
  private static void getSObjectType_returnsWaitlistRecalculationEvent() {
    SObjectType result = HANDLER.getSObjectType();

    Assert.areEqual(Schema.Waitlist_Recalculation_Event__e.SObjectType, result);
  }

  @IsTest
  private static void onAfterInsert_withValidCapacityIds_enqueuesJob() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    List<SObject> events = new List<SObject>{
      new Waitlist_Recalculation_Event__e(Lottery_Capacity_Id__c = capacityId)
    };

    Test.startTest();
    HANDLER.onAfterInsert(events);
    Test.stopTest();

    Assert.isTrue(HANDLER.hasEnqueuedJob, 'Should have enqueued a job');
  }

  @IsTest
  private static void onAfterInsert_withMultipleCapacityIds_enqueuesSingleJob() {
    Id capacityId1 = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id capacityId2 = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    List<SObject> events = new List<SObject>{
      new Waitlist_Recalculation_Event__e(Lottery_Capacity_Id__c = capacityId1),
      new Waitlist_Recalculation_Event__e(Lottery_Capacity_Id__c = capacityId2)
    };

    Test.startTest();
    HANDLER.onAfterInsert(events);
    Test.stopTest();

    Assert.isTrue(HANDLER.hasEnqueuedJob, 'Should have enqueued a job');
  }

  @IsTest
  private static void onAfterInsert_withDuplicateCapacityIds_deduplicates() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    List<SObject> events = new List<SObject>{
      new Waitlist_Recalculation_Event__e(Lottery_Capacity_Id__c = capacityId),
      new Waitlist_Recalculation_Event__e(Lottery_Capacity_Id__c = capacityId)
    };

    Test.startTest();
    HANDLER.onAfterInsert(events);
    Test.stopTest();

    Assert.isTrue(HANDLER.hasEnqueuedJob, 'Should have enqueued a job');
  }

  @IsTest
  private static void onAfterInsert_withEmptyCapacityId_doesNotEnqueueJob() {
    List<SObject> events = new List<SObject>{
      new Waitlist_Recalculation_Event__e(Lottery_Capacity_Id__c = '')
    };

    Test.startTest();
    HANDLER.onAfterInsert(events);
    Test.stopTest();

    Assert.isFalse(HANDLER.hasEnqueuedJob, 'Should not have enqueued a job');
  }

  @IsTest
  private static void onAfterInsert_withInvalidCapacityId_skipsInvalidAndContinues() {
    Id validCapacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    List<SObject> events = new List<SObject>{
      new Waitlist_Recalculation_Event__e(Lottery_Capacity_Id__c = 'invalid-id'),
      new Waitlist_Recalculation_Event__e(Lottery_Capacity_Id__c = validCapacityId)
    };

    Test.startTest();
    HANDLER.onAfterInsert(events);
    Test.stopTest();

    Assert.isTrue(HANDLER.hasEnqueuedJob, 'Should have enqueued a job with valid ID');
  }

  @IsTest
  private static void onAfterInsert_withNullCapacityId_doesNotEnqueueJob() {
    List<SObject> events = new List<SObject>{
      new Waitlist_Recalculation_Event__e(Lottery_Capacity_Id__c = null)
    };

    Test.startTest();
    HANDLER.onAfterInsert(events);
    Test.stopTest();

    Assert.isFalse(HANDLER.hasEnqueuedJob, 'Should not have enqueued a job');
  }

  @IsTest
  private static void onAfterInsert_withEmptyList_doesNotEnqueueJob() {
    List<SObject> events = new List<SObject>();

    Test.startTest();
    HANDLER.onAfterInsert(events);
    Test.stopTest();

    Assert.isFalse(HANDLER.hasEnqueuedJob, 'Should not have enqueued a job');
  }

  @IsTest
  private static void onAfterInsert_flaggedAcrossGrades_enqueuesLowestGradeCarryingTheRest() {
    Lottery_Capacity__c gradeTwo = capacity('2');
    Lottery_Capacity__c kindergartenA = capacity('K');
    Lottery_Capacity__c transitional = capacity('TK');
    Lottery_Capacity__c gradeOne = capacity('1');
    Lottery_Capacity__c kindergartenB = capacity('K');
    DatabaseRepoMock databaseRepo = new DatabaseRepoMock();
    databaseRepo.when(databaseRepo.method.updateSObjects()).thenReturnVoid();
    databaseRepo.when(databaseRepo.method.queryWithBinds())
      .thenReturn(
        new List<Lottery_Capacity__c>{
          gradeTwo,
          kindergartenA,
          transitional,
          gradeOne,
          kindergartenB
        }
      );
    RecordingEnqueuer enqueuer = new RecordingEnqueuer();

    new WaitlistRecalculationEventHandler(databaseRepo, enqueuer)
      .onAfterInsert(
        new List<SObject>{
          flagged(gradeTwo.Id),
          flagged(kindergartenA.Id),
          flagged(transitional.Id),
          flagged(gradeOne.Id),
          flagged(kindergartenB.Id)
        }
      );

    Assert.areEqual(1, enqueuer.jobs.size(), 'A flagged run should enqueue one job');
    WaitlistRecalcQueueable job = enqueuer.jobs[0];
    Assert.areEqual(
      new Set<Id>{ transitional.Id },
      job.capacityIds,
      'The first job should run TK alone'
    );
    Assert.areEqual(
      new List<Set<Id>>{
        new Set<Id>{ kindergartenA.Id, kindergartenB.Id },
        new Set<Id>{ gradeOne.Id },
        new Set<Id>{ gradeTwo.Id }
      },
      job.remainingGrades,
      'The first job should carry K, 1 and 2, in that order'
    );
    List<Lottery_Capacity__c> queued = (List<Lottery_Capacity__c>) databaseRepo.getCalls(
        databaseRepo.method.updateSObjects()
      )[0]
      .get('sobjects');
    Assert.areEqual(5, queued.size(), 'Every flagged capacity should be marked Queued');
  }

  @IsTest
  private static void onAfterInsert_mixedFlags_unflaggedGetTodaysSingleJob() {
    Lottery_Capacity__c kindergarten = capacity('K');
    Lottery_Capacity__c gradeOne = capacity('1');
    Id unflaggedA = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id unflaggedB = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    DatabaseRepoMock databaseRepo = new DatabaseRepoMock();
    databaseRepo.when(databaseRepo.method.updateSObjects()).thenReturnVoid();
    databaseRepo.when(databaseRepo.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ gradeOne, kindergarten });
    RecordingEnqueuer enqueuer = new RecordingEnqueuer();

    new WaitlistRecalculationEventHandler(databaseRepo, enqueuer)
      .onAfterInsert(
        new List<SObject>{
          flagged(gradeOne.Id),
          new Waitlist_Recalculation_Event__e(Lottery_Capacity_Id__c = unflaggedA),
          flagged(kindergarten.Id),
          new Waitlist_Recalculation_Event__e(Lottery_Capacity_Id__c = unflaggedB)
        }
      );

    Assert.areEqual(2, enqueuer.jobs.size(), 'Unflagged and flagged events should get a job each');
    WaitlistRecalcQueueable single;
    WaitlistRecalcQueueable chain;
    for (WaitlistRecalcQueueable job : enqueuer.jobs) {
      if (job.capacityIds.contains(unflaggedA)) {
        single = job;
      } else {
        chain = job;
      }
    }
    Assert.areEqual(
      new Set<Id>{ unflaggedA, unflaggedB },
      single.capacityIds,
      'The unflagged capacities should share one job'
    );
    Assert.isTrue(single.remainingGrades.isEmpty(), 'The unflagged job should chain nothing');
    Assert.areEqual(
      new Set<Id>{ kindergarten.Id },
      chain.capacityIds,
      'The chain should start at K'
    );
    Assert.areEqual(
      new List<Set<Id>>{ new Set<Id>{ gradeOne.Id } },
      chain.remainingGrades,
      'The chain should carry grade 1'
    );
  }

  private static Lottery_Capacity__c capacity(String grade) {
    return new Lottery_Capacity__c(
      Id = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType),
      Grade__c = grade
    );
  }

  private static Waitlist_Recalculation_Event__e flagged(Id capacityId) {
    return new Waitlist_Recalculation_Event__e(
      Lottery_Capacity_Id__c = capacityId,
      Process_By_Grade__c = true
    );
  }

  private class RecordingEnqueuer implements QueueableEnqueuer {
    private final List<WaitlistRecalcQueueable> jobs = new List<WaitlistRecalcQueueable>();

    public void enqueue(Queueable job) {
      jobs.add((WaitlistRecalcQueueable) job);
    }

    public void attachFinalizer(Finalizer finalizer) {
    }
  }
}