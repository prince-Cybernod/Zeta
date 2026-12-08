/**
 * Tests for {@link WaitlistRankComparator}.
 */
@IsTest(IsParallel=true)
private class WaitlistRankComparatorTest {
  private static final WaitlistRankComparator COMPARATOR = new WaitlistRankComparator();

  @IsTest
  private static void compare_sortsByPriorityGroupAsc() {
    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecord(4, null, 100),
      createRecord(1, null, 200),
      createRecord(3, null, 300),
      createRecord(2, null, 400)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(1, result[0].Current_Priority_Group__c, 'First should be priority 1');
    Assert.areEqual(2, result[1].Current_Priority_Group__c, 'Second should be priority 2');
    Assert.areEqual(3, result[2].Current_Priority_Group__c, 'Third should be priority 3');
    Assert.areEqual(4, result[3].Current_Priority_Group__c, 'Fourth should be priority 4');
  }

  @IsTest
  private static void compare_withinGroupSortsByLotteryNumber() {
    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecord(2, null, 500),
      createRecord(2, null, 100),
      createRecord(2, null, 300)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(100, result[0].Randomized_Sort_Key__c, 'First should be lottery 100');
    Assert.areEqual(300, result[1].Randomized_Sort_Key__c, 'Second should be lottery 300');
    Assert.areEqual(500, result[2].Randomized_Sort_Key__c, 'Third should be lottery 500');
  }

  @IsTest
  private static void compare_recordWithLotteryNumberComesBeforeRecordWithout() {
    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecord(2, null, null), // no lottery number
      createRecord(2, null, 100) // has lottery number
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(
      100,
      result[0].Randomized_Sort_Key__c,
      'Record with lottery number should come first'
    );
    Assert.isNull(
      result[1].Randomized_Sort_Key__c,
      'Record without lottery number should come last'
    );
  }

  @IsTest
  private static void compare_siblingBumpGoesToBottomOfGroup() {
    Datetime priorityChangeDate = Datetime.now().addHours(-1);

    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecord(1, priorityChangeDate, 100), // sibling bump
      createRecord(1, null, 200) // original lottery order
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.isNull(
      result[0].Date_of_Current_Priority_Change__c,
      'First should be record without priority change date'
    );
    Assert.isNotNull(
      result[1].Date_of_Current_Priority_Change__c,
      'Second should be record with priority change date (sibling bump)'
    );
  }

  @IsTest
  private static void compare_nullPriorityGroup_sortsLast() {
    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecord(null, null, 100),
      createRecord(1, null, 200)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(
      1,
      result[0].Current_Priority_Group__c,
      'Record with priority should come first'
    );
    Assert.isNull(
      result[1].Current_Priority_Group__c,
      'Record with null priority should come last'
    );
  }

  @IsTest
  private static void compare_mixedScenario_sortsCorrectly() {
    Datetime now = Datetime.now();

    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecord(2, null, 300),
      createRecord(1, now, 100), // sibling bump in group 1
      createRecord(1, null, 200), // original group 1
      createRecord(2, null, 100),
      createRecord(1, null, 150) // original group 1
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(1, result[0].Current_Priority_Group__c);
    Assert.isNull(result[0].Date_of_Current_Priority_Change__c);
    Assert.areEqual(150, result[0].Randomized_Sort_Key__c);

    Assert.areEqual(1, result[1].Current_Priority_Group__c);
    Assert.isNull(result[1].Date_of_Current_Priority_Change__c);
    Assert.areEqual(200, result[1].Randomized_Sort_Key__c);

    Assert.areEqual(1, result[2].Current_Priority_Group__c);
    Assert.isNotNull(result[2].Date_of_Current_Priority_Change__c);
    Assert.areEqual(100, result[2].Randomized_Sort_Key__c);

    Assert.areEqual(2, result[3].Current_Priority_Group__c);
    Assert.areEqual(100, result[3].Randomized_Sort_Key__c);

    Assert.areEqual(2, result[4].Current_Priority_Group__c);
    Assert.areEqual(300, result[4].Randomized_Sort_Key__c);
  }

