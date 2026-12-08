/** Tests for {@link EventCatalogController}. */
@IsTest(IsParallel=true)
private class EventCatalogControllerTest {
  private static final EventCatalogServiceMock SERVICE_MOCK;

  static {
    SERVICE_MOCK = new EventCatalogServiceMock();
    EventCatalogController.service = SERVICE_MOCK;
  }

  @IsTest
  private static void getPublishedEvents_serviceReturnsEvents_returnsThemUnchanged() {
    SERVICE_MOCK.reset();
    PublicEventDto dto = new PublicEventDto();
    dto.name = 'Fall Tour';
    List<PublicEventDto> served = new List<PublicEventDto>{ dto };
    SERVICE_MOCK.when(SERVICE_MOCK.method.getPublishedEvents()).thenReturn(served);

    List<PublicEventDto> result = EventCatalogController.getPublishedEvents();

    Assert.areEqual(served, result, 'the controller passes the service result through untouched');
    SERVICE_MOCK.verify(SERVICE_MOCK.method.getPublishedEvents(), 1);
  }

  @IsTest
  private static void getPublishedEvents_serviceThrows_returnsTheGuestFacingMessage() {
    SERVICE_MOCK.reset();
    SERVICE_MOCK.when(SERVICE_MOCK.method.getPublishedEvents())
      .thenThrow(new QueryException('SELECT exploded'));

    try {
      EventCatalogController.getPublishedEvents();
      Assert.fail('the controller should not swallow a service failure');
    } catch (AuraHandledException e) {
      Assert.areEqual(
        EventCatalogController.UNAVAILABLE_MESSAGE,
        e.getMessage(),
        'an unauthenticated visitor sees fixed copy, never the underlying error'
      );
    }
  }

  @IsTest
  private static void getEventFilterOptions_serviceReturnsOptions_returnsThemUnchanged() {
    SERVICE_MOCK.reset();
    EventFilterOptionsDto dto = new EventFilterOptionsDto();
    dto.boroughOptions = new List<Map<String, String>>{
      new Map<String, String>{ 'value' => 'Manhattan', 'label' => 'Manhattan' }
    };
    SERVICE_MOCK.when(SERVICE_MOCK.method.getEventFilterOptions()).thenReturn(dto);

    EventFilterOptionsDto result = EventCatalogController.getEventFilterOptions();

    Assert.areEqual(dto, result, 'the controller passes the service result through untouched');
    SERVICE_MOCK.verify(SERVICE_MOCK.method.getEventFilterOptions(), 1);
  }

  @IsTest
  private static void getEventFilterOptions_serviceThrows_returnsTheGuestFacingMessage() {
    SERVICE_MOCK.reset();
    SERVICE_MOCK.when(SERVICE_MOCK.method.getEventFilterOptions())
      .thenThrow(new QueryException('describe exploded'));

    try {
      EventCatalogController.getEventFilterOptions();
      Assert.fail('the controller should not swallow a service failure');
    } catch (AuraHandledException e) {
      Assert.areEqual(EventCatalogController.UNAVAILABLE_MESSAGE, e.getMessage());
    }
  }

  @IsTest
  private static void getPublishedEvent_serviceReturnsEvent_returnsItUnchanged() {
    SERVICE_MOCK.reset();
    PublicEventDto dto = new PublicEventDto();
    dto.name = 'Fall Tour';
    Id campaignId = SObjectIds.generateFakeId(Schema.Campaign.SObjectType);
    SERVICE_MOCK.when(SERVICE_MOCK.method.getPublishedEvent()).thenReturn(dto);

    PublicEventDto result = EventCatalogController.getPublishedEvent(campaignId);

    Assert.areEqual(dto, result, 'the controller passes the service result through untouched');
    SERVICE_MOCK.verify(SERVICE_MOCK.method.getPublishedEvent(), 1);
  }

  @IsTest
  private static void getPublishedEvent_serviceReturnsNull_returnsNull() {
    SERVICE_MOCK.reset();
    SERVICE_MOCK.when(SERVICE_MOCK.method.getPublishedEvent()).thenReturn(null);

    PublicEventDto result = EventCatalogController.getPublishedEvent(
      SObjectIds.generateFakeId(Schema.Campaign.SObjectType)
    );

    Assert.isNull(result, 'an id that does not resolve is not-found, not an error');
  }

  @IsTest
  private static void getPublishedEvent_serviceThrows_returnsTheGuestFacingMessage() {
    SERVICE_MOCK.reset();
    SERVICE_MOCK.when(SERVICE_MOCK.method.getPublishedEvent())
      .thenThrow(new QueryException('SELECT exploded'));

    try {
      EventCatalogController.getPublishedEvent(
        SObjectIds.generateFakeId(Schema.Campaign.SObjectType)
      );
      Assert.fail('the controller should not swallow a service failure');
    } catch (AuraHandledException e) {
      Assert.areEqual(
        EventCatalogController.UNAVAILABLE_MESSAGE,
        e.getMessage(),
        'an unauthenticated visitor sees fixed copy, never the underlying error'
      );
    }
  }

