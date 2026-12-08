/**
 * Integration tests for the Waitlist Recalc flow.
 *
 * Tests the full workflow:
 * 1. Sorting waitlisted students
 * 2. Assigning positions
 * 3. Detecting changes
 * 4. Identifying records to promote
 *
 * Note: OfferOptimizer is a stub, so offer optimization tests
 * validate stub behavior only. Full tests added with WI-1021.
 */
@IsTest(IsParallel=true)
private class WaitlistRecalcIntegrationTest {
  private static final WaitlistRecalcServiceImpl RECALC_SERVICE = new WaitlistRecalcServiceImpl();

  @IsTest
  private static void fullRecalcFlow_sortsAndAssignsPositions() {
    // Setup: unsorted waitlisted students
    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecord(4, null, 400), // priority 4
      createRecord(1, null, 100), // priority 1 - should be first
      createRecord(2, null, 200), // priority 2
      createRecord(1, null, 150) // priority 1 - should be second
    };

    // Execute: recalculate positions
    List<AcademicInterest> changedRecords = RECALC_SERVICE.recalculatePositions(records);

    // Verify: all records changed (had no position before)
    Assert.areEqual(4, changedRecords.size(), 'All records should have changed');

    // Verify: records are sorted correctly and have positions
    // Priority 1 students first (sorted by lottery number)
    AcademicInterest p1l100 = findByPriorityAndLottery(records, 1, 100);
    AcademicInterest p1l150 = findByPriorityAndLottery(records, 1, 150);
    AcademicInterest p2l200 = findByPriorityAndLottery(records, 2, 200);
    AcademicInterest p4l400 = findByPriorityAndLottery(records, 4, 400);

