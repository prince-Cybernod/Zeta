/**
 * Attaches an uploaded file to a Campaign as its public event image.
 *
 * Reuses FileDistributionInvocable's get-or-create public distribution logic, then writes the
 * distribution's ContentDownloadUrl onto the Campaign's Form: Event Image URL field.
 */
public with sharing class CampaignEventImageUploadController {
  @TestVisible
  private final DatabaseRepo databaseRepo;

  public CampaignEventImageUploadController() {
    this(new SystemModeDatabaseRepo());
  }

  @TestVisible
  private CampaignEventImageUploadController(DatabaseRepo databaseRepo) {
    this.databaseRepo = databaseRepo;
  }

  @AuraEnabled
  public static void attachEventImage(Id campaignId, Id contentDocumentId) {
    new CampaignEventImageUploadController().attach(campaignId, contentDocumentId);
  }

  @TestVisible
  private void attach(Id campaignId, Id contentDocumentId) {
    FileDistributionInvocable.Request request = new FileDistributionInvocable.Request();
    request.contentDocumentId = contentDocumentId;

    List<FileDistributionInvocable.Result> results = FileDistributionInvocable.getOrCreateDistributions(
      new List<FileDistributionInvocable.Request>{ request }
    );
    FileDistributionInvocable.Result result = results.isEmpty() ? null : results[0];
    if (result == null || !result.isSuccess || String.isBlank(result.contentDownloadUrl)) {
      throw new AuraHandledException('Could not create a public link for the uploaded image.');
    }

    databaseRepo.updateSObjects(
      new List<Campaign>{
        new Campaign(Id = campaignId, Form_Event_Image_URL__c = result.contentDownloadUrl)
      }
    );
  }
}