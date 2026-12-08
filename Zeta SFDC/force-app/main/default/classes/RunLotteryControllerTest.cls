/**
 * Tests for {@link RunLotteryController}.
 */
@IsTest(IsParallel=true)
private class RunLotteryControllerTest {
  private static final LotteryOrchestrationServiceMock ORCHESTRATION_MOCK;
  private static final LotteryAuditLogServiceMock AUDIT_LOG_MOCK;
  private static final DatabaseRepoMock DB_MOCK;
  private static final LotteryLockServiceMock LOCK_MOCK;
  private static final CharterRollupServiceMock CHARTER_ROLLUP_MOCK;
  private static final StaffPriorityCapServiceMock STAFF_PRIORITY_CAP_MOCK;

  static {
    ORCHESTRATION_MOCK = new LotteryOrchestrationServiceMock();
    AUDIT_LOG_MOCK = new LotteryAuditLogServiceMock();
    DB_MOCK = new DatabaseRepoMock();
    LOCK_MOCK = new LotteryLockServiceMock();
    CHARTER_ROLLUP_MOCK = new CharterRollupServiceMock();
    STAFF_PRIORITY_CAP_MOCK = new StaffPriorityCapServiceMock();

    RunLotteryController.orchestrationService = ORCHESTRATION_MOCK;
    RunLotteryController.auditLogService = AUDIT_LOG_MOCK;
    RunLotteryController.databaseRepo = DB_MOCK;
    RunLotteryController.lockService = LOCK_MOCK;
    RunLotteryController.charterRollupService = CHARTER_ROLLUP_MOCK;
    RunLotteryController.staffPriorityCapService = STAFF_PRIORITY_CAP_MOCK;
  }

