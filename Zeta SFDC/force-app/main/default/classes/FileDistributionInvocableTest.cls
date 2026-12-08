@IsTest(IsParallel=true)
private class FileDistributionInvocableTest {
  private static final DatabaseRepoMock DATABASE_REPO_MOCK;

  static {
    DATABASE_REPO_MOCK = new DatabaseRepoMock();
  }

  @IsTest
  private static void testBlankAndInvalidInput() {
    Id validDocumentId = SObjectIds.generateFakeId(Schema.ContentDocument.SObjectType);
    Id validVersionId = SObjectIds.generateFakeId(Schema.ContentVersion.SObjectType);
    Id validDistributionId = SObjectIds.generateFakeId(Schema.ContentDistribution.SObjectType);
    Id missingDocumentId = SObjectIds.generateFakeId(Schema.ContentDocument.SObjectType);

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<ContentVersion>{ fakeContentVersion(validVersionId, validDocumentId) })
      .thenReturn(
        new List<ContentDistribution>{
          fakeContentDistribution(
            validDistributionId,
            validDocumentId,
            'https://example.com/public/valid',
            'https://example.com/download/valid'
          )
        }
      );

    FileDistributionInvocable.Request blankRequest = new FileDistributionInvocable.Request();
    blankRequest.contentDocumentId = '';
    FileDistributionInvocable.Request malformedRequest = new FileDistributionInvocable.Request();
    malformedRequest.contentDocumentId = 'not-an-id';
    FileDistributionInvocable.Request missingRequest = new FileDistributionInvocable.Request();
    missingRequest.contentDocumentId = missingDocumentId;
    FileDistributionInvocable.Request validRequest = new FileDistributionInvocable.Request();
    validRequest.contentDocumentId = validDocumentId;

    Test.startTest();
    List<FileDistributionInvocable.Result> results = invokeViaMock(
      new List<FileDistributionInvocable.Request>{
        blankRequest,
        malformedRequest,
        missingRequest,
        validRequest
      }
    );
    Test.stopTest();

