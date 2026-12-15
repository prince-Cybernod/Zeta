/**
 * Tests for {@link EnrollmentHours}. Uses the org's "Enrollment Hours" business hours
 * (Monday to Friday, 9 am to 5 pm New York) and its office closure days, as the code does.
 * New York is UTC-5 in December, so 10 am there is 15:00 GMT. The closure-day test needs the
 * Dec 24, 25 and 31 2026 and Jan 1 2027 closure days to stay in Setup > Holidays.
 */
@IsTest(IsParallel=true)
private class EnrollmentHoursTest {
  private static final Datetime WEDNESDAY_10AM = Datetime.newInstanceGmt(2026, 12, 16, 15, 0, 0);

  @IsTest
  private static void endOfWorkingDay_onAWorkingDay_isThatDayAt5pm() {
    Assert.areEqual(
      '2026-12-16 17:00',
      newYork(EnrollmentHours.endOfWorkingDay(WEDNESDAY_10AM)),
      'Wednesday 10 am should be due Wednesday 5 pm'
    );
    Assert.areEqual(
      '2026-12-16 17:00',
      newYork(EnrollmentHours.endOfWorkingDay(Datetime.newInstanceGmt(2026, 12, 16, 11, 0, 0))),
      'Wednesday 6 am, before opening, should be due Wednesday 5 pm'
    );
    Assert.areEqual(
      '2026-12-16 17:00',
      newYork(EnrollmentHours.endOfWorkingDay(Datetime.newInstanceGmt(2026, 12, 17, 1, 0, 0))),
      'Wednesday 8 pm, after closing, should still be due Wednesday 5 pm'
    );
  }

  @IsTest
  private static void endOfWorkingDay_forAMinimumAccessUser_isStillThatDayAt5pm() {
    User minimumAccess = new User(
      ProfileId = [SELECT Id FROM Profile WHERE Name = 'Minimum Access - Salesforce'].Id,
      Username = 'sfrtest.' + UUID.randomUUID() + '@example.com',
      LastName = 'Sfrtest',
      Email = 'sfrtest.enrollmenthours@example.com',
      Alias = 'sfrtest',
      TimeZoneSidKey = 'America/New_York',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );

    System.runAs(minimumAccess) {
      Assert.areEqual(
        '2026-12-16 17:00',
        newYork(EnrollmentHours.endOfWorkingDay(WEDNESDAY_10AM)),
        'A user who cannot see Setup, like staff saving a lead, should get the same due time'
      );
    }
  }

  @IsTest
  private static void endOfWorkingDay_onAWeekend_movesToMonday() {
    Assert.areEqual(
      '2026-12-21 17:00',
      newYork(EnrollmentHours.endOfWorkingDay(Datetime.newInstanceGmt(2026, 12, 19, 15, 0, 0))),
      'Saturday should move to Monday 5 pm'
    );
    Assert.areEqual(
      '2026-12-21 17:00',
      newYork(EnrollmentHours.endOfWorkingDay(Datetime.newInstanceGmt(2026, 12, 20, 15, 0, 0))),
      'Sunday should move to Monday 5 pm'
    );
  }

  @IsTest
  private static void endOfWorkingDay_onClosureDays_movesToTheNextWorkingDay() {
    Assert.areEqual(
      '2026-12-28 17:00',
      newYork(EnrollmentHours.endOfWorkingDay(Datetime.newInstanceGmt(2026, 12, 24, 15, 0, 0))),
      'Christmas Eve and Christmas Day are closed, then the weekend, so Thursday Dec 24 is due Monday Dec 28 5 pm'
    );
    Assert.areEqual(
      '2027-01-04 17:00',
      newYork(EnrollmentHours.endOfWorkingDay(Datetime.newInstanceGmt(2026, 12, 31, 15, 0, 0))),
      'New Year\'s Eve and New Year\'s Day are closed, then the weekend, so Thursday Dec 31 is due Monday Jan 4 5 pm'
    );
  }

  @IsTest
  private static void receivedBefore9am_onAWorkingDay_countsAsTheDayBefore() {
    Assert.areEqual('2026-12-15 17:00', dueFor(newYork7am(14)), 'Monday 7 am should be due Tuesday');
    Assert.areEqual('2026-12-16 17:00', dueFor(newYork7am(15)), 'Tuesday 7 am should be due Wednesday');
    Assert.areEqual('2026-12-17 17:00', dueFor(newYork7am(16)), 'Wednesday 7 am should be due Thursday');
    Assert.areEqual('2026-12-18 17:00', dueFor(newYork7am(17)), 'Thursday 7 am should be due Friday');
    Assert.areEqual('2026-12-21 17:00', dueFor(newYork7am(18)), 'Friday 7 am should be due Monday');
  }

