/**
 * @description Tests for adding and tagging in StudentTimelineController (SFR-215 "Student notes and tasks" box).
 *              SeeAllData: Salesforce's Chatter classes don't run in tests without it.
 * @author      Prinsu Khristi
 * @since       2026-12-17
 */
@IsTest(SeeAllData=true)
private class StudentTimelineNoteTest {
  private static Id newStudent() {
    Account student = new Account(
      FirstName = 'Note',
      LastName = 'Timeline Test',
      PersonBirthdate = Date.newInstance(2017, 1, 1),
      RecordTypeId = Account.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
        .getRecordTypeInfosByDeveloperName()
        .get('Student')
        .getRecordTypeId()
    );
    insert student;
    return student.Id;
  }

  private static User newUser(String profileName) {
    User person = new User(
      ProfileId = [SELECT Id FROM Profile WHERE Name = :profileName LIMIT 1].Id,
      Username = 'timelinenote.' + UserInfo.getOrganizationId() + '@example.invalid',
      Email = 'timelinenote@example.invalid',
      FirstName = 'Pat',
      LastName = 'Timeline Test',
      Alias = 'timenote',
      TimeZoneSidKey = 'America/New_York',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert person;
    }
    return person;
  }

  // Found by Id: other entries can share the same second, and ties have no set order.
  private static StudentTimelineController.Entry entry(Id recordId, Id entryId) {
    for (StudentTimelineController.Entry entry : StudentTimelineController.getTimeline(recordId)) {
      if (entry.id == entryId) {
        return entry;
      }
    }
    return null;
  }

  private static List<FeedItem> notes(Id recordId) {
    return [SELECT Body, Visibility, CreatedById FROM FeedItem WHERE ParentId = :recordId AND Type = 'TextPost'];
  }

  @IsTest
  static void addedNoteIsStaffOnlyAndShowsInTheList() {
    Id studentId = newStudent();
    StudentTimelineController.addNote(studentId, 'Mom asked about the bus\nand lunch');
    List<FeedItem> saved = notes(studentId);
    Assert.areEqual(1, saved.size(), 'saved once, on the record the page shows');
    Assert.areEqual('InternalUsers', saved[0].Visibility, 'parents in the portal never see it');
    Assert.areEqual(UserInfo.getUserId(), saved[0].CreatedById, 'author');
    Assert.areEqual('Mom asked about the bus<br>and lunch', entry(studentId, saved[0].Id).body, 'line breaks are kept');
  }

  @IsTest
  static void taggedPersonIsMentioned() {
    Id studentId = newStudent();
    User colleague = newUser('Standard User');
    StudentTimelineController.addNote(studentId, 'Hi {' + colleague.Id + '}, please call mom');
    FeedItem saved = notes(studentId)[0];
    Assert.isTrue(saved.Body.contains('Hi @Pat Timeline Test, please call mom'), saved.Body);
    Set<Id> mentioned = new Set<Id>();
    for (ConnectApi.MessageSegment segment : ConnectApi.ChatterFeeds.getFeedElement(null, saved.Id).body.messageSegments) {
      if (segment instanceof ConnectApi.MentionSegment) {
        mentioned.add(((ConnectApi.MentionSegment) segment).record.id);
      }
    }
    Assert.areEqual(new Set<Id>{ colleague.Id }, mentioned, 'a real tag, not just the name');
    Assert.areEqual(
      'Hi <a href="/lightning/r/' + colleague.Id + '/view">@Pat Timeline Test</a>, please call mom',
      entry(studentId, saved.Id).body,
      'the tag shows as a link to the person'
    );
  }