  @IsTest
  private static void isPastEvent_serviceReturnsTrue_returnsTrue() {
    SERVICE_MOCK.reset();
    Id campaignId = SObjectIds.generateFakeId(Schema.Campaign.SObjectType);
    SERVICE_MOCK.when(SERVICE_MOCK.method.isPastEvent()).thenReturn(true);

    Boolean result = EventCatalogController.isPastEvent(campaignId);

    Assert.isTrue(result, 'the controller passes the service result through untouched');
    SERVICE_MOCK.verify(SERVICE_MOCK.method.isPastEvent(), 1);
  }

  @IsTest
  private static void isPastEvent_serviceThrows_returnsTheGuestFacingMessage() {
    SERVICE_MOCK.reset();
    SERVICE_MOCK.when(SERVICE_MOCK.method.isPastEvent())
      .thenThrow(new QueryException('SELECT exploded'));

    try {
      EventCatalogController.isPastEvent(SObjectIds.generateFakeId(Schema.Campaign.SObjectType));
      Assert.fail('the controller should not swallow a service failure');
    } catch (AuraHandledException e) {
      Assert.areEqual(EventCatalogController.UNAVAILABLE_MESSAGE, e.getMessage());
    }
  }

  @IsTest
  private static void getMyRegistrations_serviceReturnsEvents_returnsThemUnchanged() {
    SERVICE_MOCK.reset();
    PublicEventDto dto = new PublicEventDto();
    dto.name = 'Fall Tour';
    dto.isRegistered = true;
    List<PublicEventDto> served = new List<PublicEventDto>{ dto };
    SERVICE_MOCK.when(SERVICE_MOCK.method.getMyRegistrations()).thenReturn(served);

    List<PublicEventDto> result = EventCatalogController.getMyRegistrations();

    Assert.areEqual(served, result, 'the controller passes the service result through untouched');
    SERVICE_MOCK.verify(SERVICE_MOCK.method.getMyRegistrations(), 1);
  }

  @IsTest
  private static void getMyRegistrations_serviceThrows_returnsTheGuestFacingMessage() {
    SERVICE_MOCK.reset();
    SERVICE_MOCK.when(SERVICE_MOCK.method.getMyRegistrations())
      .thenThrow(new QueryException('SELECT exploded'));

    try {
      EventCatalogController.getMyRegistrations();
      Assert.fail('the controller should not swallow a service failure');
    } catch (AuraHandledException e) {
      Assert.areEqual(EventCatalogController.UNAVAILABLE_MESSAGE, e.getMessage());
    }
  }

  @IsTest
  private static void getCarouselImages_serviceReturnsImages_returnsThemUnchanged() {
    SERVICE_MOCK.reset();
    List<String> images = new List<String>{ '/resource/1700000000000/EventCarousel_1' };
    SERVICE_MOCK.when(SERVICE_MOCK.method.getCarouselImages()).thenReturn(images);

    List<String> result = EventCatalogController.getCarouselImages();

    Assert.areEqual(images, result, 'the controller passes the service result through untouched');
    SERVICE_MOCK.verify(SERVICE_MOCK.method.getCarouselImages(), 1);
  }

  @IsTest
  private static void getCarouselImages_serviceThrows_returnsTheGuestFacingMessage() {
    SERVICE_MOCK.reset();
    SERVICE_MOCK.when(SERVICE_MOCK.method.getCarouselImages())
      .thenThrow(new QueryException('SELECT exploded'));

    try {
      EventCatalogController.getCarouselImages();
      Assert.fail('the controller should not swallow a service failure');
    } catch (AuraHandledException e) {
      Assert.areEqual(
        EventCatalogController.UNAVAILABLE_MESSAGE,
        e.getMessage(),
        'an unauthenticated visitor sees fixed copy, never the underlying error'
      );
    }
  }

  @IsTest
  private static void cancelRegistration_validCampaign_delegatesToTheService() {
    SERVICE_MOCK.reset();
    SERVICE_MOCK.when(SERVICE_MOCK.method.cancelRegistration()).thenReturnVoid();
    Id campaignId = SObjectIds.generateFakeId(Schema.Campaign.SObjectType);

    EventCatalogController.cancelRegistration(campaignId);

    SERVICE_MOCK.verify(SERVICE_MOCK.method.cancelRegistration(), 1);
    Assert.areEqual(
      campaignId,
      SERVICE_MOCK.getCalls(SERVICE_MOCK.method.cancelRegistration())[0].get('campaignId'),
      'the controller hands the campaign id to the service unchanged'
    );
  }

  @IsTest
  private static void cancelRegistration_serviceThrows_returnsTheGuestFacingMessage() {
    SERVICE_MOCK.reset();
    SERVICE_MOCK.when(SERVICE_MOCK.method.cancelRegistration())
      .thenThrow(new QueryException('update exploded'));

    try {
      EventCatalogController.cancelRegistration(
        SObjectIds.generateFakeId(Schema.Campaign.SObjectType)
      );
      Assert.fail('the controller should not swallow a service failure');
    } catch (AuraHandledException e) {
      Assert.areEqual(EventCatalogController.UNAVAILABLE_MESSAGE, e.getMessage());
    }
  }
}