  @IsTest
  private static void receivedFrom9am_keepsThe2Days() {
    Assert.areEqual(
      '2026-12-18 17:00',
      dueFor(Datetime.newInstanceGmt(2026, 12, 17, 13, 59, 59)),
      'Thursday 8:59 am is before opening, so it should be due Friday'
    );
    Assert.areEqual(
      '2026-12-21 17:00',
      dueFor(Datetime.newInstanceGmt(2026, 12, 17, 14, 0, 0)),
      'Thursday 9:00 am is opening time, so 2 days later is Saturday and it should be due Monday'
    );
  }

  @IsTest
  private static void receivedEarlyOnADayOff_keepsThe2Days() {
    Assert.areEqual(
      '2026-12-22 17:00',
      dueFor(newYork7am(20)),
      'Sunday has no opening time, so 7 am should be due Tuesday like the rest of Sunday'
    );
  }

  @IsTest
  private static void withoutADay_givesNoDueDateAndNoError() {
    Assert.isNull(EnrollmentHours.endOfWorkingDay(null), 'No day should give no due date');
    Assert.isNull(
      EnrollmentHours.endOfWorkingDays(new List<EnrollmentHours.Request>{ new EnrollmentHours.Request() })[0].dueAt,
      'A flow passing no day should get no due time instead of an error'
    );
  }

  @IsTest
  private static void endOfWorkingDays_forFlows_returnsAWorkingDayAt5pmPerRequestInOrder() {
    List<EnrollmentHours.Request> requests = new List<EnrollmentHours.Request>();
    for (Integer i = 0; i < 200; i++) {
      EnrollmentHours.Request request = new EnrollmentHours.Request();
      // Every 7 hours from Dec 16: about 8 weeks with weekends and closure days in between
      request.day = WEDNESDAY_10AM.addHours(i * 7);
      requests.add(request);
    }

    Integer queriesBefore = Limits.getQueries();
    List<EnrollmentHours.Result> results = EnrollmentHours.endOfWorkingDays(requests);

    Assert.areEqual(200, results.size(), 'Flows should get one result per request');
    Assert.isTrue(
      Limits.getQueries() - queriesBefore <= 1,
      'Enrollment Hours should be read once for the whole batch'
    );
    for (Integer i = 0; i < 200; i++) {
      Datetime dueAt = results[i].dueAt;
      Assert.areEqual('17:00', dueAt.format('HH:mm', 'America/New_York'), 'Result ' + i + ' should be due at 5 pm');
      Assert.isFalse(
        new Set<String>{ '6', '7' }.contains(dueAt.format('u', 'America/New_York')),
        'Result ' + i + ' should not be due on a weekend'
      );
      Assert.isTrue(
        Date.valueOf(dueAt.format('yyyy-MM-dd', 'America/New_York')) >=
        Date.valueOf(requests[i].day.format('yyyy-MM-dd', 'America/New_York')),
        'Result ' + i + ' should be due on or after its own day'
      );
      Assert.areEqual(
        EnrollmentHours.endOfWorkingDay(requests[i].day),
        dueAt,
        'Result ' + i + ' should belong to request ' + i
      );
    }
  }

  @IsTest
  private static void withoutEnrollmentHours_casesKeepTheGivenTimeAndLeadsGetNone() {
    EnrollmentHours.hours = null;
    EnrollmentHours.Request request = new EnrollmentHours.Request();
    request.day = WEDNESDAY_10AM;
    request.receivedAt = newYork7am(14);

    Assert.areEqual(
      WEDNESDAY_10AM,
      EnrollmentHours.endOfWorkingDays(new List<EnrollmentHours.Request>{ request })[0].dueAt,
      'Without Enrollment Hours a case should keep its 2-day due time, as before'
    );
    Assert.isNull(
      EnrollmentHours.endOfWorkingDay(WEDNESDAY_10AM),
      'Without Enrollment Hours a lead should get no due date, as before'
    );
  }

  private static String dueFor(Datetime receivedAt) {
    EnrollmentHours.Request request = new EnrollmentHours.Request();
    request.day = receivedAt.addDays(2);
    request.receivedAt = receivedAt;
    return newYork(EnrollmentHours.endOfWorkingDays(new List<EnrollmentHours.Request>{ request })[0].dueAt);
  }

  private static Datetime newYork7am(Integer dayInDecember) {
    return Datetime.newInstanceGmt(2026, 12, dayInDecember, 12, 0, 0);
  }

  private static String newYork(Datetime moment) {
    return moment?.format('yyyy-MM-dd HH:mm', 'America/New_York');
  }
}