  @IsTest
  private static void compare_singleRecord_returnsRecord() {
    List<AcademicInterest> records = new List<AcademicInterest>{ createRecord(1, null, 100) };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(1, result.size(), 'Should have one record');
  }

  @IsTest
  private static void compare_emptyList_returnsEmptyList() {
    List<AcademicInterest> records = new List<AcademicInterest>();

    List<AcademicInterest> result = sortRecords(records);

    Assert.isTrue(result.isEmpty(), 'Should return empty list for empty input');
  }

  @IsTest
  private static void compare_newPostLotteryApp_sortsAfterSiblingBump() {
    Datetime now = Datetime.now();
    Datetime earlier = now.addHours(-1);

    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecordWithCreatedDate(1, null, null, now),
      createRecordWithCreatedDate(1, earlier, 100, earlier)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.isNotNull(
      result[0].Date_of_Current_Priority_Change__c,
      'First should be sibling bump (has date change)'
    );
    Assert.isNull(
      result[1].Date_of_Current_Priority_Change__c,
      'Second should be new post-lottery (no date change, no lottery)'
    );
    Assert.isNull(result[1].Randomized_Sort_Key__c, 'Second should have no lottery number');
  }

  @IsTest
  private static void compare_newPostLotteryApp_sortsAfterOriginalLottery() {
    Datetime now = Datetime.now();
    Datetime earlier = now.addHours(-1);

    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecordWithCreatedDate(1, null, null, now),
      createRecordWithCreatedDate(1, null, 100, earlier)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(
      100,
      result[0].Randomized_Sort_Key__c,
      'First should be original lottery participant'
    );
    Assert.isNull(result[1].Randomized_Sort_Key__c, 'Second should be new post-lottery applicant');
  }

