/**
 * @description Tests for CallsWithThisNumberController (SFR-224 "Calls with this number" box).
 * @author      Prinsu Khristi
 * @since       2026-11-30
 */
@IsTest
private class CallsWithThisNumberControllerTest {
  private static final String STAFF_LINE = '+12125550100';

  private static Account person(String firstName, String recordType, String mobile) {
    return new Account(
      FirstName = firstName,
      LastName = 'Calls Test',
      PersonMobilePhone = mobile,
      PersonBirthdate = Date.newInstance(2017, 1, 1),
      RecordTypeId = Account.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
        .getRecordTypeInfosByDeveloperName()
        .get(recordType)
        .getRecordTypeId()
    );
  }

  // The family is the callee on outbound calls and the caller on inbound calls.
  private static ZVC__Zoom_Call_Log__c call(String direction, String familyNumber, Integer minutesAgo) {
    Boolean inbound = direction == 'inbound';
    return new ZVC__Zoom_Call_Log__c(
      ZVC__Call_Type__c = direction,
      ZVC__Caller_Phone_Number__c = inbound ? familyNumber : STAFF_LINE,
      ZVC__Callee_Phone_Number__c = inbound ? STAFF_LINE : familyNumber,
      ZVC__Call_Result__c = inbound ? 'answered' : 'connected',
      ZVC__Call_Duration__c = '01:05',
      ZVC__Ring_Start_Time__c = Datetime.now().addMinutes(-minutesAgo)
    );
  }

  private static Set<String> numbers(List<CallsWithThisNumberController.Call> calls) {
    Set<String> found = new Set<String>();
    for (CallsWithThisNumberController.Call c : calls) {
      found.add(c.familyNumber);
    }
    return found;
  }