  @IsTest
  private static void runLottery_withValidInput_returnsSuccessfulResponse() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);

    LotteryRunResult lotteryResult = new LotteryRunResult();
    lotteryResult.totalEligible = 10;
    lotteryResult.preOffersAssigned = 5;
    lotteryResult.offersRescinded = 1;
    lotteryResult.waitlisted = 4;
    lotteryResult.isSuccess = true;

    List<AcademicInterest> offeredRecords = new List<AcademicInterest>{
      new AcademicInterest(
        Id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
        Status = LotteryConstants.STATUS_PRE_OFFER,
        Current_Priority_Group__c = 1,
        Randomized_Sort_Key__c = 12345
      )
    };

    Lottery_Run_Log__c runLog = (Lottery_Run_Log__c) ReadOnlySObject.create(
      new Lottery_Run_Log__c(Id = runLogId),
      new Map<String, Object>{ 'Name' => 'LR-001' }
    );

    // First query: idempotency check returns no already-run capacities
    // Second query: returns processed records
    // Third query: returns run log
    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>())
      .thenReturn(offeredRecords)
      .thenReturn(new List<Lottery_Run_Log__c>{ runLog });
    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.createLotteryRunLog()).thenReturn(runLogId);
    ORCHESTRATION_MOCK.when(ORCHESTRATION_MOCK.method.runLottery()).thenReturn(lotteryResult);
    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.createLotteryRunResults()).thenReturn(1);
    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.linkCapacitiesToRun()).thenReturnVoid();

    RunLotteryController.LotteryRunResponse response = RunLotteryController.runLottery(
      new List<Id>{ capacityId },
      timelineId,
      null,
      null
    );

    Assert.areEqual(runLogId, response.runLogId, 'Run log ID should match');
    Assert.areEqual(10, response.totalEligible, 'Total eligible should match');
    Assert.areEqual(5, response.preOffersAssigned, 'Pre-offers assigned should match');
    Assert.areEqual(1, response.offersRescinded, 'Offers rescinded should match');
    Assert.areEqual(4, response.waitlisted, 'Waitlisted should match');
    Assert.areEqual(1, response.results.size(), 'Should have 1 result row');
    AUDIT_LOG_MOCK.verify(AUDIT_LOG_MOCK.method.createLotteryRunLog());
    ORCHESTRATION_MOCK.verify(ORCHESTRATION_MOCK.method.runLottery());
    AUDIT_LOG_MOCK.verify(AUDIT_LOG_MOCK.method.createLotteryRunResults());
    AUDIT_LOG_MOCK.verify(AUDIT_LOG_MOCK.method.linkCapacitiesToRun());
  }

  @IsTest
  private static void getUnrunCapacities_withValidInput_returnsCapacities() {
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    Lottery_Capacity__c capacity = (Lottery_Capacity__c) ReadOnlySObject.create(
      new Lottery_Capacity__c(
        Id = capacityId,
        Name = 'Grade K',
        Grade__c = 'K',
        Total_Available_Seats__c = 30
      ),
      new Map<String, Object>{ 'Remaining_Available_Seats__c' => 25 }
    );

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ capacity });

    List<Lottery_Capacity__c> results = RunLotteryController.getUnrunCapacities(timelineId);

    Assert.areEqual(1, results.size(), 'Should return 1 capacity');
    Assert.areEqual(capacityId, results[0].Id, 'ID should match');
    Assert.areEqual('Grade K', results[0].Name, 'Name should match');
    Assert.areEqual('K', results[0].Grade__c, 'Grade should match');
    Assert.areEqual(30, results[0].Total_Available_Seats__c, 'Total seats should match');
    Assert.areEqual(25, results[0].Remaining_Available_Seats__c, 'Available seats should match');
    DB_MOCK.verify(DB_MOCK.method.queryWithBinds());
  }

  @IsTest
  private static void publishLotteryRun_withValidInput_callsService() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.publishLotteryRun()).thenReturnVoid();

    RunLotteryController.publishLotteryRun(runLogId);

    AUDIT_LOG_MOCK.verify(AUDIT_LOG_MOCK.method.publishLotteryRun());
  }

  @IsTest
  private static void publishLotteryRun_refused_surfacesMessage() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String message = 'Cannot publish yet. The waitlist refill is still running for Grade K.';
    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.publishLotteryRun())
      .thenThrow(new RunLotteryException(message));

    try {
      RunLotteryController.publishLotteryRun(runLogId);
      Assert.fail('Expected RunLotteryException');
    } catch (RunLotteryException e) {
      Assert.areEqual(message, e.getMessage(), 'Service message should reach the caller');
    }
  }

  @IsTest
  private static void getUnrunCapacities_withNullTimelineId_returnsEmptyList() {
    List<Lottery_Capacity__c> results = RunLotteryController.getUnrunCapacities(null);

    Assert.isNotNull(results, 'Should return non-null list');
    Assert.isTrue(results.isEmpty(), 'Should return empty list for null timeline ID');
  }

  @IsTest
  private static void runLottery_withNullCapacityIds_throwsException() {
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'At least one capacity must be selected'
    );

    try {
      RunLotteryController.runLottery(null, timelineId, null, null);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void runLottery_withEmptyCapacityIds_throwsException() {
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'At least one capacity must be selected'
    );

    try {
      RunLotteryController.runLottery(new List<Id>(), timelineId, null, null);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void runLottery_withNullTimelineId_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Application Timeline ID is required'
    );

    try {
      RunLotteryController.runLottery(new List<Id>{ capacityId }, null, null, null);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void publishLotteryRun_withNullRunLogId_throwsException() {
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Run Log ID is required'
    );

    try {
      RunLotteryController.publishLotteryRun(null);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void runLottery_withAlreadyRunCapacities_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);

    Lottery_Capacity__c alreadyRunCapacity = new Lottery_Capacity__c(
      Id = capacityId,
      Name = 'Grade K',
      Lottery_Run_Log__c = runLogId
    );

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ alreadyRunCapacity });

    try {
      RunLotteryController.runLottery(new List<Id>{ capacityId }, timelineId, null, null);
      Assert.fail('Expected RunLotteryException');
    } catch (RunLotteryException e) {
      Assert.isTrue(
        e.getMessage().contains('already been run'),
        'Error should mention already run: ' + e.getMessage()
      );
      Assert.isTrue(
        e.getMessage().contains('Grade K'),
        'Error should include capacity name: ' + e.getMessage()
      );
    }
  }

  @IsTest
  private static void lotteryRunResponse_hasDefaultValues() {
    RunLotteryController.LotteryRunResponse response = new RunLotteryController.LotteryRunResponse();

    Assert.areEqual(0, response.totalEligible, 'Default totalEligible should be 0');
    Assert.areEqual(0, response.preOffersAssigned, 'Default preOffersAssigned should be 0');
    Assert.areEqual(0, response.offersRescinded, 'Default offersRescinded should be 0');
    Assert.areEqual(0, response.waitlisted, 'Default waitlisted should be 0');
    Assert.isNotNull(response.results, 'Results list should not be null');
    Assert.isTrue(response.results.isEmpty(), 'Results list should be empty');
  }

  @IsTest
  private static void resultRow_canBePopulated() {
    RunLotteryController.ResultRow row = new RunLotteryController.ResultRow();
    row.id = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);
    row.applicationName = 'Test Application';
    row.lotteryNumber = 1;
    row.priorityGroup = 2;
    row.randomizedKey = 12345;

    Assert.isNotNull(row.id, 'ID should be set');
    Assert.areEqual('Test Application', row.applicationName, 'Application name should match');
    Assert.areEqual(1, row.lotteryNumber, 'Lottery number should match');
    Assert.areEqual(2, row.priorityGroup, 'Priority group should match');
    Assert.areEqual(12345, row.randomizedKey, 'Randomized key should match');
  }

  @IsTest
  private static void rollbackLotteryRun_withValidInput_returnsSuccessfulResponse() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);

    LotteryRollbackResult rollbackResult = new LotteryRollbackResult();
    rollbackResult.capacitiesUnlinked = 2;
    rollbackResult.academicInterestsReset = 10;
    rollbackResult.waitlistHistoryDeleted = 3;
    rollbackResult.runResultsDeleted = 5;

    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.rollbackLotteryRun()).thenReturn(rollbackResult);

    RunLotteryController.LotteryRollbackResponse response = RunLotteryController.rollbackLotteryRun(
      runLogId
    );

    Assert.isTrue(response.success, 'Response should be successful');
    Assert.areEqual(
      'Lottery run rolled back successfully',
      response.message,
      'Message should match'
    );
    Assert.areEqual(20, response.recordsReset, 'Records reset should be sum of all counts');
    AUDIT_LOG_MOCK.verify(AUDIT_LOG_MOCK.method.rollbackLotteryRun());
  }

  @IsTest
  private static void rollbackLotteryRun_withNullRunLogId_throwsException() {
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Run Log ID is required'
    );

    try {
      RunLotteryController.rollbackLotteryRun(null);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void rollbackLotteryRun_withPublishedRun_returnsFailure() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);

    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.rollbackLotteryRun())
      .thenThrow(new IllegalArgumentException('Cannot rollback a published lottery run'));

    RunLotteryController.LotteryRollbackResponse response = RunLotteryController.rollbackLotteryRun(
      runLogId
    );

    Assert.isFalse(response.success, 'Response should not be successful');
    Assert.areEqual(
      'Cannot rollback a published lottery run',
      response.message,
      'Message should indicate published status'
    );
    Assert.areEqual(0, response.recordsReset, 'Records reset should be 0');
  }

  @IsTest
  private static void lotteryRollbackResponse_hasDefaultValues() {
    RunLotteryController.LotteryRollbackResponse response = new RunLotteryController.LotteryRollbackResponse();

    Assert.isNull(response.success, 'Default success should be null');
    Assert.isNull(response.message, 'Default message should be null');
    Assert.isNull(response.recordsReset, 'Default recordsReset should be null');
  }

  @IsTest
  private static void getCapacityStats_withNoApplications_returnsRowForEachCapacity() {
    Id capacityId1 = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id capacityId2 = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    Lottery_Capacity__c cap1 = (Lottery_Capacity__c) ReadOnlySObject.create(
      new Lottery_Capacity__c(Id = capacityId1, Grade__c = 'K', Total_Available_Seats__c = 30),
      new Map<String, Object>{}
    );
    Lottery_Capacity__c cap2 = (Lottery_Capacity__c) ReadOnlySObject.create(
      new Lottery_Capacity__c(Id = capacityId2, Grade__c = '1', Total_Available_Seats__c = 25),
      new Map<String, Object>{}
    );

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ cap1, cap2 })
      .thenReturn(new List<AggregateResult>());

    List<RunLotteryController.CapacityStats> results = RunLotteryController.getCapacityStats(
      new List<Id>{ capacityId1, capacityId2 },
      null,
      null
    );

    Assert.areEqual(2, results.size(), 'Every selected capacity should have a row');
    for (RunLotteryController.CapacityStats stats : results) {
      Assert.areEqual(0, stats.applicationCount, 'Missing count should be 0');
    }
    DB_MOCK.verify(DB_MOCK.method.queryWithBinds(), 2);
  }

  @IsTest
  private static void getCapacityStats_withNullCapacityIds_returnsEmptyList() {
    List<RunLotteryController.CapacityStats> results = RunLotteryController.getCapacityStats(
      null,
      null,
      null
    );

    Assert.isNotNull(results, 'Should return non-null list');
    Assert.isTrue(results.isEmpty(), 'Should return empty list for null capacity IDs');
  }

  @IsTest
  private static void getCapacityStats_withEmptyCapacityIds_returnsEmptyList() {
    List<RunLotteryController.CapacityStats> results = RunLotteryController.getCapacityStats(
      new List<Id>(),
      null,
      null
    );

    Assert.isNotNull(results, 'Should return non-null list');
    Assert.isTrue(results.isEmpty(), 'Should return empty list for empty capacity IDs');
  }

  @IsTest
  private static void getCapacityStats_withDateFilters_passesFiltersToQuery() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    Lottery_Capacity__c cap = (Lottery_Capacity__c) ReadOnlySObject.create(
      new Lottery_Capacity__c(Id = capacityId, Grade__c = 'K', Total_Available_Seats__c = 30),
      new Map<String, Object>{}
    );

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Capacity__c>{ cap })
      .thenReturn(new List<AggregateResult>());

    Date startDate = Date.newInstance(2024, 1, 1);
    Date endDate = Date.newInstance(2024, 12, 31);

    List<RunLotteryController.CapacityStats> results = RunLotteryController.getCapacityStats(
      new List<Id>{ capacityId },
      startDate,
      endDate
    );

    Assert.areEqual(1, results.size(), 'Capacity with no applications should still have a row');
    Assert.areEqual(capacityId, results[0].capacityId, 'Row should be for the selected capacity');
    Assert.areEqual(
      30,
      results[0].availableSeats,
      'Seats should come from Total_Available_Seats__c'
    );
    Assert.areEqual(0, results[0].applicationCount, 'Missing count should be 0');
    // Verify both queries were called (capacity query + aggregate query with date filters)
    DB_MOCK.verify(DB_MOCK.method.queryWithBinds(), 2);
  }

  @IsTest
  private static void buildCapacityStats_withSomeCounts_returnsRowForEachCapacity() {
    List<Integer> seats = new List<Integer>{ 5, 5, 4, 4, 4, 3, 3, 3, 2, 2, 2, 2, 1, 1, 1, null };
    List<Integer> counts = new List<Integer>{ 4, 3, 2, 2, 1, 1, 1, 1, 1, 1 };
    List<Lottery_Capacity__c> capacities = new List<Lottery_Capacity__c>();
    Map<Id, Integer> countByCapacity = new Map<Id, Integer>();
    for (Integer i = 0; i < seats.size(); i++) {
      Lottery_Capacity__c cap = new Lottery_Capacity__c(
        Id = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType),
        Grade__c = String.valueOf(i + 1),
        Total_Available_Seats__c = seats[i]
      );
      capacities.add(cap);
      if (i < counts.size()) {
        countByCapacity.put(cap.Id, counts[i]);
      }
    }

    List<RunLotteryController.CapacityStats> results = RunLotteryController.buildCapacityStats(
      capacities,
      countByCapacity
    );

    Assert.areEqual(16, results.size(), 'Every capacity should have a row');
    Integer zeroRows = 0;
    Integer totalSeats = 0;
    Integer totalApplications = 0;
    for (RunLotteryController.CapacityStats stats : results) {
      Integer expectedCount = countByCapacity.containsKey(stats.capacityId)
        ? countByCapacity.get(stats.capacityId)
        : 0;
      Assert.areEqual(expectedCount, stats.applicationCount, 'Count should be on its own row');
      if (stats.applicationCount == 0) {
        zeroRows++;
      }
      if (stats.capacityId == capacities[15].Id) {
        Assert.areEqual(0, stats.availableSeats, 'Blank seats should show as 0');
      }
      totalSeats += stats.availableSeats;
      totalApplications += stats.applicationCount;
    }
    Assert.areEqual(6, zeroRows, 'Capacities without a count should show 0');
    Assert.areEqual(42, totalSeats, 'Seats should sum to the header total');
    Assert.areEqual(17, totalApplications, 'Applications should sum to the counted total');
  }

  @IsTest
  private static void capacityStats_canBePopulated() {
    RunLotteryController.CapacityStats stats = new RunLotteryController.CapacityStats();
    stats.capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    stats.schoolName = 'Test School';
    stats.grade = 'K';
    stats.availableSeats = 30;
    stats.applicationCount = 15;

    Assert.isNotNull(stats.capacityId, 'Capacity ID should be set');
    Assert.areEqual('Test School', stats.schoolName, 'School name should match');
    Assert.areEqual('K', stats.grade, 'Grade should match');
    Assert.areEqual(30, stats.availableSeats, 'Available seats should match');
    Assert.areEqual(15, stats.applicationCount, 'Application count should match');
  }

  @IsTest
  private static void initializeLottery_withValidInput_returnsSuccessfulResult() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    Lottery_Run_Log__c runLog = (Lottery_Run_Log__c) ReadOnlySObject.create(
      new Lottery_Run_Log__c(Id = runLogId),
      new Map<String, Object>{ 'Name' => 'LR-001' }
    );

    CHARTER_ROLLUP_MOCK.when(CHARTER_ROLLUP_MOCK.method.recalculate()).thenReturnVoid();
    STAFF_PRIORITY_CAP_MOCK.when(STAFF_PRIORITY_CAP_MOCK.method.getCharterStats())
      .thenReturn(new List<StaffPriorityCapCharterStats>());
    LOCK_MOCK.when(LOCK_MOCK.method.acquireLock()).thenReturn(testJobId);
    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.createLotteryRunLog()).thenReturn(runLogId);
    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.linkCapacitiesToRun()).thenReturnVoid();
    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Account>{ new Account(Id = SObjectIds.generateFakeId(Schema.Account.SObjectType)) }
      )
      .thenReturn(new List<Lottery_Run_Log__c>{ runLog });

    InitializeLotteryResult result = RunLotteryController.initializeLottery(
      new List<Id>{ capacityId },
      timelineId
    );

    Assert.isTrue(result.isSuccess, 'Result should be successful');
    Assert.areEqual(testJobId, result.jobId, 'Job ID should match');
    Assert.areEqual(runLogId, result.runLogId, 'Run log ID should match');
    Assert.areEqual('LR-001', result.runLogName, 'Run log name should match');
    Assert.isNull(result.errorMessage, 'Error message should be null');
    LOCK_MOCK.verify(LOCK_MOCK.method.acquireLock());
    AUDIT_LOG_MOCK.verify(AUDIT_LOG_MOCK.method.createLotteryRunLog());
    AUDIT_LOG_MOCK.verify(AUDIT_LOG_MOCK.method.linkCapacitiesToRun());
  }

  @IsTest
  private static void initializeLottery_withNullCapacityIds_throwsException() {
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'At least one capacity must be selected'
    );

    try {
      RunLotteryController.initializeLottery(null, timelineId);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void initializeLottery_withEmptyCapacityIds_throwsException() {
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'At least one capacity must be selected'
    );

    try {
      RunLotteryController.initializeLottery(new List<Id>(), timelineId);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void initializeLottery_withNullTimelineId_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Application Timeline ID is required'
    );

    try {
      RunLotteryController.initializeLottery(new List<Id>{ capacityId }, null);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void initializeLottery_withLockFailure_returnsError() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);

    DB_MOCK.when(DB_MOCK.method.queryWithBinds()).thenReturn(new List<Account>());
    STAFF_PRIORITY_CAP_MOCK.when(STAFF_PRIORITY_CAP_MOCK.method.getCharterStats())
      .thenReturn(new List<StaffPriorityCapCharterStats>());
    LOCK_MOCK.when(LOCK_MOCK.method.acquireLock())
      .thenThrow(new LotteryLockException('Capacity already locked by another job'));

    InitializeLotteryResult result = RunLotteryController.initializeLottery(
      new List<Id>{ capacityId },
      timelineId
    );

    Assert.isFalse(result.isSuccess, 'Result should not be successful');
    Assert.isTrue(
      result.errorMessage.contains('Lock acquisition failed'),
      'Error should mention lock failure: ' + result.errorMessage
    );
    Assert.isNull(result.jobId, 'Job ID should be null on failure');
    Assert.isNull(result.runLogId, 'Run log ID should be null on failure');
  }

  @IsTest
  private static void initializeLottery_withGeneralException_returnsError() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);

    DB_MOCK.when(DB_MOCK.method.queryWithBinds()).thenReturn(new List<Account>());
    STAFF_PRIORITY_CAP_MOCK.when(STAFF_PRIORITY_CAP_MOCK.method.getCharterStats())
      .thenReturn(new List<StaffPriorityCapCharterStats>());
    LOCK_MOCK.when(LOCK_MOCK.method.acquireLock()).thenReturn('test-job-123');
    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.createLotteryRunLog())
      .thenThrow(new DmlException('Database error'));

    InitializeLotteryResult result = RunLotteryController.initializeLottery(
      new List<Id>{ capacityId },
      timelineId
    );

    Assert.isFalse(result.isSuccess, 'Result should not be successful');
    Assert.isTrue(
      result.errorMessage.contains('Initialization failed'),
      'Error should mention initialization failure: ' + result.errorMessage
    );
  }

  @IsTest
  private static void initializeLottery_recalculatesCharterRollup() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    Id charterId1 = SObjectIds.generateFakeId(Schema.Account.SObjectType);
    Id charterId2 = SObjectIds.generateFakeId(Schema.Account.SObjectType);

    Lottery_Run_Log__c runLog = (Lottery_Run_Log__c) ReadOnlySObject.create(
      new Lottery_Run_Log__c(Id = runLogId),
      new Map<String, Object>{ 'Name' => 'LR-001' }
    );

    CHARTER_ROLLUP_MOCK.when(CHARTER_ROLLUP_MOCK.method.recalculate()).thenReturnVoid();
    STAFF_PRIORITY_CAP_MOCK.when(STAFF_PRIORITY_CAP_MOCK.method.getCharterStats())
      .thenReturn(new List<StaffPriorityCapCharterStats>());
    LOCK_MOCK.when(LOCK_MOCK.method.acquireLock()).thenReturn('test-job-123');
    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.createLotteryRunLog()).thenReturn(runLogId);
    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.linkCapacitiesToRun()).thenReturnVoid();
    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Account>{ new Account(Id = charterId1), new Account(Id = charterId2) })
      .thenReturn(new List<Lottery_Run_Log__c>{ runLog });

    InitializeLotteryResult result = RunLotteryController.initializeLottery(
      new List<Id>{ capacityId },
      timelineId
    );

    Assert.isTrue(result.isSuccess, 'Result should be successful');
    CHARTER_ROLLUP_MOCK.verify(CHARTER_ROLLUP_MOCK.method.recalculate(), 1);
    Set<Id> capturedIds = (Set<Id>) CHARTER_ROLLUP_MOCK.getCalls(
        CHARTER_ROLLUP_MOCK.method.recalculate()
      )[0]
      .get('charterAccountIds');
    Assert.areEqual(2, capturedIds.size(), 'Should pass both Charter IDs');
    Assert.isTrue(capturedIds.contains(charterId1), 'Should include the first Charter');
    Assert.isTrue(capturedIds.contains(charterId2), 'Should include the second Charter');
    LOCK_MOCK.verify(LOCK_MOCK.method.acquireLock());
  }

  @IsTest
  private static void initializeLottery_withCharterRollupFailure_returnsErrorWithoutLock() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);

    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Account>{ new Account(Id = SObjectIds.generateFakeId(Schema.Account.SObjectType)) }
      );
    CHARTER_ROLLUP_MOCK.when(CHARTER_ROLLUP_MOCK.method.recalculate())
      .thenThrow(new DmlException('Rollup failed'));
    LOCK_MOCK.when(LOCK_MOCK.method.acquireLock()).thenReturn('test-job-123');
    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.createLotteryRunLog())
      .thenReturn(SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType));

    InitializeLotteryResult result = RunLotteryController.initializeLottery(
      new List<Id>{ capacityId },
      timelineId
    );

    Assert.isFalse(result.isSuccess, 'Result should not be successful');
    Assert.isTrue(
      result.errorMessage.startsWith('Initialization failed: '),
      'Error should mention initialization failure: ' + result.errorMessage
    );
    Assert.isTrue(
      result.errorMessage.contains('Rollup failed'),
      'Error should carry the rollup failure: ' + result.errorMessage
    );
    CHARTER_ROLLUP_MOCK.verify(CHARTER_ROLLUP_MOCK.method.recalculate(), 1);
    LOCK_MOCK.never(LOCK_MOCK.method.acquireLock());
    AUDIT_LOG_MOCK.never(AUDIT_LOG_MOCK.method.createLotteryRunLog());
  }

  @IsTest
  private static void initializeLottery_withNoCharters_skipsRecalculate() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);

    Lottery_Run_Log__c runLog = (Lottery_Run_Log__c) ReadOnlySObject.create(
      new Lottery_Run_Log__c(Id = runLogId),
      new Map<String, Object>{ 'Name' => 'LR-001' }
    );

    STAFF_PRIORITY_CAP_MOCK.when(STAFF_PRIORITY_CAP_MOCK.method.getCharterStats())
      .thenReturn(new List<StaffPriorityCapCharterStats>());
    LOCK_MOCK.when(LOCK_MOCK.method.acquireLock()).thenReturn('test-job-123');
    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.createLotteryRunLog()).thenReturn(runLogId);
    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.linkCapacitiesToRun()).thenReturnVoid();
    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Account>())
      .thenReturn(new List<Lottery_Run_Log__c>{ runLog });

    InitializeLotteryResult result = RunLotteryController.initializeLottery(
      new List<Id>{ capacityId },
      timelineId
    );

    Assert.isTrue(result.isSuccess, 'Result should be successful');
    CHARTER_ROLLUP_MOCK.never(CHARTER_ROLLUP_MOCK.method.recalculate());
  }

  @IsTest
  private static void initializeLottery_withBlockedCharter_returnsFailureWithoutLocking() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id timelineId = SObjectIds.generateFakeId(Schema.ApplicationTimeline.SObjectType);

    StaffPriorityCapCharterStats blockedStats = new StaffPriorityCapCharterStats();
    blockedStats.status = StaffPriorityCapCharterStats.STATUS_BLOCKED;
    blockedStats.message = 'Inwood 1 Kindergarten: Total Available Seats for School Year is blank or zero.';

    DB_MOCK.when(DB_MOCK.method.queryWithBinds()).thenReturn(new List<Account>());
    STAFF_PRIORITY_CAP_MOCK.when(STAFF_PRIORITY_CAP_MOCK.method.getCharterStats())
      .thenReturn(new List<StaffPriorityCapCharterStats>{ blockedStats });

    InitializeLotteryResult result = RunLotteryController.initializeLottery(
      new List<Id>{ capacityId },
      timelineId
    );

    Assert.isFalse(result.isSuccess, 'Should fail when a Charter is Blocked');
    Assert.areEqual(
      blockedStats.message,
      result.errorMessage,
      'Error message should be the Blocked Charter message'
    );
    LOCK_MOCK.never(LOCK_MOCK.method.acquireLock());
    AUDIT_LOG_MOCK.never(AUDIT_LOG_MOCK.method.createLotteryRunLog());
  }

  @IsTest
  private static void getStaffPriorityStats_delegatesToService() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    StaffPriorityCapCharterStats stats = new StaffPriorityCapCharterStats();
    stats.status = StaffPriorityCapCharterStats.STATUS_OVER;

    STAFF_PRIORITY_CAP_MOCK.when(STAFF_PRIORITY_CAP_MOCK.method.getCharterStats())
      .thenReturn(new List<StaffPriorityCapCharterStats>{ stats });

    List<StaffPriorityCapCharterStats> result = RunLotteryController.getStaffPriorityStats(
      new List<Id>{ capacityId },
      null,
      null
    );

    Assert.areEqual(1, result.size(), 'Should return the service result');
    STAFF_PRIORITY_CAP_MOCK.verify(STAFF_PRIORITY_CAP_MOCK.method.getCharterStats(), 1);
  }

  @IsTest
  private static void removeStaffPriority_verifiesLockAndAppendsSummary() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id charterId = SObjectIds.generateFakeId(Schema.Account.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    StaffPriorityCapCharterStats preRemovalStats = new StaffPriorityCapCharterStats();
    preRemovalStats.charterId = charterId;
    preRemovalStats.charterName = 'Charter A';
    preRemovalStats.staffApplicantCount = 20;
    preRemovalStats.seats = 100;
    preRemovalStats.maxAllowed = 15;
    preRemovalStats.status = StaffPriorityCapCharterStats.STATUS_OVER;

    StaffPriorityCapRemovalResult removalResult = new StaffPriorityCapRemovalResult();
    removalResult.removedCount = 3;
    removalResult.residual = 2;

    Lottery_Run_Log__c runLog = new Lottery_Run_Log__c(
      Id = runLogId,
      Staff_Priority_Summary__c = null
    );

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock()).thenReturnVoid();
    STAFF_PRIORITY_CAP_MOCK.when(STAFF_PRIORITY_CAP_MOCK.method.getCharterStats())
      .thenReturn(new List<StaffPriorityCapCharterStats>{ preRemovalStats });
    STAFF_PRIORITY_CAP_MOCK.when(STAFF_PRIORITY_CAP_MOCK.method.removeForCharter())
      .thenReturn(removalResult);
    DB_MOCK.when(DB_MOCK.method.queryWithBinds())
      .thenReturn(new List<Lottery_Run_Log__c>{ runLog });
    DB_MOCK.when(DB_MOCK.method.updateSObjects()).thenReturnVoid();

    StaffPriorityCapRemovalResult result = RunLotteryController.removeStaffPriority(
      charterId,
      new List<Id>{ capacityId },
      runLogId,
      testJobId,
      null,
      null
    );

    Assert.areEqual(3, result.removedCount, 'Should return the service result');
    LOCK_MOCK.verify(LOCK_MOCK.method.verifyLock(), 1);
    List<Map<String, Object>> updateCalls = DB_MOCK.getCalls(DB_MOCK.method.updateSObjects());
    Assert.areEqual(1, updateCalls.size(), 'Should write the run log summary once');
    List<SObject> updatedRecords = (List<SObject>) updateCalls[0].get('sobjects');
    Lottery_Run_Log__c updatedRunLog = (Lottery_Run_Log__c) updatedRecords[0];
    String summary = updatedRunLog.Staff_Priority_Summary__c;
    Assert.isTrue(summary.contains('Charter A'), 'Summary should record the Charter name');
    Assert.isTrue(
      summary.contains('staff 20'),
      'Summary should record the pre-removal staff count'
    );
    Assert.isTrue(summary.contains('seats 100'), 'Summary should record the seats');
    Assert.isTrue(summary.contains('max allowed 15'), 'Summary should record max allowed');
    Assert.isTrue(summary.contains('removed 3'), 'Summary should record the removed count');
    Assert.isTrue(summary.contains('residual 2'), 'Summary should record the residual');
  }

  @IsTest
  private static void removeStaffPriority_withFailingLock_doesNotCallService() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id charterId = SObjectIds.generateFakeId(Schema.Account.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock())
      .thenThrow(new LotteryLockException('Lock expired'));

    AssertThrows.Throwing throwing = AssertThrows.with(LotteryLockException.class, 'Lock expired');
    try {
      RunLotteryController.removeStaffPriority(
        charterId,
        new List<Id>{ capacityId },
        runLogId,
        'test-job-123',
        null,
        null
      );
    } catch (Exception e) {
      throwing.threw(e);
    }
    throwing.assertHasThrown();

    STAFF_PRIORITY_CAP_MOCK.never(STAFF_PRIORITY_CAP_MOCK.method.removeForCharter());
  }

  @IsTest
  private static void randomizeApplications_withValidInput_returnsCount() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock()).thenReturnVoid();
    ORCHESTRATION_MOCK.when(ORCHESTRATION_MOCK.method.randomizeApplications()).thenReturn(25);

    Integer count = RunLotteryController.randomizeApplications(
      new List<Id>{ capacityId },
      runLogId,
      testJobId,
      null,
      null
    );

    Assert.areEqual(25, count, 'Should return count from orchestration service');
    LOCK_MOCK.verify(LOCK_MOCK.method.verifyLock());
    ORCHESTRATION_MOCK.verify(ORCHESTRATION_MOCK.method.randomizeApplications());
  }

  @IsTest
  private static void randomizeApplications_withNullCapacityIds_throwsException() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'At least one capacity must be selected'
    );

    try {
      RunLotteryController.randomizeApplications(null, runLogId, 'job-123', null, null);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void randomizeApplications_withNullJobId_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Job ID is required'
    );

    try {
      RunLotteryController.randomizeApplications(
        new List<Id>{ capacityId },
        runLogId,
        null,
        null,
        null
      );
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void randomizeApplications_withLockFailure_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock())
      .thenThrow(new LotteryLockException('Lock verification failed'));

    try {
      RunLotteryController.randomizeApplications(
        new List<Id>{ capacityId },
        runLogId,
        testJobId,
        null,
        null
      );
      Assert.fail('Expected LotteryLockException');
    } catch (LotteryLockException e) {
      Assert.isTrue(
        e.getMessage().contains('Lock verification failed'),
        'Error should mention lock failure: ' + e.getMessage()
      );
    }
  }

  @IsTest
  private static void assignPreOffers_withValidInput_returnsResult() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    AssignPreOffersResult expectedResult = new AssignPreOffersResult();
    expectedResult.preOfferCount = 15;
    expectedResult.isSuccess = true;

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock()).thenReturnVoid();
    ORCHESTRATION_MOCK.when(ORCHESTRATION_MOCK.method.assignPreOffers()).thenReturn(expectedResult);

    AssignPreOffersResult result = RunLotteryController.assignPreOffers(
      new List<Id>{ capacityId },
      runLogId,
      testJobId,
      null,
      null
    );

    Assert.areEqual(15, result.preOfferCount, 'Pre-offer count should match');
    Assert.isTrue(result.isSuccess, 'Result should be successful');
    LOCK_MOCK.verify(LOCK_MOCK.method.verifyLock());
    ORCHESTRATION_MOCK.verify(ORCHESTRATION_MOCK.method.assignPreOffers());
  }

  @IsTest
  private static void assignPreOffers_withNullCapacityIds_throwsException() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'At least one capacity must be selected'
    );

    try {
      RunLotteryController.assignPreOffers(null, runLogId, 'job-123', null, null);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void assignPreOffers_withNullJobId_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Job ID is required'
    );

    try {
      RunLotteryController.assignPreOffers(new List<Id>{ capacityId }, runLogId, null, null, null);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void assignPreOffers_withLockFailure_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock())
      .thenThrow(new LotteryLockException('Lock verification failed'));

    try {
      RunLotteryController.assignPreOffers(
        new List<Id>{ capacityId },
        runLogId,
        testJobId,
        null,
        null
      );
      Assert.fail('Expected LotteryLockException');
    } catch (LotteryLockException e) {
      Assert.isTrue(
        e.getMessage().contains('Lock verification failed'),
        'Error should mention lock failure: ' + e.getMessage()
      );
    }
  }

  @IsTest
  private static void optimizeOffers_withValidInput_returnsResult() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    OptimizeOffersResult expectedResult = new OptimizeOffersResult();
    expectedResult.rescindedCount = 5;
    expectedResult.isSuccess = true;

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock()).thenReturnVoid();
    ORCHESTRATION_MOCK.when(ORCHESTRATION_MOCK.method.optimizeOffers()).thenReturn(expectedResult);

    OptimizeOffersResult result = RunLotteryController.optimizeOffers(
      runLogId,
      testJobId,
      new List<Id>{ capacityId }
    );

    Assert.areEqual(5, result.rescindedCount, 'Rescinded count should match');
    Assert.isTrue(result.isSuccess, 'Result should be successful');
    LOCK_MOCK.verify(LOCK_MOCK.method.verifyLock());
    ORCHESTRATION_MOCK.verify(ORCHESTRATION_MOCK.method.optimizeOffers());
  }

  @IsTest
  private static void optimizeOffers_withNullRunLogId_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Run Log ID is required'
    );

    try {
      RunLotteryController.optimizeOffers(null, 'job-123', new List<Id>{ capacityId });
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void optimizeOffers_withNullJobId_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Job ID is required'
    );

    try {
      RunLotteryController.optimizeOffers(runLogId, null, new List<Id>{ capacityId });
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void optimizeOffers_withLockFailure_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock())
      .thenThrow(new LotteryLockException('Lock verification failed'));

    try {
      RunLotteryController.optimizeOffers(runLogId, testJobId, new List<Id>{ capacityId });
      Assert.fail('Expected LotteryLockException');
    } catch (LotteryLockException e) {
      Assert.isTrue(
        e.getMessage().contains('Lock verification failed'),
        'Error should mention lock failure: ' + e.getMessage()
      );
    }
  }

  @IsTest
  private static void finalizeLottery_withValidInput_returnsResultAndReleasesLock() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    FinalizeResult expectedResult = new FinalizeResult();
    expectedResult.waitlistCount = 10;
    expectedResult.eventsPublished = 5;
    expectedResult.isSuccess = true;

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock()).thenReturnVoid();
    LOCK_MOCK.when(LOCK_MOCK.method.releaseLock()).thenReturnVoid();
    ORCHESTRATION_MOCK.when(ORCHESTRATION_MOCK.method.finalizeLottery()).thenReturn(expectedResult);

    FinalizeResult result = RunLotteryController.finalizeLottery(
      new List<Id>{ capacityId },
      runLogId,
      testJobId
    );

    Assert.areEqual(10, result.waitlistCount, 'Waitlist count should match');
    Assert.areEqual(5, result.eventsPublished, 'Events published should match');
    Assert.isTrue(result.isSuccess, 'Result should be successful');
    LOCK_MOCK.verify(LOCK_MOCK.method.verifyLock());
    LOCK_MOCK.verify(LOCK_MOCK.method.releaseLock());
    ORCHESTRATION_MOCK.verify(ORCHESTRATION_MOCK.method.finalizeLottery());
  }

  @IsTest
  private static void finalizeLottery_withNullCapacityIds_throwsException() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'At least one capacity must be selected'
    );

    try {
      RunLotteryController.finalizeLottery(null, runLogId, 'job-123');
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void finalizeLottery_withNullJobId_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Job ID is required'
    );

    try {
      RunLotteryController.finalizeLottery(new List<Id>{ capacityId }, runLogId, null);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void finalizeLottery_withLockFailure_returnsError() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock())
      .thenThrow(new LotteryLockException('Lock taken by another job'));

    FinalizeResult result = RunLotteryController.finalizeLottery(
      new List<Id>{ capacityId },
      runLogId,
      testJobId
    );

    Assert.isFalse(result.isSuccess, 'Result should not be successful');
    Assert.isTrue(
      result.errorMessage.contains('Lock verification failed'),
      'Error should mention lock failure: ' + result.errorMessage
    );
  }

  @IsTest
  private static void finalizeLottery_withGeneralException_releasesLockAndReturnsError() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock()).thenReturnVoid();
    LOCK_MOCK.when(LOCK_MOCK.method.releaseLock()).thenReturnVoid();
    ORCHESTRATION_MOCK.when(ORCHESTRATION_MOCK.method.finalizeLottery())
      .thenThrow(new DmlException('Database error'));

    FinalizeResult result = RunLotteryController.finalizeLottery(
      new List<Id>{ capacityId },
      runLogId,
      testJobId
    );

    Assert.isFalse(result.isSuccess, 'Result should not be successful');
    Assert.isTrue(
      result.errorMessage.contains('Finalization failed'),
      'Error should mention finalization failure: ' + result.errorMessage
    );
    LOCK_MOCK.verify(LOCK_MOCK.method.releaseLock());
  }

  @IsTest
  private static void releaseLotteryLock_withValidInput_delegatesToService() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    String testJobId = 'test-job-123';

    LOCK_MOCK.when(LOCK_MOCK.method.releaseLock()).thenReturnVoid();

    RunLotteryController.releaseLotteryLock(new List<Id>{ capacityId }, testJobId);

    LOCK_MOCK.verify(LOCK_MOCK.method.releaseLock());
  }

  @IsTest
  private static void releaseLotteryLock_withNullCapacityIds_returnsWithoutError() {
    RunLotteryController.releaseLotteryLock(null, 'job-123');

    // Should not throw, just return silently
    Assert.isTrue(true, 'Method should complete without error');
  }

  @IsTest
  private static void releaseLotteryLock_withNullJobId_returnsWithoutError() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    RunLotteryController.releaseLotteryLock(new List<Id>{ capacityId }, null);

    // Should not throw, just return silently
    Assert.isTrue(true, 'Method should complete without error');
  }

  // ==================== Batch Controller Method Tests ====================

  @IsTest
  private static void randomizeApplicationsBatch_withValidInput_returnsResult() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    RandomizeBatchResult expectedResult = new RandomizeBatchResult();
    expectedResult.processedCount = 50;
    expectedResult.hasMore = true;
    expectedResult.lastRecordId = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock()).thenReturnVoid();
    ORCHESTRATION_MOCK.when(ORCHESTRATION_MOCK.method.randomizeApplicationsBatch())
      .thenReturn(expectedResult);

    RandomizeBatchResult result = RunLotteryController.randomizeApplicationsBatch(
      new List<Id>{ capacityId },
      runLogId,
      testJobId,
      null,
      null,
      null,
      100
    );

    Assert.areEqual(50, result.processedCount, 'Processed count should match');
    Assert.isTrue(result.hasMore, 'Should indicate more records');
    LOCK_MOCK.verify(LOCK_MOCK.method.verifyLock());
    ORCHESTRATION_MOCK.verify(ORCHESTRATION_MOCK.method.randomizeApplicationsBatch());
  }

  @IsTest
  private static void randomizeApplicationsBatch_withNullCapacityIds_throwsException() {
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'At least one capacity must be selected'
    );

    try {
      RunLotteryController.randomizeApplicationsBatch(null, null, 'job-123', null, null, null, 100);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void randomizeApplicationsBatch_withNullBatchSize_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Batch size must be positive'
    );

    try {
      RunLotteryController.randomizeApplicationsBatch(
        new List<Id>{ capacityId },
        null,
        'job-123',
        null,
        null,
        null,
        null
      );
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void assignPreOffersBatch_withValidInput_returnsResult() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    AssignPreOffersResult expectedResult = new AssignPreOffersResult();
    expectedResult.preOfferCount = 20;
    expectedResult.hasMore = false;
    expectedResult.isSuccess = true;

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock()).thenReturnVoid();
    ORCHESTRATION_MOCK.when(ORCHESTRATION_MOCK.method.assignPreOffersBatch())
      .thenReturn(expectedResult);

    AssignPreOffersResult result = RunLotteryController.assignPreOffersBatch(
      new List<Id>{ capacityId },
      runLogId,
      testJobId,
      null,
      null,
      null,
      100
    );

    Assert.areEqual(20, result.preOfferCount, 'Pre-offer count should match');
    Assert.isFalse(result.hasMore, 'Should not have more records');
    LOCK_MOCK.verify(LOCK_MOCK.method.verifyLock());
    ORCHESTRATION_MOCK.verify(ORCHESTRATION_MOCK.method.assignPreOffersBatch());
  }

  @IsTest
  private static void assignPreOffersBatch_withNullCapacityIds_throwsException() {
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'At least one capacity must be selected'
    );

    try {
      RunLotteryController.assignPreOffersBatch(null, null, 'job-123', null, null, null, 100);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void optimizeOffersBatch_withValidInput_returnsResult() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    OptimizeOffersResult expectedResult = new OptimizeOffersResult();
    expectedResult.rescindedCount = 3;
    expectedResult.hasMore = true;
    expectedResult.isSuccess = true;

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock()).thenReturnVoid();
    ORCHESTRATION_MOCK.when(ORCHESTRATION_MOCK.method.optimizeOffersBatch())
      .thenReturn(expectedResult);

    OptimizeOffersResult result = RunLotteryController.optimizeOffersBatch(
      runLogId,
      testJobId,
      new List<Id>{ capacityId },
      null,
      50
    );

    Assert.areEqual(3, result.rescindedCount, 'Rescinded count should match');
    Assert.isTrue(result.hasMore, 'Should indicate more records');
    LOCK_MOCK.verify(LOCK_MOCK.method.verifyLock());
    ORCHESTRATION_MOCK.verify(ORCHESTRATION_MOCK.method.optimizeOffersBatch());
  }

  @IsTest
  private static void optimizeOffersBatch_withNullRunLogId_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Run Log ID is required'
    );

    try {
      RunLotteryController.optimizeOffersBatch(
        null,
        'job-123',
        new List<Id>{ capacityId },
        null,
        50
      );
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void optimizeOffersBatch_withNullBatchSize_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Batch size must be positive'
    );

    try {
      RunLotteryController.optimizeOffersBatch(
        runLogId,
        'job-123',
        new List<Id>{ capacityId },
        null,
        null
      );
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void finalizeLotteryBatch_withValidInput_returnsResult() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    String testJobId = 'test-job-123';

    FinalizeResult expectedResult = new FinalizeResult();
    expectedResult.waitlistCount = 8;
    expectedResult.hasMore = false;
    expectedResult.isSuccess = true;

    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock()).thenReturnVoid();
    LOCK_MOCK.when(LOCK_MOCK.method.releaseLock()).thenReturnVoid();
    ORCHESTRATION_MOCK.when(ORCHESTRATION_MOCK.method.finalizeLotteryBatch())
      .thenReturn(expectedResult);

    FinalizeResult result = RunLotteryController.finalizeLotteryBatch(
      new List<Id>{ capacityId },
      runLogId,
      testJobId,
      null,
      100
    );

    Assert.areEqual(8, result.waitlistCount, 'Waitlist count should match');
    Assert.isFalse(result.hasMore, 'Should not have more records');
    LOCK_MOCK.verify(LOCK_MOCK.method.verifyLock());
    ORCHESTRATION_MOCK.verify(ORCHESTRATION_MOCK.method.finalizeLotteryBatch());
  }

  @IsTest
  private static void finalizeLotteryBatch_lastBatch_releasesLock() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    FinalizeResult batchResult = new FinalizeResult();
    batchResult.hasMore = false;
    batchResult.isSuccess = true;
    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock()).thenReturnVoid();
    LOCK_MOCK.when(LOCK_MOCK.method.releaseLock()).thenReturnVoid();
    ORCHESTRATION_MOCK.when(ORCHESTRATION_MOCK.method.finalizeLotteryBatch())
      .thenReturn(batchResult);

    RunLotteryController.finalizeLotteryBatch(
      new List<Id>{ capacityId },
      runLogId,
      'test-job-123',
      null,
      100
    );

    LOCK_MOCK.verify(LOCK_MOCK.method.releaseLock(), 1);
    Map<String, Object> releaseArgs = LOCK_MOCK.getCalls(LOCK_MOCK.method.releaseLock())[0];
    Assert.areEqual(
      new Set<Id>{ capacityId },
      (Set<Id>) releaseArgs.get('capacityIds'),
      'Should release the run capacities'
    );
    Assert.areEqual('test-job-123', releaseArgs.get('jobId'), 'Should release the run job lock');
  }

  @IsTest
  private static void finalizeLotteryBatch_moreBatchesToCome_keepsLock() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    FinalizeResult batchResult = new FinalizeResult();
    batchResult.hasMore = true;
    batchResult.isSuccess = true;
    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock()).thenReturnVoid();
    ORCHESTRATION_MOCK.when(ORCHESTRATION_MOCK.method.finalizeLotteryBatch())
      .thenReturn(batchResult);

    RunLotteryController.finalizeLotteryBatch(
      new List<Id>{ capacityId },
      runLogId,
      'test-job-123',
      null,
      100
    );

    LOCK_MOCK.never(LOCK_MOCK.method.releaseLock());
  }

  @IsTest
  private static void finalizeLotteryBatch_failedBatch_keepsLock() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    FinalizeResult batchResult = new FinalizeResult();
    batchResult.hasMore = false;
    batchResult.isSuccess = false;
    batchResult.errorMessage = 'Batch failed';
    LOCK_MOCK.when(LOCK_MOCK.method.verifyLock()).thenReturnVoid();
    ORCHESTRATION_MOCK.when(ORCHESTRATION_MOCK.method.finalizeLotteryBatch())
      .thenReturn(batchResult);

    RunLotteryController.finalizeLotteryBatch(
      new List<Id>{ capacityId },
      runLogId,
      'test-job-123',
      null,
      100
    );

    LOCK_MOCK.never(LOCK_MOCK.method.releaseLock());
  }

  @IsTest
  private static void finalizeLotteryBatch_withNullCapacityIds_throwsException() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'At least one capacity must be selected'
    );

    try {
      RunLotteryController.finalizeLotteryBatch(null, runLogId, 'job-123', null, 100);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void finalizeLotteryBatch_withNullBatchSize_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Batch size must be positive'
    );

    try {
      RunLotteryController.finalizeLotteryBatch(
        new List<Id>{ capacityId },
        runLogId,
        'job-123',
        null,
        null
      );
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void getResults_withValidInput_returnsResponse() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id aiId = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);

    List<AcademicInterest> processedRecords = new List<AcademicInterest>{
      new AcademicInterest(
        Id = aiId,
        Status = LotteryConstants.STATUS_PRE_OFFER,
        Current_Priority_Group__c = 1,
        Randomized_Sort_Key__c = 12345
      )
    };

    DB_MOCK.when(DB_MOCK.method.queryWithBinds()).thenReturn(processedRecords);

    RunLotteryController.LotteryResultsResponse response = RunLotteryController.getResults(
      new List<Id>{ capacityId }
    );

    Assert.areEqual(1, response.results.size(), 'Should have 1 offered result');
    Assert.areEqual(1, response.allResults.size(), 'Should have 1 total result');
    Assert.areEqual(1, response.totalEligible, 'Total eligible should be 1');
  }

  @IsTest
  private static void getResults_withNullCapacityIds_throwsException() {
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'At least one capacity must be provided'
    );

    try {
      RunLotteryController.getResults(null);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void createAuditRecords_withValidInput_returnsCount() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.createAuditRecords()).thenReturn(5);

    Integer count = RunLotteryController.createAuditRecords(runLogId, new List<Id>{ capacityId });

    Assert.areEqual(5, count, 'Should return count from audit service');
    AUDIT_LOG_MOCK.verify(AUDIT_LOG_MOCK.method.createAuditRecords());
  }

  @IsTest
  private static void createAuditRecords_withNullRunLogId_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Run Log ID is required'
    );

    try {
      RunLotteryController.createAuditRecords(null, new List<Id>{ capacityId });
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void createAuditRecordsBatch_withValidInput_returnsResult() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    CreateAuditBatchResult expectedResult = new CreateAuditBatchResult();
    expectedResult.recordsCreated = 10;
    expectedResult.hasMore = true;
    expectedResult.nextLotteryNumber = 11;

    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.createAuditRecordsBatch()).thenReturn(expectedResult);

    CreateAuditBatchResult result = RunLotteryController.createAuditRecordsBatch(
      runLogId,
      new List<Id>{ capacityId },
      null,
      100,
      1
    );

    Assert.areEqual(10, result.recordsCreated, 'Records created should match');
    Assert.isTrue(result.hasMore, 'Should indicate more records');
    Assert.areEqual(11, result.nextLotteryNumber, 'Next lottery number should match');
    AUDIT_LOG_MOCK.verify(AUDIT_LOG_MOCK.method.createAuditRecordsBatch());
  }

  @IsTest
  private static void createAuditRecordsBatch_withNullCapacityIds_throwsException() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'At least one capacity must be provided'
    );

    try {
      RunLotteryController.createAuditRecordsBatch(runLogId, null, null, 100, 1);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void prepareRollback_withValidInput_returnsResult() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);

    RollbackPrepareResult expectedResult = new RollbackPrepareResult();
    expectedResult.capacitiesUnlinked = 3;
    expectedResult.waitlistHistoryDeleted = 5;
    expectedResult.runResultsDeleted = 10;
    expectedResult.totalRecordsToReset = 25;

    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.prepareRollback()).thenReturn(expectedResult);

    RollbackPrepareResult result = RunLotteryController.prepareRollback(runLogId);

    Assert.isTrue(result.isSuccess, 'Should be successful');
    Assert.areEqual(3, result.capacitiesUnlinked, 'Capacities unlinked should match');
    Assert.areEqual(5, result.waitlistHistoryDeleted, 'Waitlist history deleted should match');
    Assert.areEqual(10, result.runResultsDeleted, 'Run results deleted should match');
    Assert.areEqual(25, result.totalRecordsToReset, 'Total records to reset should match');
    AUDIT_LOG_MOCK.verify(AUDIT_LOG_MOCK.method.prepareRollback());
  }

  @IsTest
  private static void prepareRollback_withNullRunLogId_throwsException() {
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Run Log ID is required'
    );

    try {
      RunLotteryController.prepareRollback(null);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void prepareRollback_withIllegalArgument_returnsFailure() {
    Id runLogId = SObjectIds.generateFakeId(Schema.Lottery_Run_Log__c.SObjectType);

    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.prepareRollback())
      .thenThrow(new IllegalArgumentException('Rollback is only available for test lottery runs'));

    RollbackPrepareResult result = RunLotteryController.prepareRollback(runLogId);

    Assert.isFalse(result.isSuccess, 'Should not be successful');
    Assert.areEqual(
      'Rollback is only available for test lottery runs',
      result.errorMessage,
      'Error message should match'
    );
  }

  @IsTest
  private static void rollbackAcademicInterestsBatch_withValidInput_returnsResult() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    RollbackBatchResult expectedResult = new RollbackBatchResult();
    expectedResult.resetCount = 15;
    expectedResult.hasMore = true;
    expectedResult.lastRecordId = SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType);

    AUDIT_LOG_MOCK.when(AUDIT_LOG_MOCK.method.rollbackAcademicInterestsBatch())
      .thenReturn(expectedResult);

    RollbackBatchResult result = RunLotteryController.rollbackAcademicInterestsBatch(
      new List<Id>{ capacityId },
      null,
      100
    );

    Assert.areEqual(15, result.resetCount, 'Reset count should match');
    Assert.isTrue(result.hasMore, 'Should indicate more records');
    AUDIT_LOG_MOCK.verify(AUDIT_LOG_MOCK.method.rollbackAcademicInterestsBatch());
  }

  @IsTest
  private static void rollbackAcademicInterestsBatch_withNullCapacityIds_throwsException() {
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'At least one capacity must be provided'
    );

    try {
      RunLotteryController.rollbackAcademicInterestsBatch(null, null, 100);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }

  @IsTest
  private static void rollbackAcademicInterestsBatch_withNullBatchSize_throwsException() {
    Id capacityId = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    AssertThrows.Throwing throwing = AssertThrows.with(
      IllegalArgumentException.class,
      'Batch size must be positive'
    );

    try {
      RunLotteryController.rollbackAcademicInterestsBatch(new List<Id>{ capacityId }, null, null);
    } catch (Exception e) {
      throwing.threw(e);
    }

    throwing.assertHasThrown();
  }
}