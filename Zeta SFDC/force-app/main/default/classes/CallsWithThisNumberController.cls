/**
 * @description SFR-224 "Calls with this number" box: every Zoom call to or from the family's phone
 *              numbers, shown on the lead, guardian, student, application and enrollment pages.
 *              SFR-370: staff add and edit each call's note in the box.
 * @author      Prinsu Khristi
 * @since       2026-11-30
 */
public with sharing class CallsWithThisNumberController {
  private static final String NO_ACCESS = 'Unable to load calls. Check your access to this record, then refresh.';
  private static final String CANNOT_SAVE = 'Unable to save the note. Check your access to this call, then try again.';

  @AuraEnabled(cacheable=true)
  public static List<Call> getCalls(Id recordId) {
    if (!canOpen(recordId)) {
      throw handled(NO_ACCESS);
    }
    return new CallLog().find(familyPhones(recordId));
  }

  // The note is the call activity's Comments, so the Activity section shows the same note. User mode:
  // only someone who can edit the activity there can change it here.
  @AuraEnabled
  public static void saveNote(Id taskId, String note) {
    try {
      Database.update(new Task(Id = taskId, Description = note), AccessLevel.USER_MODE);
    } catch (Exception cannotSave) {
      throw handled(CANNOT_SAVE);
    }
  }

  private static AuraHandledException handled(String message) {
    AuraHandledException error = new AuraHandledException(message);
    error.setMessage(message);
    return error;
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

  // Each family phone, as Zoom saves it, with the name of the person it belongs to.
  private static Map<String, String> familyPhones(Id recordId) {
    Map<String, String> phones = new Map<String, String>();
    Set<Id> people = new Set<Id>();
    Set<Id> applications = new Set<Id>();
    switch on String.valueOf(recordId.getSobjectType()) {
      when 'Lead' {
        Lead lead = [SELECT Name, Phone, MobilePhone FROM Lead WHERE Id = :recordId WITH SYSTEM_MODE];
        addPhone(phones, lead.Phone, lead.Name);
        addPhone(phones, lead.MobilePhone, lead.Name);
        return phones;
      }
      when 'Account' {
        people.add(recordId);
      }
      when 'IndividualApplication' {
        applications.add(recordId);
      }
      when 'AcademicTermEnrollment' {
        AcademicTermEnrollment enrollment = [
          SELECT LearnerAccountId, Individual_Application__c, Primary_Guardian__r.Name, Primary_Guardian__r.Phone,
            Primary_Guardian__r.PersonMobilePhone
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
        SELECT Name, Phone, PersonMobilePhone, Primary_Guardian__r.Name, Primary_Guardian__r.Phone, Primary_Guardian__r.PersonMobilePhone,
          Secondary_Guardian__r.Name, Secondary_Guardian__r.Phone, Secondary_Guardian__r.PersonMobilePhone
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
        Primary_Guardian__r.Name, Primary_Guardian__r.Phone, Primary_Guardian__r.PersonMobilePhone, Secondary_Guardian__r.Name,
        Secondary_Guardian__r.Phone, Secondary_Guardian__r.PersonMobilePhone
      FROM IndividualApplication
      WHERE Id IN :applications OR AccountId IN :people OR Primary_Guardian__c IN :people OR Secondary_Guardian__c IN :people
      WITH SYSTEM_MODE
    ]) {
      // On a guardian's page, only the application phone in that guardian's own slot is theirs.
      Boolean wholeFamily = applications.contains(app.Id) || people.contains(app.AccountId);
      if (wholeFamily || people.contains(app.Primary_Guardian__c)) {
        addPhone(phones, app.Parent_Guardian_1_Phone__c, app.Primary_Guardian__r?.Name);
      }
      if (wholeFamily || people.contains(app.Secondary_Guardian__c)) {
        addPhone(phones, app.Parent_Guardian_2_Phone__c, app.Secondary_Guardian__r?.Name);
      }
      if (wholeFamily) {
        addPhones(phones, app.Primary_Guardian__r);
        addPhones(phones, app.Secondary_Guardian__r);
      }
    }
    return phones;
  }

  private static void addPhones(Map<String, String> phones, Account person) {
    if (person != null) {
      addPhone(phones, person.Phone, person.Name);
      addPhone(phones, person.PersonMobilePhone, person.Name);
    }
  }

  // Zoom saves the family's number as +1XXXXXXXXXX (rarely 1XXXXXXXXXX), while our records hold any
  // format, including 1XXXXXXXXXX. The first person found keeps a shared number: the page's own person
  // comes first.
  private static void addPhone(Map<String, String> phones, String phone, String name) {
    String digits = phone?.replaceAll('\\D', '') ?? '';
    if (digits.length() == 11 && digits.startsWith('1')) {
      digits = digits.substring(1);
    }
    if (digits.length() == 10 && !phones.containsKey('+1' + digits)) {
      phones.put('+1' + digits, name);
      phones.put('1' + digits, name);
    }
  }

  public class Call implements Comparable {
    @AuraEnabled public Id id;
    @AuraEnabled public Datetime startedAt;
    @AuraEnabled public String direction;
    @AuraEnabled public String familyNumber;
    @AuraEnabled public String familyName;
    @AuraEnabled public String staff;
    @AuraEnabled public String result;
    @AuraEnabled public String duration;
    @AuraEnabled public String notes;
    @AuraEnabled public Id taskId;
    @AuraEnabled public Boolean canEditNote;
    @AuraEnabled public String voicemail;
    // Row colour, like a phone's recent calls: in, missed (inbound nobody answered), out, unreached.
    @AuraEnabled public String tone;

    // Newest first by the time shown, which falls back to when Zoom logged the call if it has no ring time.
    public Integer compareTo(Object other) {
      Datetime otherStart = ((Call) other).startedAt;
      return startedAt == otherStart ? 0 : (startedAt > otherStart ? -1 : 1);
    }
  }

  // Without sharing: staff see each other's calls with the family, not only their own.
  private without sharing class CallLog {
    private final Set<String> reachedResults = new Set<String>{ 'answered', 'connected' };

    // Zoom number -> family member's name.
    List<Call> find(Map<String, String> numbers) {
      List<Call> calls = new List<Call>();
      if (numbers.isEmpty()) {
        return calls;
      }
      List<ZVC__Zoom_Call_Log__c> logs = [
        SELECT Id, CreatedDate, ZVC__Ring_Start_Time__c, ZVC__Call_Type__c, ZVC__Caller_Phone_Number__c, ZVC__Callee_Phone_Number__c,
          ZVC__Call_Result__c, ZVC__Call_Duration__c, ZVC__Voice_Mail__c, ZVC__Task_Id__c, OwnerId
        FROM ZVC__Zoom_Call_Log__c
        WHERE ZVC__Caller_Phone_Number__c IN :numbers.keySet() OR ZVC__Callee_Phone_Number__c IN :numbers.keySet()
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
      Set<Id> editable = editableActivities(tasks.keySet());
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
        c.familyName = numbers.get(c.familyNumber);
        c.staff = staff.get(log.OwnerId)?.Name;
        c.result = log.ZVC__Call_Result__c?.replace('_', ' ').capitalize();
        c.duration = log.ZVC__Call_Duration__c;
        Task activity = tasks.get(log.ZVC__Task_Id__c);
        c.notes = activity?.Description;
        c.taskId = activity?.Id;
        c.canEditNote = editable.contains(c.taskId);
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

    // The call activities this user can edit, so the box offers to edit only those notes. At most 200,
    // the limit for one access check.
    Set<Id> editableActivities(Set<Id> taskIds) {
      Set<Id> editable = new Set<Id>();
      if (taskIds.isEmpty() || !Schema.SObjectType.Task.fields.Description.isUpdateable()) {
        return editable;
      }
      for (UserRecordAccess access : [
        SELECT RecordId, HasEditAccess
        FROM UserRecordAccess
        WHERE UserId = :UserInfo.getUserId() AND RecordId IN :taskIds
      ]) {
        if (access.HasEditAccess) {
          editable.add(access.RecordId);
        }
      }
      return editable;
    }
  }
}