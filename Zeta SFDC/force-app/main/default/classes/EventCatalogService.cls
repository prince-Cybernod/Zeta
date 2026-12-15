/**
 * Read-only public events catalog. Every method returns only data a guest
 * user (zero object permissions in this org) is allowed to see.
 */
public interface EventCatalogService {
  /**
   * @return published events: Event record type, active, dated today or later.
   */
  List<PublicEventDto> getPublishedEvents();

  /**
   * @return the option lists for the catalog's filter bar.
   */
  EventFilterOptionsDto getEventFilterOptions();

  /**
   * Resolves a single published event for a direct, shareable link. Gated
   * only on Event record type and a publishable Status — not on
   * Display_in_Catalogue__c or the event's date.
   *
   * @return the event, or null if the id does not resolve to a published Event.
   */
  PublicEventDto getPublishedEvent(String campaignId);

  /**
   * Tells a retired event apart from a link that matches nothing, without
   * returning any of the event's details.
   *
   * @return whether the id resolves to an Event whose Status is Past Event.
   */
  Boolean isPastEvent(String campaignId);

  /**
   * @return the running user's upcoming registered events, soonest first.
   * Empty for a guest or internal user — neither has a Contact.
   */
  List<PublicEventDto> getMyRegistrations();

  /**
   * Cancels the running user's own registration for an event. A registration
   * belonging to anyone else is never touched.
   *
   * @throws AuraHandledException if the running user has no active registration
   * for the event.
   */
  void cancelRegistration(Id campaignId);

  /**
   * @return the catalog hero's carousel photos, as relative resource paths,
   * in Name order.
   */
  List<String> getCarouselImages();
}