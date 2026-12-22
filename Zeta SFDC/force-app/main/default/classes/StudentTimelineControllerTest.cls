/**
 * @description Tests for StudentTimelineController (SFR-215 "Student notes and tasks" box).
 * @author      Prinsu Khristi
 * @since       2026-12-17
 */
@IsTest
private class StudentTimelineControllerTest {
  private static Account person(String firstName, String recordType) {
    return new Account(
      FirstName = firstName,
      LastName = 'Timeline Test',
      PersonBirthdate = Date.newInstance(2017, 1, 1),
      RecordTypeId = Account.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
        .getRecordTypeInfosByDeveloperName()
        .get(recordType)
        .getRecordTypeId()
    );
  }

  private static User newUser(String profileName, String alias) {
    User person = new User(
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
    insert person;
    return person;
  }

  private static FeedItem post(Id parentId, String body) {
    return new FeedItem(ParentId = parentId, Body = body);
  }

  private static Id addPost(Id parentId, String body) {
    FeedItem saved = post(parentId, body);
    insert saved;
    return saved.Id;
  }

  private static Id applicationId(String firstName) {
    return [SELECT Id FROM IndividualApplication WHERE Account.FirstName = :firstName AND Account.LastName = 'Timeline Test'].Id;
  }

  private static void assertNoAccess(Id recordId, String why) {
    try {
      StudentTimelineController.getTimeline(recordId);
      Assert.fail(why);
    } catch (AuraHandledException error) {
      Assert.isTrue(error.getMessage().contains('access'), error.getMessage());
    }
  }

  private static Id accountId(String firstName) {
    return [SELECT Id FROM Account WHERE FirstName = :firstName AND LastName = 'Timeline Test'].Id;
  }

  private static Set<String> texts(Id recordId) {
    Set<String> found = new Set<String>();
    for (StudentTimelineController.Entry entry : StudentTimelineController.getTimeline(recordId)) {
      found.add(entry.body ?? entry.subject);
    }
    return found;
  }

  private static Id contactId(Id accountId) {
    return [SELECT PersonContactId FROM Account WHERE Id = :accountId].PersonContactId;
  }

  private static Map<Id, StudentTimelineController.Entry> entriesById(Id recordId) {
    Map<Id, StudentTimelineController.Entry> found = new Map<Id, StudentTimelineController.Entry>();
    for (StudentTimelineController.Entry entry : StudentTimelineController.getTimeline(recordId)) {
      found.put(entry.id, entry);
    }
    return found;
  }

  // Maya and Leo are siblings: One is Guardian 1 of both, Two is Guardian 2 of Maya only.
  // Every record holds one post that names it.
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
    Account one = person('One', 'Guardian');
    Account two = person('Two', 'Guardian');
    insert new List<Account>{ one, two };
    Account maya = person('Maya', 'Student');
    maya.Primary_Guardian__c = one.Id;
    // Leo's guardian is only on his application, as for students created by staff.
    Account leo = person('Leo', 'Student');
    insert new List<Account>{ maya, leo };
    ApplicationTimeline timeline = new ApplicationTimeline(
      Name = 'Timeline test',
      ApplicationOpenDate = Date.today().addDays(-1),
      ApplicationCloseDate = Date.today().addDays(1)
    );
    insert timeline;
    IndividualApplication mayaApp = new IndividualApplication(
      AccountId = maya.Id,
      Category = 'Education',
      Status = 'Applied',
      Application_Timeline__c = timeline.Id,
      Primary_Guardian__c = one.Id,
      Secondary_Guardian__c = two.Id
    );
    IndividualApplication leoApp = mayaApp.clone();
    leoApp.AccountId = leo.Id;
    leoApp.Secondary_Guardian__c = null;
    insert new List<IndividualApplication>{ mayaApp, leoApp };
    AcademicTerm term = new AcademicTerm(Name = 'Timeline test term');
    insert term;
    AcademicTermEnrollment enrollment = new AcademicTermEnrollment(
      LearnerAccountId = maya.Id,
      LearnerContactId = [SELECT PersonContactId FROM Account WHERE Id = :maya.Id].PersonContactId,
      AcademicTermId = term.Id,
      Individual_Application__c = mayaApp.Id
    );
    insert enrollment;
    insert new List<FeedItem>{
      post(maya.Id, 'on Maya'),
      post(mayaApp.Id, 'on Maya application'),
      post(enrollment.Id, 'on Maya enrollment'),
      post(one.Id, 'on One'),
      post(two.Id, 'on Two'),
      post(leo.Id, 'on Leo'),
      post(leoApp.Id, 'on Leo application')
    };
  }

