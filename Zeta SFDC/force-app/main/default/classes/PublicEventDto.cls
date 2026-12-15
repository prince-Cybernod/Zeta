/**
 * Read-only shape for one card in the public events catalog. This is the
 * entire surface a guest user can see of a Campaign — never expose the raw
 * SObject to {@link EventCatalogController} callers.
 *
 * The field count is the point: this is a flat projection of one card, and
 * grouping the fields into sub-objects would only add shape for the client to
 * unpack.
 */
@SuppressWarnings('PMD.TooManyFields')
public class PublicEventDto {
  @AuraEnabled
  public Id id;
  @AuraEnabled
  public String name;
  @AuraEnabled
  public String type;
  // The catalog's three families. Derived here so the page never has to know
  // Campaign.Type's values, and so one definition drives filter, badge and art.
  @AuraEnabled
  public String typeBucket;
  @AuraEnabled
  public String typeCategoryLabel;
  @AuraEnabled
  public Date eventDate;
  @AuraEnabled
  public String eventTime;
  @AuraEnabled
  public String location;
  @AuraEnabled
  public String zetaSchool;
  @AuraEnabled
  public String borough;
  // Components of Campaign.Event_Address__c, for the detail page's map.
  @AuraEnabled
  public String addressStreet;
  @AuraEnabled
  public String addressCity;
  @AuraEnabled
  public String addressState;
  @AuraEnabled
  public String addressPostalCode;
  @AuraEnabled
  public String addressCountry;
  // Raw Campaign.Grade__c value: a multi-select picklist, semicolon-delimited.
  @AuraEnabled
  public String gradeBand;
  /** The event's school level as the Campaign.Grade_Band__c API value. */
  @AuraEnabled
  public String schoolLevel;
  /** The event's school level as its picklist label, for display. */
  @AuraEnabled
  public String schoolLevelLabel;
  // True when the event serves every grade, so the page compares a flag
  // rather than matching a sentinel string minted on this side of the wire.
  @AuraEnabled
  public Boolean isAllGrades;
  // Rich text HTML from Campaign.Event_Details__c, or plain text from Description.
  @AuraEnabled
  public String description;
  // description with markup removed, for a card excerpt or search.
  @AuraEnabled
  public String descriptionText;
  @AuraEnabled
  public String imageUrl;
  // CSS object-position for the cropped image, from Campaign.Event_Image_Focus__c.
  @AuraEnabled
  public String imagePosition;
  // Blank when Campaign.Form_Link_to_Form__c has no value (formula yields "" for non-Event
  // record types; every published event here is Event record type, so this is populated
  // whenever Custom Metadata has a registration form configured).
  @AuraEnabled
  public String registrationUrl;
  // Campaign.Status = 'Tickets Sold Out', or tickets sold have reached a set
  // Event_Capacity__c. Distinct from registrationClosed — different reason,
  // different card message.
  @AuraEnabled
  public Boolean isFull;
  // Past Campaign.Ticket_Close_Date__c, independent of isFull.
  @AuraEnabled
  public Boolean registrationClosed;
  // Set by getMyRegistrations only; the cacheable catalog and detail results
  // leave it false and the page marks registered events itself.
  @AuraEnabled
  public Boolean isRegistered;
  // Populated only by getMyRegistrations, from CampaignMember.Quantity_of_Tickets__c.
  @AuraEnabled
  public Integer ticketQuantity;
}