  @IsTest
  private static void compare_multipleNewPostLotteryApps_sortBySubmittedDate() {
    Datetime oldest = Datetime.now().addHours(-3);
    Datetime middle = Datetime.now().addHours(-2);
    Datetime newest = Datetime.now().addHours(-1);

    List<AcademicInterest> records = new List<AcademicInterest>{
      createPostLotteryRecord(1, 1, oldest, middle, oldest),
      createPostLotteryRecord(1, 1, middle, newest, middle),
      createPostLotteryRecord(1, 1, newest, oldest, newest)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(oldest, result[0].Application_Submitted_Date__c, 'First should be oldest');
    Assert.areEqual(middle, result[1].Application_Submitted_Date__c, 'Second should be middle');
    Assert.areEqual(newest, result[2].Application_Submitted_Date__c, 'Third should be newest');
  }

  @IsTest
  private static void compare_postLotteryAppCreatedLaterSubmittedEarlier_ranksAhead() {
    Datetime earlier = Datetime.now().addHours(-2);
    Datetime later = Datetime.now().addHours(-1);

    List<AcademicInterest> records = new List<AcademicInterest>{
      createPostLotteryRecord(1, 1, earlier, later, earlier),
      createPostLotteryRecord(1, 1, later, earlier, later)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(
      earlier,
      result[0].Application_Submitted_Date__c,
      'Earlier submitted date should rank first even though the record was created later'
    );
    Assert.areEqual(later, result[0].CreatedDate, 'Later created record should rank first');
  }

  @IsTest
  private static void compare_nullKeyInOriginalGroup_ranksAheadOfBumpedNullKey() {
    Datetime earlier = Datetime.now().addHours(-2);
    Datetime later = Datetime.now().addHours(-1);

    List<AcademicInterest> records = new List<AcademicInterest>{
      createPostLotteryRecord(2, 3, earlier, earlier, earlier),
      createPostLotteryRecord(2, 2, later, later, later)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(
      2,
      result[0].Original_Priority_Group__c,
      'Applicant still in original group should rank first'
    );
    Assert.areEqual(
      3,
      result[1].Original_Priority_Group__c,
      'Applicant bumped from another group should rank after'
    );
  }

  @IsTest
  private static void compare_bumpedNullKeys_sortByPriorityChangeDate() {
    Datetime oldest = Datetime.now().addHours(-3);
    Datetime middle = Datetime.now().addHours(-2);
    Datetime newest = Datetime.now().addHours(-1);

    List<AcademicInterest> records = new List<AcademicInterest>{
      createPostLotteryRecord(1, 2, newest, oldest, oldest),
      createPostLotteryRecord(1, 2, oldest, newest, newest),
      createPostLotteryRecord(1, 3, middle, middle, middle)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(oldest, result[0].Date_of_Current_Priority_Change__c);
    Assert.areEqual(middle, result[1].Date_of_Current_Priority_Change__c);
    Assert.areEqual(newest, result[2].Date_of_Current_Priority_Change__c);
  }

  @IsTest
  private static void compare_existingWaitlisted_keepPositionsAheadOfNewEligible() {
    Datetime hour1 = Datetime.now().addHours(-4);
    Datetime hour2 = Datetime.now().addHours(-3);
    Datetime hour3 = Datetime.now().addHours(-2);
    Datetime hour4 = Datetime.now().addHours(-1);

    AcademicInterest lotteryWaitlisted = createRecordWithCreatedDate(1, null, 500, hour1);
    AcademicInterest bumpedLotteryWaitlisted = createRecordWithCreatedDate(1, hour2, 100, hour1);
    AcademicInterest postLotteryWaitlisted = createPostLotteryRecord(1, 1, hour3, hour2, hour3);
    AcademicInterest newEligible = createPostLotteryRecord(1, 1, hour4, hour4, hour4);
    lotteryWaitlisted.Status = WaitlistConstants.STATUS_WAITLISTED;
    bumpedLotteryWaitlisted.Status = WaitlistConstants.STATUS_WAITLISTED;
    postLotteryWaitlisted.Status = WaitlistConstants.STATUS_WAITLISTED;
    postLotteryWaitlisted.Waitlist_Position__c = 3;
    newEligible.Status = LotteryConstants.STATUS_ELIGIBLE;

    List<AcademicInterest> result = sortRecords(
      new List<AcademicInterest>{
        newEligible,
        postLotteryWaitlisted,
        bumpedLotteryWaitlisted,
        lotteryWaitlisted
      }
    );

    Assert.areEqual(lotteryWaitlisted, result[0]);
    Assert.areEqual(bumpedLotteryWaitlisted, result[1]);
    Assert.areEqual(postLotteryWaitlisted, result[2]);
    Assert.areEqual(newEligible, result[3], 'New Eligible should merge in behind the waitlist');
  }

  @IsTest
  private static void compare_newEligibleSubmittedEarlier_ranksBehindExistingWaitlisted() {
    Datetime hour1 = Datetime.now().addHours(-4);
    Datetime hour2 = Datetime.now().addHours(-3);
    Datetime hour3 = Datetime.now().addHours(-2);
    Datetime hour4 = Datetime.now().addHours(-1);

    AcademicInterest waitlisted = createPostLotteryRecord(1, 1, hour3, hour2, hour3);
    AcademicInterest newEligible = createPostLotteryRecord(1, 1, hour4, hour1, hour4);
    waitlisted.Status = WaitlistConstants.STATUS_WAITLISTED;
    waitlisted.Waitlist_Position__c = 1;
    newEligible.Status = LotteryConstants.STATUS_ELIGIBLE;

    List<AcademicInterest> result = sortRecords(
      new List<AcademicInterest>{ newEligible, waitlisted }
    );

    Assert.areEqual(waitlisted, result[0], 'Existing waitlisted should keep its place');
    Assert.areEqual(newEligible, result[1], 'New Eligible should merge in behind the waitlist');
  }

  @IsTest
  private static void compare_newEligibleSubmittedLater_ranksBehindExistingWaitlisted() {
    Datetime hour1 = Datetime.now().addHours(-4);
    Datetime hour2 = Datetime.now().addHours(-3);
    Datetime hour3 = Datetime.now().addHours(-2);

    AcademicInterest waitlisted = createPostLotteryRecord(1, 1, hour2, hour1, hour2);
    AcademicInterest newEligible = createPostLotteryRecord(1, 1, hour3, hour2, hour3);
    waitlisted.Status = WaitlistConstants.STATUS_WAITLISTED;
    waitlisted.Waitlist_Position__c = 1;
    newEligible.Status = LotteryConstants.STATUS_ELIGIBLE;

    List<AcademicInterest> result = sortRecords(
      new List<AcademicInterest>{ newEligible, waitlisted }
    );

    Assert.areEqual(waitlisted, result[0], 'Existing waitlisted should keep its place');
    Assert.areEqual(newEligible, result[1], 'New Eligible should merge in behind the waitlist');
  }

  @IsTest
  private static void compare_newEligible_ranksBehindBumpedWaitlisted() {
    Datetime hour1 = Datetime.now().addHours(-4);
    Datetime hour2 = Datetime.now().addHours(-3);
    Datetime hour3 = Datetime.now().addHours(-2);

    AcademicInterest bumpedWaitlisted = createPostLotteryRecord(1, 2, hour3, hour2, hour2);
    AcademicInterest newEligible = createPostLotteryRecord(1, 1, hour3, hour1, hour3);
    bumpedWaitlisted.Status = WaitlistConstants.STATUS_WAITLISTED;
    bumpedWaitlisted.Waitlist_Position__c = 1;
    newEligible.Status = LotteryConstants.STATUS_ELIGIBLE;

    List<AcademicInterest> result = sortRecords(
      new List<AcademicInterest>{ newEligible, bumpedWaitlisted }
    );

    Assert.areEqual(bumpedWaitlisted, result[0], 'Bumped waitlisted should stay ahead');
    Assert.areEqual(newEligible, result[1], 'New Eligible should merge in behind the waitlist');
  }

  @IsTest
  private static void compare_positionedEligible_ranksAheadOfLaterWaitlisted() {
    Datetime hour1 = Datetime.now().addHours(-4);
    Datetime hour2 = Datetime.now().addHours(-3);
    Datetime hour3 = Datetime.now().addHours(-2);

    AcademicInterest positionedEligible = createPostLotteryRecord(1, 1, hour2, hour2, hour2);
    AcademicInterest laterWaitlisted = createPostLotteryRecord(1, 1, hour3, hour1, hour3);
    positionedEligible.Status = LotteryConstants.STATUS_ELIGIBLE;
    positionedEligible.Waitlist_Position__c = 1;
    laterWaitlisted.Status = WaitlistConstants.STATUS_WAITLISTED;

    List<AcademicInterest> result = sortRecords(
      new List<AcademicInterest>{ laterWaitlisted, positionedEligible }
    );

    Assert.areEqual(positionedEligible, result[0], 'Positioned Eligible should keep its place');
    Assert.areEqual(laterWaitlisted, result[1], 'Later Waitlisted should merge in behind');
  }

  @IsTest
  private static void compare_positionedEligible_ranksAheadOfNewEligibleSubmittedEarlier() {
    Datetime hour1 = Datetime.now().addHours(-4);
    Datetime hour2 = Datetime.now().addHours(-3);
    Datetime hour3 = Datetime.now().addHours(-2);

    AcademicInterest positionedEligible = createPostLotteryRecord(1, 1, hour2, hour2, hour2);
    AcademicInterest newEligible = createPostLotteryRecord(1, 1, hour3, hour1, hour3);
    positionedEligible.Status = LotteryConstants.STATUS_ELIGIBLE;
    positionedEligible.Waitlist_Position__c = 1;
    newEligible.Status = LotteryConstants.STATUS_ELIGIBLE;

    List<AcademicInterest> result = sortRecords(
      new List<AcademicInterest>{ newEligible, positionedEligible }
    );

    Assert.areEqual(positionedEligible, result[0], 'Positioned Eligible should keep its place');
    Assert.areEqual(newEligible, result[1], 'New Eligible should merge in behind');
  }

  @IsTest
  private static void compare_positionedPostLotteryApps_keepPositionOrder() {
    Datetime hour1 = Datetime.now().addHours(-4);
    Datetime hour2 = Datetime.now().addHours(-3);

    AcademicInterest first = createPostLotteryRecord(1, 1, hour2, hour2, hour2);
    AcademicInterest second = createPostLotteryRecord(1, 1, hour2, hour1, hour2);
    first.Waitlist_Position__c = 4;
    second.Waitlist_Position__c = 5;

    List<AcademicInterest> result = sortRecords(new List<AcademicInterest>{ second, first });

    Assert.areEqual(
      first,
      result[0],
      'Earlier position should hold despite a later submitted date'
    );
    Assert.areEqual(second, result[1]);
  }

  @IsTest
  private static void compare_nullOriginalGroup_isNotBumped() {
    Datetime earlier = Datetime.now().addHours(-2);
    Datetime later = Datetime.now().addHours(-1);

    List<AcademicInterest> records = new List<AcademicInterest>{
      createPostLotteryRecord(1, null, earlier, later, earlier),
      createPostLotteryRecord(1, 1, later, earlier, later)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(
      earlier,
      result[0].Application_Submitted_Date__c,
      'Blank original group should sort by submitted date with the original group'
    );
    Assert.isNull(result[1].Original_Priority_Group__c);
  }

  @IsTest
  private static void compare_nullSubmittedDate_sortsLast() {
    Datetime earlier = Datetime.now().addHours(-2);
    Datetime later = Datetime.now().addHours(-1);

    List<AcademicInterest> records = new List<AcademicInterest>{
      createPostLotteryRecord(1, 1, earlier, null, earlier),
      createPostLotteryRecord(1, 1, later, later, later)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(later, result[0].Application_Submitted_Date__c);
    Assert.isNull(result[1].Application_Submitted_Date__c, 'Blank submitted date should be last');
  }

  @IsTest
  private static void compare_allThreeCategories_sortCorrectly() {
    Datetime now = Datetime.now();
    Datetime hour1 = now.addHours(-3);
    Datetime hour2 = now.addHours(-2);
    Datetime hour3 = now.addHours(-1);

    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecordWithCreatedDate(1, null, null, now),
      createRecordWithCreatedDate(1, null, 200, hour1),
      createRecordWithCreatedDate(1, hour2, 300, hour2),
      createRecordWithCreatedDate(1, null, 100, hour3)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(100, result[0].Randomized_Sort_Key__c, 'First: lottery 100');
    Assert.isNull(result[0].Date_of_Current_Priority_Change__c);

    Assert.areEqual(200, result[1].Randomized_Sort_Key__c, 'Second: lottery 200');
    Assert.isNull(result[1].Date_of_Current_Priority_Change__c);

    Assert.isNotNull(result[2].Date_of_Current_Priority_Change__c, 'Third: sibling bump');

    Assert.isNull(result[3].Randomized_Sort_Key__c, 'Fourth: no lottery');
    Assert.isNull(result[3].Date_of_Current_Priority_Change__c, 'Fourth: no date change');
  }

  @IsTest
  private static void compare_multipleSiblingBumps_sortByDateOfPriorityChange() {
    Datetime oldest = Datetime.now().addHours(-3);
    Datetime middle = Datetime.now().addHours(-2);
    Datetime newest = Datetime.now().addHours(-1);

    List<AcademicInterest> records = new List<AcademicInterest>{
      createRecord(1, newest, 300),
      createRecord(1, oldest, 100),
      createRecord(1, middle, 200)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(
      oldest,
      result[0].Date_of_Current_Priority_Change__c,
      'First should have oldest priority change'
    );
    Assert.areEqual(
      middle,
      result[1].Date_of_Current_Priority_Change__c,
      'Second should have middle priority change'
    );
    Assert.areEqual(
      newest,
      result[2].Date_of_Current_Priority_Change__c,
      'Third should have newest priority change'
    );
  }

  @IsTest
  private static void compare_lotterySiblingBump_ranksAheadOfBumpedNullKey() {
    Datetime earlier = Datetime.now().addHours(-2);
    Datetime later = Datetime.now().addHours(-1);

    List<AcademicInterest> records = new List<AcademicInterest>{
      createPostLotteryRecord(1, 2, earlier, earlier, earlier),
      createRecord(1, later, 50)
    };

    List<AcademicInterest> result = sortRecords(records);

    Assert.areEqual(
      50,
      result[0].Randomized_Sort_Key__c,
      'Sibling bump with a lottery number should rank first'
    );
    Assert.isNull(
      result[1].Randomized_Sort_Key__c,
      'Bumped applicant without a lottery number should rank after'
    );
  }

  @IsTest
  private static void compare_sameSubmittedDate_breaksTieByCreatedDate() {
    Datetime submitted = Datetime.now().addHours(-3);
    AcademicInterest createdEarlier = createPostLotteryRecord(
      1,
      1,
      null,
      submitted,
      Datetime.now().addHours(-2)
    );
    AcademicInterest createdLater = createPostLotteryRecord(
      1,
      1,
      null,
      submitted,
      Datetime.now().addHours(-1)
    );

    Assert.areEqual(-1, COMPARATOR.compare(createdEarlier, createdLater));
    Assert.areEqual(1, COMPARATOR.compare(createdLater, createdEarlier));
    Assert.areEqual(0, COMPARATOR.compare(createdEarlier, createdEarlier));
  }

  @IsTest
  private static void compare_blankSubmittedDates_breakTieByCreatedDate() {
    AcademicInterest createdEarlier = createPostLotteryRecord(
      1,
      1,
      null,
      null,
      Datetime.now().addHours(-2)
    );
    AcademicInterest createdLater = createPostLotteryRecord(
      1,
      1,
      null,
      null,
      Datetime.now().addHours(-1)
    );

    Assert.areEqual(-1, COMPARATOR.compare(createdEarlier, createdLater));
    Assert.areEqual(1, COMPARATOR.compare(createdLater, createdEarlier));
  }

  @IsTest
  private static void compare_blankCreatedDate_sortsLast() {
    Datetime submitted = Datetime.now().addHours(-3);
    AcademicInterest created = createPostLotteryRecord(
      1,
      1,
      null,
      submitted,
      Datetime.now().addHours(-1)
    );
    AcademicInterest notCreated = createPostLotteryRecord(1, 1, null, submitted, null);
    AcademicInterest alsoNotCreated = createPostLotteryRecord(1, 1, null, submitted, null);

    Assert.areEqual(-1, COMPARATOR.compare(created, notCreated));
    Assert.areEqual(1, COMPARATOR.compare(notCreated, created));
    Assert.areEqual(0, COMPARATOR.compare(notCreated, alsoNotCreated));
  }

  private static List<AcademicInterest> sortRecords(List<AcademicInterest> records) {
    if (records == null || records.isEmpty()) {
      return records;
    }
    List<AcademicInterest> sorted = new List<AcademicInterest>(records);
    sorted.sort(COMPARATOR);
    return sorted;
  }

  private static AcademicInterest createRecord(
    Decimal priorityGroup,
    Datetime priorityChangeDate,
    Decimal lotteryNumber
  ) {
    return new AcademicInterest(
      Current_Priority_Group__c = priorityGroup,
      Date_of_Current_Priority_Change__c = priorityChangeDate,
      Randomized_Sort_Key__c = lotteryNumber
    );
  }

  private static AcademicInterest createRecordWithCreatedDate(
    Decimal priorityGroup,
    Datetime priorityChangeDate,
    Decimal lotteryNumber,
    Datetime createdDate
  ) {
    String jsonStr = JSON.serialize(
      new Map<String, Object>{
        'Current_Priority_Group__c' => priorityGroup,
        'Date_of_Current_Priority_Change__c' => priorityChangeDate,
        'Randomized_Sort_Key__c' => lotteryNumber,
        'CreatedDate' => createdDate
      }
    );
    return (AcademicInterest) JSON.deserialize(jsonStr, AcademicInterest.class);
  }

  private static AcademicInterest createPostLotteryRecord(
    Decimal currentGroup,
    Decimal originalGroup,
    Datetime priorityChangeDate,
    Datetime submittedDate,
    Datetime createdDate
  ) {
    String jsonStr = JSON.serialize(
      new Map<String, Object>{
        'Current_Priority_Group__c' => currentGroup,
        'Original_Priority_Group__c' => originalGroup,
        'Date_of_Current_Priority_Change__c' => priorityChangeDate,
        'Application_Submitted_Date__c' => submittedDate,
        'CreatedDate' => createdDate
      }
    );
    return (AcademicInterest) JSON.deserialize(jsonStr, AcademicInterest.class);
  }
}