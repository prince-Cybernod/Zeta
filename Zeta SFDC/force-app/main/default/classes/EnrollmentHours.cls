/**
 * Due dates on Enrollment Hours working days: Monday to Friday, with the office closure days on
 * the "Enrollment Hours" business hours (Setup > Holidays) as days off. Used for
 * Lead.Next_Follow_Up_Due__c by LeadTriggerHandler, and for Case.Response_Due_Date__c by the
 * email and text case flows through the "End of Working Day" action.
 */
public with sharing class EnrollmentHours {
  // Queried once per transaction, even when Enrollment Hours is missing
  @TestVisible
  private static BusinessHours hours = findEnrollmentHours();

  /**
   * Closing time of the first working day on or after the given day.
   * @param day date and time to start from
   * @return that closing time, or null when there is no day or Enrollment Hours is missing
   */
  public static Datetime endOfWorkingDay(Datetime day) {
    if (day == null || hours == null) {
      return null;
    }
    Datetime opens = BusinessHours.nextStartDate(hours.Id, startOfDay(day));
    Datetime nextOpens = BusinessHours.nextStartDate(hours.Id, startOfDay(opens.addDays(1)));
    Long openMillis = BusinessHours.diff(hours.Id, opens, nextOpens);
    return opens.addSeconds((Integer) (openMillis / 1000));
  }

  /**
   * Flow action for endOfWorkingDay. Keeps the given time if Enrollment Hours is missing.
   * @param requests one per flow interview
   * @return one result per request, in the same order
   */
  @InvocableMethod(
    Label='End of Working Day'
    Description='Closing time (5 pm) of the first Enrollment Hours working day on or after the given date and time. Keeps the given time if Enrollment Hours is missing.'
    Category='Enrollment'
  )
  public static List<Result> endOfWorkingDays(List<Request> requests) {
    List<Result> results = new List<Result>();
    for (Request request : requests) {
      Result result = new Result();
      result.dueAt = endOfWorkingDay(request.day) ?? request.day;
      results.add(result);
    }
    return results;
  }

  /** Flow input. */
  public class Request {
    @InvocableVariable(
      Label='Day'
      Description='Date and time to start from, for example 2 days after the family wrote.'
    )
    public Datetime day;
  }

  /** Flow output. */
  public class Result {
    @InvocableVariable(Label='Due At' Description='Closing time of the first working day on or after Day.')
    public Datetime dueAt;
  }

  private static Datetime startOfDay(Datetime moment) {
    String tz = hours.TimeZoneSidKey;
    Integer secondsIntoDay =
      Integer.valueOf(moment.format('H', tz)) * 3600 +
      Integer.valueOf(moment.format('m', tz)) * 60 +
      Integer.valueOf(moment.format('s', tz));
    return moment.addSeconds(-secondsIntoDay);
  }

  private static BusinessHours findEnrollmentHours() {
    List<BusinessHours> found = [
      SELECT Id, TimeZoneSidKey
      FROM BusinessHours
      WHERE Name = 'Enrollment Hours' AND IsActive = TRUE
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    return found.isEmpty() ? null : found[0];
  }
}