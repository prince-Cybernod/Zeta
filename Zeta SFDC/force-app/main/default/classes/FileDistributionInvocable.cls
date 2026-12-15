/**
 * Flow-invocable action that resolves an uploaded file's public download links.
 *
 * Given a ContentDocumentId, gets the file's existing public ContentDistribution if one
 * exists, or creates one, and returns its DistributionPublicUrl and ContentDownloadUrl.
 * Bulk-safe: one Request per uploaded file, one Result per Request, same order.
 *
 * Never throws: a blank, malformed, or unresolvable ContentDocumentId, or a caller without
 * create access to ContentDistribution, returns isSuccess = false instead of a Flow fault,
 * so the caller can branch on it directly.
 */
public with sharing class FileDistributionInvocable {
  @TestVisible
  private final DatabaseRepo databaseRepo;

  public FileDistributionInvocable() {
    this(new SystemModeDatabaseRepo());
  }

  @TestVisible
  private FileDistributionInvocable(DatabaseRepo databaseRepo) {
    this.databaseRepo = databaseRepo;
  }

  @InvocableMethod(
    Label='Get or Create Public Image Distribution'
    Description='Given an uploaded file ContentDocumentId, creates a public ContentDistribution if none exists yet and returns its DistributionPublicUrl, ContentDownloadUrl and a success indicator. Never throws: a blank or unresolvable id, or a caller without create access to ContentDistribution, returns isSuccess = false instead of a Flow fault.'
    Category='Files'
  )
  public static List<Result> getOrCreateDistributions(List<Request> requests) {
    return new FileDistributionInvocable().processAll(requests);
  }

  @TestVisible
  private List<Result> processAll(List<Request> requests) {
    List<Result> results = new List<Result>();
    if (requests == null || requests.isEmpty()) {
      return results;
    }

    Map<Integer, Id> documentIdByRequestIndex = new Map<Integer, Id>();
    List<Id> documentIdsWithDuplicates = new List<Id>();
    for (Integer i = 0; i < requests.size(); i++) {
      Id documentId = parseDocumentId(requests[i]?.contentDocumentId);
      if (documentId != null) {
        documentIdByRequestIndex.put(i, documentId);
        documentIdsWithDuplicates.add(documentId);
      }
    }

    Map<Id, ContentDistribution> distributionByDocumentId = resolveDistributions(
      documentIdsWithDuplicates
    );

    for (Integer i = 0; i < requests.size(); i++) {
      Result result = new Result();
      Id documentId = documentIdByRequestIndex.get(i);
      if (documentId == null) {
        result.isSuccess = false;
      } else {
        ContentDistribution distribution = distributionByDocumentId.get(documentId);
        result.isSuccess = distribution != null;
        result.distributionPublicUrl = distribution?.DistributionPublicUrl;
        result.contentDownloadUrl = distribution?.ContentDownloadUrl;
      }
      results.add(result);
    }
    return results;
  }

  private Map<Id, ContentDistribution> resolveDistributions(List<Id> documentIdsWithDuplicates) {
    Set<Id> documentIds = new Set<Id>(documentIdsWithDuplicates);

    Map<Id, Id> latestVersionIdByDocumentId = new Map<Id, Id>();
    for (
      ContentVersion version : (List<ContentVersion>) databaseRepo.queryWithBinds(
        'SELECT Id, ContentDocumentId FROM ContentVersion WHERE ContentDocumentId IN :documentIds AND IsLatest = TRUE',
        new Map<String, Object>{ 'documentIds' => documentIds }
      )
    ) {
      latestVersionIdByDocumentId.put(version.ContentDocumentId, version.Id);
    }

    Map<Id, ContentDistribution> distributionByDocumentId = new Map<Id, ContentDistribution>();
    for (
      ContentDistribution distribution : (List<ContentDistribution>) databaseRepo.queryWithBinds(
        'SELECT Id, ContentDocumentId, DistributionPublicUrl, ContentDownloadUrl FROM ContentDistribution WHERE ContentDocumentId IN :documentIds',
        new Map<String, Object>{ 'documentIds' => documentIds }
      )
    ) {
      distributionByDocumentId.put(distribution.ContentDocumentId, distribution);
    }

    List<ContentDistribution> toInsert = new List<ContentDistribution>();
    Map<Id, Integer> insertIndexByDocumentId = new Map<Id, Integer>();
    for (Id documentId : latestVersionIdByDocumentId.keySet()) {
      if (!distributionByDocumentId.containsKey(documentId)) {
        insertIndexByDocumentId.put(documentId, toInsert.size());
        toInsert.add(buildDistribution(latestVersionIdByDocumentId.get(documentId)));
      }
    }

    if (!toInsert.isEmpty()) {
      mergeInserted(toInsert, insertIndexByDocumentId, distributionByDocumentId);
    }
    return distributionByDocumentId;
  }

  private ContentDistribution buildDistribution(Id contentVersionId) {
    return new ContentDistribution(
      Name = 'Public Image Distribution',
      ContentVersionId = contentVersionId,
      PreferencesAllowViewInBrowser = true,
      PreferencesAllowOriginalDownload = true,
      PreferencesLinkLatestVersion = true,
      PreferencesNotifyOnVisit = false,
      PreferencesPasswordRequired = false
    );
  }

  private void mergeInserted(
    List<ContentDistribution> toInsert,
    Map<Id, Integer> insertIndexByDocumentId,
    Map<Id, ContentDistribution> distributionByDocumentId
  ) {
    List<Database.SaveResult> saveResults;
    try {
      saveResults = Database.insert(toInsert, false);
    } catch (System.TypeException e) {
      System.debug(
        LoggingLevel.ERROR,
        'ContentDistribution insert not allowed for the running user — ' + e.getMessage()
      );
      return;
    }
    Map<Id, Id> documentIdByNewId = new Map<Id, Id>();
    for (Id documentId : insertIndexByDocumentId.keySet()) {
      Database.SaveResult saveResult = saveResults[insertIndexByDocumentId.get(documentId)];
      if (saveResult.isSuccess()) {
        documentIdByNewId.put(saveResult.getId(), documentId);
      } else {
        logInsertFailure(documentId, saveResult);
      }
    }

    if (documentIdByNewId.isEmpty()) {
      return;
    }
    for (
      ContentDistribution inserted : (List<ContentDistribution>) databaseRepo.queryWithBinds(
        'SELECT Id, ContentDocumentId, DistributionPublicUrl, ContentDownloadUrl FROM ContentDistribution WHERE Id IN :insertedIds',
        new Map<String, Object>{ 'insertedIds' => documentIdByNewId.keySet() }
      )
    ) {
      distributionByDocumentId.put(documentIdByNewId.get(inserted.Id), inserted);
    }
  }

  private void logInsertFailure(Id documentId, Database.SaveResult saveResult) {
    List<String> messages = new List<String>();
    for (Database.Error err : saveResult.getErrors()) {
      messages.add(err.getStatusCode() + ': ' + err.getMessage());
    }
    System.debug(
      LoggingLevel.ERROR,
      'ContentDistribution insert failed for ContentDocumentId ' +
        documentId +
        ' — ' +
        String.join(messages, '; ')
    );
  }

  private Id parseDocumentId(String rawId) {
    if (String.isBlank(rawId)) {
      return null;
    }
    try {
      return Id.valueOf(rawId);
    } catch (System.StringException e) {
      return null;
    }
  }

  public class Request {
    @InvocableVariable(
      Label='Content Document Id'
      Description='Id of the uploaded file ContentDocument.'
    )
    public String contentDocumentId;
  }

  public class Result {
    @InvocableVariable(Label='Distribution Public Url')
    public String distributionPublicUrl;
    @InvocableVariable(Label='Content Download Url')
    public String contentDownloadUrl;
    @InvocableVariable(Label='Is Success')
    public Boolean isSuccess;
  }
}