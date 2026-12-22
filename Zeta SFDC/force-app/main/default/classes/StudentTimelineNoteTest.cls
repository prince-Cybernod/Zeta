/**
 * @description Tests for adding and tagging in StudentTimelineController (SFR-215 "Student notes and tasks" box).
 *              SeeAllData: Salesforce's Chatter classes don't run in tests without it.
 * @author      Prinsu Khristi
 * @since       2026-12-17
 */
@IsTest(SeeAllData=true)
private class StudentTimelineNoteTest {
  private static final String COLLEAGUE_NAME = 'Pat Timeline Test';
  private static final String FORM_URL = 'https://example.com/form';
  private static final String MOM_EMAIL = 'ana@example.com';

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

  // How the box sends a picked name, and how the list shows it.
  private static String tagText(Id userId) {
    return '{' + userId + '}';
  }

  private static String tagLink(Id userId) {
    return '<a href="/lightning/r/' + userId + '/view">@' + COLLEAGUE_NAME + '</a>';
  }

  // Adds a note through the box and returns it.
  private static Id addNote(Id recordId, String text) {
    StudentTimelineController.addNote(recordId, text);
    return notes(recordId)[0].Id;
  }

  private static List<FeedItem> notes(Id recordId) {
    return [SELECT Body, Visibility, CreatedById FROM FeedItem WHERE ParentId = :recordId AND Type = 'TextPost'];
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

  private static String webLink(String url, String text) {
    return '<a href="' + url + '">' + text + '</a>';
  }

  private static String bodyShown(Id recordId, Id noteId) {
    return entry(recordId, noteId).body;
  }

  private static String savedBody(Id noteId) {
    return [SELECT Body FROM FeedItem WHERE Id = :noteId].Body;
  }

  // A note the list can't rebuild exactly (a picture, or no tag) shows just as it was saved.
  private static void assertShownAsSaved(Id recordId, Id noteId, String mustKeep) {
    String shown = bodyShown(recordId, noteId);
    Assert.isTrue(shown.contains(mustKeep), 'keeps ' + mustKeep + ': ' + shown);
    Assert.areEqual(savedBody(noteId), shown);
  }

  private static Set<Id> mentioned(List<ConnectApi.MessageSegment> segments) {
    Set<Id> people = new Set<Id>();
    for (ConnectApi.MessageSegment segment : segments) {
      if (segment instanceof ConnectApi.MentionSegment) {
        people.add(((ConnectApi.MentionSegment) segment).record.id);
      }
    }
    return people;
  }

  // Staff search can't run in tests, so it returns these people for the letters "time".
  private static void searchFinds(Id recordId, Set<Id> userIds) {
    ConnectApi.MentionCompletionPage found = new ConnectApi.MentionCompletionPage();
    found.mentionCompletions = new List<ConnectApi.MentionCompletion>();
    for (User person : [SELECT Name FROM User WHERE Id IN :userIds]) {
      ConnectApi.MentionCompletion completion = new ConnectApi.MentionCompletion();
      completion.recordId = person.Id;
      completion.name = person.Name;
      found.mentionCompletions.add(completion);
    }
    ConnectApi.Mentions.setTestGetMentionCompletions(null, 'time', recordId, ConnectApi.MentionCompletionType.User, 0, 5, found);
  }

  private static void assertError(AuraHandledException error, String expected) {
    Assert.isTrue(error.getMessage().contains(expected), error.getMessage());
  }

  // Saves a formatted note, the way the standard Chatter box does.
  private static Id postHtml(Id recordId, String html) {
    FeedItem note = new FeedItem(ParentId = recordId, IsRichText = true, Body = html);
    insert note;
    return note.Id;
  }

  // Posts the parts as given, the way the standard Chatter box saves a note with formatting.
  private static Id post(Id recordId, List<ConnectApi.MessageSegmentInput> parts) {
    ConnectApi.FeedItemInput note = new ConnectApi.FeedItemInput();
    note.subjectId = recordId;
    note.body = new ConnectApi.MessageBodyInput();
    note.body.messageSegments = parts;
    return ConnectApi.ChatterFeeds.postFeedElement(null, note).id;
  }

  private static ConnectApi.TextSegmentInput text(String text) {
    ConnectApi.TextSegmentInput part = new ConnectApi.TextSegmentInput();
    part.text = text;
    return part;
  }

  private static ConnectApi.MentionSegmentInput tag(Id userId) {
    ConnectApi.MentionSegmentInput part = new ConnectApi.MentionSegmentInput();
    part.id = userId;
    return part;
  }

  private static ConnectApi.MarkupBeginSegmentInput linkStart(String url) {
    ConnectApi.MarkupBeginSegmentInput part = new ConnectApi.MarkupBeginSegmentInput();
    part.markupType = ConnectApi.MarkupType.Hyperlink;
    part.url = url;
    return part;
  }

  private static ConnectApi.MarkupEndSegmentInput linkEnd() {
    ConnectApi.MarkupEndSegmentInput part = new ConnectApi.MarkupEndSegmentInput();
    part.markupType = ConnectApi.MarkupType.Hyperlink;
    return part;
  }

  private static ConnectApi.MarkupBeginSegmentInput markupStart(ConnectApi.MarkupType type) {
    ConnectApi.MarkupBeginSegmentInput part = new ConnectApi.MarkupBeginSegmentInput();
    part.markupType = type;
    return part;
  }

  private static ConnectApi.MarkupEndSegmentInput markupEnd(ConnectApi.MarkupType type) {
    ConnectApi.MarkupEndSegmentInput part = new ConnectApi.MarkupEndSegmentInput();
    part.markupType = type;
    return part;
  }

  // The people the Edit box knows are tagged in the note.
  private static Set<Id> taggedInBox(StudentTimelineController.Entry note) {
    Set<Id> people = new Set<Id>();
    for (StudentTimelineController.Person person : note.tagged) {
      people.add(person.id);
    }
    return people;
  }

  private static ConnectApi.InlineImageSegmentInput picture() {
    ContentVersion file = new ContentVersion(
      Title = 'Sfrtest picture',
      PathOnClient = 'sfrtest.png',
      VersionData = EncodingUtil.base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==')
    );
    insert file;
    ConnectApi.InlineImageSegmentInput part = new ConnectApi.InlineImageSegmentInput();
    part.fileId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :file.Id].ContentDocumentId;
    return part;
  }

