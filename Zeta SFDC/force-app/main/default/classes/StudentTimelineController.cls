/**
 * @description SFR-215 "Student notes and tasks" box: the Chatter posts and tasks from all of a student's
 *              records in one list, shown on the student, guardian, application and enrollment pages.
 * @author      Prinsu Khristi
 * @since       2026-12-17
 */
public with sharing class StudentTimelineController {
  private static final String NO_ACCESS = 'Unable to load the notes and tasks. Check your access to this record, then refresh.';
  private static final String NOT_SAVED = 'Unable to save the note. ';
  private static final String NOT_REPLIED = 'Unable to save the reply. ';
  private static final String NOT_FOUND = 'Unable to search for staff. ';
  private static final String NOT_LIKED = 'Unable to save the like. ';
  private static final String NOT_WRITER = 'Only the person who wrote a note can change it.';
  private static final Integer PREVIEW_LENGTH = 300;
  // A tagged person (005) or group (0F9).
  private static final Pattern TAG = Pattern.compile('\\{((?:005|0F9)[A-Za-z0-9]{12}(?:[A-Za-z0-9]{3})?)\\}');
  private static final Pattern WEB_LINK = Pattern.compile('(?i)(https?://|mailto:)');
  private static final Set<SObjectType> STUDENT_RECORDS = new Set<SObjectType>{
    Account.SObjectType,
    IndividualApplication.SObjectType,
    AcademicTermEnrollment.SObjectType
  };

  @AuraEnabled(cacheable=true)
  public static List<Entry> getTimeline(Id recordId) {
    checkAccess(recordId);
    return new Timeline(recordId).entries();
  }

  // The application page's Emails list, in place of the activity timeline.
  @AuraEnabled(cacheable=true)
  public static List<EmailMessage> getEmails(Id recordId) {
    checkAccess(recordId);
    List<EmailMessage> emails = [
      SELECT Subject, FromName, FromAddress, ToAddress, MessageDate, toLabel(Status), Incoming, TextBody
      FROM EmailMessage
      WHERE RelatedToId = :recordId
      WITH USER_MODE
      ORDER BY MessageDate DESC NULLS LAST, CreatedDate DESC
      LIMIT 200
    ];
    // Only a short preview of each email goes to the page, not the whole text.
    for (EmailMessage email : emails) {
      email.TextBody = email.TextBody?.normalizeSpace().abbreviate(PREVIEW_LENGTH);
    }
    return emails;
  }

  @AuraEnabled(cacheable=true)
  public static List<Person> findStaff(Id recordId, String searchText) {
    checkStaff();
    List<ConnectApi.MentionCompletion> found;
    Set<String> canOpen = new Set<String>();
    try {
      // The same search the Notes box uses when somebody types @.
      found = ConnectApi.Mentions.getMentionCompletions(null, searchText, recordId, ConnectApi.MentionCompletionType.User, 0, 5)
        .mentionCompletions;
      List<String> ids = new List<String>();
      for (ConnectApi.MentionCompletion completion : found) {
        ids.add(completion.recordId);
      }
      // Salesforce only notifies people who can open the record.
      if (!ids.isEmpty()) {
        for (
          ConnectApi.MentionValidation validation : ConnectApi.Mentions.getMentionValidations(
              null, recordId, ids, ConnectApi.FeedItemVisibilityType.InternalUsers
            )
            .mentionValidations
        ) {
          if (validation.validationStatus == ConnectApi.MentionValidationStatus.Ok) {
            canOpen.add(validation.recordId);
          }
        }
      }
    } catch (Exception error) {
      throw handled(NOT_FOUND + error.getMessage());
    }
    List<Person> people = new List<Person>();
    for (ConnectApi.MentionCompletion completion : found) {
      Person person = new Person();
      person.id = completion.recordId;
      person.name = completion.name;
      person.canOpen = canOpen.contains(completion.recordId);
      people.add(person);
    }
    return people;
  }

  @AuraEnabled
  public static void addNote(Id recordId, String body) {
    checkAccess(recordId);
    ConnectApi.FeedItemInput note = new ConnectApi.FeedItemInput();
    note.subjectId = recordId;
    // InternalUsers, like the Notes box: parents in the portal never see it.
    note.visibility = ConnectApi.FeedItemVisibilityType.InternalUsers;
    note.body = new ConnectApi.MessageBodyInput();
    note.body.messageSegments = segments(body ?? '');
    try {
      ConnectApi.ChatterFeeds.postFeedElement(null, note);
    } catch (Exception error) {
      throw handled(NOT_SAVED + error.getMessage());
    }
  }

  @AuraEnabled
  public static void addReply(Id noteId, String body) {
    checkStaff();
    ConnectApi.CommentInput reply = new ConnectApi.CommentInput();
    reply.body = new ConnectApi.MessageBodyInput();
    reply.body.messageSegments = segments(body ?? '');
    try {
      ConnectApi.ChatterFeeds.postCommentToFeedElement(null, noteId, reply, null);
    } catch (Exception error) {
      throw handled(NOT_REPLIED + error.getMessage());
    }
  }

  // A note or a comment on one. The writer only, even where Salesforce would let others (admins, record owners) change it.
  @AuraEnabled
  public static void editNote(Id noteId, String body) {
    checkStaff();
    Boolean isComment = noteId?.getSobjectType() == FeedComment.SObjectType;
    Boolean isWriter = isComment
      ? ![SELECT Id FROM FeedComment WHERE Id = :noteId AND CreatedById = :UserInfo.getUserId() WITH SYSTEM_MODE].isEmpty()
      : ![SELECT Id FROM FeedItem WHERE Id = :noteId AND CreatedById = :UserInfo.getUserId() WITH SYSTEM_MODE].isEmpty();
    if (!isWriter) {
      throw handled(NOT_SAVED + NOT_WRITER);
    }
    ConnectApi.MessageBodyInput text = new ConnectApi.MessageBodyInput();
    text.messageSegments = segments(body ?? '');
    try {
      if (isComment) {
        ConnectApi.CommentInput comment = new ConnectApi.CommentInput();
        comment.body = text;
        ConnectApi.ChatterFeeds.updateComment(null, noteId, comment);
      } else {
        ConnectApi.FeedItemInput note = new ConnectApi.FeedItemInput();
        note.body = text;
        ConnectApi.ChatterFeeds.updateFeedElement(null, noteId, note);
      }
    } catch (Exception error) {
      throw handled(NOT_SAVED + error.getMessage());
    }
  }

  @AuraEnabled
  public static void setLike(Id noteId, Boolean liked) {
    checkStaff();
    try {
      ConnectApi.ChatterFeeds.updateLikeForFeedElement(null, noteId, liked);
    } catch (Exception error) {
      throw handled(NOT_LIKED + error.getMessage());
    }
  }

  // A tagged person arrives as {userId}, the format of Salesforce's ConnectApiHelper.
  private static List<ConnectApi.MessageSegmentInput> segments(String body) {
    List<ConnectApi.MessageSegmentInput> segments = new List<ConnectApi.MessageSegmentInput>();
    Matcher tag = TAG.matcher(body);
    Integer textStart = 0;
    while (tag.find()) {
      addText(segments, body.substring(textStart, tag.start()));
      ConnectApi.MentionSegmentInput mention = new ConnectApi.MentionSegmentInput();
      mention.id = tag.group(1);
      segments.add(mention);
      textStart = tag.end();
    }
    addText(segments, body.substring(textStart));
    return segments;
  }

  private static void addText(List<ConnectApi.MessageSegmentInput> segments, String text) {
    if (String.isNotEmpty(text)) {
      ConnectApi.TextSegmentInput segment = new ConnectApi.TextSegmentInput();
      segment.text = text;
      segments.add(segment);
    }
  }

  // Object access and sharing on the page's record.
  private static void checkAccess(Id recordId) {
    checkStaff();
    Boolean canRead;
    try {
      // Read as the user: empty when the record is missing or shared away, an error without object access.
      canRead = !Database.queryWithBinds(
          'SELECT Id FROM ' + recordId.getSobjectType() + ' WHERE Id = :recordId',
          new Map<String, Object>{ 'recordId' => recordId },
          AccessLevel.USER_MODE
        )
        .isEmpty();
    } catch (QueryException noObjectAccess) {
      canRead = false;
    }
    if (!canRead) {
      throw handled(NO_ACCESS);
    }
  }

  // Staff only: the notes are internal, so a parent-portal user never gets them, even if granted this class.
  private static void checkStaff() {
    if (UserInfo.getUserType() != 'Standard') {
      throw handled(NO_ACCESS);
    }
  }

  private static AuraHandledException handled(String message) {
    AuraHandledException handled = new AuraHandledException(message);
    handled.setMessage(message);
    return handled;
  }

  public class Person {
    @AuraEnabled public Id id;
    @AuraEnabled public String name;
    @AuraEnabled public Boolean canOpen;
  }

  public class Entry implements Comparable {
    @AuraEnabled public Id id;
    @AuraEnabled public String subject;
    @AuraEnabled public String body;
    @AuraEnabled public String author;
    @AuraEnabled public Datetime createdAt;
    @AuraEnabled public String source;
    @AuraEnabled public Id sourceId;
    // Set on tasks only; the due date only while the task is open.
    @AuraEnabled public Boolean isOpen;
    @AuraEnabled public Date dueDate;
    // Set on notes: true when the user can open the note's record, which Salesforce needs for a reply.
    @AuraEnabled public Boolean canReply;
    @AuraEnabled public Boolean likedByMe;
    @AuraEnabled public Integer likeCount;
    @AuraEnabled public List<Entry> comments = new List<Entry>();
    // Set on the user's own notes and comments they can edit here: the text with each tag as "@Name", and who is tagged.
    @AuraEnabled public String editText;
    @AuraEnabled public List<Person> tagged;
    private Id authorId;

    private Entry(Id id, Id authorId, Datetime createdAt, String body) {
      this.id = id;
      this.authorId = authorId;
      this.createdAt = createdAt;
      this.body = body;
    }

    // Newest first.
    public Integer compareTo(Object other) {
      Datetime otherCreated = ((Entry) other).createdAt;
      return createdAt == otherCreated ? 0 : (createdAt > otherCreated ? -1 : 1);
    }
  }

  // Without sharing: staff who can open one of the student's records see the notes from all of them.
  private without sharing class Timeline {
    // Every record whose posts and tasks belong here, with the name shown on each entry.
    private final Map<Id, String> sources = new Map<Id, String>();
    // Tasks logged on a person hold their contact, so each contact points to its account.
    private final Map<Id, Id> accountByContact = new Map<Id, Id>();
    // The page's record: an application or enrollment with no student linked still shows its own notes.
    private final Id pageId;
    // The user's own plain posts and text comments, when they may edit posts, on notes they can reply to:
    // a post with a file, link or question has parts the box can't show.
    private final Set<Id> editable = new Set<Id>();

    Timeline(Id recordId) {
      pageId = recordId;
      if (isGuardian(recordId)) {
        // A guardian's page leaves out the other guardian.
        addStudentRecords(childrenOf(recordId));
        addPeople(new Set<Id>{ recordId }, 'Guardian');
      } else {
        addPeople(addStudentRecords(new Set<Id>{ studentOf(recordId) }), 'Guardian');
      }
    }

    private Boolean isGuardian(Id recordId) {
      return ![SELECT Id FROM Account WHERE Id = :recordId AND RecordType.DeveloperName = 'Guardian' WITH SYSTEM_MODE].isEmpty();
    }

    private Id studentOf(Id recordId) {
      switch on String.valueOf(recordId.getSobjectType()) {
        when 'IndividualApplication' {
          return [SELECT AccountId FROM IndividualApplication WHERE Id = :recordId WITH SYSTEM_MODE].AccountId;
        }
        when 'AcademicTermEnrollment' {
          return [SELECT LearnerAccountId FROM AcademicTermEnrollment WHERE Id = :recordId WITH SYSTEM_MODE].LearnerAccountId;
        }
        when else {
          return recordId;
        }
      }
    }

    // Students created by staff have their guardian only on the application.
    private Set<Id> childrenOf(Id guardianId) {
      Set<Id> children = new Set<Id>();
      for (Account child : [
        SELECT Id
        FROM Account
        WHERE Primary_Guardian__c = :guardianId OR Secondary_Guardian__c = :guardianId
        WITH SYSTEM_MODE
      ]) {
        children.add(child.Id);
      }
      for (IndividualApplication app : [
        SELECT AccountId
        FROM IndividualApplication
        WHERE Primary_Guardian__c = :guardianId OR Secondary_Guardian__c = :guardianId
        WITH SYSTEM_MODE
      ]) {
        children.add(app.AccountId);
      }
      return children;
    }

    // Returns the students' guardians.
    private Set<Id> addStudentRecords(Set<Id> students) {
      // A null in an IN list would match every record with that field blank.
      students.remove(null);
      Set<Id> guardians = addPeople(students, 'Student');
      for (IndividualApplication app : [
        SELECT Name, Account.Name, Primary_Guardian__c, Secondary_Guardian__c
        FROM IndividualApplication
        WHERE AccountId IN :students OR Id = :pageId
        WITH SYSTEM_MODE
      ]) {
        sources.put(app.Id, label('Application', app.Name, app.Account?.Name));
        guardians.addAll(new List<Id>{ app.Primary_Guardian__c, app.Secondary_Guardian__c });
      }
      for (AcademicTermEnrollment enrollment : [
        SELECT Name, LearnerAccount.Name, Primary_Guardian__c
        FROM AcademicTermEnrollment
        WHERE LearnerAccountId IN :students OR Id = :pageId
        WITH SYSTEM_MODE
      ]) {
        sources.put(enrollment.Id, label('Enrollment', enrollment.Name, enrollment.LearnerAccount?.Name));
        guardians.add(enrollment.Primary_Guardian__c);
      }
      for (Lead lead : [SELECT Name FROM Lead WHERE ConvertedAccountId IN :students WITH SYSTEM_MODE]) {
        sources.put(lead.Id, 'Lead · ' + lead.Name);
      }
      return guardians;
    }

    // "Application A-123 · Maya Smith", or just "Application A-123" when no student is linked.
    private String label(String kind, String name, String studentName) {
      return kind + ' ' + name + (studentName == null ? '' : ' · ' + studentName);
    }

    // Returns the guardians set on these people's accounts.
    private Set<Id> addPeople(Set<Id> accountIds, String role) {
      Set<Id> guardians = new Set<Id>();
      for (Account person : [
        SELECT Name, PersonContactId, Primary_Guardian__c, Secondary_Guardian__c
        FROM Account
        WHERE Id IN :accountIds
        WITH SYSTEM_MODE
      ]) {
        sources.put(person.Id, role + ' · ' + person.Name);
        // A business account has no contact, and a blank key would match every task with no contact.
        if (person.PersonContactId != null) {
          accountByContact.put(person.PersonContactId, person.Id);
        }
        guardians.addAll(new List<Id>{ person.Primary_Guardian__c, person.Secondary_Guardian__c });
      }
      return guardians;
    }

    List<Entry> entries() {
      List<Entry> entries = posts();
      allowReplies(entries);
      linkTags(entries);
      entries.addAll(tasks());
      entries.sort();
      addAuthors(entries);
      return entries;
    }

    // Staff see notes from records they can't open, but Salesforce saves a reply only where they can.
    private void allowReplies(List<Entry> posts) {
      Set<Id> openable = new Set<Id>();
      for (UserRecordAccess access : [
        SELECT RecordId, HasReadAccess
        FROM UserRecordAccess
        WHERE UserId = :UserInfo.getUserId() AND RecordId IN :sources.keySet()
        WITH SYSTEM_MODE
      ]) {
        if (access.HasReadAccess) {
          openable.add(access.RecordId);
        }
      }
      for (Entry post : posts) {
        post.canReply = openable.contains(post.sourceId);
        // Salesforce saves an edit only where the user can open the record, like a reply.
        if (!post.canReply) {
          editable.remove(post.id);
          for (Entry comment : post.comments) {
            editable.remove(comment.id);
          }
        }
      }
    }

    // Chatter keeps who was tagged outside the note text, so tags are read from it and shown as links,
    // and kept in the Edit box.
    private void linkTags(List<Entry> posts) {
      Map<String, Entry> taggedPosts = new Map<String, Entry>();
      Map<String, Entry> taggedComments = new Map<String, Entry>();
      for (Entry post : posts) {
        if (post.body?.contains('@') == true || editable.contains(post.id)) {
          taggedPosts.put(post.id, post);
        }
        for (Entry comment : post.comments) {
          if (comment.body?.contains('@') == true || editable.contains(comment.id)) {
            taggedComments.put(comment.id, comment);
          }
        }
      }
      try {
        if (!taggedPosts.isEmpty()) {
          for (ConnectApi.BatchResult result : ConnectApi.ChatterFeeds.getFeedElementBatch(null, new List<String>(taggedPosts.keySet()))) {
            if (result.isSuccess()) {
              ConnectApi.FeedElement post = (ConnectApi.FeedElement) result.getResult();
              Entry entry = taggedPosts.get(post.id);
              showTags(entry, post.body);
              if (editable.contains(post.id)) {
                allowEdit(entry, post.body.messageSegments);
              }
            }
          }
        }
        if (!taggedComments.isEmpty()) {
          for (ConnectApi.BatchResult result : ConnectApi.ChatterFeeds.getCommentBatch(null, new List<String>(taggedComments.keySet()))) {
            if (result.isSuccess()) {
              ConnectApi.Comment comment = (ConnectApi.Comment) result.getResult();
              Entry entry = taggedComments.get(comment.id);
              showTags(entry, comment.body);
              if (editable.contains(comment.id)) {
                allowEdit(entry, comment.body.messageSegments);
              }
            }
          }
        }
      } catch (Exception chatterUnavailable) {
        // The note still shows, with its tags as plain text.
        System.debug(LoggingLevel.WARN, 'SFR-215 tags shown as plain text: ' + chatterUnavailable.getMessage());
      }
    }

    // Keeps the saved text when the rebuilt one can't be trusted to look the same.
    private void showTags(Entry entry, ConnectApi.FeedBody body) {
      entry.body = toHtml(body.messageSegments) ?? entry.body;
    }

    // Null when the note has no tag, or has a part only the saved note shows right, like a picture.
    private String toHtml(List<ConnectApi.MessageSegment> segments) {
      String html = '';
      Boolean tagged = false;
      for (ConnectApi.MessageSegment segment : segments) {
        if (segment instanceof ConnectApi.MentionSegment) {
          tagged = true;
          Id taggedId = ((ConnectApi.MentionSegment) segment).record.id;
          html += '<a href="/lightning/r/' + taggedId + '/view">' + segment.text.escapeHtml4() + '</a>';
        } else if (segment instanceof ConnectApi.LinkSegment) {
          html += link(((ConnectApi.LinkSegment) segment).url) + segment.text.escapeHtml4() + '</a>';
        } else if (segment instanceof ConnectApi.MarkupBeginSegment) {
          ConnectApi.MarkupBeginSegment markup = (ConnectApi.MarkupBeginSegment) segment;
          html += markup.markupType == ConnectApi.MarkupType.Hyperlink ? link(markup.url) : '<' + markup.htmlTag + '>';
        } else if (segment instanceof ConnectApi.MarkupEndSegment) {
          html += '</' + ((ConnectApi.MarkupEndSegment) segment).htmlTag + '>';
        } else if (segment instanceof ConnectApi.TextSegment) {
          html += html(segment.text ?? '', false);
        } else {
          return null;
        }
      }
      return tagged ? html : null;
    }

    // Only notes of text, typed links, tags and paragraphs (as lines), so saving from the box loses nothing.
    private void allowEdit(Entry post, List<ConnectApi.MessageSegment> segments) {
      String text = '';
      List<Person> tagged = new List<Person>();
      for (ConnectApi.MessageSegment segment : segments) {
        if (segment instanceof ConnectApi.TextSegment || segment instanceof ConnectApi.LinkSegment) {
          text += segment.text;
        } else if (segment instanceof ConnectApi.MentionSegment) {
          text += segment.text;
          Person person = new Person();
          person.id = ((ConnectApi.MentionSegment) segment).record.id;
          person.name = segment.text.removeStart('@');
          tagged.add(person);
        } else if (segment instanceof ConnectApi.MarkupEndSegment && ((ConnectApi.MarkupEndSegment) segment).markupType == ConnectApi.MarkupType.Paragraph) {
          text += '\n';
        } else if (!(segment instanceof ConnectApi.MarkupBeginSegment && ((ConnectApi.MarkupBeginSegment) segment).markupType == ConnectApi.MarkupType.Paragraph)) {
          return;
        }
      }
      post.editText = text.trim();
      post.tagged = tagged;
    }

    // Only web and email links: a script address never becomes a link.
    private String link(String url) {
      return WEB_LINK.matcher(url ?? '').lookingAt() ? '<a href="' + url.escapeHtml4() + '">' : '<a>';
    }

    // Names read through CreatedBy and Owner come back blank in tests, so they are read from User directly.
    private void addAuthors(List<Entry> entries) {
      List<Entry> written = entries.clone();
      for (Entry entry : entries) {
        written.addAll(entry.comments);
      }
      Set<Id> authorIds = new Set<Id>();
      for (Entry entry : written) {
        authorIds.add(entry.authorId);
      }
      Map<Id, User> users = new Map<Id, User>([SELECT Name FROM User WHERE Id IN :authorIds WITH SYSTEM_MODE]);
      for (Entry entry : written) {
        entry.author = users.get(entry.authorId)?.Name;
      }
    }

    // Posts people wrote, not the field changes and emails Chatter also logs.
    private List<Entry> posts() {
      List<Entry> entries = new List<Entry>();
      Boolean canEditOwn = [SELECT PermissionsChatterEditOwnPost FROM UserPermissionAccess LIMIT 1].PermissionsChatterEditOwnPost;
      for (FeedItem post : [
        SELECT ParentId, Type, Title, Body, IsRichText, CreatedDate, CreatedById, LikeCount,
          (SELECT CommentBody, CommentType, IsRichText, CreatedDate, CreatedById FROM FeedComments ORDER BY CreatedDate),
          (SELECT Id FROM FeedLikes WHERE CreatedById = :UserInfo.getUserId())
        FROM FeedItem
        WHERE ParentId IN :sources.keySet() AND Type IN ('TextPost', 'ContentPost', 'LinkPost', 'QuestionPost')
        WITH SYSTEM_MODE
        ORDER BY CreatedDate DESC
        LIMIT 200
      ]) {
        Entry entry = new Entry(post.Id, post.CreatedById, post.CreatedDate, html(post.Body, post.IsRichText));
        entry.subject = post.Title;
        entry.likedByMe = !post.FeedLikes.isEmpty();
        entry.likeCount = post.LikeCount;
        setSource(entry, post.ParentId);
        if (canEditOwn && post.CreatedById == UserInfo.getUserId() && post.Type == 'TextPost') {
          editable.add(post.Id);
        }
        for (FeedComment comment : post.FeedComments) {
          entry.comments.add(new Entry(comment.Id, comment.CreatedById, comment.CreatedDate, html(comment.CommentBody, comment.IsRichText)));
          if (canEditOwn && comment.CreatedById == UserInfo.getUserId() && comment.CommentType == 'TextComment') {
            editable.add(comment.Id);
          }
        }
        entries.add(entry);
      }
      return entries;
    }

    // Open and completed tasks, and calls somebody wrote notes on: calls without notes are mostly logged
    // automatically and show in the calls box.
    // Emails are left out: almost all are automatic.
    private List<Entry> tasks() {
      List<Entry> entries = new List<Entry>();
      // ALL ROWS: Salesforce archives tasks after a year, and their notes should still show.
      // Open tasks first, so the limit never cuts one.
      for (Task task : [
        SELECT WhatId, WhoId, Subject, Description, IsClosed, ActivityDate, CreatedDate, OwnerId, TaskSubtype
        FROM Task
        WHERE (WhatId IN :sources.keySet() OR WhoId IN :sources.keySet() OR WhoId IN :accountByContact.keySet())
          AND TaskSubtype != 'Email' AND IsDeleted = FALSE
        WITH SYSTEM_MODE
        ORDER BY IsClosed, CreatedDate DESC
        LIMIT 500
        ALL ROWS
      ]) {
        // Logged with a guardian, but about a child this page doesn't show.
        Boolean aboutAnotherChild =
          task.WhatId != null &&
          STUDENT_RECORDS.contains(task.WhatId.getSobjectType()) &&
          !sources.containsKey(task.WhatId);
        Boolean bareCall = task.IsClosed && task.TaskSubtype != 'Task' && String.isBlank(task.Description);
        if (aboutAnotherChild || bareCall) {
          continue;
        }
        Entry entry = new Entry(task.Id, task.OwnerId, task.CreatedDate, html(task.Description, false));
        entry.subject = task.Subject;
        entry.isOpen = !task.IsClosed;
        entry.dueDate = task.IsClosed ? null : task.ActivityDate;
        setSource(entry, sources.containsKey(task.WhatId) ? task.WhatId : accountByContact.get(task.WhoId) ?? task.WhoId);
        entries.add(entry);
      }
      return entries;
    }

    private void setSource(Entry entry, Id recordId) {
      entry.source = sources.get(recordId);
      // A converted lead has no page to open.
      entry.sourceId = recordId.getSobjectType() == Lead.SObjectType ? null : recordId;
    }

    private String html(String text, Boolean isHtml) {
      return isHtml ? text : text?.escapeHtml4().replace('\n', '<br>');
    }
  }
}