  private static User user(String profileName, String alias) {
    return new User(
      ProfileId = [SELECT Id FROM Profile WHERE Name = :profileName LIMIT 1].Id,
      Username = alias + '.' + UserInfo.getOrganizationId() + '@example.invalid',
      Email = alias + '@example.invalid',
      LastName = alias,
      Alias = alias,
      TimeZoneSidKey = 'America/New_York',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
  }

  // Family: guardian One (mobile 0102) is the student's primary guardian and Guardian 1 on the
  // application (with a different phone, 0103); guardian Two (mobile 0105) is Guardian 2.
  @TestSetup
  static void makeFamily() {
    // The Account flow that links a student to their guardian needs these roles.
    insert new List<PartyRoleRelation>{
      new PartyRoleRelation(
        Name = 'Student-Guardian-CCR',
        RoleName = 'Student',
        RelatedRoleName = 'Guardian',
        RelationshipObjectName = 'Contact_Contact_Relationship',
        ShouldCreaInversRoleAuto = false
      ),
      new PartyRoleRelation(
        Name = 'Guardian-Student-CCR',
        RoleName = 'Guardian',
        RelatedRoleName = 'Student',
        RelationshipObjectName = 'Contact_Contact_Relationship',
        ShouldCreaInversRoleAuto = false
      )
    };
    Account guardianOne = person('One', 'Guardian', '2125550102');
    Account guardianTwo = person('Two', 'Guardian', '(212) 555-0105');
    insert new List<Account>{ guardianOne, guardianTwo };
    Account student = person('Student', 'Student', null);
    student.Primary_Guardian__c = guardianOne.Id;
    insert student;
    ApplicationTimeline timeline = new ApplicationTimeline(
      Name = 'Calls test timeline',
      ApplicationOpenDate = Date.today().addDays(-1),
      ApplicationCloseDate = Date.today().addDays(1)
    );
    insert timeline;
    IndividualApplication app = new IndividualApplication(
      AccountId = student.Id,
      Category = 'Education',
      Status = 'Applied',
      Application_Timeline__c = timeline.Id,
      Primary_Guardian__c = guardianOne.Id,
      Secondary_Guardian__c = guardianTwo.Id,
      Parent_Guardian_1_Phone__c = '+1 212-555-0103'
    );
    insert app;
    AcademicTerm term = new AcademicTerm(Name = 'Calls test term');
    insert term;
    student = [SELECT PersonContactId FROM Account WHERE Id = :student.Id];
    insert new AcademicTermEnrollment(
      LearnerAccountId = student.Id,
      LearnerContactId = student.PersonContactId,
      AcademicTermId = term.Id,
      Individual_Application__c = app.Id
    );
    insert new List<ZVC__Zoom_Call_Log__c>{
      call('outbound', '+12125550102', 30),
      call('outbound', '+12125550103', 20),
      call('inbound', '+12125550105', 10),
      call('outbound', '+12125550199', 5)
    };
  }

  private static Lead lead(String phone) {
    Lead lead = new Lead(LastName = 'Calls Test', Company = 'Calls Test', Phone = phone);
    insert lead;
    return lead;
  }

  private static Id idOf(String firstName) {
    return [SELECT Id FROM Account WHERE FirstName = :firstName AND LastName = 'Calls Test'].Id;
  }

  @IsTest
  static void guardianPageShowsTheirNumbersAndTheirApplicationPhone() {
    Set<String> found = numbers(CallsWithThisNumberController.getCalls(idOf('One')));

    Assert.areEqual(new Set<String>{ '+12125550102', '+12125550103' }, found, 'Own mobile + Guardian 1 phone');
  }

  @IsTest
  static void secondGuardianPageShowsOnlyTheirOwnNumber() {
    Set<String> found = numbers(CallsWithThisNumberController.getCalls(idOf('Two')));

    Assert.areEqual(new Set<String>{ '+12125550105' }, found, 'A "(212) 555-0105" mobile matches Zoom +12125550105');
  }

  @IsTest
  static void studentApplicationAndEnrollmentPagesShowTheWholeFamily() {
    Set<String> family = new Set<String>{ '+12125550102', '+12125550103', '+12125550105' };
    IndividualApplication app = [SELECT Id FROM IndividualApplication WHERE Application_Timeline__r.Name = 'Calls test timeline'];
    AcademicTermEnrollment ate = [SELECT Id FROM AcademicTermEnrollment WHERE Individual_Application__c = :app.Id];

    Assert.areEqual(family, numbers(CallsWithThisNumberController.getCalls(idOf('Student'))), 'Student');
    Assert.areEqual(family, numbers(CallsWithThisNumberController.getCalls(app.Id)), 'Application');
    Assert.areEqual(family, numbers(CallsWithThisNumberController.getCalls(ate.Id)), 'Enrollment');
  }

  @IsTest
  static void eachCallNamesTheFamilyMemberWhoseNumberItIs() {
    Map<String, String> names = new Map<String, String>();
    for (CallsWithThisNumberController.Call c : CallsWithThisNumberController.getCalls(idOf('Student'))) {
      names.put(c.familyNumber, c.familyName);
    }

    Assert.areEqual('One Calls Test', names.get('+12125550102'), 'Guardian One\'s own mobile');
    Assert.areEqual('One Calls Test', names.get('+12125550103'), 'Guardian 1 phone on the application belongs to guardian One');
    Assert.areEqual('Two Calls Test', names.get('+12125550105'), 'Guardian Two\'s own mobile');
    Assert.areEqual('Two Calls Test', CallsWithThisNumberController.getCalls(idOf('Two'))[0].familyName, 'Guardian Two\'s own page');
  }

  @IsTest
  static void leadPageShowsCallDetailsNewestFirst() {
    Lead lead = lead('(212) 555-0101');
    Task notes = new Task(Subject = 'Call', TaskSubtype = 'Call', WhoId = lead.Id, Description = 'Asked about K tours');
    insert notes;
    ZVC__Zoom_Call_Log__c older = call('outbound', '+12125550101', 60);
    ZVC__Zoom_Call_Log__c newer = call('inbound', '+12125550101', 1);
    newer.ZVC__Task_Id__c = notes.Id;
    newer.ZVC__Voice_Mail__c = 'https://applications.zoom.us/voicemail/1';
    insert new List<ZVC__Zoom_Call_Log__c>{ older, newer };

    List<CallsWithThisNumberController.Call> calls = CallsWithThisNumberController.getCalls(lead.Id);

    Assert.areEqual(2, calls.size(), 'Only the two calls with the lead number');
    CallsWithThisNumberController.Call first = calls[0];
    Assert.areEqual(newer.Id, first.id, 'Newest first');
    Assert.areEqual('Inbound', first.direction, 'Direction');
    Assert.areEqual('+12125550101', first.familyNumber, 'Caller is the family on inbound calls');
    Assert.areEqual(UserInfo.getName(), first.staff, 'Staff member who owns the call');
    Assert.areEqual([SELECT Name FROM Lead WHERE Id = :lead.Id].Name, first.familyName, 'Lead whose number it is');
    Assert.areEqual('Answered', first.result, 'Result');
    Assert.areEqual('01:05', first.duration, 'Length');
    Assert.areEqual('Asked about K tours', first.notes, 'Notes come from the call task');
    Assert.areEqual(newer.ZVC__Voice_Mail__c, first.voicemail, 'Voicemail link');
    Assert.areEqual('in', first.tone, 'Answered inbound call');
    Assert.areEqual('Outbound', calls[1].direction, 'Older outbound call second');
    Assert.areEqual('out', calls[1].tone, 'Connected outbound call');
    Assert.isNull(calls[1].taskId, 'Call with no activity');
    Assert.isFalse(calls[1].canEditNote, 'No activity, so there is no note to edit');
  }

  @IsTest
  static void staffMemberEditsTheCallNoteInTheBox() {
    Lead lead = lead('2125550115');
    Task activity = new Task(Subject = 'Call', TaskSubtype = 'Call', WhoId = lead.Id, Description = 'First note');
    insert activity;
    ZVC__Zoom_Call_Log__c log = call('outbound', '+12125550115', 1);
    log.ZVC__Task_Id__c = activity.Id;
    insert log;
    CallsWithThisNumberController.Call before = CallsWithThisNumberController.getCalls(lead.Id)[0];

    CallsWithThisNumberController.saveNote(before.taskId, 'Mom asked for a call back after 5pm');

    Assert.areEqual(activity.Id, before.taskId, 'The call activity that holds the note');
    Assert.isTrue(before.canEditNote, 'The call owner can edit the note');
    Assert.areEqual(
      'Mom asked for a call back after 5pm',
      CallsWithThisNumberController.getCalls(lead.Id)[0].notes,
      'Saved on the call activity, so the box shows it'
    );
  }

  @IsTest
  static void noteCannotBeEditedWithoutEditAccessToTheActivity() {
    User colleague = user('Standard User', 'notemate');
    insert colleague;
    Lead lead = lead('2125550116');
    // A call activity linked to no record: only its owner can edit it.
    Task activity = new Task(Subject = 'Call', TaskSubtype = 'Call', Description = 'Owner note');
    insert activity;
    ZVC__Zoom_Call_Log__c log = call('outbound', '+12125550116', 1);
    log.ZVC__Task_Id__c = activity.Id;
    insert log;

    System.runAs(colleague) {
      Assert.isFalse(CallsWithThisNumberController.getCalls(lead.Id)[0].canEditNote, 'No edit button');
      try {
        CallsWithThisNumberController.saveNote(activity.Id, 'Changed');
        Assert.fail('A user who cannot edit the activity must not change its note');
      } catch (AuraHandledException error) {
        Assert.isTrue(error.getMessage().contains('Unable to save'), error.getMessage());
      }
    }
    Assert.areEqual('Owner note', [SELECT Description FROM Task WHERE Id = :activity.Id].Description, 'Note unchanged');
  }

  @IsTest
  static void unansweredCallsAreMissedOrNotConnected() {
    Lead lead = lead('2125550108');
    ZVC__Zoom_Call_Log__c missed = call('inbound', '+12125550108', 2);
    missed.ZVC__Call_Result__c = 'no_answer';
    ZVC__Zoom_Call_Log__c notConnected = call('outbound', '+12125550108', 1);
    notConnected.ZVC__Call_Result__c = 'call_failed';
    insert new List<ZVC__Zoom_Call_Log__c>{ missed, notConnected };

    List<CallsWithThisNumberController.Call> calls = CallsWithThisNumberController.getCalls(lead.Id);

    Assert.areEqual('unreached', calls[0].tone, 'Outbound call that did not connect');
    Assert.areEqual('Call failed', calls[0].result, 'Result shown as words');
    Assert.areEqual('missed', calls[1].tone, 'Inbound call nobody answered');
  }

  @IsTest
  static void callWithoutRingTimeSortsByWhenItWasLogged() {
    Lead lead = lead('2125550110');
    ZVC__Zoom_Call_Log__c hourAgo = call('outbound', '+12125550110', 60);
    ZVC__Zoom_Call_Log__c noRingTime = call('outbound', '+12125550110', 0);
    noRingTime.ZVC__Ring_Start_Time__c = null;
    insert new List<ZVC__Zoom_Call_Log__c>{ hourAgo, noRingTime };

    List<CallsWithThisNumberController.Call> calls = CallsWithThisNumberController.getCalls(lead.Id);

    Assert.areEqual(noRingTime.Id, calls[0].id, 'Logged just now, so it is the newest');
    Assert.areEqual(hourAgo.Id, calls[1].id, 'Rang an hour ago');
  }

  @IsTest
  static void newestCallWithoutRingTimeIsKeptWhenThereAreOver200() {
    Lead lead = lead('2125550111');
    List<ZVC__Zoom_Call_Log__c> logs = new List<ZVC__Zoom_Call_Log__c>();
    for (Integer i = 0; i < 200; i++) {
      logs.add(call('outbound', '+12125550111', 60 + i));
    }
    ZVC__Zoom_Call_Log__c noRingTime = call('outbound', '+12125550111', 0);
    noRingTime.ZVC__Ring_Start_Time__c = null;
    logs.add(noRingTime);
    insert logs;

    List<CallsWithThisNumberController.Call> calls = CallsWithThisNumberController.getCalls(lead.Id);

    Assert.areEqual(200, calls.size(), 'Newest 200 calls');
    Assert.areEqual(noRingTime.Id, calls[0].id, 'Logged just now, so it is in the list and first');
  }

  @IsTest
  static void callWithNoResultCountsAsNotReached() {
    Lead lead = lead('2125550112');
    ZVC__Zoom_Call_Log__c inbound = call('inbound', '+12125550112', 2);
    inbound.ZVC__Call_Result__c = null;
    ZVC__Zoom_Call_Log__c outbound = call('outbound', '+12125550112', 1);
    outbound.ZVC__Call_Result__c = null;
    insert new List<ZVC__Zoom_Call_Log__c>{ inbound, outbound };

    List<CallsWithThisNumberController.Call> calls = CallsWithThisNumberController.getCalls(lead.Id);

    Assert.areEqual('unreached', calls[0].tone, 'Outbound call with no result');
    Assert.areEqual('missed', calls[1].tone, 'Inbound call with no result');
  }

  @IsTest
  static void onlyWebLinksShowAsVoicemail() {
    Lead lead = lead('2125550113');
    ZVC__Zoom_Call_Log__c webLink = call('inbound', '+12125550113', 2);
    webLink.ZVC__Voice_Mail__c = 'https://applications.zoom.us/voicemail/2';
    ZVC__Zoom_Call_Log__c script = call('inbound', '+12125550113', 1);
    script.ZVC__Voice_Mail__c = 'javascript:alert(1)';
    insert new List<ZVC__Zoom_Call_Log__c>{ webLink, script };

    List<CallsWithThisNumberController.Call> calls = CallsWithThisNumberController.getCalls(lead.Id);

    Assert.isNull(calls[0].voicemail, 'Not a web link, so no voicemail button');
    Assert.areEqual(webLink.ZVC__Voice_Mail__c, calls[1].voicemail, 'Zoom web link kept');
  }

  @IsTest
  static void notesFromADeletedTaskDoNotShow() {
    Lead lead = lead('2125550114');
    Task notes = new Task(Subject = 'Call', TaskSubtype = 'Call', WhoId = lead.Id, Description = 'Deleted note');
    insert notes;
    ZVC__Zoom_Call_Log__c log = call('outbound', '+12125550114', 1);
    log.ZVC__Task_Id__c = notes.Id;
    insert log;
    delete notes;

    Assert.isNull(CallsWithThisNumberController.getCalls(lead.Id)[0].notes, 'Deleted task, so no notes');
  }

  @IsTest
  static void familyWithoutNumbersOrCallsGetsNoCalls() {
    Lead emailOnly = new Lead(LastName = 'Calls Test', Company = 'Calls Test', Email = 'calls.test@example.com');
    insert emailOnly;
    Assert.isTrue(CallsWithThisNumberController.getCalls(emailOnly.Id).isEmpty(), 'Lead with no phone number');
    Assert.isTrue(CallsWithThisNumberController.getCalls(lead('2125550109').Id).isEmpty(), 'Lead whose number has no calls');
  }

  @IsTest
  static void anotherStaffMemberSeesTheCall() {
    User colleague = user('Standard User', 'callmate');
    insert colleague;
    Lead lead = lead('2125550106');
    insert call('outbound', '+12125550106', 1);

    System.runAs(colleague) {
      Assert.areEqual(1, CallsWithThisNumberController.getCalls(lead.Id).size(), 'Calls are shared between staff');
    }
  }

  @IsTest
  static void userWithoutAccessGetsAHandledError() {
    User outsider = user('Minimum Access - Salesforce', 'nocalls');
    insert outsider;
    Lead lead = lead('2125550107');

    System.runAs(outsider) {
      try {
        CallsWithThisNumberController.getCalls(lead.Id);
        Assert.fail('A user who cannot open the record must not get its calls');
      } catch (AuraHandledException error) {
        Assert.isTrue(error.getMessage().contains('access'), error.getMessage());
      }
    }
  }
}