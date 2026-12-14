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

  private static String newYork(Datetime moment) {
    return moment?.format('yyyy-MM-dd HH:mm', 'America/New_York');
  }
}