  @IsTest
  static void studentApplicationAndEnrollmentPagesShowTheSameTimeline() {
    Id mayaId = accountId('Maya');
    Set<String> expected = new Set<String>{ 'on Maya', 'on Maya application', 'on Maya enrollment', 'on One', 'on Two' };
    Assert.areEqual(expected, texts(mayaId), 'student page');
    Assert.areEqual(expected, texts(applicationId('Maya')), 'application page');
    Assert.areEqual(expected, texts([SELECT Id FROM AcademicTermEnrollment WHERE LearnerAccountId = :mayaId].Id), 'enrollment page');
  }

  @IsTest
  static void guardianPageShowsAllTheirChildrenButNotTheOtherGuardian() {
    Assert.areEqual(
      new Set<String>{ 'on One', 'on Maya', 'on Maya application', 'on Maya enrollment', 'on Leo', 'on Leo application' },
      texts(accountId('One'))
    );
  }

  @IsTest
  static void showsOpenAndCompletedTasksButNotBareCallsOrEmails() {
    Id mayaId = accountId('Maya');
    Id appId = applicationId('Maya');
    // A completed task shows even with no notes; a call with no notes is in the calls box instead.
    Task closedTask = new Task(WhatId = appId, Subject = 'Send the bus form', Status = 'Completed', TaskSubtype = 'Task');
    Task bareCall = new Task(WhatId = appId, Subject = 'Call without notes', Status = 'Completed', TaskSubtype = 'Call');
    insert new List<Task>{
      closedTask,
      bareCall,
      new Task(WhatId = appId, Subject = 'Open task', Status = 'Not Started', ActivityDate = Date.today()),
      new Task(WhoId = contactId(mayaId), Subject = 'Call', Status = 'Completed', TaskSubtype = 'Call', Description = 'Mom will call back'),
      new Task(WhatId = appId, Subject = 'Email: Thank you', Status = 'Completed', TaskSubtype = 'Email', Description = 'Automatic email')
    };
    Set<String> found = texts(mayaId);
    Assert.isTrue(found.contains('Open task'), 'open task');
    Assert.isTrue(found.contains('Mom will call back'), 'completed call with notes');
    Assert.isFalse(found.contains('Automatic email'), 'logged email');
    Map<Id, StudentTimelineController.Entry> entries = entriesById(mayaId);
    Assert.isTrue(entries.containsKey(closedTask.Id), 'completed task without notes');
    Assert.isFalse(entries.get(closedTask.Id).isOpen, 'shown as closed');
    Assert.isFalse(entries.containsKey(bareCall.Id), 'completed call without notes');
  }

  @IsTest
  static void taskShowsItsRecordDueDateAndOwner() {
    Id mayaId = accountId('Maya');
    Id oneId = accountId('One');
    Id appId = applicationId('Maya');
    Task onBoth = new Task(WhatId = appId, WhoId = contactId(oneId), Subject = 'Both', Status = 'Not Started', ActivityDate = Date.today());
    Task onGuardian = new Task(WhoId = contactId(oneId), Subject = 'Call', Status = 'Completed', Description = 'Called mom');
    insert new List<Task>{ onBoth, onGuardian };
    Map<Id, StudentTimelineController.Entry> entries = entriesById(mayaId);
    StudentTimelineController.Entry entry = entries.get(onBoth.Id);
    Assert.areEqual(appId, entry.sourceId, 'the application comes before the person');
    Assert.isTrue(entry.isOpen, 'open');
    Assert.areEqual(Date.today(), entry.dueDate, 'due date');
    Assert.areEqual(UserInfo.getName(), entry.author, 'owner');
    entry = entries.get(onGuardian.Id);
    Assert.areEqual(oneId, entry.sourceId, 'a task on a person belongs to their account');
    Assert.isFalse(entry.isOpen, 'completed');
    Assert.isNull(entry.dueDate, 'no due date once completed');
  }

  @IsTest
  static void guardianTaskAboutASiblingStaysOffTheOtherChildsPage() {
    Id oneId = accountId('One');
    Id leoAppId = applicationId('Leo');
    Task aboutLeo = new Task(WhatId = leoAppId, WhoId = contactId(oneId), Subject = 'About Leo', Status = 'Not Started');
    insert aboutLeo;
    Assert.isFalse(entriesById(accountId('Maya')).containsKey(aboutLeo.Id), 'sibling page');
    Assert.isTrue(entriesById(accountId('Leo')).containsKey(aboutLeo.Id), 'own page');
    Assert.isTrue(entriesById(oneId).containsKey(aboutLeo.Id), 'guardian page');
  }

