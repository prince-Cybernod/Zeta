/**
 * Controller for the APFieldPathFinder component
 * @author David Schach
 */
public with sharing class ActionPlansFieldPathFinderController {
  /**
   * Gets compact date and reference field metadata for a batch of SObjects.
   * @param objectNames SObject API names to describe
   * @return Map of canonical SObject API name to compact metadata
   */
  @RemoteAction
  public static Map<String, Object> getObjectFieldMetadataRemote(List<String> objectNames) {
    return ActionPlanTemplateCreationController.getObjectFieldMetadataRemote(objectNames);
  }

  /**
   * Gets all user lookup fields for a given object.
   * @param objectName The API name of the object
   * @return Map of field API names to field labels
   */
  @RemoteAction
  public static Map<String, String> getUserLookupFieldsRemote(String objectName) {
    return ActionPlanTemplateCreationController.getUserLookupFieldsRemote(objectName);
  }

  /**
   * Gets all date fields for a given object.
   * @param objectName The API name of the object
   * @return Map of field API names to field labels
   */
  @RemoteAction
  public static Map<String, String> getDateFieldsRemote(String objectName) {
    return ActionPlanTemplateCreationController.getDateFieldsRemote(objectName);
  }

  /**
   * Gets all date fields for a given object with relationship metadata.
   * @param objectName The API name of the object
   * @return Map of field paths to field details (fieldName, relationshipName, label)
   */
  @RemoteAction
  public static Map<String, Map<String, Object>> getDateFieldsWithRelationshipsRemote(
      String objectName
  ) {
    return ActionPlanTemplateCreationController.getDateFieldsWithRelationshipsRemote(objectName);
  }

  /**
   * Gets all user lookup fields for a given object with relationship metadata.
   * @param objectName The API name of the object
   * @return Map of field paths to field details (fieldName, relationshipName, label)
   */
  @RemoteAction
  public static Map<String, Map<String, Object>> getUserLookupFieldsWithRelationshipsRemote(
      String objectName
  ) {
    return ActionPlanTemplateCreationController.getUserLookupFieldsWithRelationshipsRemote(
        objectName
    );
  }

  /**
   * Validates a related field path.
   * @param objectName The API name of the starting object
   * @param fieldPath The field path to validate (e.g., "Account.CreatedDate")
   * @return Map with validation results (success, message)
   */
  @RemoteAction
  public static Map<String, Object> validateFieldPathRemote(String objectName, String fieldPath) {
    return ActionPlanTemplateCreationController.validateFieldPathRemote(objectName, fieldPath);
  }
}