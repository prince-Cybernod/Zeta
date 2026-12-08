/**
 * Comparator for sorting lottery candidates by eligibility order.
 *
 * Sort order:
 * 1. Current_Priority_Group__c ASC (lower = higher priority)
 * 2. Within group by category:
 *    - Category 1: Has lottery number, no Date_of_Current_Priority_Change__c
 *    - Category 2: Has lottery number and Date_of_Current_Priority_Change__c (sibling bumps)
 *    - Category 3: No lottery number, still in the original priority group
 *    - Category 4: No lottery number, bumped from the original priority group
 * 3. Within same category:
 *    - Categories 1 & 2: Randomized_Sort_Key__c ASC
 *    - Category 3: Application_Submitted_Date__c ASC
 *    - Category 4: see compareBumpedPostLottery
 * 4. Tie-breakers: Application_Submitted_Date__c ASC, then CreatedDate ASC
 */
public class LotteryEligibilityComparator implements Comparator<AcademicInterest> {
  public Integer compare(AcademicInterest a, AcademicInterest b) {
    // 1. Compare by priority group (lower = higher priority)
    Integer priorityCompare = comparePriorityGroup(a, b);
    if (priorityCompare != 0) {
      return priorityCompare;
    }

    // 2. Within same group: sort by category
    Integer categoryA = getRecordCategory(a);
    Integer categoryB = getRecordCategory(b);
    if (categoryA != categoryB) {
      return categoryA < categoryB ? -1 : 1;
    }

    // 3. Within same category
    if (categoryA == 4) {
      return compareBumpedPostLottery(a, b);
    }

    Integer lotteryCompare = compareLotteryNumber(a, b);
    if (lotteryCompare != 0) {
      return lotteryCompare;
    }

    // 4. Tie-breakers
    return compareSubmittedDate(a, b);
  }

  private Integer comparePriorityGroup(AcademicInterest a, AcademicInterest b) {
    Decimal priorityA = a.Current_Priority_Group__c != null ? a.Current_Priority_Group__c : 999;
    Decimal priorityB = b.Current_Priority_Group__c != null ? b.Current_Priority_Group__c : 999;

    if (priorityA < priorityB) {
      return -1;
    } else if (priorityA > priorityB) {
      return 1;
    }
    return 0;
  }

  private Integer getRecordCategory(AcademicInterest record) {
    Boolean hasLottery = record.Randomized_Sort_Key__c != null;
    Boolean hasDateChange = record.Date_of_Current_Priority_Change__c != null;

    if (hasLottery && !hasDateChange) {
      return 1;
    } else if (hasLottery) {
      return 2;
    } else if (!isBumpedFromOriginalGroup(record)) {
      return 3;
    } else {
      return 4;
    }
  }

  /**
   * A blank original group counts as not bumped: lottery rollback clears Original_Priority_Group__c.
   */
  private Boolean isBumpedFromOriginalGroup(AcademicInterest record) {
    return record.Original_Priority_Group__c != null &&
      record.Original_Priority_Group__c != record.Current_Priority_Group__c;
  }

  /**
   * Orders applicants without a lottery number who were bumped from their original priority group.
   */
  private Integer compareBumpedPostLottery(AcademicInterest a, AcademicInterest b) {
    Integer priorityChangeCompare = compareDateOfPriorityChange(a, b);
    if (priorityChangeCompare != 0) {
      return priorityChangeCompare;
    }
    return compareSubmittedDate(a, b);
  }

  private Integer compareDateOfPriorityChange(AcademicInterest a, AcademicInterest b) {
    Datetime dateA = a.Date_of_Current_Priority_Change__c;
    Datetime dateB = b.Date_of_Current_Priority_Change__c;

    if (dateA == null && dateB == null) {
      return 0;
    }
    if (dateA == null) {
      return 1;
    }
    if (dateB == null) {
      return -1;
    }

    if (dateA < dateB) {
      return -1;
    } else if (dateA > dateB) {
      return 1;
    }
    return 0;
  }

  private Integer compareLotteryNumber(AcademicInterest a, AcademicInterest b) {
    // Both have lottery numbers - compare them
    if (a.Randomized_Sort_Key__c != null && b.Randomized_Sort_Key__c != null) {
      if (a.Randomized_Sort_Key__c < b.Randomized_Sort_Key__c) {
        return -1;
      } else if (a.Randomized_Sort_Key__c > b.Randomized_Sort_Key__c) {
        return 1;
      }
      return 0;
    }

    // Record with lottery number comes before record without
    if (a.Randomized_Sort_Key__c != null && b.Randomized_Sort_Key__c == null) {
      return -1;
    } else if (a.Randomized_Sort_Key__c == null && b.Randomized_Sort_Key__c != null) {
      return 1;
    }

    // Neither has lottery number - fall through to submitted date
    return 0;
  }

  private Integer compareSubmittedDate(AcademicInterest a, AcademicInterest b) {
    Datetime submittedA = a.Application_Submitted_Date__c;
    Datetime submittedB = b.Application_Submitted_Date__c;

    if (submittedA == null && submittedB == null) {
      return compareCreatedDate(a, b);
    }
    if (submittedA == null) {
      return 1;
    }
    if (submittedB == null) {
      return -1;
    }

    if (submittedA < submittedB) {
      return -1;
    } else if (submittedA > submittedB) {
      return 1;
    }
    return compareCreatedDate(a, b);
  }

  private Integer compareCreatedDate(AcademicInterest a, AcademicInterest b) {
    Datetime createdA = a.CreatedDate;
    Datetime createdB = b.CreatedDate;

    if (createdA == null && createdB == null) {
      return 0;
    }
    if (createdA == null) {
      return 1;
    }
    if (createdB == null) {
      return -1;
    }

    if (createdA < createdB) {
      return -1;
    } else if (createdA > createdB) {
      return 1;
    }
    return 0;
  }
}