  @IsTest
  static void addedNoteIsStaffOnlyAndShowsInTheList() {
    Id studentId = newStudent();
    StudentTimelineController.addNote(studentId, 'Mom asked about the bus\nand lunch');
    List<FeedItem> saved = notes(studentId);
    Assert.areEqual(1, saved.size(), 'saved once, on the record the page shows');
    Assert.areEqual('InternalUsers', saved[0].Visibility, 'parents in the portal never see it');
    Assert.areEqual(UserInfo.getUserId(), saved[0].CreatedById, 'author');
    Assert.areEqual('Mom asked about the bus<br>and lunch', bodyShown(studentId, saved[0].Id), 'line breaks are kept');
  }

  @IsTest
  static void taggedPersonIsMentioned() {
    Id studentId = newStudent();
    User colleague = newUser('Standard User');
    Id noteId = addNote(studentId, 'Hi ' + tagText(colleague.Id) + ', please call mom');
    Assert.isTrue(savedBody(noteId).contains('Hi @' + COLLEAGUE_NAME + ', please call mom'), savedBody(noteId));
    Assert.areEqual(
      new Set<Id>{ colleague.Id },
      mentioned(ConnectApi.ChatterFeeds.getFeedElement(null, noteId).body.messageSegments),
      'a real tag, not just the name'
    );
    Assert.areEqual('Hi ' + tagLink(colleague.Id) + ', please call mom', bodyShown(studentId, noteId), 'the tag shows as a link');
  }

  @IsTest
  static void searchSaysWhoCanOpenTheRecord() {
    Id studentId = newStudent();
    User outsider = newUser('Minimum Access - Salesforce');
    searchFinds(studentId, new Set<Id>{ UserInfo.getUserId(), outsider.Id });
    Map<Id, Boolean> canOpen = new Map<Id, Boolean>();
    for (StudentTimelineController.Person person : StudentTimelineController.findStaff(studentId, 'time')) {
      canOpen.put(person.id, person.canOpen);
    }
    Assert.areEqual(new Map<Id, Boolean>{ UserInfo.getUserId() => true, outsider.Id => false }, canOpen);
  }

  @IsTest
  static void searchWithoutARecordGetsAHandledError() {
    searchFinds(null, new Set<Id>{ UserInfo.getUserId() });
    try {
      StudentTimelineController.findStaff(null, 'time');
      Assert.fail('Who can be told needs a record to check');
    } catch (AuraHandledException error) {
      assertError(error, 'Unable to search for staff');
    }
  }

