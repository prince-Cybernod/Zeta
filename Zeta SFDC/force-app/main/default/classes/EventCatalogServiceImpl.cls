/**
 * Implementation of {@link EventCatalogService}.
 *
 * `without sharing` here is the security boundary, since guest users have
 * zero object permissions. The catalog's publish gate (Event record type,
 * publishable Status, dated today or later, Display_in_Catalogue__c) is
 * applied both in SOQL and again in Apex, deliberately.
 *
 * Publication is Campaign.Status, not IsActive — the one genuinely
 * published event in this org has IsActive = false.
 */
public without sharing class EventCatalogServiceImpl implements EventCatalogService {
  private static final String EVENT_RECORD_TYPE_DEV_NAME = 'Event';

  // Shared by both queries below, so a field added to one can't be missed on the other.
  private static final String EVENT_FIELDS =
    'Id, Name, Type, RecordTypeId, Status, Event_Date__c, Start_Time__c, End_Time__c, ' +
    'Location__c, Zeta_School__c, Borough__c, Grade__c, ' +
    'Grade_Band__c, Description, Event_Details__c, ' +
    'Form_Event_Image_URL__c, Form_Link_to_Form__c, Ticket_Close_Date_in_Past__c, ' +
    'Display_in_Catalogue__c, Event_Address__Street__s, Event_Address__City__s, ' +
    'Event_Address__StateCode__s, Event_Address__PostalCode__s, Event_Address__CountryCode__s, ' +
    'Sold_Out__c, Event_Capacity__c, Event_Image_Focus__c';

  // A sold-out event still shows — families want to see they missed it.
  private static final Set<String> PUBLISHED_STATUSES = new Set<String>{
    'Tickets Available',
    'Tickets Sold Out'
  };

  // The Status an event moves to once it is over. Never published: a direct
  // link to one is only told apart from a link that matches nothing.
  private static final String PAST_STATUS = 'Past Event';

  // Only these Campaign.Type values are recognised; anything else lands in
  // COMMUNITY rather than being hidden.
  private static final Map<String, String> BUCKET_BY_TYPE = new Map<String, String>{
    'Tour' => 'TOUR',
    'School Tours' => 'TOUR',
    'School Open House' => 'TOUR',
    'Webinar' => 'WEBINAR',
    'Zoom Webinar' => 'WEBINAR',
    // Explicit even though it matches DEFAULT_BUCKET today: this is the type
    // the catalog's COMMUNITY label is actually named after, not a type that
    // happens to fall through.
    'Community Events' => 'COMMUNITY'
  };
  private static final String DEFAULT_BUCKET = 'COMMUNITY';
  private static final Map<String, String> CATEGORY_LABEL_BY_BUCKET = new Map<String, String>{
    'TOUR' => System.Label.Events_TourCategory,
    'WEBINAR' => System.Label.Events_WebinarCategory,
    'COMMUNITY' => System.Label.Events_CommunityCategory
  };

  // Admins paste a Drive share link, not the direct-image URL an <img> needs.
  // Requires the host to be exactly drive.google.com, immediately followed by
  // a path/query/end boundary, so a lookalike domain never matches.
  private static final Pattern DRIVE_HOST_PATTERN = Pattern.compile(
    '(?i)^https?://drive\\.google\\.com(?:[/?:]|$)'
  );
  // Covers /file/d/<ID>(/view...), /file/u/<n>/d/<ID>(/view...), /open?id=<ID>,
  // /uc?id=<ID>&..., and /thumbnail?id=<ID>... — every share-link shape Drive produces.
  private static final Pattern DRIVE_FILE_ID_PATTERN = Pattern.compile(
    '(?:/file/(?:u/\\d+/)?d/|[?&]id=)([\\w-]+)'
  );
  private static final String DRIVE_THUMBNAIL_BASE_URL = 'https://lh3.googleusercontent.com/d/';

  // Event_Image_Focus__c values to the CSS object-position that keeps that
  // part of the image in view inside the 16:9 crop.
  private static final Map<String, String> IMAGE_POSITION_BY_FOCUS = new Map<String, String>{
    'Top' => 'center top',
    'Center' => 'center',
    'Bottom' => 'center bottom'
  };
  private static final String DEFAULT_IMAGE_POSITION = 'center';

  // Same shape as EVENT_FIELDS, traversed through CampaignMember.Campaign so a
  // field added to one query can't be missed on getMyRegistrations.
  private static final String CAMPAIGN_FIELDS_VIA_MEMBER = prefixFields(EVENT_FIELDS, 'Campaign.');

  // The CampaignMember statuses that count as "registered".
  private static final Set<String> REGISTERED_STATUSES = new Set<String>{ 'Active RSVP' };

  private static final String CANCELLED_STATUS = 'Cancelled RSVP';

  // Caps what an unbounded org can hand a guest; ordered by date, so a
  // truncated catalog drops the furthest-future events, not the soonest.
  private static final Integer MAX_CATALOG_EVENTS = 500;

  // Escaped so the underscore in EventCarousel_ matches literally, not as a
  // single-character SOQL wildcard.
  private static final String CAROUSEL_RESOURCE_NAME_PATTERN = 'EventCarousel\\_%';
  private static final String IMAGE_CONTENT_TYPE_PATTERN = 'image/%';
  private static final Integer MAX_CAROUSEL_IMAGES = 20;

  private final DatabaseRepo databaseRepo;

  /** Production constructor: queries in system mode, per the class contract above. */
  public EventCatalogServiceImpl() {
    this(new SystemModeDatabaseRepo());
  }

  @TestVisible
  private EventCatalogServiceImpl(DatabaseRepo databaseRepo) {
    this.databaseRepo = databaseRepo;
  }

  /**
   * @return every published event, soonest first, as the narrow shape a card needs.
   */
  public List<PublicEventDto> getPublishedEvents() {
    Schema.RecordTypeInfo eventRecordType = Schema.SObjectType.Campaign.getRecordTypeInfosByDeveloperName()
      .get(EVENT_RECORD_TYPE_DEV_NAME);
    if (eventRecordType == null) {
      // No Event record type in this org means no events to publish. An empty
      // catalog is the honest answer; a null dereference here would surface to
      // an unauthenticated visitor as an error page.
      return new List<PublicEventDto>();
    }
    Id eventRecordTypeId = eventRecordType.getRecordTypeId();
    Date today = Date.today();

    List<Campaign> campaigns = (List<Campaign>) databaseRepo.queryWithBinds(
      'SELECT ' +
        EVENT_FIELDS +
        ' ' +
        'FROM Campaign ' +
        'WHERE RecordTypeId = :eventRecordTypeId AND Status IN :publishedStatuses ' +
        'AND Event_Date__c >= :today AND Display_in_Catalogue__c = true ' +
        'ORDER BY Event_Date__c ASC ' +
        'LIMIT :maxEvents',
      new Map<String, Object>{
        'eventRecordTypeId' => eventRecordTypeId,
        'publishedStatuses' => new List<String>(PUBLISHED_STATUSES),
        'today' => today,
        'maxEvents' => MAX_CATALOG_EVENTS
      }
    );

    List<PublicEventDto> events = new List<PublicEventDto>();
    for (Campaign c : campaigns) {
      if (
        c.RecordTypeId != eventRecordTypeId ||
        !PUBLISHED_STATUSES.contains(c.Status) ||
        c.Event_Date__c == null ||
        c.Event_Date__c < today ||
        c.Display_in_Catalogue__c != true
      ) {
        continue;
      }
      events.add(toDto(c));
    }
    return events;
  }

  /**
   * @return the single published event a direct link points at, or null.
   * Gated only on Event record type and a publishable Status. Does not
   * select or filter on Display_in_Catalogue__c or Event_Date__c. The
   * parameter is a raw String, not an Id, so an unresolvable link (blank,
   * malformed, or well-formed for some other object) fails before the query
   * ever runs, instead of the query having to absorb it.
   */
  public PublicEventDto getPublishedEvent(String rawId) {
    Id campaignId = toCampaignId(rawId);
    if (campaignId == null) {
      return null;
    }

    Schema.RecordTypeInfo eventRecordType = Schema.SObjectType.Campaign.getRecordTypeInfosByDeveloperName()
      .get(EVENT_RECORD_TYPE_DEV_NAME);
    if (eventRecordType == null) {
      return null;
    }
    Id eventRecordTypeId = eventRecordType.getRecordTypeId();

    List<Campaign> campaigns = (List<Campaign>) databaseRepo.queryWithBinds(
      'SELECT ' +
        EVENT_FIELDS +
        ' ' +
        'FROM Campaign ' +
        'WHERE Id = :campaignId AND RecordTypeId = :eventRecordTypeId ' +
        'AND Status IN :publishedStatuses',
      new Map<String, Object>{
        'campaignId' => campaignId,
        'eventRecordTypeId' => eventRecordTypeId,
        'publishedStatuses' => new List<String>(PUBLISHED_STATUSES)
      }
    );

    if (campaigns.isEmpty()) {
      return null;
    }
    Campaign c = campaigns[0];
    if (c.RecordTypeId != eventRecordTypeId || !PUBLISHED_STATUSES.contains(c.Status)) {
      return null;
    }
    return toDto(c);
  }

  /**
   * @return whether a direct link points at an Event whose Status is Past
   * Event. Selects nothing but the gate fields, so a past event's details
   * never leave this class.
   */
  public Boolean isPastEvent(String rawId) {
    Id campaignId = toCampaignId(rawId);
    Schema.RecordTypeInfo eventRecordType = Schema.SObjectType.Campaign.getRecordTypeInfosByDeveloperName()
      .get(EVENT_RECORD_TYPE_DEV_NAME);
    if (campaignId == null || eventRecordType == null) {
      return false;
    }
    Id eventRecordTypeId = eventRecordType.getRecordTypeId();

    List<Campaign> campaigns = (List<Campaign>) databaseRepo.queryWithBinds(
      'SELECT Id, RecordTypeId, Status ' +
        'FROM Campaign ' +
        'WHERE Id = :campaignId AND RecordTypeId = :eventRecordTypeId ' +
        'AND Status = :pastStatus',
      new Map<String, Object>{
        'campaignId' => campaignId,
        'eventRecordTypeId' => eventRecordTypeId,
        'pastStatus' => PAST_STATUS
      }
    );

    return !campaigns.isEmpty() &&
      campaigns[0].RecordTypeId == eventRecordTypeId &&
      campaigns[0].Status == PAST_STATUS;
  }

  /**
   * @return the running user's upcoming registered events, soonest first.
   * Empty for a guest or internal user, since neither has a Contact.
   */
  public List<PublicEventDto> getMyRegistrations() {
    Id contactId = resolveRunningContactId();
    if (contactId == null) {
      return new List<PublicEventDto>();
    }
    Schema.RecordTypeInfo eventRecordType = Schema.SObjectType.Campaign.getRecordTypeInfosByDeveloperName()
      .get(EVENT_RECORD_TYPE_DEV_NAME);
    if (eventRecordType == null) {
      return new List<PublicEventDto>();
    }
    Id eventRecordTypeId = eventRecordType.getRecordTypeId();
    Date today = Date.today();

    // The catalogue flag deliberately does not gate this list — a
    // registration stays visible even if the admin later hid the event.
    List<CampaignMember> members = (List<CampaignMember>) databaseRepo.queryWithBinds(
      'SELECT Quantity_of_Tickets__c, ' +
        CAMPAIGN_FIELDS_VIA_MEMBER +
        ' ' +
        'FROM CampaignMember ' +
        'WHERE ContactId = :contactId AND Status IN :registeredStatuses ' +
        'AND Campaign.RecordTypeId = :eventRecordTypeId AND Campaign.Status IN :publishedStatuses ' +
        'AND Campaign.Event_Date__c >= :today ' +
        'ORDER BY Campaign.Event_Date__c ASC',
      new Map<String, Object>{
        'contactId' => contactId,
        'registeredStatuses' => new List<String>(REGISTERED_STATUSES),
        'eventRecordTypeId' => eventRecordTypeId,
        'publishedStatuses' => new List<String>(PUBLISHED_STATUSES),
        'today' => today
      }
    );

    List<PublicEventDto> events = new List<PublicEventDto>();
    for (CampaignMember m : members) {
      Campaign c = m.Campaign;
      if (
        c.RecordTypeId != eventRecordTypeId ||
        !PUBLISHED_STATUSES.contains(c.Status) ||
        c.Event_Date__c == null ||
        c.Event_Date__c < today
      ) {
        continue;
      }
      PublicEventDto dto = toDto(c);
      dto.isRegistered = true;
      dto.ticketQuantity = m.Quantity_of_Tickets__c == null
        ? 1
        : m.Quantity_of_Tickets__c.intValue();
      events.add(dto);
    }
    return events;
  }

  /**
   * Marks the running user's active registration for the event as cancelled.
   * The ContactId filter is the ownership boundary, since this class runs
   * `without sharing`: another contact's registration is never queried.
   *
   * @throws AuraHandledException if the running user has no active registration
   * for the event.
   */
  public void cancelRegistration(Id campaignId) {
    Id contactId = resolveRunningContactId();
    Schema.RecordTypeInfo eventRecordType = Schema.SObjectType.Campaign.getRecordTypeInfosByDeveloperName()
      .get(EVENT_RECORD_TYPE_DEV_NAME);
    List<CampaignMember> members = new List<CampaignMember>();
    if (contactId != null && eventRecordType != null) {
      members = (List<CampaignMember>) databaseRepo.queryWithBinds(
        'SELECT Id FROM CampaignMember ' +
          'WHERE ContactId = :contactId AND CampaignId = :campaignId ' +
          'AND Status IN :registeredStatuses AND Campaign.RecordTypeId = :eventRecordTypeId ' +
          'LIMIT 1',
        new Map<String, Object>{
          'contactId' => contactId,
          'campaignId' => campaignId,
          'registeredStatuses' => new List<String>(REGISTERED_STATUSES),
          'eventRecordTypeId' => eventRecordType.getRecordTypeId()
        }
      );
    }
    if (members.isEmpty()) {
      throw new AuraHandledException(System.Label.Events_CancelReservationError);
    }
    databaseRepo.updateSObjects(
      new List<CampaignMember>{ new CampaignMember(Id = members[0].Id, Status = CANCELLED_STATUS) }
    );
  }

  /**
   * @return every EventCarousel_ static resource, mapped to the relative
   * path its content is served from, in Name order.
   */
  public List<String> getCarouselImages() {
    List<StaticResource> resources = (List<StaticResource>) databaseRepo.queryWithBinds(
      'SELECT Name, SystemModstamp FROM StaticResource ' +
        'WHERE Name LIKE :namePattern AND ContentType LIKE :contentTypePattern ' +
        'ORDER BY Name ' +
        'LIMIT :maxImages',
      new Map<String, Object>{
        'namePattern' => CAROUSEL_RESOURCE_NAME_PATTERN,
        'contentTypePattern' => IMAGE_CONTENT_TYPE_PATTERN,
        'maxImages' => MAX_CAROUSEL_IMAGES
      }
    );

    List<String> paths = new List<String>();
    for (StaticResource resource : resources) {
      paths.add('/resource/' + resource.SystemModstamp.getTime() + '/' + resource.Name);
    }
    return paths;
  }

  /**
   * @return the borough options the catalog's filter bar renders, and the
   * Event record type id the grade and school filters read their values from.
   * Issues no SOQL — borough comes from a describe, not a query.
   */
  public EventFilterOptionsDto getEventFilterOptions() {
    EventFilterOptionsDto options = new EventFilterOptionsDto();
    // Apex can't describe a picklist per record type; the page reads the Event
    // record type's grades and schools through the UI API with this id.
    Schema.RecordTypeInfo eventRecordType = Schema.SObjectType.Campaign.getRecordTypeInfosByDeveloperName()
      .get(EVENT_RECORD_TYPE_DEV_NAME);
    options.eventRecordTypeId = eventRecordType?.getRecordTypeId();
    options.boroughOptions = picklistOptions(Campaign.Borough__c);
    return options;
  }

  // Values come from the org, not from here: getPicklistValues() returns every
  // value including inactive ones, so isActive() is what makes activating or
  // deactivating one in Setup change the filter with no deploy.
  private List<Map<String, String>> picklistOptions(Schema.SObjectField field) {
    List<Map<String, String>> options = new List<Map<String, String>>();
    for (Schema.PicklistEntry entry : field.getDescribe().getPicklistValues()) {
      if (!entry.isActive()) {
        continue;
      }
      options.add(
        new Map<String, String>{ 'value' => entry.getValue(), 'label' => entry.getLabel() }
      );
    }
    return options;
  }

  private PublicEventDto toDto(Campaign c) {
    PublicEventDto dto = new PublicEventDto();
    dto.id = c.Id;
    dto.name = c.Name;
    dto.type = c.Type;
    String bucket = BUCKET_BY_TYPE.containsKey(c.Type)
      ? BUCKET_BY_TYPE.get(c.Type)
      : DEFAULT_BUCKET;
    dto.typeBucket = bucket;
    dto.typeCategoryLabel = CATEGORY_LABEL_BY_BUCKET.get(bucket);
    dto.eventDate = c.Event_Date__c;
    dto.eventTime = formatTimeRange(c.Start_Time__c, c.End_Time__c);
    dto.location = c.Location__c;
    dto.zetaSchool = c.Zeta_School__c;
    dto.borough = c.Borough__c;
    dto.addressStreet = c.Event_Address__Street__s;
    dto.addressCity = c.Event_Address__City__s;
    dto.addressState = c.Event_Address__StateCode__s;
    dto.addressPostalCode = c.Event_Address__PostalCode__s;
    dto.addressCountry = c.Event_Address__CountryCode__s;
    // The client's event copy lives in Event_Details__c; Description is the
    // standard field and is empty on every campaign in the org.
    dto.description = String.isNotBlank(c.Event_Details__c) ? c.Event_Details__c : c.Description;
    dto.descriptionText = toPlainText(dto.description);
    dto.imageUrl = normalizeImageUrl(c.Form_Event_Image_URL__c);
    dto.imagePosition = IMAGE_POSITION_BY_FOCUS.containsKey(c.Event_Image_Focus__c)
      ? IMAGE_POSITION_BY_FOCUS.get(c.Event_Image_Focus__c)
      : DEFAULT_IMAGE_POSITION;
    dto.registrationUrl = c.Form_Link_to_Form__c;
    dto.gradeBand = c.Grade__c;
    dto.isAllGrades = isAllGrades(dto.gradeBand);
    dto.schoolLevel = c.Grade_Band__c;
    dto.schoolLevelLabel = dto.schoolLevel == null
      ? null
      : schoolLevelLabels().get(dto.schoolLevel);

    // Sold_Out__c treats a blank capacity as zero, so an event with no
    // capacity set would otherwise read as sold out before any ticket sells.
    dto.isFull =
      c.Status == 'Tickets Sold Out' || (c.Sold_Out__c == true && c.Event_Capacity__c != null);
    // Registration cutoff is independent of Sold Out — an event can close by
    // date while tickets are still available. A null close date means no cutoff.
    dto.registrationClosed = c.Ticket_Close_Date_in_Past__c == true;
    dto.isRegistered = false;
    return dto;
  }

  /**
   * @return the Campaign id a direct link carries, or null when it is blank,
   * malformed, or well-formed for another object.
   */
  private static Id toCampaignId(String rawId) {
    if (String.isBlank(rawId)) {
      return null;
    }
    Id campaignId;
    try {
      campaignId = Id.valueOf(rawId);
    } catch (System.StringException e) {
      return null;
    }
    // Well-formed for a different object (e.g. an Account id) — binding
    // that into a Campaign query throws a QueryException.
    return campaignId.getSObjectType() == Campaign.SObjectType ? campaignId : null;
  }

  /**
   * @return the running user's Contact id, or null for a guest or internal
   * user — neither has one.
   */
  private Id resolveRunningContactId() {
    Id userId = UserInfo.getUserId();
    List<User> users = (List<User>) databaseRepo.queryWithBinds(
      'SELECT ContactId FROM User WHERE Id = :userId LIMIT 1',
      new Map<String, Object>{ 'userId' => userId }
    );
    return users.isEmpty() ? null : users[0].ContactId;
  }

  private static Map<String, String> schoolLevelLabelByValue;

  /**
   * @return the Campaign.Grade_Band__c picklist labels keyed by API value, read from the schema
   */
  private static Map<String, String> schoolLevelLabels() {
    if (schoolLevelLabelByValue == null) {
      schoolLevelLabelByValue = new Map<String, String>();
      for (Schema.PicklistEntry entry : Campaign.Grade_Band__c.getDescribe().getPicklistValues()) {
        schoolLevelLabelByValue.put(entry.getValue(), entry.getLabel());
      }
    }
    return schoolLevelLabelByValue;
  }

  // A comma-joined SOQL field list, prefixed for traversal through a parent
  // relationship (e.g. "Id" -> "Campaign.Id").
  private static String prefixFields(String fields, String relationshipPrefix) {
    List<String> prefixed = new List<String>();
    for (String field : fields.split(',')) {
      prefixed.add(relationshipPrefix + field.trim());
    }
    return String.join(prefixed, ', ');
  }

  /**
   * @return the event's time as "10:00 AM – 12:00 PM", just the start when
   * there is no end, or null when there is no start
   */
  private static String formatTimeRange(Time startTime, Time endTime) {
    if (startTime == null) {
      return null;
    }
    String formatted = formatTime(startTime);
    return endTime == null ? formatted : formatted + ' – ' + formatTime(endTime);
  }

  // Time fields carry no time zone, so format in GMT to print the stored value unshifted.
  private static String formatTime(Time value) {
    return Datetime.newInstanceGmt(Date.today(), value).formatGmt('h:mm a');
  }

  /**
   * @param gradeBand the event's raw Campaign.Grade__c value
   * @return whether the event serves every grade rather than a specific list
   */
  @TestVisible
  private static Boolean isAllGrades(String gradeBand) {
    return String.isBlank(gradeBand);
  }

  /**
   * @param html Event_Details__c rich text, or plain text from Description
   * @return the text alone, for a card excerpt or search
   */
  @TestVisible
  private static String toPlainText(String html) {
    if (String.isBlank(html)) {
      return html;
    }
    // stripHtmlTags drops block boundaries outright, which would run the
    // last word of one paragraph or list item into the first of the next.
    return html.replaceAll('(?i)<br\\s*/?>|</(p|li|div|h[1-6])>', ' ')
      .stripHtmlTags()
      .normalizeSpace();
  }

  /**
   * @param rawUrl the admin-pasted image URL, e.g. a Google Drive share link
   * @return a Drive share link rewritten to a URL an <img> can load directly;
   * any other URL, or a blank one, passes through unchanged
   */
  @TestVisible
  private static String normalizeImageUrl(String rawUrl) {
    if (String.isBlank(rawUrl) || !DRIVE_HOST_PATTERN.matcher(rawUrl).find()) {
      return rawUrl;
    }
    Matcher fileIdMatcher = DRIVE_FILE_ID_PATTERN.matcher(rawUrl);
    return fileIdMatcher.find() ? DRIVE_THUMBNAIL_BASE_URL + fileIdMatcher.group(1) : rawUrl;
  }
}