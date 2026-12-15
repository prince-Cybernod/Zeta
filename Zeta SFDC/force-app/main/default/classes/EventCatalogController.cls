/**
 * Apex controller for the public events catalog LWC. Guest-accessible: this
 * class and {@link EventCatalogServiceImpl} together are the entire security
 * model, since the guest profile has no object permissions to fall back on.
 */
public with sharing class EventCatalogController {
  @TestVisible
  private static EventCatalogService service = new EventCatalogServiceImpl();

  @TestVisible
  private static final String UNAVAILABLE_MESSAGE = System.Label.Events_LoadError;

  /**
   * @return every published event for the catalog's card grid.
   */
  @AuraEnabled(cacheable=true)
  public static List<PublicEventDto> getPublishedEvents() {
    try {
      return service.getPublishedEvents();
    } catch (Exception e) {
      throw unavailable(e);
    }
  }

  /**
   * @return the option lists for the catalog's filter bar.
   */
  @AuraEnabled(cacheable=true)
  public static EventFilterOptionsDto getEventFilterOptions() {
    try {
      return service.getEventFilterOptions();
    } catch (Exception e) {
      throw unavailable(e);
    }
  }

  /**
   * @return the event a shareable detail-page link points at, or null.
   */
  @AuraEnabled(cacheable=true)
  public static PublicEventDto getPublishedEvent(String campaignId) {
    try {
      return service.getPublishedEvent(campaignId);
    } catch (Exception e) {
      throw unavailable(e);
    }
  }

  /**
   * @return whether a detail-page link that resolves to no published event
   * points at one that has already passed.
   */
  @AuraEnabled(cacheable=true)
  public static Boolean isPastEvent(String campaignId) {
    try {
      return service.isPastEvent(campaignId);
    } catch (Exception e) {
      throw unavailable(e);
    }
  }

  /**
   * @return the running user's upcoming registered events, soonest first.
   * Not cacheable — the result is specific to the running user.
   */
  @AuraEnabled
  public static List<PublicEventDto> getMyRegistrations() {
    try {
      return service.getMyRegistrations();
    } catch (Exception e) {
      throw unavailable(e);
    }
  }

  /**
   * Cancels the running user's registration for an event. Not cacheable, since
   * it writes.
   */
  @AuraEnabled
  public static void cancelRegistration(Id campaignId) {
    try {
      service.cancelRegistration(campaignId);
    } catch (Exception e) {
      throw unavailable(e);
    }
  }

  /**
   * @return the catalog hero's carousel photos, as relative resource paths.
   */
  @AuraEnabled(cacheable=true)
  public static List<String> getCarouselImages() {
    try {
      return service.getCarouselImages();
    } catch (Exception e) {
      throw unavailable(e);
    }
  }

  // Callers here are unauthenticated visitors, so the detail stays in the log
  // and the page gets the same wording it already falls back to.
  private static AuraHandledException unavailable(Exception e) {
    System.debug(LoggingLevel.ERROR, 'Event catalog failed: ' + e);
    AuraHandledException handled = new AuraHandledException(UNAVAILABLE_MESSAGE);
    handled.setMessage(UNAVAILABLE_MESSAGE);
    return handled;
  }
}