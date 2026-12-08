/**
 * Tests for {@link EventCatalogServiceImpl}.
 *
 * The publish gate is applied twice on purpose — once in the SOQL WHERE clause
 * and again in Apex over the results. The mock returns rows directly, so tests
 * that feed an unpublishable row through it exercise only the Apex half; the
 * SOQL half is asserted separately by reading the query the mock recorded.
 */
@IsTest(IsParallel=true)
private class EventCatalogServiceImplTest {
  private static final Id EVENT_RECORD_TYPE_ID = Schema.SObjectType.Campaign.getRecordTypeInfosByDeveloperName()
    .get('Event')
    .getRecordTypeId();

  private static final DatabaseRepoMock DATABASE_REPO_MOCK;
  private static final EventCatalogServiceImpl SERVICE;

  // An empty User query result: the running user has no Contact (guest or
  // internal) — getMyRegistrations' own early-return case.
  private static final List<User> NO_CONTACT_USER = new List<User>();

  static {
    DATABASE_REPO_MOCK = new DatabaseRepoMock();
    SERVICE = new EventCatalogServiceImpl(DATABASE_REPO_MOCK);
  }

  @IsTest
  private static void constructor_publicNoArg_canBeInstantiated() {
    EventCatalogServiceImpl service = new EventCatalogServiceImpl();

    Assert.isNotNull(service, 'Should be instantiable via the public no-arg constructor');
  }

