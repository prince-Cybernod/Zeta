/**
 * Trigger handler for Waitlist_Recalculation_Event__e platform events.
 * Extracts unique Lottery_Capacity__c IDs and optional seats overrides,
 * then enqueues async recalculation. Capacities whose event sets Process_By_Grade__c
 * run grade by grade, one job per grade, lowest grade first.
 */
public without sharing class WaitlistRecalculationEventHandler extends NoOpTriggerHandler {
  private final DatabaseRepo databaseRepo;
  private final QueueableEnqueuer enqueuer;

  @TestVisible
  private Boolean hasEnqueuedJob = false;

  public WaitlistRecalculationEventHandler() {
    this(new SystemModeDatabaseRepo());
  }

  @TestVisible
  private WaitlistRecalculationEventHandler(DatabaseRepo databaseRepo) {
    this(databaseRepo, new SystemQueueableEnqueuer());
  }

  @TestVisible
  private WaitlistRecalculationEventHandler(DatabaseRepo databaseRepo, QueueableEnqueuer enqueuer) {
    this.databaseRepo = databaseRepo;
    this.enqueuer = enqueuer;
  }

  public override SObjectType getSObjectType() {
    return Schema.Waitlist_Recalculation_Event__e.SObjectType;
  }

  public override void onAfterInsert(List<SObject> sobjects) {
    List<Waitlist_Recalculation_Event__e> events = (List<Waitlist_Recalculation_Event__e>) sobjects;
    Set<Id> capacityIds = new Set<Id>();
    Set<Id> byGradeCapacityIds = new Set<Id>();
    Map<Id, Integer> seatsOverride = new Map<Id, Integer>();
    extractEventData(events, capacityIds, byGradeCapacityIds, seatsOverride);

    if (!capacityIds.isEmpty()) {
      List<Lottery_Capacity__c> capsToUpdate = new List<Lottery_Capacity__c>();
      for (Id capId : capacityIds) {
        capsToUpdate.add(
          new Lottery_Capacity__c(
            Id = capId,
            Last_Recalculation_Status__c = 'Queued',
            Last_Recalculation_Date__c = Datetime.now(),
            Last_Recalculation_Error__c = null
          )
        );
      }
      databaseRepo.updateSObjects(capsToUpdate);

      hasEnqueuedJob = true;
      capacityIds.removeAll(byGradeCapacityIds);
      if (!capacityIds.isEmpty()) {
        enqueuer.enqueue(new WaitlistRecalcQueueable(capacityIds, seatsOverride));
      }
      if (!byGradeCapacityIds.isEmpty()) {
        enqueuer.enqueue(
          new WaitlistRecalcQueueable(groupByGrade(byGradeCapacityIds), seatsOverride, enqueuer)
        );
      }
    }
  }

  /**
   * Groups capacities by grade in the lottery's order: TK, PK, K, then 1 to 12, then any other.
   */
  private List<Set<Id>> groupByGrade(Set<Id> capacityIds) {
    Map<Integer, Set<Id>> idsByGradeRank = new Map<Integer, Set<Id>>();
    for (
      Lottery_Capacity__c capacity : (List<Lottery_Capacity__c>) databaseRepo.queryWithBinds(
        'SELECT Id, Grade__c FROM Lottery_Capacity__c WHERE Id IN :capacityIds',
        new Map<String, Object>{ 'capacityIds' => capacityIds }
      )
    ) {
      Integer rank = gradeRank(capacity.Grade__c);
      if (!idsByGradeRank.containsKey(rank)) {
        idsByGradeRank.put(rank, new Set<Id>());
      }
      idsByGradeRank.get(rank).add(capacity.Id);
    }
    List<Integer> ranks = new List<Integer>(idsByGradeRank.keySet());
    ranks.sort();
    List<Set<Id>> grades = new List<Set<Id>>();
    for (Integer rank : ranks) {
      grades.add(idsByGradeRank.get(rank));
    }
    return grades;
  }

  private static Integer gradeRank(String grade) {
    if (grade == 'TK') {
      return -2;
    }
    if (grade == 'PK') {
      return -1;
    }
    if (grade == 'K') {
      return 0;
    }
    return grade != null && grade.isNumeric() ? Integer.valueOf(grade) : 999;
  }

  private static void extractEventData(
    List<Waitlist_Recalculation_Event__e> events,
    Set<Id> capacityIds,
    Set<Id> byGradeCapacityIds,
    Map<Id, Integer> seatsOverride
  ) {
    for (Waitlist_Recalculation_Event__e event : events) {
      if (String.isBlank(event.Lottery_Capacity_Id__c)) {
        continue;
      }
      Id capacityId;
      try {
        capacityId = Id.valueOf(event.Lottery_Capacity_Id__c);
      } catch (StringException e) {
        System.debug(
          LoggingLevel.WARN,
          'Invalid Lottery_Capacity_Id: ' + event.Lottery_Capacity_Id__c
        );
        continue;
      }
      capacityIds.add(capacityId);
      if (event.Process_By_Grade__c == true) {
        byGradeCapacityIds.add(capacityId);
      }

      if (event.Seats_Override__c != null) {
        Integer seats = event.Seats_Override__c.intValue();
        if (!seatsOverride.containsKey(capacityId) || seats > seatsOverride.get(capacityId)) {
          seatsOverride.put(capacityId, seats);
        }
      }
    }
  }
}