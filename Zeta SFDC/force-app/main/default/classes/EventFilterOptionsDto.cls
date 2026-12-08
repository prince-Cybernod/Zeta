/**
 * Filter option lists for the public events catalog.
 */
public class EventFilterOptionsDto {
  @AuraEnabled
  public Id eventRecordTypeId;
  @AuraEnabled
  public List<Map<String, String>> boroughOptions;
}