/*
Action Plans v4
David Schach 2022
https://appexchange.salesforce.com/appxListingDetail?listingId=a0N4V00000Gg6NVUAZ

Copyright (c) 2022, salesforce.com, inc.
All rights reserved.
SPDX-License-Identifier: BSD-3-Clause
For full license text, see the LICENSE file in the repo root or https://opensource.org/licenses/BSD-3-Clause
*/

/**
 * Tests for ActionPlansFieldPathFinderController and field metadata caching
 * @group Tests
 */
@IsTest
private class ActionPlansFieldPathFinderControllerTest {
  @IsTest
  private static void getObjectFieldMetadataReturnsCompactDatesAndRefs() {
    Test.startTest();
    Map<String, Object> result =
        ActionPlansFieldPathFinderController.getObjectFieldMetadataRemote(
            new List<String>{ 'Contact', 'Account' }
        );
    Test.stopTest();

    Assert.isTrue(result.containsKey('Contact'), 'Expected Contact metadata to be returned');
    Assert.isTrue(result.containsKey('Account'), 'Expected Account metadata to be returned');

    Map<String, Object> contactMeta = (Map<String, Object>) result.get('Contact');
    Assert.areEqual('Contact', contactMeta.get('name'), 'Expected canonical SObject name');

    List<Map<String, String>> dateFields = (List<Map<String, String>>) contactMeta.get('dates');
    Boolean foundBirthdate = false;
    for (Map<String, String> i : dateFields) {
      if (i.get('n') == 'Birthdate') {
        foundBirthdate = true;
        break;
      }
    }
    Assert.isTrue(foundBirthdate, 'Expected Contact.Birthdate in compact date metadata');

    List<Map<String, Object>> refFields = (List<Map<String, Object>>) contactMeta.get('refs');
    Boolean foundAccountRef = false;
    Boolean foundOwnerUserRef = false;
    Boolean foundMasterRecord = false;
    for (Map<String, Object> i : refFields) {
      String apiName = (String) i.get('n');
      if (apiName == 'MasterRecordId') {
        foundMasterRecord = true;
      }
      if (apiName == 'AccountId') {
        List<String> targets = (List<String>) i.get('t');
        if (i.get('r') == 'Account' && targets.contains('Account')) {
          foundAccountRef = true;
        }
      }
      if (apiName == 'OwnerId') {
        List<String> targets = (List<String>) i.get('t');
        if (targets.contains('User')) {
          foundOwnerUserRef = true;
        }
      }
    }
    Assert.isTrue(foundAccountRef, 'Expected AccountId reference edge with Account target');
    Assert.isTrue(foundOwnerUserRef, 'Expected OwnerId reference edge targeting User');
    Assert.isFalse(foundMasterRecord, 'MasterRecordId should be excluded from metadata');
  }

  @IsTest
  private static void getObjectFieldMetadataDeduplicatesAndHandlesInvalidNames() {
    Test.startTest();
    Map<String, Object> result =
        ActionPlansFieldPathFinderController.getObjectFieldMetadataRemote(
            new List<String>{ '', '  ', 'contact', 'Contact', 'NonExistentObject__xyz' }
        );
    Test.stopTest();

    Assert.areEqual(1, result.size(), 'Only valid unique SObject should be returned');
    Assert.isTrue(result.containsKey('Contact'), 'Contact should survive invalid sibling in batch');
  }

  @IsTest
  private static void getObjectFieldMetadataHandlesEmptyAndNullInputs() {
    Test.startTest();
    Map<String, Object> nullResult =
        ActionPlansFieldPathFinderController.getObjectFieldMetadataRemote(null);
    Map<String, Object> emptyResult =
        ActionPlansFieldPathFinderController.getObjectFieldMetadataRemote(new List<String>());
    Test.stopTest();

    Assert.isTrue(nullResult.isEmpty(), 'Null input should return empty map');
    Assert.isTrue(emptyResult.isEmpty(), 'Empty input should return empty map');
  }

  @IsTest
  private static void getObjectFieldMetadataCapsBatchSize() {
    List<String> manyNames = new List<String>();
    for (Integer i = 0; i < 30; i++) {
      manyNames.add('FakeObject_' + i + '__c');
    }
    manyNames.set(0, 'Account');
    manyNames.set(29, 'Contact');

    Test.startTest();
    Map<String, Object> result =
        ActionPlansFieldPathFinderController.getObjectFieldMetadataRemote(manyNames);
    Test.stopTest();

    Assert.isTrue(result.containsKey('Account'), 'Objects within batch cap should be returned');
    Assert.isFalse(result.containsKey('Contact'), 'Objects past batch cap of 25 should be skipped');
  }

  @IsTest
  private static void getDateFieldsWithRelationshipsReturnsDirectAndRelatedPaths() {
    Test.startTest();
    Map<String, Map<String, Object>> result =
        ActionPlansFieldPathFinderController.getDateFieldsWithRelationshipsRemote('Contact');
    Map<String, Map<String, Object>> blankResult =
        ActionPlansFieldPathFinderController.getDateFieldsWithRelationshipsRemote('');
    Test.stopTest();

    Assert.isTrue(result.containsKey('Birthdate'), 'Expected direct date field Birthdate');
    Assert.isTrue(
        result.containsKey('Account.CreatedDate'),
        'Expected related date field Account.CreatedDate'
    );
    Assert.isFalse(
        result.containsKey('Owner.LastLoginDate'),
        'Date traversal should skip recursing into User'
    );
    Assert.isTrue(blankResult.isEmpty(), 'Blank object name should return empty map');
  }