    Assert.areEqual(4, results.size());
    Assert.isFalse(results[0].isSuccess);
    Assert.isFalse(results[1].isSuccess);
    Assert.isFalse(results[2].isSuccess);
    Assert.isTrue(results[3].isSuccess);
    Assert.areEqual('https://example.com/public/valid', results[3].distributionPublicUrl);
    Assert.areEqual('https://example.com/download/valid', results[3].contentDownloadUrl);
    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.queryWithBinds(), 2);
  }

  @IsTest
  private static void testReusesExistingDistribution() {
    Id documentId = SObjectIds.generateFakeId(Schema.ContentDocument.SObjectType);
    Id versionId = SObjectIds.generateFakeId(Schema.ContentVersion.SObjectType);
    Id distributionId = SObjectIds.generateFakeId(Schema.ContentDistribution.SObjectType);

    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<ContentVersion>{ fakeContentVersion(versionId, documentId) })
      .thenReturn(
        new List<ContentDistribution>{
          fakeContentDistribution(
            distributionId,
            documentId,
            'https://example.com/public/existing',
            'https://example.com/download/existing'
          )
        }
      );

    FileDistributionInvocable.Request request = new FileDistributionInvocable.Request();
    request.contentDocumentId = documentId;

    Test.startTest();
    List<FileDistributionInvocable.Result> results = invokeViaMock(
      new List<FileDistributionInvocable.Request>{ request }
    );
    Test.stopTest();

    Assert.areEqual(1, results.size());
    Assert.isTrue(results[0].isSuccess);
    Assert.areEqual('https://example.com/public/existing', results[0].distributionPublicUrl);
    Assert.areEqual('https://example.com/download/existing', results[0].contentDownloadUrl);
    DATABASE_REPO_MOCK.verify(DATABASE_REPO_MOCK.method.queryWithBinds(), 2);
  }

  @IsTest
  private static void testCreateDuplicateAndReuseInOneBatch() {
    Id newDocumentId = createDocument('Event Image New');
    Id existingDocumentId = createDocument('Event Image Existing');
    ContentDistribution existingRead = createDistributionAndReadBack(existingDocumentId);

    FileDistributionInvocable.Request firstNew = new FileDistributionInvocable.Request();
    firstNew.contentDocumentId = newDocumentId;
    FileDistributionInvocable.Request secondNew = new FileDistributionInvocable.Request();
    secondNew.contentDocumentId = newDocumentId;
    FileDistributionInvocable.Request existingRequest = new FileDistributionInvocable.Request();
    existingRequest.contentDocumentId = existingDocumentId;

    Test.startTest();
    List<FileDistributionInvocable.Result> results = FileDistributionInvocable.getOrCreateDistributions(
      new List<FileDistributionInvocable.Request>{ firstNew, secondNew, existingRequest }
    );
    Test.stopTest();

    Assert.areEqual(3, results.size());

    Assert.isTrue(results[0].isSuccess);
    Assert.isNotNull(results[0].distributionPublicUrl);
    Assert.isNotNull(results[0].contentDownloadUrl);
    Assert.isTrue(results[1].isSuccess);
    Assert.areEqual(results[0].distributionPublicUrl, results[1].distributionPublicUrl);
    Assert.areEqual(results[0].contentDownloadUrl, results[1].contentDownloadUrl);
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM ContentDistribution WHERE ContentDocumentId = :newDocumentId]
    );

    Assert.isTrue(results[2].isSuccess);
    Assert.areEqual(existingRead.DistributionPublicUrl, results[2].distributionPublicUrl);
    Assert.areEqual(existingRead.ContentDownloadUrl, results[2].contentDownloadUrl);
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM ContentDistribution WHERE ContentDocumentId = :existingDocumentId]
    );
  }

  /**
   * Observes, under System.runAs, whether a user with no sharing or ownership of a file can
   * still reach an existing public ContentDistribution through this invocable, using
   * `Minimum Access - Salesforce` as a restricted-access proxy.
   */
  @IsTest
  private static void testRestrictedUserAccessUnderRunAs() {
    User restrictedUser = createMinimalAccessUser();

    Id ownerDocumentIdNoDistribution = createDocument('Owner File No Distribution');
    Id ownerDocumentIdWithDistribution = createDocument('Owner File With Distribution');
    ContentDistribution ownerExistingRead = createDistributionAndReadBack(
      ownerDocumentIdWithDistribution
    );

    FileDistributionInvocable.Result controlResult;
    FileDistributionInvocable.Result noAccessNoDistributionResult;
    FileDistributionInvocable.Result noAccessWithDistributionResult;

    System.runAs(restrictedUser) {
      Id ownDocumentId = createDocument('Restricted User Own File');
      controlResult = invokeStatic(ownDocumentId);
      noAccessNoDistributionResult = invokeStatic(ownerDocumentIdNoDistribution);
      noAccessWithDistributionResult = invokeStatic(ownerDocumentIdWithDistribution);
    }

    Assert.isTrue(
      controlResult.isSuccess,
      'control: a restricted user acting on their own file must still succeed'
    );
    Assert.isNotNull(controlResult.distributionPublicUrl);
    Assert.isNotNull(controlResult.contentDownloadUrl);

    Assert.isFalse(
      noAccessNoDistributionResult.isSuccess,
      'observed: the create-on-a-file-the-user-cannot-see path fails, it does not silently succeed'
    );
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM ContentDistribution
        WHERE ContentDocumentId = :ownerDocumentIdNoDistribution
      ]
    );

    Assert.isTrue(noAccessWithDistributionResult.isSuccess);
    Assert.areEqual(
      ownerExistingRead.DistributionPublicUrl,
      noAccessWithDistributionResult.distributionPublicUrl
    );
    Assert.areEqual(
      ownerExistingRead.ContentDownloadUrl,
      noAccessWithDistributionResult.contentDownloadUrl
    );
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM ContentDistribution
        WHERE ContentDocumentId = :ownerDocumentIdWithDistribution
      ]
    );
  }

  /**
   * Observes, under System.runAs, whether this org's actual Experience Cloud guest user can
   * reach an existing public ContentDistribution through this invocable, and what happens
   * when the guest's create attempt is refused by the platform.
   */
  @IsTest
  private static void testGuestUserAccessUnderRunAs() {
    User guest = guestUser();

    Id ownerDocumentIdNoDistribution = createDocument('Guest Owner File No Distribution');
    Id ownerDocumentIdWithDistribution = createDocument('Guest Owner File With Distribution');
    ContentDistribution ownerExistingRead = createDistributionAndReadBack(
      ownerDocumentIdWithDistribution
    );

    FileDistributionInvocable.Result guestWithDistributionResult;
    FileDistributionInvocable.Result guestNoDistributionResult;
    List<FileDistributionInvocable.Result> guestBatchResults;
    Boolean guestOwnFileThrew = false;
    String guestOwnFileMessage;
    FileDistributionInvocable.Result guestOwnFileResult;

    FileDistributionInvocable.Request existingRequest = new FileDistributionInvocable.Request();
    existingRequest.contentDocumentId = ownerDocumentIdWithDistribution;
    FileDistributionInvocable.Request noDistributionRequest = new FileDistributionInvocable.Request();
    noDistributionRequest.contentDocumentId = ownerDocumentIdNoDistribution;

    System.runAs(guest) {
      guestNoDistributionResult = invokeStatic(ownerDocumentIdNoDistribution);
      guestWithDistributionResult = invokeStatic(ownerDocumentIdWithDistribution);

      guestBatchResults = FileDistributionInvocable.getOrCreateDistributions(
        new List<FileDistributionInvocable.Request>{ existingRequest, noDistributionRequest }
      );

      Id guestOwnDocumentId;
      try {
        guestOwnDocumentId = createDocument('Guest Own File Control');
      } catch (Exception e) {
        guestOwnFileThrew = true;
        guestOwnFileMessage = e.getMessage();
      }
      if (!guestOwnFileThrew) {
        guestOwnFileResult = invokeStatic(guestOwnDocumentId);
      }
    }

    Assert.isFalse(
      guestNoDistributionResult.isSuccess,
      'observed: a caller without create access to ContentDistribution gets a graceful ' +
      'failure result, not a Flow fault'
    );
    Assert.isNull(guestNoDistributionResult.distributionPublicUrl);
    Assert.isNull(guestNoDistributionResult.contentDownloadUrl);

    Assert.isTrue(guestWithDistributionResult.isSuccess);
    Assert.areEqual(
      ownerExistingRead.DistributionPublicUrl,
      guestWithDistributionResult.distributionPublicUrl
    );
    Assert.areEqual(
      ownerExistingRead.ContentDownloadUrl,
      guestWithDistributionResult.contentDownloadUrl
    );

    Assert.areEqual(
      2,
      guestBatchResults.size(),
      'bulk claim: one Request without create access does not cost the other Requests ' +
      'in the same batch their own Results'
    );
    Assert.isTrue(guestBatchResults[0].isSuccess);
    Assert.areEqual(
      ownerExistingRead.DistributionPublicUrl,
      guestBatchResults[0].distributionPublicUrl
    );
    Assert.areEqual(ownerExistingRead.ContentDownloadUrl, guestBatchResults[0].contentDownloadUrl);
    Assert.isFalse(guestBatchResults[1].isSuccess);
    Assert.isNull(guestBatchResults[1].distributionPublicUrl);
    Assert.isNull(guestBatchResults[1].contentDownloadUrl);

    if (guestOwnFileThrew) {
      Assert.isNotNull(
        guestOwnFileMessage,
        'observed: the guest user cannot even create its own ContentVersion — ' +
        guestOwnFileMessage
      );
    } else {
      Assert.isTrue(
        guestOwnFileResult.isSuccess,
        'control: a guest acting on a file it just created itself must still succeed'
      );
      Assert.isNotNull(guestOwnFileResult.distributionPublicUrl);
      Assert.isNotNull(guestOwnFileResult.contentDownloadUrl);
    }
  }

  private static FileDistributionInvocable.Result invokeStatic(Id documentId) {
    FileDistributionInvocable.Request request = new FileDistributionInvocable.Request();
    request.contentDocumentId = documentId;
    return FileDistributionInvocable.getOrCreateDistributions(
      new List<FileDistributionInvocable.Request>{ request }
    )[0];
  }

  private static User createMinimalAccessUser() {
    Profile minimalAccessProfile = [
      SELECT Id
      FROM Profile
      WHERE Name = 'Minimum Access - Salesforce'
      LIMIT 1
    ];
    String uniqueSuffix = String.valueOf(Crypto.getRandomInteger());
    User restrictedUser = new User(
      FirstName = 'No Access',
      LastName = 'Test User',
      Email = 'no.access.test@example.com.invalid',
      Username = 'no.access.test.' + uniqueSuffix + '@example.com.invalid',
      Alias = 'noaccess',
      TimeZoneSidKey = 'America/Los_Angeles',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US',
      ProfileId = minimalAccessProfile.Id
    );
    insert restrictedUser;
    return restrictedUser;
  }

  private static User guestUser() {
    return [
      SELECT Id
      FROM User
      WHERE UserType = 'Guest' AND Profile.Name = 'Zeta Charter Schools Profile'
      LIMIT 1
    ];
  }

  private static List<FileDistributionInvocable.Result> invokeViaMock(
    List<FileDistributionInvocable.Request> requests
  ) {
    return new FileDistributionInvocable(DATABASE_REPO_MOCK).processAll(requests);
  }

  private static ContentVersion fakeContentVersion(Id versionId, Id documentId) {
    return (ContentVersion) JSON.deserialize(
      JSON.serialize(
        new Map<String, Object>{ 'Id' => versionId, 'ContentDocumentId' => documentId }
      ),
      ContentVersion.class
    );
  }

  private static ContentDistribution fakeContentDistribution(
    Id distributionId,
    Id documentId,
    String publicUrl,
    String downloadUrl
  ) {
    return (ContentDistribution) JSON.deserialize(
      JSON.serialize(
        new Map<String, Object>{
          'Id' => distributionId,
          'ContentDocumentId' => documentId,
          'DistributionPublicUrl' => publicUrl,
          'ContentDownloadUrl' => downloadUrl
        }
      ),
      ContentDistribution.class
    );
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

  private static ContentDistribution createDistributionAndReadBack(Id documentId) {
    Id versionId = [
      SELECT Id
      FROM ContentVersion
      WHERE ContentDocumentId = :documentId AND IsLatest = TRUE
    ]
    .Id;
    ContentDistribution existing = new ContentDistribution(
      Name = 'Public Image Distribution',
      ContentVersionId = versionId,
      PreferencesAllowViewInBrowser = true,
      PreferencesAllowOriginalDownload = true,
      PreferencesLinkLatestVersion = true,
      PreferencesNotifyOnVisit = false,
      PreferencesPasswordRequired = false
    );
    insert existing;
    return [
      SELECT DistributionPublicUrl, ContentDownloadUrl
      FROM ContentDistribution
      WHERE Id = :existing.Id
    ];
  }
}