  @IsTest
  static void taggedNoteKeepsItsWebLinks() {
    Id studentId = newStudent();
    Id colleagueId = newUser('Standard User').Id;
    Id noteId = addNote(studentId, 'Hi ' + tagText(colleagueId) + ', the form is at ' + FORM_URL + ' or ask ' + MOM_EMAIL);
    Assert.areEqual(
      'Hi ' + tagLink(colleagueId) + ', the form is at ' + webLink(FORM_URL, FORM_URL) + ' or ask ' + webLink('mailto:' + MOM_EMAIL, MOM_EMAIL),
      bodyShown(studentId, noteId)
    );
  }

  @IsTest
  static void taggedFormattedNoteKeepsItsLink() {
    Id studentId = newStudent();
    Id colleagueId = newUser('Standard User').Id;
    Id noteId = post(
      studentId,
      new List<ConnectApi.MessageSegmentInput>{ tag(colleagueId), text(' see '), linkStart(FORM_URL), text('the form'), linkEnd() }
    );
    String shown = bodyShown(studentId, noteId);
    Assert.isTrue(shown.contains(tagLink(colleagueId)), shown);
    Assert.isTrue(shown.contains(webLink(FORM_URL, 'the form')), shown);
  }

  @IsTest
  static void taggedNoteWithAPictureIsShownAsSaved() {
    Id studentId = newStudent();
    Id noteId = post(studentId, new List<ConnectApi.MessageSegmentInput>{ tag(UserInfo.getUserId()), text(' see the picture'), picture() });
    assertShownAsSaved(studentId, noteId, '<img');
  }

  @IsTest
  static void formattedNoteWithAnEmailButNoTagIsShownAsSaved() {
    Id studentId = newStudent();
    // An email address has an @ but is not a tag.
    Id noteId = postHtml(studentId, '<p>Form: ' + webLink(FORM_URL, 'link') + '. Mom: ' + MOM_EMAIL + '</p>');
    assertShownAsSaved(studentId, noteId, 'href="' + FORM_URL + '"');
  }

