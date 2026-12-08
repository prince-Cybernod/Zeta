/**
 * Controller for the {@code LotteryApplicationStatusTable} email component. Lists every school
 * application on one Individual Application in the family's rank order.
 */
public with sharing class LotteryStatusEmailController {
  // System mode: the user whose change fires the email may not see every school application on
  // the family's Individual Application, and the email has to list all of them.
  @TestVisible
  private static DatabaseRepo databaseRepo = new SystemModeDatabaseRepo();

  /** The Individual Application whose school applications are listed. */
  public Id applicationId { get; set; }

  private List<SchoolApplicationRow> rows;

  /**
   * @return the application's school applications by rank, unranked last; empty when no
   *         application is set.
   */
  public List<SchoolApplicationRow> getSchoolApplications() {
    if (rows != null) {
      return rows;
    }
    rows = new List<SchoolApplicationRow>();
    if (applicationId == null) {
      return rows;
    }

    List<SObject> records = databaseRepo.queryWithBinds(
      'SELECT fx_SchoolName__c, School_Rank__c, toLabel(Status) FROM AcademicInterest' +
        ' WHERE IndividualApplicationId = :applicationId' +
        ' ORDER BY School_Rank__c ASC NULLS LAST, Name ASC',
      new Map<String, Object>{ 'applicationId' => applicationId }
    );
    for (SObject record : records) {
      rows.add(new SchoolApplicationRow((AcademicInterest) record));
    }
    return rows;
  }

  /**
   * @return the same rows as {@link #getSchoolApplications}, one plain-text line each, starting on
   *         a new line.
   */
  public String getPlainTextList() {
    List<String> lines = new List<String>();
    for (SchoolApplicationRow row : getSchoolApplications()) {
      String rankSuffix = row.rank == null ? '' : ' (rank ' + row.rank + ')';
      lines.add('- ' + row.schoolName + rankSuffix + ': ' + row.status);
    }
    // Leading line break: a plain-text email body trims the whitespace in front of a component.
    return '\n' + String.join(lines, '\n');
  }

  /** One school application as the email shows it. */
  public class SchoolApplicationRow {
    public String schoolName { get; private set; }
    public Integer rank { get; private set; }
    public String status { get; private set; }

    public SchoolApplicationRow(AcademicInterest schoolApplication) {
      schoolName = schoolApplication.fx_SchoolName__c;
      rank = schoolApplication.School_Rank__c == null
        ? null
        : schoolApplication.School_Rank__c.intValue();
      status = schoolApplication.Status;
    }
  }
}