  @IsTest
  static void entryHasAuthorSourceCommentsAndSafeText() {
    Id leoId = accountId('Leo');
    Id plainId = addPost(leoId, 'Likes <b>math</b>\nand art');
    insert new FeedComment(FeedItemId = plainId, CommentBody = 'Noted');
    StudentTimelineController.Entry entry = entriesById(leoId).get(plainId);
    Assert.areEqual('Likes &lt;b&gt;math&lt;/b&gt;<br>and art', entry.body, 'plain text is never read as HTML');
    Assert.areEqual(UserInfo.getName(), entry.author);
    Assert.areEqual('Student · Leo Timeline Test', entry.source);
    Assert.areEqual(leoId, entry.sourceId);
    Assert.areEqual(1, entry.comments.size());
    Assert.areEqual('Noted', entry.comments[0].body);
    Assert.areEqual(UserInfo.getName(), entry.comments[0].author);
  }

  @IsTest
  static void questionsShowWithTheirTitle() {
    Id leoId = accountId('Leo');
    FeedItem question = new FeedItem(ParentId = leoId, Type = 'QuestionPost', Title = 'Does Leo need a bus?', Body = 'Mom asked today');
    insert question;
    Assert.areEqual('Does Leo need a bus?', entriesById(leoId).get(question.Id)?.subject);
  }

  @IsTest
  static void newestComesFirst() {
    Id leoId = accountId('Leo');
    FeedItem older = post(leoId, 'older');
    older.CreatedDate = Datetime.now().addDays(-3);
    FeedItem newer = post(leoId, 'newer');
    newer.CreatedDate = Datetime.now().addDays(-2);
    insert new List<FeedItem>{ older, newer };
    List<StudentTimelineController.Entry> entries = StudentTimelineController.getTimeline(leoId);
    Assert.areEqual('newer', entries[entries.size() - 2].body);
    Assert.areEqual('older', entries[entries.size() - 1].body);
  }

  @IsTest
  static void colleagueSeesNotesFromRecordsTheyCannotOpen() {
    Id mayaId = accountId('Maya');
    User colleague = newUser('Standard User', 'timemate');
    System.runAs(colleague) {
      Assert.isTrue(texts(mayaId).contains('on Maya application'), 'Notes are shared between staff');
    }
  }

  @IsTest
  static void userWithoutAccessGetsAHandledError() {
    Id mayaId = accountId('Maya');
    System.runAs(newUser('Minimum Access - Salesforce', 'notime')) {
      assertNoAccess(mayaId, 'A user who cannot open the record must not get its notes');
    }
  }

  @IsTest
  static void longHistoryShowsTheNewestNotesWithoutExtraQueries() {
    Id leoId = accountId('Leo');
    Test.startTest();
    StudentTimelineController.getTimeline(leoId);
    Integer queriesForAFewNotes = Limits.getQueries();
    Test.stopTest();
    List<FeedItem> posts = new List<FeedItem>();
    List<Task> tasks = new List<Task>();
    for (Integer i = 0; i < 250; i++) {
      FeedItem old = post(leoId, 'Bulk note ' + i);
      old.CreatedDate = Datetime.now().addDays(-1);
      posts.add(old);
      tasks.add(new Task(WhatId = leoId, Subject = 'Bulk task ' + i, Status = 'Not Started'));
    }
    insert posts;
    insert tasks;
    addPost(leoId, 'Added last');
    Integer queriesBefore = Limits.getQueries();
    List<StudentTimelineController.Entry> entries = StudentTimelineController.getTimeline(leoId);
    Assert.areEqual(queriesForAFewNotes, Limits.getQueries() - queriesBefore, 'more notes must not mean more queries');
    Assert.areEqual(450, entries.size(), 'the newest 200 notes and every open task');
    Assert.isTrue(texts(leoId).contains('Added last'), 'the newest note is never cut');
  }

  @IsTest
  static void notesOfferRepliesOnlyWhereTheUserCanOpenTheRecord() {
    Id mayaId = accountId('Maya');
    User colleague = newUser('Standard User', 'replymat');
    System.runAs(colleague) {
      Set<Boolean> offered = new Set<Boolean>();
      for (StudentTimelineController.Entry entry : StudentTimelineController.getTimeline(mayaId)) {
        Boolean canOpen = [SELECT RecordId, HasReadAccess FROM UserRecordAccess WHERE UserId = :colleague.Id AND RecordId = :entry.sourceId].HasReadAccess;
        Assert.areEqual(canOpen, entry.canReply, entry.body);
        offered.add(entry.canReply);
      }
      // Applications are private, so a colleague can open Maya's page but not her application.
      Assert.areEqual(new Set<Boolean>{ true, false }, offered, 'some notes offer a reply and some do not');
    }
    for (StudentTimelineController.Entry entry : StudentTimelineController.getTimeline(mayaId)) {
      Assert.isTrue(entry.canReply, 'the owner can reply to ' + entry.body);
    }
  }