  @IsTest
  private static void getPublishedEvents_publishedEvent_mapsEveryDtoField() {
    DATABASE_REPO_MOCK.reset();
    Date eventDate = Date.today().addDays(10);
    Campaign published = campaign('Fall Tour', 'Tour', eventDate);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ published });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.queryWithBinds(), 1);
    Assert.areEqual(1, events.size());
    PublicEventDto dto = events[0];
    Assert.areEqual(published.Id, dto.id, 'the campaign id round-trips to the card');
    Assert.areEqual('Fall Tour', dto.name);
    Assert.areEqual('Tour', dto.type);
    Assert.areEqual(eventDate, dto.eventDate);
    Assert.areEqual('9:00 AM', dto.eventTime);
    Assert.areEqual('123 Main St', dto.location);
    Assert.areEqual('Inwood Elementary', dto.zetaSchool);
    Assert.areEqual('Manhattan', dto.borough);
    Assert.areEqual('555 W 181st St', dto.addressStreet);
    Assert.areEqual('New York', dto.addressCity);
    Assert.areEqual('NY', dto.addressState);
    Assert.areEqual('10033', dto.addressPostalCode);
    Assert.areEqual('US', dto.addressCountry);
    Assert.areEqual(
      'Please join us!',
      dto.description,
      'Event_Details__c is the client copy field'
    );
    Assert.areEqual('Please join us!', dto.descriptionText);
    Assert.areEqual('https://example.com/img.png', dto.imageUrl);
    Assert.areEqual('center', dto.imagePosition);
    Assert.areEqual('https://zetacharterschools.tfaforms.net/27?id=abc', dto.registrationUrl);
    Assert.areEqual('TOUR', dto.typeBucket, 'Tour buckets to the tours family');
    Assert.areEqual('School Tours and Open Houses', dto.typeCategoryLabel);
    Assert.isFalse(dto.isAllGrades, 'a tour serves a specific band, not every grade');
    Assert.isFalse(dto.isFull);
    Assert.isFalse(dto.registrationClosed, 'no Ticket_Close_Date__c means no cutoff');
    Assert.isFalse(
      dto.isRegistered,
      'the query never marks registration — the LWC does, client-side'
    );
    Assert.areEqual(
      'PK;K;1',
      dto.gradeBand,
      'the event\'s own Grade__c value, not a Type stand-in'
    );
  }

  @IsTest
  private static void getPublishedEvents_serializedDto_hasNoAudienceField() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ campaign('Fall Tour', 'Tour', Date.today().addDays(5)) });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Map<String, Object> serialized = (Map<String, Object>) JSON.deserializeUntyped(
      JSON.serialize(events[0])
    );
    Assert.isFalse(
      serialized.containsKey('audience'),
      'Audience is scoped to internal tracking and must never reach the guest wire'
    );
  }

  @IsTest
  private static void getPublishedEvents_eventDetailsNull_descriptionFallsBackToDescription() {
    DATABASE_REPO_MOCK.reset();
    Campaign noDetails = campaign('Fall Tour', 'Tour', Date.today().addDays(10));
    noDetails.Event_Details__c = null;
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ noDetails });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual(
      'Come tour our campus',
      events[0].description,
      'a null Event_Details__c falls back to the standard Description field'
    );
  }

  @IsTest
  private static void getPublishedEvents_richTextDetails_keepsHtmlAndAddsPlainText() {
    DATABASE_REPO_MOCK.reset();
    Campaign richText = campaign(
      'Fall Tour',
      'Tour',
      Date.today().addDays(10),
      new Map<String, Object>{
        'Event_Details__c' => '<p>Join <b>us</b>!</p><ul><li>Tour</li><li>Q&amp;A</li></ul>'
      }
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ richText });

    PublicEventDto dto = SERVICE.getPublishedEvents()[0];

    Assert.areEqual(
      '<p>Join <b>us</b>!</p><ul><li>Tour</li><li>Q&amp;A</li></ul>',
      dto.description,
      'the detail page renders the rich text itself'
    );
    Assert.areEqual(
      'Join us! Tour Q&A',
      dto.descriptionText,
      'a card excerpt carries no markup, and block boundaries keep words apart'
    );
  }

  @IsTest
  private static void toPlainText_blank_isUnchanged() {
    Assert.isNull(EventCatalogServiceImpl.toPlainText(null));
  }

  @IsTest
  private static void toPlainText_plainDescription_isUnchanged() {
    Assert.areEqual(
      'Come tour our campus',
      EventCatalogServiceImpl.toPlainText('Come tour our campus')
    );
  }

  @IsTest
  private static void getPublishedEvents_startAndEndTime_showsTimeRange() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Campaign>{
          campaign(
            'Fall Tour',
            'Tour',
            Date.today().addDays(10),
            new Map<String, Object>{
              'Start_Time__c' => Time.newInstance(10, 0, 0, 0),
              'End_Time__c' => Time.newInstance(14, 30, 0, 0)
            }
          )
        }
      );

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual('10:00 AM – 2:30 PM', events[0].eventTime);
  }

  @IsTest
  private static void getPublishedEvents_noStartTime_hasNoTime() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Campaign>{
          campaign(
            'Fall Tour',
            'Tour',
            Date.today().addDays(10),
            new Map<String, Object>{
              'Start_Time__c' => null,
              'End_Time__c' => Time.newInstance(12, 0, 0, 0)
            }
          )
        }
      );

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isNull(events[0].eventTime, 'an end time alone is not shown');
  }

  @IsTest
  private static void getPublishedEvents_imageFocusTop_positionsImageTop() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Campaign>{
          campaign(
            'Fall Tour',
            'Tour',
            Date.today().addDays(10),
            new Map<String, Object>{ 'Event_Image_Focus__c' => 'Top' }
          ),
          campaign(
            'Spring Tour',
            'Tour',
            Date.today().addDays(11),
            new Map<String, Object>{ 'Event_Image_Focus__c' => 'Bottom' }
          )
        }
      );

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual('center top', events[0].imagePosition);
    Assert.areEqual('center bottom', events[1].imagePosition);
  }

  @IsTest
  private static void getPublishedEvents_imageFocusBlank_centersImage() {
    DATABASE_REPO_MOCK.reset();
    Campaign noFocus = campaign(
      'Fall Tour',
      'Tour',
      Date.today().addDays(10),
      new Map<String, Object>{ 'Event_Image_Focus__c' => null }
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ noFocus });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual('center', events[0].imagePosition, 'a blank focus centers the image');
  }

  @IsTest
  private static void getPublishedEvents_nonEventRecordType_isExcluded() {
    DATABASE_REPO_MOCK.reset();
    Campaign nonEvent = campaign('Not An Event', 'Tour', Date.today().addDays(5));
    nonEvent.RecordTypeId = SObjectIds.generateFakeId(Schema.Campaign.SObjectType);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ nonEvent });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isTrue(events.isEmpty(), 'a non-Event record type must never reach the public catalog');
  }

  // The regression this fix exists for: IsActive is not the gate. The one
  // genuinely published event in the org has IsActive = False, so an
  // IsActive-gated query would have rendered the public page empty.
  @IsTest
  private static void getPublishedEvents_inactiveButTicketsAvailableStatus_isIncluded() {
    DATABASE_REPO_MOCK.reset();
    Campaign inactive = campaign('Inactive But Published', 'Tour', Date.today().addDays(5));
    inactive.IsActive = false;
    inactive.Status = 'Tickets Available';
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ inactive });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual(
      1,
      events.size(),
      'IsActive is deliberately not the publication gate — Status is'
    );
  }

  @IsTest
  private static void getPublishedEvents_statusTicketsSoldOut_isIncluded() {
    DATABASE_REPO_MOCK.reset();
    Campaign soldOut = campaign('Sold Out Tour', 'Tour', Date.today().addDays(5));
    soldOut.Status = 'Tickets Sold Out';
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ soldOut });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual(
      1,
      events.size(),
      'a sold-out event still shows so families see they missed it'
    );
  }

  @IsTest
  private static void getPublishedEvents_statusPastEvent_isExcluded() {
    DATABASE_REPO_MOCK.reset();
    Campaign pastStatus = campaign('Past Status Event', 'Tour', Date.today().addDays(5));
    pastStatus.Status = 'Past Event';
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ pastStatus });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isTrue(events.isEmpty(), 'Status = Past Event must never reach the public catalog');
  }

  @IsTest
  private static void getPublishedEvents_statusNotYetOnline_isExcluded() {
    DATABASE_REPO_MOCK.reset();
    Campaign notYetOnline = campaign('Not Yet Online Event', 'Tour', Date.today().addDays(5));
    notYetOnline.Status = 'Not Yet Online';
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ notYetOnline });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isTrue(events.isEmpty(), 'Status = Not Yet Online must never reach the public catalog');
  }

  @IsTest
  private static void getPublishedEvents_statusPlanned_isExcluded() {
    DATABASE_REPO_MOCK.reset();
    Campaign planned = campaign('Planned Event', 'Tour', Date.today().addDays(5));
    planned.Status = 'Planned';
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ planned });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isTrue(events.isEmpty(), 'Status = Planned must never reach the public catalog');
  }

  @IsTest
  private static void getPublishedEvents_pastCutoff_registrationClosedNotFull() {
    DATABASE_REPO_MOCK.reset();
    Campaign pastCutoff = campaign(
      'Past Cutoff Tour',
      'Tour',
      Date.today().addDays(5),
      new Map<String, Object>{
        'Ticket_Close_Date__c' => Date.today().addDays(-1),
        'Ticket_Close_Date_in_Past__c' => true
      }
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ pastCutoff });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isTrue(
      events[0].registrationClosed,
      'past the ticket close date, registration is closed'
    );
    Assert.isFalse(
      events[0].isFull,
      'Tickets Available — closed for a different reason than sold out'
    );
  }

  @IsTest
  private static void getPublishedEvents_soldOutStatusNoCutoff_isFullNotRegistrationClosed() {
    DATABASE_REPO_MOCK.reset();
    Campaign soldOut = campaign(
      'Full Tour',
      'Tour',
      Date.today().addDays(5),
      new Map<String, Object>{ 'Status' => 'Tickets Sold Out' }
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ soldOut });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isTrue(events[0].isFull);
    Assert.isFalse(
      events[0].registrationClosed,
      'no Ticket_Close_Date__c set — full is a status reason, not a date reason'
    );
  }

  @IsTest
  private static void getPublishedEvents_pastDatedCampaign_isExcluded() {
    DATABASE_REPO_MOCK.reset();
    Campaign past = campaign('Past Event', 'Tour', Date.today().addDays(-1));
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ past });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isTrue(events.isEmpty(), 'a past-dated Campaign must never reach the public catalog');
  }

  @IsTest
  private static void getPublishedEvents_blankFormLinkToForm_registrationUrlIsBlank() {
    DATABASE_REPO_MOCK.reset();
    Campaign noLink = campaign(
      'Fall Tour',
      'Tour',
      Date.today().addDays(10),
      new Map<String, Object>{ 'Form_Link_to_Form__c' => '' }
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ noLink });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual(
      '',
      events[0].registrationUrl,
      'a blank formula result (non-Event record types) must pass through blank, not null'
    );
  }

  @IsTest
  private static void getPublishedEvents_statusTicketsSoldOut_isFull() {
    DATABASE_REPO_MOCK.reset();
    Campaign soldOut = campaign(
      'Full Info Session',
      'Information Session',
      Date.today().addDays(3),
      new Map<String, Object>{ 'Status' => 'Tickets Sold Out' }
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ soldOut });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isTrue(
      events[0].isFull,
      'Status = Tickets Sold Out is full, regardless of any order count'
    );
  }

  @IsTest
  private static void getPublishedEvents_statusTicketsAvailable_isNotFull() {
    DATABASE_REPO_MOCK.reset();
    Campaign available = campaign(
      'Open Info Session',
      'Information Session',
      Date.today().addDays(3)
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ available });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isFalse(events[0].isFull, 'Status = Tickets Available is never full');
  }

  @IsTest
  private static void getPublishedEvents_ticketsReachCapacityWhileAvailable_isFull() {
    DATABASE_REPO_MOCK.reset();
    Campaign reachedCapacity = campaign(
      'Packed Tour',
      'Tour',
      Date.today().addDays(3),
      new Map<String, Object>{ 'Sold_Out__c' => true, 'Event_Capacity__c' => 40 }
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ reachedCapacity });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isTrue(
      events[0].isFull,
      'tickets sold reaching capacity is full even while Status still says Tickets Available'
    );
  }

  @IsTest
  private static void getPublishedEvents_soldOutFormulaWithBlankCapacity_isNotFull() {
    DATABASE_REPO_MOCK.reset();
    Campaign noCapacity = campaign(
      'Open Community Night',
      'Community Events',
      Date.today().addDays(3),
      new Map<String, Object>{ 'Sold_Out__c' => true, 'Event_Capacity__c' => null }
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ noCapacity });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isFalse(
      events[0].isFull,
      'Sold_Out__c reads a blank capacity as zero; an event with no capacity is never full by count'
    );
  }

  @IsTest
  private static void getPublishedEvents_queryIssued_selectsSoldOutAndCapacity() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>());

    SERVICE.getPublishedEvents();

    String soql = (String) DATABASE_REPO_MOCK.getCalls(
        DATABASE_REPO_MOCK.method.queryWithBinds()
      )[0]
      .get('query');
    Assert.isTrue(soql.contains('Sold_Out__c'), 'isFull needs the sold-out formula selected');
    Assert.isTrue(soql.contains('Event_Capacity__c'), 'isFull needs the capacity selected');
  }

  @IsTest
  private static void getPublishedEvents_queryIssued_gatesRecordTypeStatusAndDateInSoql() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>());

    SERVICE.getPublishedEvents();

    List<Map<String, Object>> calls = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.queryWithBinds()
    );
    Assert.areEqual(
      1,
      calls.size(),
      'exactly one query for the whole catalog — never one per event'
    );

    String soql = (String) calls[0].get('query');
    Assert.isTrue(
      soql.contains('RecordTypeId = :eventRecordTypeId'),
      'the record type gate is in the query, not only in the Apex re-check'
    );
    Assert.isTrue(
      soql.contains('Status IN :publishedStatuses'),
      'the status gate is in the query, not only in the Apex re-check'
    );
    Assert.isTrue(
      soql.contains('Event_Date__c >= :today'),
      'the date gate is in the query, not only in the Apex re-check'
    );
    Assert.isTrue(
      soql.contains('Display_in_Catalogue__c = true'),
      'the catalogue flag is in the query, not only in the Apex re-check'
    );
    Assert.isTrue(
      soql.contains('ORDER BY Event_Date__c ASC'),
      'cards are ordered by date in SOQL; nothing re-sorts them afterwards'
    );
    Assert.isTrue(soql.contains('Zeta_School__c'), 'the school filter needs this field selected');
    Assert.isTrue(soql.contains('Borough__c'), 'the borough filter needs this field selected');
    Assert.isTrue(soql.contains('Grade__c'), 'the grade filter needs this field selected');
    Assert.isTrue(
      soql.contains('LIMIT :maxEvents'),
      'the catalog caps what an unbounded org can hand a guest'
    );

    Map<String, Object> binds = (Map<String, Object>) calls[0].get('bindMap');
    Assert.areEqual(EVENT_RECORD_TYPE_ID, binds.get('eventRecordTypeId'));
    Assert.areEqual(Date.today(), binds.get('today'));
    Assert.areEqual(500, binds.get('maxEvents'));
    Assert.areEqual(
      new Set<String>{ 'Tickets Available', 'Tickets Sold Out' },
      new Set<String>((List<String>) binds.get('publishedStatuses')),
      'these two statuses are the entire public-visibility allowlist'
    );
  }

  @IsTest
  private static void getPublishedEvents_notDisplayedInCatalogue_isExcluded() {
    DATABASE_REPO_MOCK.reset();
    Campaign notInCatalogue = campaign(
      'Fall Tour',
      'Tour',
      Date.today().addDays(5),
      new Map<String, Object>{ 'Display_in_Catalogue__c' => false }
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ notInCatalogue });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isTrue(
      events.isEmpty(),
      'Display_in_Catalogue__c = false must never reach the public catalog'
    );
  }

  @IsTest
  private static void getPublishedEvents_eventDatedToday_isIncluded() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ campaign('Today Tour', 'Tour', Date.today()) });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual(1, events.size(), 'an event happening today has not passed yet');
  }

  @IsTest
  private static void getPublishedEvents_nullEventDate_isExcluded() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ campaign('Undated', 'Tour', null) });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isTrue(events.isEmpty(), 'an undated event cannot be shown to families');
  }

  @IsTest
  private static void getPublishedEvents_nullStatus_isExcluded() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Campaign>{
          campaign(
            'No Status',
            'Tour',
            Date.today().addDays(5),
            new Map<String, Object>{ 'Status' => null }
          )
        }
      );

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isTrue(events.isEmpty(), 'a campaign with no status is not published');
  }

  @IsTest
  private static void getPublishedEvents_mixedPublishedAndUnpublished_returnsOnlyPublished() {
    DATABASE_REPO_MOCK.reset();
    Campaign published = campaign('Fall Tour', 'Tour', Date.today().addDays(5));
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Campaign>{
          campaign(
            'Draft',
            'Tour',
            Date.today().addDays(4),
            new Map<String, Object>{ 'Status' => 'Planned' }
          ),
          published,
          campaign('Last Year', 'Tour', Date.today().addDays(-1))
        }
      );

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual(1, events.size(), 'skipping a row must not drop the rows around it');
    Assert.areEqual(published.Id, events[0].id);
  }

  @IsTest
  private static void getPublishedEvents_noMatchingCampaigns_returnsEmptyList() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>());

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isNotNull(events, 'an empty catalog returns a list, never null');
    Assert.isTrue(events.isEmpty());
  }

  @IsTest
  private static void getPublishedEvents_unrecognisedType_bucketsToCommunityEvents() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Campaign>{
          campaign('Principal Q&A', 'Meet Your Principal', Date.today().addDays(5)),
          campaign('Untyped', null, Date.today().addDays(6))
        }
      );

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual(
      'COMMUNITY',
      events[0].typeBucket,
      'a type the catalog does not recognise falls back rather than disappearing'
    );
    Assert.areEqual('Community Events', events[0].typeCategoryLabel);
    Assert.areEqual('COMMUNITY', events[1].typeBucket, 'a blank type falls back the same way');
  }

  @IsTest
  private static void getPublishedEvents_zoomWebinar_bucketsToWebinars() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Campaign>{ campaign('Online Session', 'Zoom Webinar', Date.today().addDays(5)) }
      );

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual('WEBINAR', events[0].typeBucket);
    Assert.areEqual('Webinars', events[0].typeCategoryLabel);
  }

  @IsTest
  private static void getPublishedEvents_schoolToursType_bucketsToTours() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Campaign>{
          campaign('Campus Walkthrough', 'School Tours', Date.today().addDays(5))
        }
      );

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual('TOUR', events[0].typeBucket);
    Assert.areEqual('School Tours and Open Houses', events[0].typeCategoryLabel);
  }

  @IsTest
  private static void getPublishedEvents_schoolOpenHouseType_bucketsToTours() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Campaign>{
          campaign('Spring Open House', 'School Open House', Date.today().addDays(5))
        }
      );

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual('TOUR', events[0].typeBucket);
    Assert.areEqual('School Tours and Open Houses', events[0].typeCategoryLabel);
  }

  // No test covers 'Community Events' as its own BUCKET_BY_TYPE entry — it is
  // unobservable from the DTO while DEFAULT_BUCKET is also COMMUNITY.

  @IsTest
  private static void getPublishedEvents_blankGrade_flagsIsAllGrades() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Campaign>{
          campaign(
            'Open House',
            'Webinar',
            Date.today().addDays(5),
            new Map<String, Object>{ 'Grade__c' => null }
          )
        }
      );

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isNull(events[0].gradeBand);
    Assert.isTrue(events[0].isAllGrades, 'a blank Grade__c means the event serves every grade');
  }

  @IsTest
  private static void getPublishedEvents_populatedSchoolLevel_carriesValueAndLabel() {
    Schema.PicklistEntry level = Campaign.Grade_Band__c.getDescribe().getPicklistValues()[0];
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Campaign>{
          campaign(
            'Middle Tour',
            'Tour',
            Date.today().addDays(5),
            new Map<String, Object>{ 'Grade_Band__c' => level.getValue() }
          )
        }
      );

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual(level.getValue(), events[0].schoolLevel);
    Assert.areEqual(level.getLabel(), events[0].schoolLevelLabel);
  }

  @IsTest
  private static void getPublishedEvents_blankSchoolLevel_leavesBothNull() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<Campaign>{
          campaign(
            'Open House',
            'Webinar',
            Date.today().addDays(5),
            new Map<String, Object>{ 'Grade_Band__c' => null }
          )
        }
      );

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.isNull(events[0].schoolLevel);
    Assert.isNull(events[0].schoolLevelLabel);
  }

  @IsTest
  private static void isAllGrades_blank_isTrue() {
    Assert.isTrue(EventCatalogServiceImpl.isAllGrades(null), 'no grades set serves everyone');
    Assert.isTrue(EventCatalogServiceImpl.isAllGrades('  '));
  }

  @IsTest
  private static void isAllGrades_specificBand_isFalse() {
    Assert.isFalse(EventCatalogServiceImpl.isAllGrades('PK;K;1'));
  }

  @IsTest
  private static void getEventFilterOptions_returnsEventRecordTypeAndBoroughOptions() {
    DATABASE_REPO_MOCK.reset();

    EventFilterOptionsDto options = SERVICE.getEventFilterOptions();

    DATABASE_REPO_MOCK.never(DATABASE_REPO_MOCK.method.queryWithBinds());
    Assert.areEqual(
      Schema.SObjectType.Campaign.getRecordTypeInfosByDeveloperName()
        .get('Event')
        .getRecordTypeId(),
      options.eventRecordTypeId,
      'the grade and school filters read their values from the Event record type'
    );
    Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(
      JSON.serialize(options)
    );
    Assert.isFalse(
      payload.containsKey('schoolOptions'),
      'a describe lists every school value, including ones the Event record type leaves out'
    );
    Assert.isFalse(options.boroughOptions.isEmpty(), 'the borough filter is populated');
  }

  @IsTest
  private static void getPublishedEvent_publishedEvent_returnsMappedDto() {
    DATABASE_REPO_MOCK.reset();
    Campaign published = campaign('Fall Tour', 'Tour', Date.today().addDays(10));
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ published });

    PublicEventDto dto = SERVICE.getPublishedEvent(published.Id);

    Assert.isNotNull(dto);
    Assert.areEqual(published.Id, dto.id);
    Assert.areEqual('Fall Tour', dto.name);

    List<Map<String, Object>> calls = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.queryWithBinds()
    );
    String soql = (String) calls[0].get('query');
    Assert.isTrue(soql.contains('Id = :campaignId'), 'the requested id gates the query');
    Assert.isTrue(
      soql.contains('RecordTypeId = :eventRecordTypeId'),
      'the record type gate is in the query, not only in the Apex re-check'
    );
    Assert.isTrue(
      soql.contains('Status IN :publishedStatuses'),
      'the status gate is in the query, not only in the Apex re-check'
    );
    String whereClause = soql.substringAfter('WHERE');
    Assert.isFalse(
      whereClause.contains('Event_Date__c'),
      'a direct link is not gated on the catalog date filter — the field is selected for the DTO, never bound in the filter'
    );

    Map<String, Object> binds = (Map<String, Object>) calls[0].get('bindMap');
    Assert.areEqual(published.Id, binds.get('campaignId'), 'the requested id is what gets bound');
    Assert.isFalse(
      binds.containsKey('today'),
      'no date gate — a direct link ignores the catalog date filter'
    );
  }

  // Kelsey, 9/17: Event record type should resolve from a direct link even when "Display in Catalogue" is unchecked.
  @IsTest
  private static void getPublishedEvent_eventNotDisplayedInCatalogue_returnsEvent() {
    DATABASE_REPO_MOCK.reset();
    Campaign notInCatalogue = campaign(
      'Fall Tour',
      'Tour',
      Date.today().addDays(10),
      new Map<String, Object>{ 'Display_in_Catalogue__c' => false }
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ notInCatalogue });

    PublicEventDto dto = SERVICE.getPublishedEvent(notInCatalogue.Id);

    Assert.isNotNull(dto, 'a direct link resolves an event kept out of the catalogue');
    Assert.areEqual(notInCatalogue.Id, dto.id);
    Assert.areEqual('Fall Tour', dto.name);

    List<Map<String, Object>> calls = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.queryWithBinds()
    );
    String soql = (String) calls[0].get('query');
    String whereClause = soql.substringAfter('WHERE');
    Assert.isFalse(
      whereClause.contains('Display_in_Catalogue__c'),
      'a direct link never filters on the catalogue flag — the field is selected for the DTO, never bound in the filter'
    );
  }

  @IsTest
  private static void getPublishedEvent_nullId_returnsNull() {
    DATABASE_REPO_MOCK.reset();

    PublicEventDto dto = SERVICE.getPublishedEvent(null);

    Assert.isNull(dto, 'no id in the url resolves to not-found, not an error');
    DATABASE_REPO_MOCK.never(DATABASE_REPO_MOCK.method.queryWithBinds());
  }

  @IsTest
  private static void getPublishedEvent_unknownId_returnsNull() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>());

    PublicEventDto dto = SERVICE.getPublishedEvent(
      SObjectIds.generateFakeId(Schema.Campaign.SObjectType)
    );

    Assert.isNull(dto, 'an id that matches no campaign resolves to not-found');
  }

  @IsTest
  private static void getPublishedEvent_nonEventRecordType_returnsNull() {
    DATABASE_REPO_MOCK.reset();
    Campaign nonEvent = campaign('Not An Event', 'Tour', Date.today().addDays(5));
    nonEvent.RecordTypeId = SObjectIds.generateFakeId(Schema.Campaign.SObjectType);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ nonEvent });

    PublicEventDto dto = SERVICE.getPublishedEvent(nonEvent.Id);

    Assert.isNull(dto, 'a non-Event record type must never resolve, even by direct link');
  }

  @IsTest
  private static void getPublishedEvent_unpublishedStatus_returnsNull() {
    DATABASE_REPO_MOCK.reset();
    Campaign planned = campaign('Planned Event', 'Tour', Date.today().addDays(5));
    planned.Status = 'Planned';
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ planned });

    PublicEventDto dto = SERVICE.getPublishedEvent(planned.Id);

    Assert.isNull(dto, 'an unpublished Status must never resolve, even by direct link');
  }

  @IsTest
  private static void getPublishedEvent_malformedId_returnsNullRatherThanThrow() {
    DATABASE_REPO_MOCK.reset();

    PublicEventDto dto = SERVICE.getPublishedEvent('not-a-valid-id');

    Assert.isNull(dto, 'a malformed id fails the Id.valueOf conversion before any query runs');
    DATABASE_REPO_MOCK.never(DATABASE_REPO_MOCK.method.queryWithBinds());
  }

  @IsTest
  private static void getPublishedEvent_wellFormedIdForAnotherObject_returnsNull() {
    DATABASE_REPO_MOCK.reset();

    PublicEventDto dto = SERVICE.getPublishedEvent(
      SObjectIds.generateFakeId(Schema.Account.SObjectType)
    );

    Assert.isNull(
      dto,
      'a well-formed id for a different object type must never resolve, or bind into the Campaign query'
    );
    DATABASE_REPO_MOCK.never(DATABASE_REPO_MOCK.method.queryWithBinds());
  }

  @IsTest
  private static void isPastEvent_pastEvent_returnsTrueFromAGateOnlyQuery() {
    DATABASE_REPO_MOCK.reset();
    Campaign past = campaign('Spring Tour', 'Tour', Date.today().addDays(-3));
    past.Status = 'Past Event';
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ past });

    Boolean isPast = SERVICE.isPastEvent(past.Id);

    Assert.isTrue(isPast, 'a direct link to a Past Event is told apart from not-found');
    List<Map<String, Object>> calls = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.queryWithBinds()
    );
    String soql = (String) calls[0].get('query');
    Assert.isTrue(
      soql.startsWith('SELECT Id, RecordTypeId, Status FROM Campaign'),
      'only the gate fields are selected, so none of a past event\'s details are read'
    );
    Assert.isTrue(soql.contains('Id = :campaignId'), 'the requested id gates the query');
    Assert.isTrue(
      soql.contains('RecordTypeId = :eventRecordTypeId'),
      'the record type gate is in the query, not only in the Apex re-check'
    );
    Assert.isTrue(
      soql.contains('Status = :pastStatus'),
      'the status gate is in the query, not only in the Apex re-check'
    );
    Map<String, Object> binds = (Map<String, Object>) calls[0].get('bindMap');
    Assert.areEqual(past.Id, binds.get('campaignId'));
    Assert.areEqual(EVENT_RECORD_TYPE_ID, binds.get('eventRecordTypeId'));
    Assert.areEqual('Past Event', binds.get('pastStatus'));
  }

  @IsTest
  private static void isPastEvent_unknownId_returnsFalse() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>());

    Boolean isPast = SERVICE.isPastEvent(SObjectIds.generateFakeId(Schema.Campaign.SObjectType));

    Assert.isFalse(isPast, 'an id that matches no campaign stays not-found');
  }

  @IsTest
  private static void isPastEvent_publishedStatus_returnsFalse() {
    DATABASE_REPO_MOCK.reset();
    Campaign published = campaign('Fall Tour', 'Tour', Date.today().addDays(-3));
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ published });

    Boolean isPast = SERVICE.isPastEvent(published.Id);

    Assert.isFalse(isPast, 'only Status = Past Event counts as past, whatever the date');
  }

  @IsTest
  private static void isPastEvent_nonEventRecordType_returnsFalse() {
    DATABASE_REPO_MOCK.reset();
    Campaign nonEvent = campaign('Not An Event', 'Tour', Date.today().addDays(-3));
    nonEvent.Status = 'Past Event';
    nonEvent.RecordTypeId = SObjectIds.generateFakeId(Schema.Campaign.SObjectType);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ nonEvent });

    Boolean isPast = SERVICE.isPastEvent(nonEvent.Id);

    Assert.isFalse(isPast, 'a non-Event campaign never reads as a past event');
  }

  @IsTest
  private static void isPastEvent_malformedId_returnsFalseWithoutQuerying() {
    DATABASE_REPO_MOCK.reset();

    Assert.isFalse(SERVICE.isPastEvent(null), 'no id in the url stays not-found');
    Assert.isFalse(SERVICE.isPastEvent('not-a-valid-id'), 'a malformed id stays not-found');
    Assert.isFalse(
      SERVICE.isPastEvent(SObjectIds.generateFakeId(Schema.Account.SObjectType)),
      'an id for another object stays not-found'
    );
    DATABASE_REPO_MOCK.never(DATABASE_REPO_MOCK.method.queryWithBinds());
  }

  @IsTest
  private static void normalizeImageUrl_fileViewLink_rewritesToThumbnailHost() {
    String result = EventCatalogServiceImpl.normalizeImageUrl(
      'https://drive.google.com/file/d/1AbC-xyz_123/view?usp=sharing'
    );

    Assert.areEqual('https://lh3.googleusercontent.com/d/1AbC-xyz_123', result);
  }

  @IsTest
  private static void normalizeImageUrl_fileLinkNoSuffix_rewritesToThumbnailHost() {
    String result = EventCatalogServiceImpl.normalizeImageUrl(
      'https://drive.google.com/file/d/1AbC-xyz_123'
    );

    Assert.areEqual('https://lh3.googleusercontent.com/d/1AbC-xyz_123', result);
  }

  @IsTest
  private static void normalizeImageUrl_openIdLink_rewritesToThumbnailHost() {
    String result = EventCatalogServiceImpl.normalizeImageUrl(
      'https://drive.google.com/open?id=1AbC-xyz_123'
    );

    Assert.areEqual('https://lh3.googleusercontent.com/d/1AbC-xyz_123', result);
  }

  @IsTest
  private static void normalizeImageUrl_ucIdLink_rewritesToThumbnailHost() {
    String result = EventCatalogServiceImpl.normalizeImageUrl(
      'https://drive.google.com/uc?id=1AbC-xyz_123&export=download'
    );

    Assert.areEqual('https://lh3.googleusercontent.com/d/1AbC-xyz_123', result);
  }

  @IsTest
  private static void normalizeImageUrl_thumbnailIdLink_rewritesToThumbnailHost() {
    String result = EventCatalogServiceImpl.normalizeImageUrl(
      'https://drive.google.com/thumbnail?id=1AbC-xyz_123&sz=w400'
    );

    Assert.areEqual('https://lh3.googleusercontent.com/d/1AbC-xyz_123', result);
  }

  @IsTest
  private static void normalizeImageUrl_fileLinkWithUserIndex_rewritesToThumbnailHost() {
    String result = EventCatalogServiceImpl.normalizeImageUrl(
      'https://drive.google.com/file/u/0/d/1AbC-xyz_123/view?usp=sharing'
    );

    Assert.areEqual('https://lh3.googleusercontent.com/d/1AbC-xyz_123', result);
  }

  @IsTest
  private static void normalizeImageUrl_nonDriveUrl_isUnchanged() {
    String result = EventCatalogServiceImpl.normalizeImageUrl('https://example.com/img.png');

    Assert.areEqual('https://example.com/img.png', result);
  }

  @IsTest
  private static void normalizeImageUrl_blank_isUnchanged() {
    Assert.isNull(EventCatalogServiceImpl.normalizeImageUrl(null));
    Assert.areEqual('', EventCatalogServiceImpl.normalizeImageUrl(''));
  }

  // A lookalike host must never be treated as drive.google.com — the pattern
  // requires the host to end there, immediately followed by a path/query/end
  // boundary, so none of these three spoofs match.
  @IsTest
  private static void normalizeImageUrl_subdomainSpoofHost_isUnchanged() {
    String url = 'https://drive.google.com.evil.com/file/d/1AbC-xyz_123/view';

    Assert.areEqual(url, EventCatalogServiceImpl.normalizeImageUrl(url));
  }

  @IsTest
  private static void normalizeImageUrl_driveUrlInQueryParamOfOtherHost_isUnchanged() {
    String url = 'https://evil.com/?u=https://drive.google.com/file/d/1AbC-xyz_123';

    Assert.areEqual(url, EventCatalogServiceImpl.normalizeImageUrl(url));
  }

  @IsTest
  private static void normalizeImageUrl_userinfoSpoofHost_isUnchanged() {
    String url = 'https://drive.google.com@evil.com/file/d/1AbC-xyz_123';

    Assert.areEqual(url, EventCatalogServiceImpl.normalizeImageUrl(url));
  }

  @IsTest
  private static void getPublishedEvents_driveShareLink_imageUrlIsRewritten() {
    DATABASE_REPO_MOCK.reset();
    Campaign withDriveLink = campaign(
      'Fall Tour',
      'Tour',
      Date.today().addDays(5),
      new Map<String, Object>{
        'Form_Event_Image_URL__c' => 'https://drive.google.com/file/d/1AbC-xyz_123/view'
      }
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<Campaign>{ withDriveLink });

    List<PublicEventDto> events = SERVICE.getPublishedEvents();

    Assert.areEqual('https://lh3.googleusercontent.com/d/1AbC-xyz_123', events[0].imageUrl);
  }

  @IsTest
  private static void getMyRegistrations_noContact_returnsEmptyList() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds()).thenReturn(NO_CONTACT_USER);

    List<PublicEventDto> events = SERVICE.getMyRegistrations();

    Assert.isTrue(
      events.isEmpty(),
      'a guest or internal user has no Contact to match registrations against'
    );
    Assert.areEqual(
      1,
      DATABASE_REPO_MOCK.getCalls(DATABASE_REPO_MOCK.method.queryWithBinds()).size(),
      'no Contact means the CampaignMember query never runs'
    );
  }

  @IsTest
  private static void getMyRegistrations_activeRsvp_returnsRegisteredEventWithTicketQuantity() {
    DATABASE_REPO_MOCK.reset();
    Id contactId = SObjectIds.generateFakeId(Schema.Contact.SObjectType);
    Campaign event = campaign('Fall Tour', 'Tour', Date.today().addDays(10));
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(contactUser(contactId))
      .thenReturn(new List<CampaignMember>{ registration(event, contactId, 3) });

    List<PublicEventDto> events = SERVICE.getMyRegistrations();

    Assert.areEqual(1, events.size());
    PublicEventDto dto = events[0];
    Assert.areEqual(event.Id, dto.id);
    Assert.areEqual('Fall Tour', dto.name);
    Assert.isTrue(dto.isRegistered);
    Assert.areEqual(3, dto.ticketQuantity);
  }

  @IsTest
  private static void getMyRegistrations_nullTicketQuantity_defaultsToOne() {
    DATABASE_REPO_MOCK.reset();
    Id contactId = SObjectIds.generateFakeId(Schema.Contact.SObjectType);
    Campaign event = campaign('Fall Tour', 'Tour', Date.today().addDays(10));
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(contactUser(contactId))
      .thenReturn(new List<CampaignMember>{ registration(event, contactId, null) });

    List<PublicEventDto> events = SERVICE.getMyRegistrations();

    Assert.areEqual(1, events[0].ticketQuantity, 'a blank ticket count defaults to one seat');
  }

  @IsTest
  private static void getMyRegistrations_queryIssued_scopesToContactActiveRsvpUpcomingPublishedEvents() {
    DATABASE_REPO_MOCK.reset();
    Id contactId = SObjectIds.generateFakeId(Schema.Contact.SObjectType);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(contactUser(contactId))
      .thenReturn(new List<CampaignMember>());

    SERVICE.getMyRegistrations();

    List<Map<String, Object>> calls = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.queryWithBinds()
    );
    Assert.areEqual(2, calls.size());
    String soql = (String) calls[1].get('query');
    Assert.isTrue(
      soql.contains('ContactId = :contactId'),
      'scoped to the running user — never another contact\'s registrations'
    );
    Assert.isTrue(soql.contains('Status IN :registeredStatuses'), 'only Active RSVP counts');
    Assert.isTrue(soql.contains('Campaign.RecordTypeId = :eventRecordTypeId'));
    Assert.isTrue(soql.contains('Campaign.Status IN :publishedStatuses'));
    Assert.isTrue(soql.contains('Campaign.Event_Date__c >= :today'), 'a past event is excluded');
    Assert.isTrue(
      soql.contains('Campaign.Grade_Band__c'),
      'the school level is read through the member'
    );
    Assert.isFalse(soql.contains('toLabel'), 'the label comes from the schema, not the query');
    Assert.isTrue(soql.contains('ORDER BY Campaign.Event_Date__c ASC'));

    Map<String, Object> binds = (Map<String, Object>) calls[1].get('bindMap');
    Assert.areEqual(contactId, binds.get('contactId'));
    Assert.areEqual(
      new Set<String>{ 'Active RSVP' },
      new Set<String>((List<String>) binds.get('registeredStatuses')),
      'a Cancelled RSVP, or any other status, must never count as registered'
    );
    Assert.areEqual(EVENT_RECORD_TYPE_ID, binds.get('eventRecordTypeId'));
    Assert.areEqual(Date.today(), binds.get('today'));
  }

  // Same re-check getPublishedEvents and getPublishedEvent apply after their
  // own queries — the SOQL gate can be stale by the time Apex reads the row.
  @IsTest
  private static void getMyRegistrations_memberCampaignNoLongerPublished_isExcluded() {
    DATABASE_REPO_MOCK.reset();
    Id contactId = SObjectIds.generateFakeId(Schema.Contact.SObjectType);
    Campaign noLongerPublished = campaign(
      'Fall Tour',
      'Tour',
      Date.today().addDays(10),
      new Map<String, Object>{ 'Status' => 'Planned' }
    );
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(contactUser(contactId))
      .thenReturn(new List<CampaignMember>{ registration(noLongerPublished, contactId, 1) });

    List<PublicEventDto> events = SERVICE.getMyRegistrations();

    Assert.isTrue(
      events.isEmpty(),
      'a registration whose campaign is no longer published must not be listed'
    );
  }

  @IsTest
  private static void cancelRegistration_activeMember_setsStatusToCancelledRsvp() {
    DATABASE_REPO_MOCK.reset();
    Id contactId = SObjectIds.generateFakeId(Schema.Contact.SObjectType);
    Campaign event = campaign('Fall Tour', 'Tour', Date.today().addDays(10));
    CampaignMember member = registration(event, contactId, 2);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(contactUser(contactId))
      .thenReturn(new List<CampaignMember>{ member });
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects()).thenReturnVoid();

    SERVICE.cancelRegistration(event.Id);

    List<Map<String, Object>> updates = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.updateSObjects()
    );
    Assert.areEqual(1, updates.size(), 'exactly one update is issued');
    List<CampaignMember> updated = (List<CampaignMember>) updates[0].get('sobjects');
    Assert.areEqual(1, updated.size());
    Assert.areEqual(member.Id, updated[0].Id);
    Assert.areEqual('Cancelled RSVP', updated[0].Status);
  }

  @IsTest
  private static void cancelRegistration_noActiveMember_throwsAndUpdatesNothing() {
    DATABASE_REPO_MOCK.reset();
    Id contactId = SObjectIds.generateFakeId(Schema.Contact.SObjectType);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(contactUser(contactId))
      .thenReturn(new List<CampaignMember>());

    try {
      SERVICE.cancelRegistration(SObjectIds.generateFakeId(Schema.Campaign.SObjectType));
      Assert.fail('a missing registration should not be treated as cancelled');
    } catch (AuraHandledException e) {
      DATABASE_REPO_MOCK.never(DATABASE_REPO_MOCK.method.updateSObjects());
    }
  }

  @IsTest
  private static void cancelRegistration_noContact_throwsWithoutQueryingMembers() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds()).thenReturn(NO_CONTACT_USER);

    try {
      SERVICE.cancelRegistration(SObjectIds.generateFakeId(Schema.Campaign.SObjectType));
      Assert.fail('a user with no Contact has nothing to cancel');
    } catch (AuraHandledException e) {
      Assert.areEqual(
        1,
        DATABASE_REPO_MOCK.getCalls(DATABASE_REPO_MOCK.method.queryWithBinds()).size(),
        'no Contact means the CampaignMember query never runs'
      );
    }
  }

  @IsTest
  private static void cancelRegistration_queryIssued_scopesToRunningContactAndActiveRsvp() {
    DATABASE_REPO_MOCK.reset();
    Id contactId = SObjectIds.generateFakeId(Schema.Contact.SObjectType);
    Id campaignId = SObjectIds.generateFakeId(Schema.Campaign.SObjectType);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(contactUser(contactId))
      .thenReturn(new List<CampaignMember>());

    try {
      SERVICE.cancelRegistration(campaignId);
    } catch (AuraHandledException e) {
      // The empty result throws; this test only reads the recorded query.
    }

    List<Map<String, Object>> calls = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.queryWithBinds()
    );
    Assert.areEqual(2, calls.size());
    String soql = (String) calls[1].get('query');
    Assert.isTrue(
      soql.contains('ContactId = :contactId'),
      'scoped to the running user, never another contact\'s registration'
    );
    Assert.isTrue(soql.contains('CampaignId = :campaignId'));
    Assert.isTrue(soql.contains('Status IN :registeredStatuses'), 'only Active RSVP can be cancelled');
    Assert.isTrue(soql.contains('Campaign.RecordTypeId = :eventRecordTypeId'));

    Map<String, Object> binds = (Map<String, Object>) calls[1].get('bindMap');
    Assert.areEqual(contactId, binds.get('contactId'));
    Assert.areEqual(campaignId, binds.get('campaignId'));
    Assert.areEqual(
      new Set<String>{ 'Active RSVP' },
      new Set<String>((List<String>) binds.get('registeredStatuses'))
    );
    Assert.areEqual(EVENT_RECORD_TYPE_ID, binds.get('eventRecordTypeId'));
  }

  @IsTest
  private static void getCarouselImages_resourceFound_mapsToARelativeResourcePath() {
    DATABASE_REPO_MOCK.reset();
    Datetime modstamp = Datetime.newInstanceGmt(2026, 1, 1, 0, 0, 0);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<StaticResource>{ carouselResource('EventCarousel_1', modstamp) });

    List<String> images = SERVICE.getCarouselImages();

    Assert.areEqual(
      new List<String>{ '/resource/' + modstamp.getTime() + '/EventCarousel_1' },
      images
    );
  }

  @IsTest
  private static void getCarouselImages_multipleResources_mapsEachInQueryOrder() {
    DATABASE_REPO_MOCK.reset();
    Datetime modstampA = Datetime.newInstanceGmt(2026, 1, 1, 0, 0, 0);
    Datetime modstampB = Datetime.newInstanceGmt(2026, 2, 1, 0, 0, 0);
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<StaticResource>{
          carouselResource('EventCarousel_1', modstampA),
          carouselResource('EventCarousel_2', modstampB)
        }
      );

    List<String> images = SERVICE.getCarouselImages();

    Assert.areEqual(
      new List<String>{
        '/resource/' +
        modstampA.getTime() +
        '/EventCarousel_1',
        '/resource/' +
        modstampB.getTime() +
        '/EventCarousel_2'
      },
      images,
      'the SOQL ORDER BY Name drives the order — nothing re-sorts the rows afterwards'
    );
  }

  @IsTest
  private static void getCarouselImages_noResources_returnsEmptyList() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<StaticResource>());

    List<String> images = SERVICE.getCarouselImages();

    Assert.isNotNull(images, 'no carousel resources returns a list, never null');
    Assert.isTrue(images.isEmpty());
  }

  @IsTest
  private static void getCarouselImages_queryIssued_escapesUnderscoreCapsAndOrdersByName() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<StaticResource>());

    SERVICE.getCarouselImages();

    List<Map<String, Object>> calls = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.queryWithBinds()
    );
    Assert.areEqual(1, calls.size());
    String soql = (String) calls[0].get('query');
    Assert.isTrue(soql.contains('FROM StaticResource'));
    Assert.isTrue(soql.contains('Name LIKE :namePattern'));
    Assert.isTrue(soql.contains('ContentType LIKE :contentTypePattern'));
    Assert.isTrue(soql.contains('ORDER BY Name'));
    Assert.isTrue(soql.contains('LIMIT :maxImages'));

    Map<String, Object> binds = (Map<String, Object>) calls[0].get('bindMap');
    Assert.areEqual(
      'EventCarousel\\_%',
      binds.get('namePattern'),
      'the underscore must be escaped so it matches literally, not as a single-char wildcard'
    );
    Assert.areEqual('image/%', binds.get('contentTypePattern'));
    Assert.areEqual(20, binds.get('maxImages'));
  }

  private static StaticResource carouselResource(String name, Datetime systemModstamp) {
    return (StaticResource) ReadOnlySObject.newBuilder(Schema.StaticResource.SObjectType)
      .put('Name', name)
      .put('SystemModstamp', systemModstamp)
      .build();
  }

  private static List<User> contactUser(Id contactId) {
    return new List<User>{ new User(Id = UserInfo.getUserId(), ContactId = contactId) };
  }

  // Campaign is a parent (__r-style) relationship field on CampaignMember, so it
  // can't be set via the constructor — ReadOnlySObject's JSON round-trip is what
  // lets a plain Campaign sobject (from the campaign() helper below) populate it.
  private static CampaignMember registration(Campaign event, Id contactId, Object ticketQuantity) {
    return (CampaignMember) ReadOnlySObject.newBuilder(Schema.CampaignMember.SObjectType)
      .put('Id', SObjectIds.generateFakeId(Schema.CampaignMember.SObjectType))
      .put('CampaignId', event.Id)
      .put('ContactId', contactId)
      .put('Status', 'Active RSVP')
      .put('Quantity_of_Tickets__c', ticketQuantity)
      .put('Campaign', event)
      .build();
  }

  // Ticket_Close_Date_in_Past__c is a formula field: Apex won't compile a
  // direct assignment to it, even on an unsaved SObject, so ReadOnlySObject
  // builds the fake row instead. `overrides` layers on top for fields (like
  // the formula) that can't be set after construction.
  private static Campaign campaign(String name, String type, Date eventDate) {
    return campaign(name, type, eventDate, new Map<String, Object>());
  }

  private static Campaign campaign(
    String name,
    String type,
    Date eventDate,
    Map<String, Object> overrides
  ) {
    return (Campaign) ReadOnlySObject.newBuilder(Campaign.SObjectType)
      .putAll(
        new Map<String, Object>{
          'Id' => SObjectIds.generateFakeId(Schema.Campaign.SObjectType),
          'Name' => name,
          'Type' => type,
          'RecordTypeId' => EVENT_RECORD_TYPE_ID,
          'IsActive' => true,
          'Status' => 'Tickets Available',
          'Event_Date__c' => eventDate,
          'Start_Time__c' => Time.newInstance(9, 0, 0, 0),
          'End_Time__c' => null,
          'Location__c' => '123 Main St',
          'Zeta_School__c' => 'Inwood Elementary',
          'Borough__c' => 'Manhattan',
          'Grade__c' => 'PK;K;1',
          'Description' => 'Come tour our campus',
          'Event_Details__c' => 'Please join us!',
          'Form_Event_Image_URL__c' => 'https://example.com/img.png',
          'Form_Link_to_Form__c' => 'https://zetacharterschools.tfaforms.net/27?id=abc',
          'Ticket_Close_Date__c' => null,
          'Ticket_Close_Date_in_Past__c' => false,
          'Display_in_Catalogue__c' => true,
          'Event_Address__Street__s' => '555 W 181st St',
          'Event_Address__City__s' => 'New York',
          'Event_Address__StateCode__s' => 'NY',
          'Event_Address__PostalCode__s' => '10033',
          'Event_Address__CountryCode__s' => 'US',
          'Event_Capacity__c' => 50,
          'Sold_Out__c' => false,
          'Event_Image_Focus__c' => 'Center'
        }
      )
      .putAll(overrides)
      .build();
  }
}