  @IsTest
  private static void getUserLookupFieldsWithRelationshipsReturnsUserPaths() {
    Test.startTest();
    Map<String, Map<String, Object>> result =
        ActionPlansFieldPathFinderController.getUserLookupFieldsWithRelationshipsRemote('Contact');
    Map<String, Map<String, Object>> blankResult =
        ActionPlansFieldPathFinderController.getUserLookupFieldsWithRelationshipsRemote('');
    Test.stopTest();

    Assert.isTrue(result.containsKey('Owner'), 'Expected direct Owner relationship path');
    Assert.isTrue(result.containsKey('OwnerId'), 'Expected direct OwnerId path');
    Assert.isTrue(result.containsKey('Account.Owner'), 'Expected related Account.Owner path');
    Assert.isTrue(blankResult.isEmpty(), 'Blank object name should return empty map');
  }

  @IsTest
  private static void legacyDateAndUserLookupRemoteMethodsReturnMaps() {
    Test.startTest();
    Map<String, String> dateFields =
        ActionPlansFieldPathFinderController.getDateFieldsRemote('Contact');
    Map<String, String> userFields =
        ActionPlansFieldPathFinderController.getUserLookupFieldsRemote('Contact');
    Map<String, String> invalidDates =
        ActionPlansFieldPathFinderController.getDateFieldsRemote('NoSuchObject__xyz');
    Map<String, String> invalidUsers =
        ActionPlansFieldPathFinderController.getUserLookupFieldsRemote('NoSuchObject__xyz');
    Test.stopTest();

    Assert.isTrue(dateFields.containsKey('Birthdate'), 'Expected Birthdate in legacy date map');
    Assert.isTrue(userFields.containsKey('Owner'), 'Expected Owner in legacy user map');
    Assert.isTrue(invalidDates.isEmpty(), 'Invalid object should return empty date map');
    Assert.isTrue(invalidUsers.isEmpty(), 'Invalid object should return empty user map');
  }

  @IsTest
  private static void validateFieldPathValidatesDateAndUserLookupPaths() {
    Test.startTest();
    Map<String, Object> validDate =
        ActionPlansFieldPathFinderController.validateFieldPathRemote(
            'Contact',
            'Account.CreatedDate'
        );
    Map<String, Object> validUser =
        ActionPlansFieldPathFinderController.validateFieldPathRemote(
            'Contact',
            'Account.OwnerId'
        );
    Map<String, Object> invalidField =
        ActionPlansFieldPathFinderController.validateFieldPathRemote(
            'Contact',
            'Account.NoSuchField__c'
        );
    Map<String, Object> invalidType =
        ActionPlansFieldPathFinderController.validateFieldPathRemote('Contact', 'LastName');
    Map<String, Object> blankInputs =
        ActionPlansFieldPathFinderController.validateFieldPathRemote('', '');
    Test.stopTest();

    Assert.areEqual(true, validDate.get('success'), 'Account.CreatedDate should validate');
    Assert.areEqual(false, validDate.get('isUserLookup'), 'Date path should not be user lookup');
    Assert.areEqual(true, validUser.get('success'), 'Account.OwnerId should validate');
    Assert.areEqual(true, validUser.get('isUserLookup'), 'OwnerId path should be user lookup');
    Assert.areEqual(false, invalidField.get('success'), 'Non-existent field should fail');
    Assert.areEqual(false, invalidType.get('success'), 'Text field should fail validation');
    Assert.areEqual(false, blankInputs.get('success'), 'Blank inputs should fail validation');
  }

  @IsTest
  private static void lazyControllerFieldMapsResetOnTargetObjectChange() {
    ActionPlanTemplate__c template = new ActionPlanTemplate__c(
        Name = 'Field Path Lazy Test',
        Target_Object_API_Name__c = 'Contact',
        Fallback_Queue__c = 'TestQueue'
    );
    Test.setCurrentPage(Page.ActionPlanTemplateCreation);
    ActionPlanTemplateCreationController controller =
        new ActionPlanTemplateCreationController(new ApexPages.StandardController(template));

    Test.startTest();
    controller.onLoad();
    Map<String, String> contactDates = controller.dateFields;
    Map<String, String> contactUsers = controller.userLookupFields;

    template.Target_Object_API_Name__c = 'Account';
    controller.updateFieldsForTargetObject();
    Map<String, String> accountDates = controller.dateFields;
    Test.stopTest();

    Assert.isTrue(
        contactDates.containsKey('Birthdate'),
        'Lazy getter should populate Contact dates'
    );
    Assert.isTrue(
        contactUsers.containsKey('Owner'),
        'Lazy getter should populate Contact users'
    );
    Assert.isFalse(
        accountDates.containsKey('Birthdate'),
        'After target object change, Account dates should not include Contact.Birthdate'
    );
    Assert.isTrue(
        accountDates.containsKey('CreatedDate'),
        'Account dates should include CreatedDate'
    );
  }
}