  @IsTest
  static void emptyNoteGetsAHandledError() {
    try {
      StudentTimelineController.addNote(newStudent(), '');
      Assert.fail('An empty note must not save');
    } catch (AuraHandledException error) {
      assertError(error, 'Unable to save the note');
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
        assertError(error, 'access');
      }
    }
    Assert.isTrue(notes(studentId).isEmpty(), 'nothing saved');
  }

  @IsTest
  static void replyIsSavedUnderTheNoteWithItsTag() {
    Id studentId = newStudent();
    User colleague = newUser('Standard User');
    Id noteId = addNote(studentId, 'Mom called');
    StudentTimelineController.addReply(noteId, 'Thanks ' + tagText(colleague.Id));
    List<FeedComment> replies = [SELECT CommentBody FROM FeedComment WHERE FeedItemId = :noteId];
    Assert.areEqual(1, replies.size(), 'saved once, under the note');
    Assert.isTrue(replies[0].CommentBody.contains('Thanks @' + COLLEAGUE_NAME), replies[0].CommentBody);
    Assert.areEqual(
      new Set<Id>{ colleague.Id },
      mentioned(ConnectApi.ChatterFeeds.getCommentsForFeedElement(null, noteId).items[0].body.messageSegments),
      'a real tag, not just the name'
    );
    List<StudentTimelineController.Entry> shown = entry(studentId, noteId).comments;
    Assert.areEqual(1, shown.size(), 'shows under the note');
    Assert.areEqual('Thanks ' + tagLink(colleague.Id), shown[0].body, 'the tag shows as a link');
  }

  @IsTest
  static void emptyReplyGetsAHandledError() {
    Id noteId = addNote(newStudent(), 'Mom called');
    try {
      StudentTimelineController.addReply(noteId, ' ');
      Assert.fail('An empty reply must not save');
    } catch (AuraHandledException error) {
      assertError(error, 'Unable to save the reply');
    }
  }

  @IsTest
  static void likeIsSavedAndShown() {
    Id studentId = newStudent();
    Id noteId = addNote(studentId, 'Mom called');
    StudentTimelineController.setLike(noteId, true);
    Assert.isTrue(entry(studentId, noteId).likedByMe, 'liked');
    Assert.areEqual(1, entry(studentId, noteId).likeCount);
    StudentTimelineController.setLike(noteId, false);
    Assert.isFalse(entry(studentId, noteId).likedByMe, 'unliked');
    Assert.areEqual(0, entry(studentId, noteId).likeCount);
  }

  @IsTest
  static void writerEditsTheirNoteAndTheTagStaysReal() {
    Id studentId = newStudent();
    User colleague = newUser('Standard User');
    Id noteId = addNote(studentId, 'Mom called ' + tagText(colleague.Id));
    StudentTimelineController.Entry note = entry(studentId, noteId);
    Assert.areEqual('Mom called @' + COLLEAGUE_NAME, note.editText, 'the Edit box shows the tag as the name');
    Assert.areEqual(new Set<Id>{ colleague.Id }, taggedInBox(note), 'and knows who it is');
    StudentTimelineController.editNote(noteId, 'Mom called back, ' + tagText(colleague.Id) + ' please call');
    Assert.areEqual(1, notes(studentId).size(), 'changed, not added');
    Assert.areEqual(
      new Set<Id>{ colleague.Id },
      mentioned(ConnectApi.ChatterFeeds.getFeedElement(null, noteId).body.messageSegments),
      'still a real tag, not just the name'
    );
    Assert.areEqual('Mom called back, ' + tagLink(colleague.Id) + ' please call', bodyShown(studentId, noteId));
  }

  @IsTest
  static void onlyTheWriterCanEditANote() {
    Id studentId = newStudent();
    FeedItem theirs = new FeedItem(ParentId = studentId, Body = 'Written by a colleague');
    System.runAs(newUser('Standard User')) {
      insert theirs;
    }
    Assert.isNull(entry(studentId, theirs.Id).editText, 'no Edit on a colleague\'s note');
    try {
      StudentTimelineController.editNote(theirs.Id, 'Changed');
      Assert.fail('Only the writer may change a note, even an admin who could');
    } catch (AuraHandledException error) {
      assertError(error, 'Only the person who wrote a note can change it');
    }
    Assert.areEqual('Written by a colleague', savedBody(theirs.Id), 'unchanged');
  }

  @IsTest
  static void writerEditsTheirCommentAndTheTagStaysReal() {
    Id studentId = newStudent();
    User colleague = newUser('Standard User');
    Id noteId = addNote(studentId, 'Mom called');
    StudentTimelineController.addReply(noteId, 'Thanks ' + tagText(colleague.Id));
    StudentTimelineController.Entry reply = entry(studentId, noteId).comments[0];
    Assert.areEqual('Thanks @' + COLLEAGUE_NAME, reply.editText, 'the Edit box shows the tag as the name');
    Assert.areEqual(new Set<Id>{ colleague.Id }, taggedInBox(reply), 'and knows who it is');
    StudentTimelineController.editNote(reply.id, 'Thanks again ' + tagText(colleague.Id));
    Assert.areEqual(1, [SELECT COUNT() FROM FeedComment WHERE FeedItemId = :noteId], 'changed, not added');
    Assert.areEqual(
      new Set<Id>{ colleague.Id },
      mentioned(ConnectApi.ChatterFeeds.getComment(null, reply.id).body.messageSegments),
      'still a real tag, not just the name'
    );
    Assert.areEqual('Thanks again ' + tagLink(colleague.Id), entry(studentId, noteId).comments[0].body);
  }

  @IsTest
  static void onlyTheWriterCanEditAComment() {
    Id studentId = newStudent();
    Id noteId = addNote(studentId, 'Mom called');
    FeedComment theirs = new FeedComment(FeedItemId = noteId, CommentBody = 'Written by a colleague');
    System.runAs(newUser('Standard User')) {
      insert theirs;
    }
    Assert.isNull(entry(studentId, noteId).comments[0].editText, 'no Edit on a colleague\'s comment');
    try {
      StudentTimelineController.editNote(theirs.Id, 'Changed');
      Assert.fail('Only the writer may change a comment, even an admin who could');
    } catch (AuraHandledException error) {
      assertError(error, 'Only the person who wrote a note can change it');
    }
    Assert.areEqual('Written by a colleague', [SELECT CommentBody FROM FeedComment WHERE Id = :theirs.Id].CommentBody, 'unchanged');
  }

  @IsTest
  static void emptyEditGetsAHandledError() {
    Id noteId = addNote(newStudent(), 'Mom called');
    try {
      StudentTimelineController.editNote(noteId, ' ');
      Assert.fail('An edit must not empty the note');
    } catch (AuraHandledException error) {
      assertError(error, 'Unable to save the note');
    }
    Assert.areEqual('Mom called', savedBody(noteId), 'unchanged');
  }

  @IsTest
  static void noteWithParagraphsIsEditedAsLines() {
    Id studentId = newStudent();
    User colleague = newUser('Standard User');
    // How the standard Chatter box saves two lines.
    Id noteId = post(
      studentId,
      new List<ConnectApi.MessageSegmentInput>{
        markupStart(ConnectApi.MarkupType.Paragraph),
        text('Line one for '),
        tag(colleague.Id),
        markupEnd(ConnectApi.MarkupType.Paragraph),
        markupStart(ConnectApi.MarkupType.Paragraph),
        text('Line two'),
        markupEnd(ConnectApi.MarkupType.Paragraph)
      }
    );
    Assert.areEqual('Line one for @' + COLLEAGUE_NAME + '\nLine two', entry(studentId, noteId).editText);
    StudentTimelineController.editNote(noteId, 'Line one for ' + tagText(colleague.Id) + '\nLine three');
    Assert.areEqual('Line one for ' + tagLink(colleague.Id) + '<br>Line three', bodyShown(studentId, noteId));
  }

  @IsTest
  static void groupTagStaysRealAfterAnEdit() {
    Id studentId = newStudent();
    CollaborationGroup team = new CollaborationGroup(Name = 'Sfrtest Timeline Team', CollaborationType = 'Public');
    insert team;
    Id noteId = post(studentId, new List<ConnectApi.MessageSegmentInput>{ text('For '), tag(team.Id) });
    Assert.areEqual('For @Sfrtest Timeline Team', entry(studentId, noteId).editText);
    StudentTimelineController.editNote(noteId, 'Again for ' + tagText(team.Id));
    Assert.areEqual(new Set<Id>{ team.Id }, mentioned(ConnectApi.ChatterFeeds.getFeedElement(null, noteId).body.messageSegments));
  }

  @IsTest
  static void noteTheBoxCannotKeepWholeIsNotEditedThere() {
    Id studentId = newStudent();
    // First: addNote finds a note as the only one on the record.
    Id typedLinks = addNote(studentId, 'Form at ' + FORM_URL + ' or ask ' + MOM_EMAIL);
    Id bold = post(
      studentId,
      new List<ConnectApi.MessageSegmentInput>{ markupStart(ConnectApi.MarkupType.Bold), text('Urgent'), markupEnd(ConnectApi.MarkupType.Bold) }
    );
    Id linked = post(studentId, new List<ConnectApi.MessageSegmentInput>{ text('see '), linkStart(FORM_URL), text('the form'), linkEnd() });
    FeedItem question = new FeedItem(ParentId = studentId, Type = 'QuestionPost', Title = 'Does she need a bus?', Body = 'Mom asked');
    insert question;
    Assert.isNull(entry(studentId, bold).editText, 'bold would be lost');
    Assert.isNull(entry(studentId, linked).editText, 'the link behind the words would be lost');
    Assert.isNull(entry(studentId, question.Id).editText, 'the question title would be lost');
    Assert.areEqual('Form at ' + FORM_URL + ' or ask ' + MOM_EMAIL, entry(studentId, typedLinks).editText, 'typed links are just text');
  }

  @IsTest
  static void staffWhoCannotEditPostsGetNoEditBox() {
    Id studentId = newStudent();
    FeedItem mine = new FeedItem(ParentId = studentId, Body = 'My note');
    // Outreach & Enrollment staff: their profile lacks "Edit My Own Posts", so Salesforce would not save the change.
    User noEdit = newUser('Zeta Standard User');
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert new PermissionSetAssignment(
        AssigneeId = noEdit.Id,
        PermissionSetGroupId = [SELECT Id FROM PermissionSetGroup WHERE DeveloperName = 'Zeta_Outreach_Enrollment'].Id
      );
    }
    System.runAs(noEdit) {
      insert mine;
      FeedComment myReply = new FeedComment(FeedItemId = mine.Id, CommentBody = 'My reply');
      insert myReply;
      StudentTimelineController.Entry note = entry(studentId, mine.Id);
      Assert.isNull(note.editText, 'no Edit on their note');
      Assert.isNull(note.comments[0].editText, 'no Edit on their comment either');
    }
  }
}
