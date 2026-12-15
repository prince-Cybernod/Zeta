@IsTest(IsParallel=true)
private class CampaignEventImageUploadControllerTest {
  private static final DatabaseRepoMock DATABASE_REPO_MOCK;

  static {
    DATABASE_REPO_MOCK = new DatabaseRepoMock();
  }

  @IsTest
  private static void attach_newUpload_writesContentDownloadUrlToEventImageField() {
    Id campaignId = SObjectIds.generateFakeId(Schema.Campaign.SObjectType);
    Id contentDocumentId = createDocument('Event Image');
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.updateSObjects()).thenReturnVoid();

    Test.startTest();
    new CampaignEventImageUploadController(DATABASE_REPO_MOCK).attach(campaignId, contentDocumentId);
    Test.stopTest();

    List<Map<String, Object>> calls = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.updateSObjects()
    );
    Assert.areEqual(1, calls.size());
    List<Campaign> updated = (List<Campaign>) calls[0].get('sobjects');
    Assert.areEqual(1, updated.size());
    Assert.areEqual(campaignId, updated[0].Id);
    Assert.isNotNull(updated[0].Form_Event_Image_URL__c);

    ContentDistribution distribution = [
      SELECT ContentDownloadUrl
      FROM ContentDistribution
      WHERE ContentDocumentId = :contentDocumentId
    ];
    Assert.areEqual(distribution.ContentDownloadUrl, updated[0].Form_Event_Image_URL__c);
  }

  @IsTest
  private static void attach_unresolvableDocumentId_throwsAndSkipsUpdate() {
    Id campaignId = SObjectIds.generateFakeId(Schema.Campaign.SObjectType);
    Id missingDocumentId = SObjectIds.generateFakeId(Schema.ContentDocument.SObjectType);

    Boolean threw = false;
    Test.startTest();
    try {
      new CampaignEventImageUploadController(DATABASE_REPO_MOCK).attach(campaignId, missingDocumentId);
    } catch (AuraHandledException e) {
      threw = true;
    }
    Test.stopTest();

    Assert.isTrue(threw, 'an unresolvable ContentDocumentId must raise AuraHandledException');
    DATABASE_REPO_MOCK.never(DATABASE_REPO_MOCK.method.updateSObjects());
  }

  private static Id createDocument(String title) {
    ContentVersion version = new ContentVersion(
      Title = title,
      PathOnClient = title + '.png',
      VersionData = Blob.valueOf('test')
    );
    insert version;
    return [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :version.Id].ContentDocumentId;
  }
}