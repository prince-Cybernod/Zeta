/**
 * SFR-224 "Calls with this number" box: every Zoom call to or from the family's phone numbers,
 * shown on the lead, guardian, student, application and enrollment pages.
 * The user must be able to open the page's record (checked in user mode). Everything else is read in
 * system mode so a hidden field can't break the box: the family's records with sharing, and only the
 * calls without sharing, because staff see each other's calls.
 */
public with sharing class CallsWithThisNumberController {
  private static final String NO_ACCESS = 'Unable to load calls. Check your access to this record, then refresh.';

  @AuraEnabled(cacheable=true)
  public static List<Call> getCalls(Id recordId) {
    if (!canOpen(recordId)) {
      AuraHandledException handled = new AuraHandledException(NO_ACCESS);
      handled.setMessage(NO_ACCESS);
      throw handled;
    }
    return new CallLog().find(zoomNumbers(familyPhones(recordId)));
  }

  // The user must be able to open the page's record: object access and sharing.
  private static Boolean canOpen(Id recordId) {
    try {
      return !Database.queryWithBinds(
          'SELECT Id FROM ' + recordId.getSobjectType() + ' WHERE Id = :recordId',
          new Map<String, Object>{ 'recordId' => recordId },
          AccessLevel.USER_MODE
        )
        .isEmpty();
    } catch (QueryException noObjectAccess) {
      return false;
    }
  }

  private static Set<String> familyPhones(Id recordId) {
    Set<String> phones = new Set<String>();
    Set<Id> people = new Set<Id>();
    Set<Id> applications = new Set<Id>();
    switch on String.valueOf(recordId.getSobjectType()) {
      when 'Lead' {
        Lead lead = [SELECT Phone, MobilePhone FROM Lead WHERE Id = :recordId WITH SYSTEM_MODE];
        return new Set<String>{ lead.Phone, lead.MobilePhone };
      }
      when 'Account' {
        people.add(recordId);
      }
      when 'IndividualApplication' {
        applications.add(recordId);
      }
      when 'AcademicTermEnrollment' {
        AcademicTermEnrollment enrollment = [
          SELECT LearnerAccountId, Individual_Application__c, Primary_Guardian__r.Phone, Primary_Guardian__r.PersonMobilePhone
          FROM AcademicTermEnrollment
          WHERE Id = :recordId
          WITH SYSTEM_MODE
        ];
        people.add(enrollment.LearnerAccountId);
        applications.add(enrollment.Individual_Application__c);
        addPhones(phones, enrollment.Primary_Guardian__r);
      }
    }
    // A null in an IN list would match every record with that field blank.
    people.remove(null);
    applications.remove(null);
    if (!people.isEmpty()) {
      for (Account person : [
        SELECT Phone, PersonMobilePhone, Primary_Guardian__r.Phone, Primary_Guardian__r.PersonMobilePhone,
          Secondary_Guardian__r.Phone, Secondary_Guardian__r.PersonMobilePhone
        FROM Account
        WHERE Id IN :people
        WITH SYSTEM_MODE
      ]) {
        addPhones(phones, person);
        addPhones(phones, person.Primary_Guardian__r);
        addPhones(phones, person.Secondary_Guardian__r);
      }
    }
    for (IndividualApplication app : [
      SELECT Id, AccountId, Primary_Guardian__c, Secondary_Guardian__c, Parent_Guardian_1_Phone__c, Parent_Guardian_2_Phone__c,
        Primary_Guardian__r.Phone, Primary_Guardian__r.PersonMobilePhone, Secondary_Guardian__r.Phone, Secondary_Guardian__r.PersonMobilePhone
      FROM IndividualApplication
      WHERE Id IN :applications OR AccountId IN :people OR Primary_Guardian__c IN :people OR Secondary_Guardian__c IN :people
      WITH SYSTEM_MODE
    ]) {
      // On a guardian's page, only the application phone in that guardian's own slot is theirs.
      Boolean wholeFamily = applications.contains(app.Id) || people.contains(app.AccountId);
      if (wholeFamily || people.contains(app.Primary_Guardian__c)) {
        phones.add(app.Parent_Guardian_1_Phone__c);
      }
      if (wholeFamily || people.contains(app.Secondary_Guardian__c)) {
        phones.add(app.Parent_Guardian_2_Phone__c);
      }
      if (wholeFamily) {
        addPhones(phones, app.Primary_Guardian__r);
        addPhones(phones, app.Secondary_Guardian__r);
      }
    }
    return phones;
  }

  private static void addPhones(Set<String> phones, Account person) {
    if (person != null) {
      phones.addAll(new List<String>{ person.Phone, person.PersonMobilePhone });
    }
  }

  // Zoom saves the family's number as +1XXXXXXXXXX (rarely 1XXXXXXXXXX), while our records hold any
  // format, including 1XXXXXXXXXX.
  private static Set<String> zoomNumbers(Set<String> phones) {
    Set<String> numbers = new Set<String>();
    for (String phone : phones) {
      String digits = phone?.replaceAll('\\D', '') ?? '';
      if (digits.length() == 11 && digits.startsWith('1')) {
        digits = digits.substring(1);
      }
      if (digits.length() == 10) {
        numbers.addAll(new List<String>{ '+1' + digits, '1' + digits });
      }
    }
    return numbers;
  }

  public class Call implements Comparable {
    @AuraEnabled public Id id;
    @AuraEnabled public Datetime startedAt;
    @AuraEnabled public String direction;
    @AuraEnabled public String familyNumber;
    @AuraEnabled public String staff;
    @AuraEnabled public String result;
    @AuraEnabled public String duration;
    @AuraEnabled public String notes;
    @AuraEnabled public String voicemail;
    // Row colour, like a phone's recent calls: in, missed (inbound nobody answered), out, unreached.
    @AuraEnabled public String tone;

    // Newest first by the time shown, which falls back to when Zoom logged the call if it has no ring time.
    public Integer compareTo(Object other) {
      Datetime otherStart = ((Call) other).startedAt;
      return startedAt == otherStart ? 0 : (startedAt > otherStart ? -1 : 1);
    }
  }

  private without sharing class CallLog {
    private final Set<String> reachedResults = new Set<String>{ 'answered', 'connected' };

    List<Call> find(Set<String> numbers) {
      List<Call> calls = new List<Call>();
      if (numbers.isEmpty()) {
        return calls;
      }
      List<ZVC__Zoom_Call_Log__c> logs = [
        SELECT Id, CreatedDate, ZVC__Ring_Start_Time__c, ZVC__Call_Type__c, ZVC__Caller_Phone_Number__c, ZVC__Callee_Phone_Number__c,
          ZVC__Call_Result__c, ZVC__Call_Duration__c, ZVC__Voice_Mail__c, ZVC__Task_Id__c, OwnerId
        FROM ZVC__Zoom_Call_Log__c
        WHERE ZVC__Caller_Phone_Number__c IN :numbers OR ZVC__Callee_Phone_Number__c IN :numbers
        WITH SYSTEM_MODE
        // Calls with no ring time (rare) are kept, so the newest is never cut; the list is sorted below.
        ORDER BY ZVC__Ring_Start_Time__c DESC NULLS FIRST, CreatedDate DESC
        LIMIT 200
      ];
      if (logs.isEmpty()) {
        return calls;
      }
      Set<String> taskIds = new Set<String>();
      Set<Id> ownerIds = new Set<Id>();
      for (ZVC__Zoom_Call_Log__c log : logs) {
        taskIds.add(log.ZVC__Task_Id__c);
        ownerIds.add(log.OwnerId);
      }
      // ALL ROWS: Salesforce archives tasks after a year, and their notes should still show.
      Map<Id, Task> tasks = new Map<Id, Task>(
        [SELECT Description FROM Task WHERE Id IN :taskIds AND IsDeleted = false WITH SYSTEM_MODE ALL ROWS]
      );
      // Owner.Name comes back blank in tests, so the staff names are read from User directly.
      Map<Id, User> staff = new Map<Id, User>([SELECT Name FROM User WHERE Id IN :ownerIds WITH SYSTEM_MODE]);
      for (ZVC__Zoom_Call_Log__c log : logs) {
        Boolean inbound = log.ZVC__Call_Type__c == 'inbound';
        Boolean reached = reachedResults.contains(log.ZVC__Call_Result__c?.toLowerCase());
        Call c = new Call();
        c.id = log.Id;
        c.startedAt = log.ZVC__Ring_Start_Time__c ?? log.CreatedDate;
        c.direction = log.ZVC__Call_Type__c?.capitalize();
        c.familyNumber = inbound ? log.ZVC__Caller_Phone_Number__c : log.ZVC__Callee_Phone_Number__c;
        c.staff = staff.get(log.OwnerId)?.Name;
        c.result = log.ZVC__Call_Result__c?.replace('_', ' ').capitalize();
        c.duration = log.ZVC__Call_Duration__c;
        c.notes = tasks.get(log.ZVC__Task_Id__c)?.Description;
        // Only a web link becomes the "Play voicemail" button.
        c.voicemail = log.ZVC__Voice_Mail__c?.startsWith('https://') == true ? log.ZVC__Voice_Mail__c : null;
        if (inbound) {
          c.tone = reached ? 'in' : 'missed';
        } else {
          c.tone = reached ? 'out' : 'unreached';
        }
        calls.add(c);
      }
      calls.sort();
      return calls;
    }
  }
}
