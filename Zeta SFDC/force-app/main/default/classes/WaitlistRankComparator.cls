/**
 * Comparator for determining waitlist rank order.
 *
 * Sort order:
 * 1. Current_Priority_Group__c ASC (lower = higher priority)
 * 2. Within group by category:
 *    - Category 1: Original lottery participants (has lottery number, no date change)
 *    - Category 2: Sibling bumps with a lottery number (has date change)
 *    - Category 3: Post-lottery applicants with a waitlist position, still in their original group
 *    - Category 4: Post-lottery applicants with a waitlist position, bumped from their original group
 *    - Category 5: New post-lottery applicants (no position yet), still in their original group
 *    - Category 6: New post-lottery applicants (no position yet), bumped from their original group
 * 3. Within same category:
 *    - Category 2: Date_of_Current_Priority_Change__c ASC
 *    - Categories 4 & 6: see compareBumpedPostLottery
 *    - Category 3: Waitlist_Position__c ASC, then Application_Submitted_Date__c ASC
 *    - Categories 1 & 5: Randomized_Sort_Key__c ASC, then Application_Submitted_Date__c ASC,
 *      then CreatedDate ASC
 */
public class WaitlistRankComparator implements Comparator<AcademicInterest> {
  public Integer compare(AcademicInterest a, AcademicInterest b) {
    // 1. Compare by priority group (lower = higher priority)
    Integer priorityCompare = comparePriorityGroup(a, b);
    if (priorityCompare != 0) {
      return priorityCompare;
    }

    // 2. Within same group: sort by category
    // (original lottery -> sibling bumps -> post-lottery on the waitlist -> new post-lottery)
    Integer categoryA = getRecordCategory(a);
    Integer categoryB = getRecordCategory(b);
    if (categoryA != categoryB) {
      return categoryA < categoryB ? -1 : 1;
    }

    // 3. Within same category:
    //    Category 2 (sibling bumps): sort by date of priority change
    //    Category 3: keep waitlist position
    //    Categories 1, 3 & 5: sort by lottery order, then submitted date
    //    Categories 4 & 6 (bumped post-lottery): see compareBumpedPostLottery
    if (categoryA == 2) {
      return compareDateOfPriorityChange(a, b);
    }
    if (categoryA == 4 || categoryA == 6) {
      return compareBumpedPostLottery(a, b);
    }
    if (categoryA == 3) {
      Integer positionCompare = compareWaitlistPosition(a, b);
      if (positionCompare != 0) {
        return positionCompare;
      }
    }

    Integer lotteryCompare = compareLotteryOrder(a, b);
    if (lotteryCompare != 0) {
      return lotteryCompare;
    }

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
      return 1; // Original lottery participant
    } else if (hasLottery) {
      return 2; // Sibling bump
    }

    // Status cannot mark a new applicant: Eligible keeps its status once positioned, and the
    // application status flow can create a post-lottery record as Waitlisted.
    Boolean isBumped = isBumpedFromOriginalGroup(record);
    if (record.Waitlist_Position__c != null) {
      return isBumped ? 4 : 3; // Post-lottery applicant already on the waitlist
    }
    return isBumped ? 6 : 5; // New post-lottery applicant, merges in behind the waitlist
  }

  private Integer compareWaitlistPosition(AcademicInterest a, AcademicInterest b) {
    if (a.Waitlist_Position__c < b.Waitlist_Position__c) {
      return -1;
    } else if (a.Waitlist_Position__c > b.Waitlist_Position__c) {
      return 1;
    }
    return 0;
  }

  /**
   * A blank original group counts as not bumped: lottery rollback clears Original_Priority_Group__c.
   */
  private Boolean isBumpedFromOriginalGroup(AcademicInterest record) {
    return record.Original_Priority_Group__c != null &&
      record.Original_Priority_Group__c != record.Current_Priority_Group__c;
  }

  /**
   * Orders post-lottery applicants bumped from their original priority group.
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

  private Integer compareLotteryOrder(AcademicInterest a, AcademicInterest b) {
    // Use lottery number if both have it
    if (a.Randomized_Sort_Key__c != null && b.Randomized_Sort_Key__c != null) {
      if (a.Randomized_Sort_Key__c < b.Randomized_Sort_Key__c) {
        return -1;
      } else if (a.Randomized_Sort_Key__c > b.Randomized_Sort_Key__c) {
        return 1;
      }
      return 0;
    }

    // If only one has lottery number, that one comes first (has defined order)
    if (a.Randomized_Sort_Key__c != null && b.Randomized_Sort_Key__c == null) {
      return -1;
    } else if (a.Randomized_Sort_Key__c == null && b.Randomized_Sort_Key__c != null) {
      return 1;
    }

    // Neither has lottery number, fall through to submitted date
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