  @IsTest
  static void applicationWithNoStudentShowsItsOwnNotes() {
    IndividualApplication noStudent = new IndividualApplication(
      Category = 'Education',
      Status = 'Applied',
      Application_Timeline__c = [SELECT Id FROM ApplicationTimeline].Id
    );
    insert noStudent;
    Id ownId = addPost(noStudent.Id, 'on an application with no student');
    Map<Id, StudentTimelineController.Entry> entries = entriesById(noStudent.Id);
    Assert.areEqual(new Set<Id>{ ownId }, entries.keySet(), 'its own note, and nothing from other families');
    Assert.areEqual('Application ' + [SELECT Name FROM IndividualApplication WHERE Id = :noStudent.Id].Name, entries.get(ownId).source);
  }

  @IsTest
  static void tagsShowAsPlainTextWhenChatterCannotBeRead() {
    // Chatter can't be read in a test without SeeAllData, like when it is down.
    Id leoId = accountId('Leo');
    Id taggedId = addPost(leoId, 'Hi @Pat, please call mom');
    Assert.areEqual('Hi @Pat, please call mom', entriesById(leoId).get(taggedId).body);
  }

  @IsTest
  static void missingRecordGetsAHandledError() {
    Id missing = IndividualApplication.SObjectType.getDescribe().getKeyPrefix() + '000000000000AAA';
    assertNoAccess(missing, 'A record that does not exist has no notes');
  }

  private static EmailMessage email(Id relatedToId, String subject, Integer daysAgo) {
    return new EmailMessage(
      RelatedToId = relatedToId,
      Subject = subject,
      Status = '3',
      FromAddress = 'office@example.com',
      ToAddress = 'parent@example.com',
      MessageDate = Datetime.now().addDays(-daysAgo)
    );
  }

  @IsTest
  static void emailsShowOnlyThisApplicationsEmailsNewestFirst() {
    Id mayaAppId = applicationId('Maya');
    insert new List<EmailMessage>{
      email(mayaAppId, 'older', 3),
      email(mayaAppId, 'newer', 1),
      email(applicationId('Leo'), 'on Leo application', 0)
    };
    List<EmailMessage> emails = StudentTimelineController.getEmails(mayaAppId);
    Assert.areEqual(2, emails.size(), 'only this application\'s emails');
    Assert.areEqual('newer', emails[0].Subject);
    Assert.areEqual('older', emails[1].Subject);
    Assert.areEqual('Sent', emails[0].Status, 'the status label');
    Assert.areEqual('parent@example.com', emails[0].ToAddress);
  }

  @IsTest
  static void emailsCarryAShortPreviewOfTheirText() {
    Id mayaAppId = applicationId('Maya');
    EmailMessage longEmail = email(mayaAppId, 'long', 1);
    longEmail.TextBody = 'Hi  Maya,\n\nThanks ' + 'for applying. '.repeat(50);
    insert new List<EmailMessage>{ longEmail, email(mayaAppId, 'no body', 2) };
    List<EmailMessage> emails = StudentTimelineController.getEmails(mayaAppId);
    Assert.isTrue(emails[0].TextBody.startsWith('Hi Maya, Thanks for applying. for'), 'spaces and lines joined: ' + emails[0].TextBody);
    Assert.areEqual(300, emails[0].TextBody.length(), 'cut to a short preview');
    Assert.isTrue(emails[0].TextBody.endsWith('...'), 'a cut preview says so');
    Assert.isNull(emails[1].TextBody, 'an email with no text has no preview');
  }

  @IsTest
  static void applicationWithNoEmailsShowsAnEmptyList() {
    Assert.areEqual(0, StudentTimelineController.getEmails(applicationId('Leo')).size());
  }

  @IsTest
  static void userWithoutAccessGetsNoEmails() {
    Id mayaAppId = applicationId('Maya');
    insert email(mayaAppId, 'private', 1);
    System.runAs(newUser('Minimum Access - Salesforce', 'nomail')) {
      try {
        StudentTimelineController.getEmails(mayaAppId);
        Assert.fail('A user who cannot open the application must not get its emails');
      } catch (AuraHandledException error) {
        Assert.isTrue(error.getMessage().contains('access'), error.getMessage());
      }
    }
  }
}
