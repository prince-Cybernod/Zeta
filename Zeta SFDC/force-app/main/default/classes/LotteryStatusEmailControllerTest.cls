/** Tests for {@link LotteryStatusEmailController}. */
@IsTest(IsParallel=true)
private class LotteryStatusEmailControllerTest {
  private static final DatabaseRepoMock DATABASE_REPO_MOCK;

  static {
    DATABASE_REPO_MOCK = new DatabaseRepoMock();
    LotteryStatusEmailController.databaseRepo = DATABASE_REPO_MOCK;
  }

  @IsTest
  private static void getSchoolApplications_noApplicationId_returnsEmptyWithoutQuery() {
    DATABASE_REPO_MOCK.reset();
    LotteryStatusEmailController controller = new LotteryStatusEmailController();

    List<LotteryStatusEmailController.SchoolApplicationRow> rows = controller.getSchoolApplications();

    Assert.isTrue(rows.isEmpty(), 'nothing to list without an application');
    DATABASE_REPO_MOCK.never(DATABASE_REPO_MOCK.method.queryWithBinds());
  }

  @IsTest
  private static void getSchoolApplications_applicationSet_queriesItsSchoolApplicationsByRank() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(new List<AcademicInterest>());
    Id applicationId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);
    LotteryStatusEmailController controller = new LotteryStatusEmailController();
    controller.applicationId = applicationId;

    controller.getSchoolApplications();

    Map<String, Object> call = DATABASE_REPO_MOCK.getCalls(
      DATABASE_REPO_MOCK.method.queryWithBinds()
    )[0];
    String query = (String) call.get('query');
    Map<String, Object> bindMap = (Map<String, Object>) call.get('bindMap');
    Assert.isTrue(
      query.contains('WHERE IndividualApplicationId = :applicationId'),
      'scoped to the one application'
    );
    Assert.isTrue(
      query.contains('ORDER BY School_Rank__c ASC NULLS LAST'),
      'the family\'s first choice comes first, unranked last'
    );
    Assert.areEqual(applicationId, bindMap.get('applicationId'));
  }

  @IsTest
  private static void getSchoolApplications_recordsReturned_mapsEachRowInQueryOrder() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<AcademicInterest>{
          buildSchoolApplication('Harbor Point Academy', 1, 'Seat Offered'),
          buildSchoolApplication('Ridgeview Community School', 2, 'Waitlisted'),
          buildSchoolApplication('Zeta Inwood Elementary', null, 'Eligible')
        }
      );
    LotteryStatusEmailController controller = new LotteryStatusEmailController();
    controller.applicationId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);

    List<LotteryStatusEmailController.SchoolApplicationRow> rows = controller.getSchoolApplications();

    Assert.areEqual(3, rows.size());
    Assert.areEqual('Harbor Point Academy', rows[0].schoolName);
    Assert.areEqual(1, rows[0].rank, 'a decimal rank renders as a whole number');
    Assert.areEqual('Seat Offered', rows[0].status);
    Assert.areEqual('Ridgeview Community School', rows[1].schoolName);
    Assert.areEqual(2, rows[1].rank);
    Assert.areEqual('Waitlisted', rows[1].status);
    Assert.areEqual('Zeta Inwood Elementary', rows[2].schoolName);
    Assert.isNull(rows[2].rank, 'an unranked application has no rank to show');
    Assert.areEqual('Eligible', rows[2].status);
  }

  @IsTest
  private static void getPlainTextList_recordsReturned_rendersOneLinePerApplication() {
    DATABASE_REPO_MOCK.reset();
    DATABASE_REPO_MOCK.when(DATABASE_REPO_MOCK.method.queryWithBinds())
      .thenReturn(
        new List<AcademicInterest>{
          buildSchoolApplication('Harbor Point Academy', 1, 'Seat Offered'),
          buildSchoolApplication('Zeta Inwood Elementary', null, 'Eligible')
        }
      );
    LotteryStatusEmailController controller = new LotteryStatusEmailController();
    controller.applicationId = SObjectIds.generateFakeId(Schema.IndividualApplication.SObjectType);

    String text = controller.getPlainTextList();

    Assert.areEqual(
      '\n- Harbor Point Academy (rank 1): Seat Offered\n- Zeta Inwood Elementary: Eligible',
      text,
      'an unranked application omits the rank'
    );
  }

  private static AcademicInterest buildSchoolApplication(
    String schoolName,
    Decimal rank,
    String status
  ) {
    String jsonStr = JSON.serialize(
      new Map<String, Object>{
        'attributes' => new Map<String, Object>{ 'type' => 'AcademicInterest' },
        'Id' => SObjectIds.generateFakeId(Schema.AcademicInterest.SObjectType),
        'fx_SchoolName__c' => schoolName,
        'School_Rank__c' => rank,
        'Status' => status
      }
    );
    return (AcademicInterest) JSON.deserialize(jsonStr, AcademicInterest.class);
  }
}