    Assert.areEqual(1, p1l100.Waitlist_Position__c, 'Priority 1, lottery 100 should be position 1');
    Assert.areEqual(2, p1l150.Waitlist_Position__c, 'Priority 1, lottery 150 should be position 2');
    Assert.areEqual(3, p2l200.Waitlist_Position__c, 'Priority 2, lottery 200 should be position 3');
    Assert.areEqual(4, p4l400.Waitlist_Position__c, 'Priority 4, lottery 400 should be position 4');
  }

  @IsTest
  private static void fullRecalcFlow_siblingBumpGoesToBottomOfGroup() {
    Datetime priorityChangeDate = Datetime.now().addHours(-1);

    // Setup: students with sibling bump scenario
    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecord(1, priorityChangeDate, 100), // sibling bump - should go to bottom of group 1
      createRecord(1, null, 200), // original priority 1 - should be first
      createRecord(2, null, 300) // priority 2 - should be last
    };

    // Execute
    List<AcademicInterest> changedRecords = RECALC_SERVICE.recalculatePositions(records);

    // Verify: sibling bump student is at bottom of their priority group
    AcademicInterest siblingBump = findByPriorityAndLottery(records, 1, 100);
    AcademicInterest originalP1 = findByPriorityAndLottery(records, 1, 200);
    AcademicInterest p2Student = findByPriorityAndLottery(records, 2, 300);

    Assert.areEqual(1, originalP1.Waitlist_Position__c, 'Original priority 1 should be position 1');
    Assert.areEqual(
      2,
      siblingBump.Waitlist_Position__c,
      'Sibling bump should be position 2 (bottom of group 1)'
    );
    Assert.areEqual(3, p2Student.Waitlist_Position__c, 'Priority 2 should be position 3');
  }

  @IsTest
  private static void recalcAndPromote_promotesTopStudentsWhenSeatsAvailable() {
    // Setup: sorted waitlisted students
    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecord(1, null, 100),
      createRecord(1, null, 200),
      createRecord(2, null, 300),
      createRecord(2, null, 400)
    };

    // Step 1: Recalculate positions
    RECALC_SERVICE.recalculatePositions(records);

    // Verify positions assigned
    Assert.areEqual(1, records[0].Waitlist_Position__c);
    Assert.areEqual(2, records[1].Waitlist_Position__c);
    Assert.areEqual(3, records[2].Waitlist_Position__c);
    Assert.areEqual(4, records[3].Waitlist_Position__c);

    // Step 2: Get records to promote (2 seats available)
    List<AcademicInterest> toPromote = RECALC_SERVICE.getRecordsToPromote(records, 2);

    // Verify: top 2 students selected for promotion
    Assert.areEqual(2, toPromote.size(), 'Should select 2 students for promotion');
    Assert.areEqual(
      100,
      toPromote[0].Randomized_Sort_Key__c,
      'First promoted should be lottery 100'
    );
    Assert.areEqual(
      200,
      toPromote[1].Randomized_Sort_Key__c,
      'Second promoted should be lottery 200'
    );
  }

  @IsTest
  private static void recalcByCapacity_handlesMultipleCapacitiesIndependently() {
    Id capacityId1 = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);
    Id capacityId2 = SObjectIds.generateFakeId(Schema.Lottery_Capacity__c.SObjectType);

    // Setup: students across two capacities (schools/grades)
    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecordWithCapacity(capacityId1, 2, null, 200), // cap1, lower priority
      createRecordWithCapacity(capacityId1, 1, null, 100), // cap1, higher priority
      createRecordWithCapacity(capacityId2, 1, null, 500), // cap2 - separate waitlist
      createRecordWithCapacity(capacityId2, 1, null, 400) // cap2 - separate waitlist
    };

    // Execute
    List<AcademicInterest> changedRecords = RECALC_SERVICE.recalculatePositionsByCapacity(records);

    // Verify: each capacity has independent position numbering
    AcademicInterest cap1p1 = findByCapacityAndLottery(records, capacityId1, 100);
    AcademicInterest cap1p2 = findByCapacityAndLottery(records, capacityId1, 200);
    AcademicInterest cap2p1 = findByCapacityAndLottery(records, capacityId2, 400);
    AcademicInterest cap2p2 = findByCapacityAndLottery(records, capacityId2, 500);

    // Capacity 1 positions
    Assert.areEqual(1, cap1p1.Waitlist_Position__c, 'Cap1 lottery 100 should be position 1');
    Assert.areEqual(2, cap1p2.Waitlist_Position__c, 'Cap1 lottery 200 should be position 2');

    // Capacity 2 positions (starts at 1, not 3)
    Assert.areEqual(1, cap2p1.Waitlist_Position__c, 'Cap2 lottery 400 should be position 1');
    Assert.areEqual(2, cap2p2.Waitlist_Position__c, 'Cap2 lottery 500 should be position 2');
  }

  @IsTest
  private static void offerOptimizer_returnsEmptyListWhenNoPreOffers() {
    OfferOptimizerServiceImpl optimizer = new OfferOptimizerServiceImpl();

    List<AcademicInterest> records = new List<AcademicInterest>{
      new AcademicInterest(School_Rank__c = 1),
      new AcademicInterest(School_Rank__c = 2)
    };

    List<LotteryStatusChange> transitions = new List<LotteryStatusChange>();
    List<AcademicInterest> toRescind = optimizer.optimizeOffers(records, transitions);

    Assert.isTrue(toRescind.isEmpty(), 'Should return empty list when no Pre-Offer records');
  }

  /**
   * Five one-seat grades whose queues open with 0 to 4 students who already hold a better-ranked
   * offer elsewhere, so each refill pass releases the next seat and carries one grade fewer.
   */
  @IsTest
  private static void execute_refillChain_staysWithinLimitsBudget() {
    ApplicationTimeline timeline = new ApplicationTimeline(Name = 'Refill budget');
    insert timeline;
    ProgramTermApplnTimeline programTimeline = new ProgramTermApplnTimeline(
      ApplicationTimelineId = timeline.Id
    );
    insert programTimeline;

    List<Lottery_Capacity__c> capacities = new List<Lottery_Capacity__c>();
    for (Integer i = 0; i <= 5; i++) {
      capacities.add(
        new Lottery_Capacity__c(
          Grade__c = 'K',
          Program_Term_Application_Timeline__c = programTimeline.Id,
          Total_Available_Seats__c = i == 0 ? 20 : 1
        )
      );
    }
    insert capacities;
    Lottery_Capacity__c holder = capacities.remove(0);

    List<IndividualApplication> applications = new List<IndividualApplication>();
    for (Integer i = 0; i < 15; i++) {
      applications.add(
        new IndividualApplication(
          Application_Timeline__c = timeline.Id,
          Grade_Applying_To__c = 'K',
          Status = 'Applied',
          Category = 'Education'
        )
      );
    }
    insert applications;

    Long sortKey = Math.mod(Math.abs(Crypto.getRandomLong()), 1000000000000L) + 1000000000000L;
    List<AcademicInterest> choices = new List<AcademicInterest>();
    Map<Id, Id> backupAppByCapacity = new Map<Id, Id>();
    Set<Id> chainedAppIds = new Set<Id>();
    Integer appIndex = 0;
    for (Integer grade = 0; grade < 5; grade++) {
      Lottery_Capacity__c capacity = capacities[grade];
      for (Integer position = 1; position <= grade + 1; position++) {
        Id applicationId = applications[appIndex++].Id;
        Boolean chained = position <= grade;
        choices.add(
          new AcademicInterest(
            IndividualApplicationId = applicationId,
            Lottery_Capacity__c = capacity.Id,
            Status = LotteryConstants.STATUS_WAITLISTED,
            Waitlist_Position__c = position,
            School_Rank__c = chained ? 2 : 1,
            Current_Priority_Group__c = 3,
            Original_Priority_Group__c = 3,
            Randomized_Sort_Key__c = sortKey++
          )
        );
        if (chained) {
          chainedAppIds.add(applicationId);
          choices.add(
            new AcademicInterest(
              IndividualApplicationId = applicationId,
              Lottery_Capacity__c = holder.Id,
              Status = LotteryConstants.STATUS_SEAT_OFFERED,
              School_Rank__c = 1,
              Current_Priority_Group__c = 3,
              Original_Priority_Group__c = 3,
              Randomized_Sort_Key__c = sortKey++
            )
          );
        } else {
          backupAppByCapacity.put(capacity.Id, applicationId);
        }
      }
    }
    insert choices;

    Set<Id> capacityIds = new Map<Id, Lottery_Capacity__c>(capacities).keySet();
    Test.startTest();
    new WaitlistRecalcQueueable(capacityIds).execute(null);
    Test.stopTest();

    for (Lottery_Capacity__c capacity : [
      SELECT Name, Last_Recalculation_Status__c, Last_Recalculation_Error__c
      FROM Lottery_Capacity__c
      WHERE Id IN :capacityIds
    ]) {
      Assert.areEqual(
        'Completed',
        capacity.Last_Recalculation_Status__c,
        capacity.Name + ': ' + capacity.Last_Recalculation_Error__c
      );
    }
    for (AcademicInterest choice : [
      SELECT IndividualApplicationId, Lottery_Capacity__c, Status
      FROM AcademicInterest
      WHERE Lottery_Capacity__c IN :capacityIds
    ]) {
      if (chainedAppIds.contains(choice.IndividualApplicationId)) {
        Assert.areEqual(LotteryConstants.STATUS_RESCINDED_OPTIMIZATION, choice.Status);
      } else {
        Assert.areEqual(
          backupAppByCapacity.get(choice.Lottery_Capacity__c),
          choice.IndividualApplicationId
        );
        Assert.areEqual(LotteryConstants.STATUS_SEAT_OFFERED, choice.Status);
      }
    }

    List<WaitlistRecalcQueueable.LimitsUsage> passCosts = WaitlistRecalcQueueable.refillPassCosts;
    WaitlistRecalcQueueable.LimitsUsage beforeFinalize = WaitlistRecalcQueueable.usageBeforeFinalize;
    System.debug(
      LoggingLevel.ERROR,
      'REFILL PASS COSTS ' +
        JSON.serialize(passCosts) +
        ' BEFORE FINALIZE ' +
        JSON.serialize(beforeFinalize)
    );
    Assert.areEqual(4, passCosts.size(), 'One refill pass per link in the longest chain');
    Assert.isTrue(beforeFinalize.queries <= Limits.getLimitQueries() / 2, 'SOQL past half');
    Assert.isTrue(
      beforeFinalize.dmlStatements <= Limits.getLimitDmlStatements() / 2,
      'DML statements past half'
    );
    for (WaitlistRecalcQueueable.LimitsUsage passCost : passCosts) {
      Assert.areEqual(passCosts[0].queries, passCost.queries, 'SOQL per pass should not grow');
      Assert.isTrue(
        passCost.dmlStatements <= passCosts[0].dmlStatements,
        'DML statements per pass should not grow'
      );
    }
    Assert.isTrue(passCosts[1].dmlRows < passCosts[0].dmlRows, 'Pass 2 should write fewer rows');
    Assert.areEqual(
      passCosts[0].dmlStatements,
      passCosts[1].dmlStatements,
      'DML statements should not scale with rows written'
    );
  }

  @IsTest
  private static void bulkByGrade_kOfferLiftsOlderSiblingBeforeGrade1() {
    ApplicationTimeline timeline = new ApplicationTimeline(Name = 'Bulk by grade');
    insert timeline;
    ProgramTermApplnTimeline programTimeline = new ProgramTermApplnTimeline(
      ApplicationTimelineId = timeline.Id
    );
    insert programTimeline;
    Lottery_Capacity__c kindergarten = new Lottery_Capacity__c(
      Grade__c = 'K',
      Program_Term_Application_Timeline__c = programTimeline.Id,
      Total_Available_Seats__c = 1
    );
    Lottery_Capacity__c gradeOne = new Lottery_Capacity__c(
      Grade__c = '1',
      Program_Term_Application_Timeline__c = programTimeline.Id,
      Total_Available_Seats__c = 0
    );
    insert new List<Lottery_Capacity__c>{ kindergarten, gradeOne };

    IndividualApplication younger = newApplication(timeline.Id, 'K');
    IndividualApplication olderSibling = newApplication(timeline.Id, '1');
    IndividualApplication nonSibling = newApplication(timeline.Id, '1');
    insert new List<IndividualApplication>{ younger, olderSibling, nonSibling };
    Priority_Item__c siblingItem = new Priority_Item__c(
      Related_Application__c = olderSibling.Id,
      Sibling_Application__c = younger.Id,
      Priority_Type__c = PriorityItemConstants.PRIORITY_TYPE_SIBLING_APPLYING,
      Review_Status__c = PriorityItemConstants.REVIEW_STATUS_APPROVED,
      Validated_By__c = UserInfo.getUserId(),
      Validated_On__c = Datetime.now()
    );
    insert siblingItem;

    Long sortKey = Math.mod(Math.abs(Crypto.getRandomLong()), 1000000000000L) + 1000000000000L;
    AcademicInterest youngerChoice = newWaitlisted(younger.Id, kindergarten.Id, 1, sortKey);
    AcademicInterest nonSiblingChoice = newWaitlisted(nonSibling.Id, gradeOne.Id, 1, sortKey + 1);
    AcademicInterest siblingChoice = newWaitlisted(olderSibling.Id, gradeOne.Id, 2, sortKey + 2);
    insert new List<AcademicInterest>{ youngerChoice, nonSiblingChoice, siblingChoice };

    RecordingEnqueuer enqueuer = new RecordingEnqueuer();
    Test.startTest();
    new WaitlistRecalculationEventHandler(new SystemModeDatabaseRepo(), enqueuer)
      .onAfterInsert(
        new List<Waitlist_Recalculation_Event__e>{
          new Waitlist_Recalculation_Event__e(
            Lottery_Capacity_Id__c = gradeOne.Id,
            Process_By_Grade__c = true
          ),
          new Waitlist_Recalculation_Event__e(
            Lottery_Capacity_Id__c = kindergarten.Id,
            Process_By_Grade__c = true
          )
        }
      );
    Integer jobsRun = enqueuer.runAll();
    Test.stopTest();

    Map<Id, AcademicInterest> choices = new Map<Id, AcademicInterest>(
      [
        SELECT Status, Waitlist_Position__c, Current_Priority_Group__c
        FROM AcademicInterest
        WHERE Id IN :new List<Id>{ youngerChoice.Id, nonSiblingChoice.Id, siblingChoice.Id }
      ]
    );
    Assert.areEqual(
      LotteryConstants.STATUS_SEAT_OFFERED,
      choices.get(youngerChoice.Id).Status,
      'The K applicant should get the K seat'
    );
    Assert.areEqual(
      PriorityItemConstants.PRIORITY_TYPE_SIBLING_ATTENDING,
      [SELECT Priority_Type__c FROM Priority_Item__c WHERE Id = :siblingItem.Id].Priority_Type__c,
      'The K offer should lift the older sibling to Sibling Attending'
    );
    Assert.areEqual(
      1,
      choices.get(siblingChoice.Id).Waitlist_Position__c,
      'Grade 1 should rank the lifted sibling first'
    );
    Assert.areEqual(
      2,
      choices.get(nonSiblingChoice.Id).Waitlist_Position__c,
      'The non-sibling who was ahead should drop behind the lifted sibling'
    );
    Assert.areEqual(2, jobsRun, 'The run should take one job per grade');
    for (Lottery_Capacity__c capacity : [
      SELECT Grade__c, Last_Recalculation_Status__c, Last_Recalculation_Error__c
      FROM Lottery_Capacity__c
      WHERE Id IN :new List<Id>{ kindergarten.Id, gradeOne.Id }
    ]) {
      Assert.areEqual(
        'Completed',
        capacity.Last_Recalculation_Status__c,
        capacity.Grade__c + ': ' + capacity.Last_Recalculation_Error__c
      );
    }
  }

  @IsTest
  private static void secondPress_withSeatCountFromBeforeTheFirstRun_offersNoSecondSeat() {
    ApplicationTimeline timeline = new ApplicationTimeline(Name = 'Second press');
    insert timeline;
    ProgramTermApplnTimeline programTimeline = new ProgramTermApplnTimeline(
      ApplicationTimelineId = timeline.Id
    );
    insert programTimeline;
    Lottery_Capacity__c kindergarten = new Lottery_Capacity__c(
      Grade__c = 'K',
      Program_Term_Application_Timeline__c = programTimeline.Id,
      Total_Available_Seats__c = 1
    );
    insert kindergarten;

    List<IndividualApplication> applications = new List<IndividualApplication>{
      newApplication(timeline.Id, 'K'),
      newApplication(timeline.Id, 'K'),
      newApplication(timeline.Id, 'K')
    };
    insert applications;
    Long sortKey = Math.mod(Math.abs(Crypto.getRandomLong()), 1000000000000L) + 1000000000000L;
    List<AcademicInterest> choices = new List<AcademicInterest>();
    for (Integer i = 0; i < applications.size(); i++) {
      choices.add(newWaitlisted(applications[i].Id, kindergarten.Id, i + 1, sortKey + i));
    }
    insert choices;

    RecordingEnqueuer enqueuer = new RecordingEnqueuer();
    WaitlistRecalculationEventHandler handler = new WaitlistRecalculationEventHandler(
      new SystemModeDatabaseRepo(),
      enqueuer
    );
    Test.startTest();
    for (Integer press = 0; press < 2; press++) {
      handler.onAfterInsert(
        new List<Waitlist_Recalculation_Event__e>{
          new Waitlist_Recalculation_Event__e(
            Lottery_Capacity_Id__c = kindergarten.Id,
            Process_By_Grade__c = true,
            Seats_Override__c = 1
          )
        }
      );
    }
    enqueuer.runAll();
    Test.stopTest();

    Integer offers = [
      SELECT COUNT()
      FROM AcademicInterest
      WHERE
        Id IN :choices
        AND Status IN (:LotteryConstants.STATUS_PRE_OFFER, :LotteryConstants.STATUS_SEAT_OFFERED)
    ];
    Assert.areEqual(1, offers, 'Two presses on a one-seat grade should still make one offer');
  }

  // Helper methods

  private static AcademicInterest createRecord(
    Decimal priority,
    Datetime priorityChangeDate,
    Decimal lotteryNumber
  ) {
    return new AcademicInterest(
      Current_Priority_Group__c = priority,
      Date_of_Current_Priority_Change__c = priorityChangeDate,
      Randomized_Sort_Key__c = lotteryNumber
    );
  }

  private static AcademicInterest createRecordWithCapacity(
    Id capacityId,
    Decimal priority,
    Datetime priorityChangeDate,
    Decimal lotteryNumber
  ) {
    AcademicInterest record = createRecord(priority, priorityChangeDate, lotteryNumber);
    record.Lottery_Capacity__c = capacityId;
    return record;
  }

  private static AcademicInterest findByPriorityAndLottery(
    List<AcademicInterest> records,
    Decimal priority,
    Decimal lottery
  ) {
    for (AcademicInterest r : records) {
      if (r.Current_Priority_Group__c == priority && r.Randomized_Sort_Key__c == lottery) {
        return r;
      }
    }
    return null;
  }

  private static AcademicInterest findByCapacityAndLottery(
    List<AcademicInterest> records,
    Id capacityId,
    Decimal lottery
  ) {
    for (AcademicInterest r : records) {
      if (r.Lottery_Capacity__c == capacityId && r.Randomized_Sort_Key__c == lottery) {
        return r;
      }
    }
    return null;
  }

  private static IndividualApplication newApplication(Id timelineId, String grade) {
    return new IndividualApplication(
      Application_Timeline__c = timelineId,
      Grade_Applying_To__c = grade,
      Status = 'Applied',
      Category = 'Education'
    );
  }

  private static AcademicInterest newWaitlisted(
    Id applicationId,
    Id capacityId,
    Integer position,
    Long sortKey
  ) {
    return new AcademicInterest(
      IndividualApplicationId = applicationId,
      Lottery_Capacity__c = capacityId,
      Status = LotteryConstants.STATUS_WAITLISTED,
      Waitlist_Position__c = position,
      School_Rank__c = 1,
      Current_Priority_Group__c = 4,
      Original_Priority_Group__c = 4,
      Randomized_Sort_Key__c = sortKey
    );
  }

  /**
   * Runs each enqueued job in order, including the jobs those jobs enqueue.
   */
  private class RecordingEnqueuer implements QueueableEnqueuer {
    private final List<Queueable> jobs = new List<Queueable>();

    public void enqueue(Queueable job) {
      jobs.add(job);
    }

    public void attachFinalizer(Finalizer finalizer) {
    }

    private Integer runAll() {
      Integer run = 0;
      while (!jobs.isEmpty()) {
        jobs.remove(0).execute(null);
        run++;
      }
      return run;
    }
  }
}