  @IsTest
  static void searchSaysWhoCanOpenTheRecord() {
    Id studentId = newStudent();
    User outsider = newUser('Minimum Access - Salesforce');
    ConnectApi.MentionCompletionPage found = new ConnectApi.MentionCompletionPage();
    found.mentionCompletions = new List<ConnectApi.MentionCompletion>();
    for (User person : [SELECT Name FROM User WHERE Id IN (:UserInfo.getUserId(), :outsider.Id)]) {
      ConnectApi.MentionCompletion completion = new ConnectApi.MentionCompletion();
      completion.recordId = person.Id;
      completion.name = person.Name;
      found.mentionCompletions.add(completion);
    }
    ConnectApi.Mentions.setTestGetMentionCompletions(null, 'time', studentId, ConnectApi.MentionCompletionType.User, 0, 5, found);
    Map<Id, Boolean> canOpen = new Map<Id, Boolean>();
    for (StudentTimelineController.Person person : StudentTimelineController.findStaff(studentId, 'time')) {
      canOpen.put(person.id, person.canOpen);
    }
    Assert.areEqual(new Map<Id, Boolean>{ UserInfo.getUserId() => true, outsider.Id => false }, canOpen);
  }

  @IsTest
  static void emptyNoteGetsAHandledError() {
    try {
      StudentTimelineController.addNote(newStudent(), '');
      Assert.fail('An empty note must not save');
    } catch (AuraHandledException error) {
      Assert.isTrue(error.getMessage().startsWith('Unable to save the note'), error.getMessage());
    }
  }

  @IsTest
  static void userWithoutAccessCannotAddANote() {
    Id studentId = newStudent();
    System.runAs(newUser('Minimum Access - Salesforce')) {
      try {
        StudentTimelineController.addNote(studentId, 'Should not save');
        Assert.fail('A user who cannot open the record must not add a note');
      } catch (AuraHandledException error) {
        Assert.isTrue(error.getMessage().contains('access'), error.getMessage());
      }
    }
    Assert.isTrue(notes(studentId).isEmpty(), 'nothing saved');
  }

  @IsTest
  static void replyIsSavedUnderTheNoteWithItsTag() {
    Id studentId = newStudent();
    User colleague = newUser('Standard User');
    StudentTimelineController.addNote(studentId, 'Mom called');
    Id noteId = notes(studentId)[0].Id;
    StudentTimelineController.addReply(noteId, 'Thanks {' + colleague.Id + '}');
    List<FeedComment> replies = [SELECT CommentBody FROM FeedComment WHERE FeedItemId = :noteId];
    Assert.areEqual(1, replies.size(), 'saved once, under the note');
    Assert.isTrue(replies[0].CommentBody.contains('Thanks @Pat Timeline Test'), replies[0].CommentBody);
    ConnectApi.Comment saved = ConnectApi.ChatterFeeds.getCommentsForFeedElement(null, noteId).items[0];
    Assert.isTrue(saved.body.messageSegments[1] instanceof ConnectApi.MentionSegment, 'a real tag, not just the name');
    List<StudentTimelineController.Entry> shown = entry(studentId, noteId).comments;
    Assert.areEqual(1, shown.size(), 'shows under the note');
    Assert.areEqual('Thanks <a href="/lightning/r/' + colleague.Id + '/view">@Pat Timeline Test</a>', shown[0].body, 'the tag shows as a link');
  }

  @IsTest
  static void emptyReplyGetsAHandledError() {
    Id studentId = newStudent();
    StudentTimelineController.addNote(studentId, 'Mom called');
    try {
      StudentTimelineController.addReply(notes(studentId)[0].Id, ' ');
      Assert.fail('An empty reply must not save');
    } catch (AuraHandledException error) {
      Assert.isTrue(error.getMessage().startsWith('Unable to save the reply'), error.getMessage());
    }
  }

  @IsTest
  static void likeIsSavedAndShown() {
    Id studentId = newStudent();
    StudentTimelineController.addNote(studentId, 'Mom called');
    Id noteId = notes(studentId)[0].Id;
    StudentTimelineController.setLike(noteId, true);
    Assert.isTrue(entry(studentId, noteId).likedByMe, 'liked');
    Assert.areEqual(1, entry(studentId, noteId).likeCount);
    StudentTimelineController.setLike(noteId, false);
    Assert.isFalse(entry(studentId, noteId).likedByMe, 'unliked');
    Assert.areEqual(0, entry(studentId, noteId).likeCount);
  }
}
