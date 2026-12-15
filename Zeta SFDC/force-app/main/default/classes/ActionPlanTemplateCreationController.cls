/*
Action Plans v4
David Schach 2022
https://appexchange.salesforce.com/appxListingDetail?listingId=a0N4V00000Gg6NVUAZ

Action Plans v3
Force.com Labs 2011
http://appexchange.salesforce.com/listingDetail?listingId=a0N30000003HcINEA0

Copyright (c) 2022, salesforce.com, inc.
All rights reserved.
SPDX-License-Identifier: BSD-3-Clause
For full license text, see the LICENSE file in the repo root or https://opensource.org/licenses/BSD-3-Clause

*/
/**
 * Extension for `Action Plan Template` Create/Edit page
 * @since v3
 * @author {@link [Rodrigo Birriel](https://www.linkedin.com/in/rbirriel)}
 * @author {@link [David Schach](https://github.com/dschach)}
 * @group Visualforce
 */
public with sharing class ActionPlanTemplateCreationController {
  private with sharing class DateFieldMeta {
    public String apiName;
    public String label;

    public DateFieldMeta(String apiName, String label) {
      this.apiName = apiName;
      this.label = label;
    }
  }

  private with sharing class ReferenceFieldMeta {
    public String apiName;
    public String relationshipName;
    public String label;
    public List<String> referenceTargets;

    public ReferenceFieldMeta(
      String apiName,
      String relationshipName,
      String label,
      List<String> referenceTargets
    ) {
      this.apiName = apiName;
      this.relationshipName = relationshipName;
      this.label = label;
      this.referenceTargets = referenceTargets;
    }
  }

  private with sharing class ObjectFieldMeta {
    public String objectName;
    public List<DateFieldMeta> dateFields;
    public List<ReferenceFieldMeta> referenceFields;
    public Map<String, String> relNameToApiName;

    public ObjectFieldMeta(String objectName) {
      this.objectName = objectName;
      this.dateFields = new List<DateFieldMeta>();
      this.referenceFields = new List<ReferenceFieldMeta>();
      this.relNameToApiName = new Map<String, String>();
    }

    public Map<String, Object> toRemoteMap() {
      List<Map<String, String>> dateList = new List<Map<String, String>>();
      for (DateFieldMeta i : this.dateFields) {
        dateList.add(new Map<String, String>{
          'n' => i.apiName,
          'l' => i.label
        });
      }

      List<Map<String, Object>> refList = new List<Map<String, Object>>();
      for (ReferenceFieldMeta i : this.referenceFields) {
        refList.add(new Map<String, Object>{
          'n' => i.apiName,
          'r' => i.relationshipName != null ? i.relationshipName : '',
          'l' => i.label,
          't' => i.referenceTargets
        });
      }

      return new Map<String, Object>{
        'name' => this.objectName,
        'dates' => dateList,
        'refs' => refList
      };
    }
  }

  private static final Integer MAX_METADATA_BATCH_SIZE = 25;
  private static final Integer LEGACY_MAX_TRAVERSAL_DEPTH = 3;
  private static final Integer POLYMORPHIC_FANOUT_CAP = 6;
  private static final Set<String> DEFAULT_DENY_OBJECTS = new Set<String>{
    'FeedItem',
    'FeedComment',
    'CaseFeed',
    'UserFeed',
    'ContentDocument',
    'ContentVersion',
    'ContentNote',
    'CombinedAttachment',
    'Note',
    'Task',
    'Event',
    'EmailMessage',
    'ProcessInstance',
    'ProcessInstanceStep'
  };
  private static final Set<String> PRIORITY_POLYMORPHIC_TARGETS = new Set<String>{
    'User',
    'Account',
    'Contact',
    'Lead',
    'Case',
    'Opportunity',
    'Group'
  };
  private static final Set<String> DATE_TRAVERSAL_SKIP_OBJECTS = new Set<String>{
    'User',
    'Group',
    'Profile',
    'UserRole',
    'RecordType',
    'BusinessHours',
    'CallCenter',
    'Organization',
    'SharingSet',
    'UserLicense'
  };
  private static Map<String, ObjectFieldMeta> objectFieldMetaCache =
      new Map<String, ObjectFieldMeta>();
  private static Map<String, Schema.DescribeSObjectResult> objectDescribeByNameCache =
      new Map<String, Schema.DescribeSObjectResult>();
  private static Map<String, Schema.DescribeSObjectResult> objectDescribeCache =
      new Map<String, Schema.DescribeSObjectResult>();
  private static Map<String, Map<String, Schema.SObjectField>> fieldMapCache =
      new Map<String, Map<String, Schema.SObjectField>>();

  private Double taskIndex;
  /**
   * The Action Plan Template for this page
   */
  @TestVisible
  private ActionPlanTemplate__c actionPlanTemplate;

  /**
   * Getter for the Action Plan Template
   * @return The Action Plan Template
   */
  public ActionPlanTemplate__c getActionPlanTemplate() {
    return actionPlanTemplate;
  }
  /**
   * Page SubTitle
   */
  public String subTitle { get; private set; }
  /**
   * Does the user have reminders enabled?
   */
  public Boolean canDisplayReminder { get; private set; }
  /**
   * Does the `Task` object have Record Types enabled?
   */
  public Boolean taskHasRecordType { get; private set; }

  /**
   * Map of user lookup fields for the target object
   */
  public Map<String, String> userLookupFields {
    get {
      if (userLookupFields == null) {
        if (String.isNotBlank(actionPlanTemplate?.Target_Object_API_Name__c)) {
          userLookupFields = getUserLookupFieldsRemote(
              actionPlanTemplate.Target_Object_API_Name__c
          );
        } else {
          userLookupFields = new Map<String, String>();
        }
      }
      return userLookupFields;
    }
    private set;
  }

  /**
   * Due Date Type options
   */
  public List<SelectOption> dueDateTypeOptions {
    get {
      if (dueDateTypeOptions == null) {
        dueDateTypeOptions = new List<SelectOption>();
        dueDateTypeOptions.add(new SelectOption('AssignedDate',     'Assigned Date'));
        dueDateTypeOptions.add(new SelectOption('DependentDueDate', 'Dependent Task Due Date'));
        dueDateTypeOptions.add(new SelectOption('DateField',        'Object date field'));
        dueDateTypeOptions.add(new SelectOption('StaticDate',       'User sets a static date'));
      }
      return dueDateTypeOptions;
    }
    private set;
  }

  /**
   * Date fields for the target object
   */
  public Map<String, String> dateFields {
    get {
      if (dateFields == null) {
        if (String.isNotBlank(actionPlanTemplate?.Target_Object_API_Name__c)) {
          dateFields = getDateFieldsRemote(actionPlanTemplate.Target_Object_API_Name__c);
        } else {
          dateFields = new Map<String, String>();
        }
      }
      return dateFields;
    }
    private set;
  }

  @TestVisible
  private List<APTemplateTask__c> pendingTemplateTaskDeletes;
  /**
   * If we are making this template from another template, the Id is stored here
   */
  private Id templateId;

  /**
   * Constructor
   * <br>If we can obtain the Id from the page parameters then we search for that template and set the variable for that template.
   * <br>If we can't obtain the Id from the page parameters then we create a new template and obtain from the controller.
   * <br>Then we need to check if we are cloning the template; in that case clone the template without Id.
   * @param stdController Standard Controller (`ActionPlanTemplate__c`)
   */
  public ActionPlanTemplateCreationController(ApexPages.StandardController stdController) {
    this.taskIndex = 0;
    actionPlanTemplate = (ActionPlanTemplate__c) stdController.getRecord();

    if (ApexPages.currentPage().getParameters().get('clone') == '1') {
      if (ApexPages.currentPage().getParameters().containsKey('templateId')) {
        templateId = ActionPlansUtilities.getEscapedPageParameter('templateId');
        //System.debug('we have a template : ' + templateId);
      } else if (ApexPages.currentPage().getParameters().containsKey('Id') && ApexPages.currentPage().getParameters().get('Id') != null) {
        templateId = ActionPlansUtilities.getEscapedPageParameter('Id');
        //System.debug('using Id parameter : ' + templateId);
      }

      if (templateId != null) {
        ActionPlanTemplate__c apC = [SELECT Name, Description__c, SkipDay__c, SkipWeekends__c, TaskRecordTypeID__c FROM ActionPlanTemplate__c WHERE Id = :templateId LIMIT 1];

        actionPlanTemplate.Name = apC.Name;
        actionPlanTemplate.Description__c = apC.Description__c;
        actionPlanTemplate.SkipDay__c = apC.SkipDay__c;
        actionPlanTemplate.SkipWeekends__c = apC.SkipWeekends__c;
        actionPlanTemplate.TaskRecordTypeID__c = apC.TaskRecordTypeID__c;

        ApexPages.currentPage().getParameters().put('id', null);
      }
    }

    this.canDisplayReminder = ActionPlansUtilities.getCanDisplayReminder();
    this.taskHasRecordType = ActionPlansUtilities.taskUsesRecordTypes;

    if (actionPlanTemplate.Id != null) {
      taskIndex = calculateTaskIndexValue();
      subTitle = actionPlanTemplate.Name;
    } else {
      if (taskHasRecordType) {
        actionPlanTemplate.TaskRecordTypeID__c = getDefaultTaskRecordTypeId();
      }
      this.taskIndex = 0;
      this.subTitle = System.Label.ap_New + ' ' + Schema.getGlobalDescribe().get(ActionPlansUtilities.namespacePrefix + 'ActionPlanTemplate__c').getDescribe().getLabel();
    }
  }

  /**
   * Action on page load to ensure custom setting is created
   * @return   `PageReference` null
   * @see ActionPlansUtilities.onPageLoad
   */
  public PageReference onLoad() {
    ActionPlansUtilities.onPageLoad();
    if (getTemplateWrappers().isEmpty()) {
      addTemplateTask();
    }

    // Reset lazy-loaded field maps so page load avoids eager schema traversal
    userLookupFields = null;
    dateFields = null;

    return null;
  }

  /**
   * Standalone save action so the redirects are different for Save vs Save and New
   * <br>First delete pending deletions, then upsert the template and its tasks,
   * <br>then update dependencies
   * @return `Boolean` Do we have an error?
   */
  private Boolean doSave() {
    // Validate Fallback Queue
    if (String.isBlank(actionPlanTemplate?.Fallback_Queue__c)) {
      ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.ERROR, 'Fallback Queue is required'));
      return true;
    }

    // Validate the WHERE clause if provided
    if (String.isNotBlank(actionPlanTemplate?.Where_Clause__c)) {
      if (String.isBlank(actionPlanTemplate?.Target_Object_API_Name__c)) {
        ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.ERROR, 'Target Object API Name is required when using a WHERE clause'));
        return true; // Return with error
      }

      try {
        // Remove any leading "WHERE" if the user included it
        String whereClause = actionPlanTemplate.Where_Clause__c.trim();
        if (whereClause.startsWithIgnoreCase('WHERE')) {
          whereClause = whereClause.substring(5).trim();
          actionPlanTemplate.Where_Clause__c = whereClause; // Save the cleaned version
        }

        // Test the query
        String testQuery = 'SELECT COUNT() FROM ' + actionPlanTemplate.Target_Object_API_Name__c + ' WHERE ' + whereClause;
        Database.countQuery(testQuery);
      } catch (Exception e) {
        ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.ERROR, 'Invalid WHERE clause: ' + e.getMessage()));
        return true; // Return with error
      }
    }

    // check for pending Deletes; if something is pending send it to delete
    if (pendingTemplateTaskDeletes != null) {
      Database.delete(pendingTemplateTaskDeletes);
    }
    // update Action Plan Template object
    try {
      Database.upsert(actionPlanTemplate);
    } catch (Exception e) {
      ApexPages.addMessages(e);
      System.debug('ERROR: ' + e.getMessage());
      this.errorMsg = e.getMessage();
      return true;
    }

    // save tasks to the template and attach relation to Action Plan
    for (APTemplateTask__c t : aptTasks) {
      if (t.Action_Plan_Template__c == null) {
        t.Action_Plan_Template__c = actionPlanTemplate.Id;
      }
      if (t.DaysFromStart__c == null || t.DaysFromStart__c < 0) {
        t.DaysFromStart__c = 0;
      }
      t.DaysFromStart__c = Math.abs(t.DaysFromStart__c);
    }

    try {
      Database.upsert(aptTasks);
    } catch (Exception e) {
      ApexPages.addMessages(e);
      System.debug('ERROR: ' + e.getMessage());
      this.errorMsg = e.getMessage();
      return true;
    }

    // run through the tasks and take care of dependents
    for (APTemplateTask__c t : aptTasks) {
      if (t.Dependent__c != null && t.Dependent__c != 'None') {
        t.TController__c = aptTasks[Integer.valueOf(t.Dependent__c)].Id;
      } else {
        t.TController__c = null;
        t.Dependent__c = 'None'; // Added for redundancy
      }
    }

    try {
      Database.update(aptTasks);
    } catch (Exception e) {
      ApexPages.addMessages(e);
      System.debug('ERROR: ' + e.getMessage());
      this.errorMsg = e.getMessage();
      return true;
    }
    return false;
  }

  /**
   * Saves Action Plan Template and all tasks, then redirects to the AP template list.
   * <br>First check for pending templates for delete; in case that exists then delete those objects.
   * <br>Then insert or update the Action Plan Template pending to save and save tasks to the template
   * and attach relation to Action Plan.
   * @return `PageReference` Page.ActionPlanTemplateDetail
   */
  public PageReference saveTemplate() {
    Boolean hasSaveError = doSave();
    if (hasSaveError) {
      return null;
    }
    // Send the user to the detail page for the new account.
    PageReference newPage = Page.ActionPlanTemplateDetail;
    newPage.getParameters().put('Id', actionPlanTemplate.Id);
    newPage.setRedirect(true);
    return newPage;
  }

  /**
   * Save and go to New page for Save and New
   * @return `PageReference` Page.ActionPlanTemplateCreation
   */
  public PageReference saveAndNew() {
    Boolean hasSaveError = doSave();
    if (hasSaveError) {
      return null;
    }

    PageReference newPage = Page.ActionPlanTemplateCreation;
    newPage.getParameters().clear();
    newPage.setRedirect(true);
    return newPage;
  }

  /**
   * Cancel changes
   * @return `PageReference` Object home or Template detail page
   */
  public PageReference cancelTemplate() {
    PageReference newPage;

    if (actionPlanTemplate.Id == null) {
      // Send the user to the list of templates.
      newPage = new PageReference('/' + Schema.ActionPlanTemplate__c.SObjectType.getDescribe().getKeyPrefix() + '/o');
    } else {
      // Send the user to the detail page for the new account.
      newPage = Page.ActionPlanTemplateDetail;
      newPage.getParameters().put('Id', actionPlanTemplate.Id);
    }
    newPage.setRedirect(true);

    return newPage;
  }

  /**
   * Add a new row to the Template Tasks (but do not commit to the database)
   */
  public void addTemplateTask() {
    taskIndex++;

    //in case the task limit is reached set a message error to display
    if (aptTasks.size() >= ActionPlansUtilities.MAX_APTASKS) {
      List<String> parameters = new List<String>();
      parameters.add(String.valueOf(ActionPlansUtilities.MAX_APTASKS));
      errorMsg = String.format(System.Label.ap_Errors_TaskLimitError, parameters);
    } else {
      APTemplateTask__c t = new APTemplateTask__c();
      t.TaskIndex__c = taskIndex;
      aptTasks.add(t);
    }
  }

  /**
   * Remove this row from the Template Tasks (but do not commit to the database)
   */
  public void removeTemplateTask() {
    if (ApexPages.currentPage().getParameters().get('remove') != null) {
      Integer taskIndex = Integer.valueOf(ApexPages.currentPage().getParameters().get('remove'));

      //check for dependent children and clear them since the parent is being removed.
      aptTasks[taskIndex].TController__c = null;
      aptTasks[taskIndex].Dependent__c = null;

      Integer dependentApTask;

      //update the current dependent position from tasks below of deleted one.
      for (Integer i = 0; i < aptTasks.size(); i++) {
        APTemplateTask__c aptTask = aptTasks.get(i);
        if (aptTask.Dependent__c != null && aptTask.Dependent__c != 'None') {
          dependentApTask = Integer.valueOf(aptTask.Dependent__c);
          if (dependentApTask > taskIndex) {
            aptTask.Dependent__c = String.valueOf(dependentApTask - 1);
          } else if (dependentApTask == taskIndex) {
            aptTask.Dependent__c = 'None';
            aptTask.TController__c = null;
          }
        }
      }

      // before remove check if it exists in the DB. If so, add to pendingTemplateTaskDeletes to be deleted on save.
      if (aptTasks[taskIndex].Id != null) {
        if (pendingTemplateTaskDeletes == null) {
          pendingTemplateTaskDeletes = new List<APTemplateTask__c>();
        }
        pendingTemplateTaskDeletes.add(aptTasks[taskIndex]);
      }

      aptTasks.remove(taskIndex);

      // clear errorMsg if it's set.
      if (aptTasks.size() < ActionPlansUtilities.MAX_APTASKS) {
        errorMsg = null;
      }
    }
  }

  /**
   * Iterate over aptTasks and generate wrappers for display on the page
   * @return `List<ApTTaskWrapper>` All the template wrappers for display on the page
   * @see ActionPlanTemplateCreationController.aptTasks
   */
  public List<ApTTaskWrapper> getTemplateWrappers() {
    List<ApTTaskWrapper> tasksList = new List<ApTTaskWrapper>();

    Integer i = 0;
    for (APTemplateTask__c templateTask : aptTasks) {
      ApTTaskWrapper wrapper = new ApTTaskWrapper(templateTask, i, this.actionPlanTemplate.TaskRecordTypeID__c);
      tasksList.add(wrapper);
      i++;
    }
    if (i > 0) {
      tasksList[i - 1].isLast = true;
    }
    return tasksList;
  }

  /**
   * The list of Template Tasks (no wrapper) - private for internal use only
   */
  @TestVisible
  private List<APTemplateTask__c> aptTasks {
    get {
      if (aptTasks == null) {
        aptTasks = new List<APTemplateTask__c>();
        aptTasks = getTemplateTasks();
      }
      return aptTasks;
    }
    set;
  }

  /**
   * Single query for ActionPlan Template Tasks
   * @author {@link [David Schach](https://github.com/dschach)}
   * @param  templateId `APTemplate__c` Id
   * @return          `List<APTemplateTask__c>` The related APTemplate Tasks
   */
  private List<APTemplateTask__c> queryAPTTasks(Id templateId) {
    return [
      SELECT
        Type__c,
        Subject__c,
        Priority__c,
        Dependent__c,
        Name,
        User__c,
        TaskIndex__c,
        Minutes_Reminder__c,
        User__r.Name,
        User__r.Username,
        Id,
        DaysFromStart__c,
        CreatedById,
        Action_Plan_Template__c,
        TController__c,
        TController__r.Subject__c,
        Reminder__c,
        SendEmail__c,
        Comments__c,
        StaticDueDate__c,
        DueDateType__c,
        DueDateRelatedField__c,
        UserType__c,
        UserRelatedField__c,
        FallbackUser__c,
        FallbackUser__r.Name,
        FallbackUser__r.Username,
        FallbackUserType__c,
        FallbackUserRelatedField__c
      FROM APTemplateTask__c
      WHERE Action_Plan_Template__c = :templateId
      ORDER BY TaskIndex__c ASC
    ];
  }

  /**
   * Get all tasks related to the Action Template.
   * @return `List<APTemplateTask__c>` ActionPlan Template Tasks
   */
  public List<APTemplateTask__c> getTemplateTasks() {
    if (aptTasks.isEmpty()) {
      if (actionPlanTemplate.Id != null) {
        aptTasks = queryAPTTasks(actionPlanTemplate.Id);
      } else {
        aptTasks = new List<APTemplateTask__c>();
        APTemplateTask__c t = new APTemplateTask__c();
        t.Reminder__c = ActionPlansUtilities.getCheckReminderByDefault();
        t.Priority__c = ActionPlansUtilities.getTaskRecordTypePriorityDefaultValues().get(actionPlanTemplate.TaskRecordTypeID__c);
        aptTasks.add(t);
      }

      // clone and clear ids
      if (ApexPages.currentPage().getParameters().get('clone') == '1') {
        aptTasks = queryAPTTasks(String.escapeSingleQuotes(templateId));
        List<APTemplateTask__c> tempTaskList = aptTasks.deepClone(false, false, false);
        aptTasks.clear();
        aptTasks = tempTaskList;

        // clear lookup relationship
        for (APTemplateTask__c t : aptTasks) {
          t.Action_Plan_Template__c = null;
        }
      }
    }
    return aptTasks;
  }

  /**
   * Return size of the APTTemplate Tasks List.
   * @return `Integer` the number of template tasks
   */
  public Integer getTemplateTaskSize() {
    return aptTasks.size();
  }

  /**
   * Call method getTemplateSubjectItems()
   * @return `List<SelectOption>` the picklist of Task subjects
   */
  public List<SelectOption> getTemplateSubjectItems() {
    List<SelectOption> options = new List<SelectOption>();
    options.add(new SelectOption('None', '--' + System.Label.ap_None + '--'));
    Integer i = 0;

    if (aptTasks != null) {
      for (APTemplateTask__c t : aptTasks) {
        if (t.Subject__c != null) {
          options.add(new SelectOption(String.valueOf(i), t.Subject__c + ' (' + (i + 1) + ')'));
        }
        i++;
      }
    }

    return options;
  }

  /**
   * Checks if Action Plan Tasks has cyclic dependency.
   * @return `PageReference` to allow pass-through of save action
   */
  public PageReference checkCycleDependent() {
    if (this.templateCycleDependent()) {
      return null;
    } else {
      return this.saveTemplate();
    }
  }

  /**
   * Checks if Action Plans Tasks has cyclic dependency.
   * @return `Boolean` cyclicErrorExists
   */
  public Boolean templateCycleDependent() {
    this.errorMsg = null;
    Integer index = 0;

    for (APTemplateTask__c t : aptTasks) {
      if (t.Dependent__c != null && t.Dependent__c != 'None') {
        APTemplateTask__c link = aptTasks[Integer.valueOf(t.Dependent__c)];

        //task can not depend on themselves
        if (Integer.valueOf(t.Dependent__c) == index) {
          System.debug('self-dependency error ' + System.Label.ap_ItselfDependencyError);
          this.errorMsg = System.Label.ap_ItselfDependencyError;
          return true;
        }

        if (this.dependantCycle(link, index)) {
          //System.debug('cyclic-dependency error ' + System.Label.ap_Errors_RemoveCyclicDependency);
          this.errorMsg = System.Label.ap_Errors_RemoveCyclicDependency;
          return true;
        }
      }
      index++;
    }
    return false;
  }

  /**
   * Check for dependent tasks
   * @param inspectedTask We check against a specific task
   * @param index The index (position) of the template task
   * @return `Boolean` Is there a dependency for this task?
   */
  private Boolean dependantCycle(APTemplateTask__c inspectedTask, Integer index) {
    Boolean hasDependency = false;
    Set<Integer> checkedTasks = new Set<Integer>();

    while (!hasDependency) {
      if (inspectedTask.Dependent__c != null && inspectedTask.Dependent__c != 'None') {
        if (checkedTasks.contains(Integer.valueOf(inspectedTask.Dependent__c))) {
          hasDependency = true;
          break;
        } else {
          checkedTasks.add(Integer.valueOf(inspectedTask.Dependent__c));
        }
      }

      if (inspectedTask.Dependent__c != null && inspectedTask.Dependent__c != 'None') {
        Integer tempIndexDestiny = Integer.valueOf(inspectedTask.Dependent__c);
        APTemplateTask__c link = aptTasks[tempIndexDestiny];

        if (link.Dependent__c != null && link.Dependent__c != 'None') {
          if (Integer.valueOf(link.Dependent__c) == index) {
            hasDependency = true;
            break;
          } else {
            //get next task in dependency chain
            inspectedTask = aptTasks[Integer.valueOf(inspectedTask.Dependent__c)];
          }
        } else {
          break;
        }
      } else {
        break;
      }
    }

    return hasDependency;
  }

  /**
   * Store the value of the error message
   */
  private String errorMsg;
  /**
   * Getter method to return the error message from action plans utilities
   * @return `String` errorMsg
   * @see ActionPlanTemplateCreationController.errorMsg
   */
  public String getErrorMsg() {
    return errorMsg;
  }

  /**
   * Calculates the highest task index value
   * @return `Double` maxIndex
   */
  public Double calculateTaskIndexValue() {
    Double maxIndex = 0;
    for (APTemplateTask__c tsk : [SELECT Id, TaskIndex__c FROM APTemplateTask__c WHERE Action_Plan_Template__c = :actionPlanTemplate.Id]) {
      if (tsk.TaskIndex__c > maxIndex) {
        maxIndex = tsk.TaskIndex__c;
      }
    }

    return maxIndex;
  }

  /**
   * Find user default recordtype
   * @return `Id` The org default Task RecordTypeId
   * @see ActionPlansUtilities.getDefaultTaskRecordTypeId
   */
  public Id getDefaultTaskRecordTypeId() {
    return ActionPlansUtilities.getDefaultTaskRecordTypeId();
  }

  /**
   * Generate picklist of Task Record Types
   * @return `List<SelectOption>` A picklist of available Record Types
   * @see ActionPlansUtilities.getTaskRTPicklistValues
   */
  public List<SelectOption> getTaskRTPicklistValues() {
    return ActionPlansUtilities.getTaskRTPicklistValues();
  }

  /**
   * Generate picklist of Task Queues
   */
  private List<SelectOption> taskQueueOptions;
  /**
   * Generate a picklist of Task Queues
   * @return `List<SelectOption>` Picklist of Task Queues
   */
  public List<SelectOption> getTaskQueueOptions() {
    if (taskQueueOptions == null) {
      taskQueueOptions = new List<SelectOption>();

      try {
        // Query all queues that can accept Task objects
        List<Group> queues = [
          SELECT Id, Name 
          FROM Group 
          WHERE Type = 'Queue' 
            AND Id IN (
              SELECT QueueId 
              FROM QueueSobject
              WHERE SobjectType = 'Task'
            )
          ORDER BY Name
        ];
        
        for (Group queue : queues) {
          taskQueueOptions.add(new SelectOption(queue.Id, queue.Name));
        }
      } catch (Exception e) {
        System.debug('Error querying Task queues: ' + e.getMessage());
      }
    }
    return taskQueueOptions;
  }

  /**
   * Generate picklist of Task Type
   */
  private List<SelectOption> taskTypes;
  /**
   * Generate a picklist of Task Type
   * @author {@link [David Schach](https://github.com/dschach)}
   * @return `List<SelectOption>` Picklist of `Task.Type`
   * @see ActionPlansUtilities.getFieldOptions
   */
  public List<SelectOption> getTaskTypes() {
    if (taskTypes == null) {
      taskTypes = ActionPlansUtilities.getFieldOptions('Task', 'Type', null);
    }
    return taskTypes;
  }

  /**
   * Generate picklist of Task Priority
   */
  private List<SelectOption> taskPriorities;
  /**
   * Generate picklist of Task Priorities
   * @author {@link [David Schach](https://github.com/dschach)}
   * @return `List<SelectOption>` Picklist of `Task.Priority`
   * @see ActionPlansUtilities.getFieldOptions
   */
  public List<SelectOption> getTaskPriorities() {
    if (taskPriorities == null) {
      taskPriorities = ActionPlansUtilities.getFieldOptions('Task', 'Priority', true);
    }
    return taskPriorities;
  }

  /**
   * Get the reminder time picklist options from the central utilities class
   * @return `List<SelectOption>` Picklist of reminder times
   * @see ActionPlansUtilities.getHoursOption
   */
  public List<SelectOption> getHoursOption() {
    return ActionPlansUtilities.getHoursOption();
  }

  /**
   * Inner Wrapper Class for Action Plan Template Tasks
   * @author {@link [Matias Menafra](https://www.linkedin.com/in/mmenafra)}
   * @date 08/08/2010
   * @author {@link [David Schach](https://github.com/dschach)}
   * @date 05/2021
   */
  public class ApTTaskWrapper {
    /**
     * Action Plan Template Task in wrapper
     * @return   The Action Plan Template Task
     */
    public APTemplateTask__c task { get; set; }
    /**
     * Task position (order on the page)
     * @return  Index
     */
    public Integer position { get; set; }
    /**
     * Last Task
     * @return   Is this AP Task the last in the list?
     */
    public Boolean isLast { get; set; }

    /**
     * Constructor for ActionPlan Template Task Wrapper
     * @param apTask      Action Plan Template Task
     * @param pos         Position/Index
     * @param apTTaskRTId The RecordType of the related Task
     * @see ActionPlansUtilities
     */
    public ApTTaskWrapper(APTemplateTask__c apTask, Integer pos, Id apTTaskRTId) {
      task = apTask;
      position = pos;
      isLast = false;

      Id taskRTID = null;
      if (ActionPlansUtilities.taskUsesRecordTypes) {
        if (ActionPlansUtilities.getTaskRecordTypeStatusDefaultValues().containsKey(apTTaskRTId)) {
          taskRTID = apTTaskRTId;
        } else {
          taskRTID = ActionPlansUtilities.getDefaultTaskRecordTypeId();
        }
      }

      if (task.Id == null && task.Subject__c == null) {
        task.Priority__c = task.Priority__c != null ? task.Priority__c : ActionPlansUtilities.getTaskRecordTypePriorityDefaultValues().get(taskRTID);
        task.Type__c = ActionPlansUtilities.getTaskRecordTypeTypeDefaultValues().get(taskRTID);

        if (ApexPages.currentPage().getParameters().get('clone') != '1') {
          task.Reminder__c = ActionPlansUtilities.getCheckReminderByDefault();
        }
      }
      if (task.Id == null || !task.Reminder__c) {
        task.Minutes_Reminder__c = ActionPlansUtilities.getDefaultReminderMinutes();
      }
    }
  }

  /**
   * Validates the WHERE clause for the template
   * @return PageReference null
   */
  public PageReference validateWhereClause() {
    if (String.isBlank(actionPlanTemplate.Target_Object_API_Name__c)) {
      ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.ERROR, 'Target Object API Name is required when using a WHERE clause'));
      return null;
    }

    if (String.isBlank(actionPlanTemplate.Where_Clause__c)) {
      ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.WARNING, 'Please enter a WHERE clause'));
      return null;
    }

    try {
      // Remove any leading "WHERE" if the user included it
      String whereClause = actionPlanTemplate.Where_Clause__c.trim();
      if (whereClause.startsWithIgnoreCase('WHERE')) {
        whereClause = whereClause.substring(5).trim();
      }

      // Try to run the query to see if the WHERE clause is valid
      String countQuery = 'SELECT COUNT() FROM ' + actionPlanTemplate.Target_Object_API_Name__c + ' WHERE ' + whereClause;
      System.debug('Executing query: ' + countQuery);
      Integer recordCount = Database.countQuery(countQuery);

      if (recordCount > 0) {
        ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.INFO, recordCount + ' records will be returned by this WHERE clause'));
      } else {
        ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.WARNING, 'No records found matching this criteria'));
      }
    } catch (Exception e) {
      ApexPages.addMessage(new ApexPages.Message(ApexPages.Severity.ERROR, 'Invalid WHERE clause: ' + e.getMessage()));
    }

    return null;
  }

  /**
   * Remote action to validate a custom WHERE clause for a specific object
   *
   * @param whereClause The WHERE clause to validate
   * @param objectName The API name of the object to query
   * @param extractedFields Comma-separated list of fields extracted from the WHERE clause by the client-side parser
   * @return Map<String, Object> with validation results (success, message, count)
   */
  @RemoteAction
  public static Map<String, Object> validateWhereClauseRemote(String whereClause, String objectName, String extractedFields) {
    Map<String, Object> result = new Map<String, Object>{
      'success' => false,
      'message' => '',
      'count' => 0
    };

    System.debug('validateWhereClauseRemote called with clause: ' + whereClause + ' for object: ' + objectName);
    System.debug('Extracted fields from client: ' + extractedFields);

    if (String.isBlank(whereClause)) {
      result.put('message', 'Please enter a WHERE clause');
      return result;
    }

    if (String.isBlank(objectName)) {
      result.put('message', 'Target Object API Name is required');
      return result;
    }

    try {
      // Remove any leading "WHERE" if the user included it
      String cleanWhereClause = whereClause.trim();
      if (cleanWhereClause.startsWithIgnoreCase('WHERE')) {
        cleanWhereClause = cleanWhereClause.substring(5).trim();
      }

      // Try to run the query to see if the WHERE clause is valid
      String countQuery = 'SELECT COUNT() FROM ' + objectName + ' WHERE ' + cleanWhereClause;
      System.debug('Executing query: ' + countQuery);
      Integer recordCount = Database.countQuery(countQuery);
      System.debug('Query returned ' + recordCount + ' records');

      result.put('success', true);
      result.put('count', recordCount);

      if (recordCount > 0) {
        result.put('message', recordCount + ' records will be returned');
      } else {
        result.put('message', 'No records found matching this criteria');
      }

      // Convert extracted fields from relationship notation to SObjectField notation
      if (String.isNotBlank(extractedFields)) {
        // First deduplicate the input fields
        Set<String> uniqueInputFields = new Set<String>();
        for (String field : extractedFields.split(',')) {
          uniqueInputFields.add(field.trim());
        }
        List<String> uniqueInputFieldsList = new List<String>(uniqueInputFields);

        // Then convert the deduplicated fields
        String[] convertedFields = ActionPlansFieldPathFinder.convertToSObjectFields(objectName, uniqueInputFieldsList);
        System.debug('Converted fields: ' + convertedFields);

        // Deduplicate again after conversion to ensure uniqueness
        Set<String> uniqueFields = new Set<String>();
        for (String field : convertedFields) {
          uniqueFields.add(field.trim());
        }
        List<String> uniqueFieldsList = new List<String>(uniqueFields);
        System.debug('Deduplicated fields: ' + uniqueFieldsList);

        // Directly use the Set to ensure uniqueness
        // Convert to lowercase for case-insensitive comparison
        Set<String> caseInsensitiveSet = new Set<String>();
        List<String> finalFieldsList = new List<String>();

        for (String field : convertedFields) {
          String trimmedField = field.trim();
          String lowerField = trimmedField.toLowerCase();

          // Only add if we haven't seen this field before (case-insensitive)
          if (!caseInsensitiveSet.contains(lowerField)) {
            finalFieldsList.add(trimmedField);
            caseInsensitiveSet.add(lowerField);
          }
        }

        System.debug('Final deduplicated fields: ' + finalFieldsList);

        // Join with no spaces between commas to ensure consistent splitting
        String finalResult = String.join(finalFieldsList, ',');
        System.debug('Final result string: ' + finalResult);

        result.put('convertedFields', finalResult);
      }

    } catch (Exception e) {
      result.put('message', 'Invalid WHERE clause: ' + e.getMessage());
      System.debug('Error validating WHERE clause: ' + e.getMessage());
    }

    return result;
  }


  /**
   * Returns compact date and reference field metadata for a batch of SObjects so the
   * client can perform incremental graph traversal and caching without hitting Apex limits.
   * @param objectNames SObject API names to describe (capped at 25 per request)
   * @return Map of canonical SObject API name to compact metadata
   */
  @RemoteAction
  public static Map<String, Object> getObjectFieldMetadataRemote(List<String> objectNames) {
    Map<String, Object> result = new Map<String, Object>();

    if (objectNames == null || objectNames.isEmpty()) {
      return result;
    }

    List<String> requestedOrder = new List<String>();
    Set<String> seenLower = new Set<String>();
    List<String> uncachedNames = new List<String>();

    for (String i : objectNames) {
      if (String.isBlank(i)) {
        continue;
      }
      String trimmed = i.trim();
      String lowerName = trimmed.toLowerCase();
      if (seenLower.contains(lowerName)) {
        continue;
      }
      seenLower.add(lowerName);
      requestedOrder.add(lowerName);

      if (!objectFieldMetaCache.containsKey(lowerName)) {
        uncachedNames.add(trimmed);
      }

      if (requestedOrder.size() >= MAX_METADATA_BATCH_SIZE) {
        break;
      }
    }

    if (!uncachedNames.isEmpty()) {
      loadObjectFieldMetadataBatch(uncachedNames);
    }

    for (String i : requestedOrder) {
      ObjectFieldMeta meta = objectFieldMetaCache.get(i);
      if (meta != null) {
        result.put(meta.objectName, meta.toRemoteMap());
      }
    }

    return result;
  }

  /**
   * Gets all user lookup fields for a given object, up to 3 levels deep.
   * @param objectName The API name of the object
   * @return Map of field paths to field labels
   */
  @RemoteAction
  public static Map<String, String> getUserLookupFieldsRemote(String objectName) {
    Map<String, String> result = new Map<String, String>();

    if (String.isBlank(objectName)) {
      return result;
    }

    try {
      ObjectFieldMeta rootMeta = getCachedObjectFieldMetaByName(objectName);
      if (rootMeta == null) {
        return result;
      }

      findUserLookupFields(
          rootMeta.objectName,
          '',
          '',
          result,
          0,
          LEGACY_MAX_TRAVERSAL_DEPTH,
          new Set<String>(),
          DEFAULT_DENY_OBJECTS
      );
    } catch (Exception e) {
      System.debug(LoggingLevel.WARN, 'Error getting user lookup fields: ' + e.getMessage());
    }

    return result;
  }

  /**
   * Gets all user lookup fields for a given object with relationship metadata.
   * @param objectName The API name of the object
   * @return Map of field paths to field details (fieldName, relationshipName, label)
   */
  @RemoteAction
  public static Map<String, Map<String, Object>> getUserLookupFieldsWithRelationshipsRemote(
      String objectName
  ) {
    Map<String, Map<String, Object>> result = new Map<String, Map<String, Object>>();

    if (String.isBlank(objectName)) {
      return result;
    }

    try {
      ObjectFieldMeta rootMeta = getCachedObjectFieldMetaByName(objectName);
      if (rootMeta == null) {
        return result;
      }

      findUserLookupFieldsWithRelationships(
          rootMeta.objectName,
          '',
          '',
          result,
          0,
          LEGACY_MAX_TRAVERSAL_DEPTH,
          new Set<String>(),
          DEFAULT_DENY_OBJECTS
      );
    } catch (Exception e) {
      System.debug(
          LoggingLevel.WARN,
          'Error getting user lookup fields with relationships: ' + e.getMessage()
      );
    }

    return result;
  }

  private static void findUserLookupFields(
      String objectName,
      String prefix,
      String labelPrefix,
      Map<String, String> result,
      Integer currentDepth,
      Integer maxDepth,
      Set<String> typePath,
      Set<String> denyObjects
  ) {
    if (currentDepth >= maxDepth || String.isBlank(objectName)) {
      return;
    }

    if ((denyObjects != null && denyObjects.contains(objectName))
        || typePath.contains(objectName)) {
      return;
    }

    ObjectFieldMeta meta = getCachedObjectFieldMetaByName(objectName);
    if (meta == null) {
      return;
    }

    String typeName = meta.objectName;
    if ((denyObjects != null && denyObjects.contains(typeName)) || typePath.contains(typeName)) {
      return;
    }

    typePath.add(typeName);
    try {
      for (ReferenceFieldMeta i : meta.referenceFields) {
        String pathPart = i.apiName;
        if (String.isEmpty(prefix) && i.relationshipName != null) {
          pathPart = i.relationshipName;
        }
        String fieldPath = String.isEmpty(prefix) ? pathPart : prefix + '.' + pathPart;
        String fieldLabel = String.isEmpty(labelPrefix)
            ? i.label
            : labelPrefix + ' → ' + i.label;

        for (String j : i.referenceTargets) {
          if (j == 'User') {
            result.put(fieldPath, fieldLabel);
            break;
          }

          if (j == typeName
              || (denyObjects != null && denyObjects.contains(j))
              || DATE_TRAVERSAL_SKIP_OBJECTS.contains(j)) {
            continue;
          }

          if (currentDepth < maxDepth - 1) {
            findUserLookupFields(
                j,
                fieldPath,
                fieldLabel,
                result,
                currentDepth + 1,
                maxDepth,
                typePath,
                denyObjects
            );
          }
        }
      }
    } catch (Exception e) {
      System.debug(
          LoggingLevel.WARN,
          'findUserLookupFields error on ' + typeName + ': ' + e.getMessage()
      );
    } finally {
      typePath.remove(typeName);
    }
  }

  private static void findUserLookupFieldsWithRelationships(
      String objectName,
      String prefix,
      String labelPrefix,
      Map<String, Map<String, Object>> result,
      Integer currentDepth,
      Integer maxDepth,
      Set<String> typePath,
      Set<String> denyObjects
  ) {
    if (currentDepth >= maxDepth || String.isBlank(objectName)) {
      return;
    }

    if ((denyObjects != null && denyObjects.contains(objectName))
        || typePath.contains(objectName)) {
      return;
    }

    ObjectFieldMeta meta = getCachedObjectFieldMetaByName(objectName);
    if (meta == null) {
      return;
    }

    String typeName = meta.objectName;
    if ((denyObjects != null && denyObjects.contains(typeName)) || typePath.contains(typeName)) {
      return;
    }

    typePath.add(typeName);
    try {
      for (ReferenceFieldMeta i : meta.referenceFields) {
        String pathPart = i.relationshipName != null ? i.relationshipName : i.apiName;
        String fieldPath = String.isEmpty(prefix) ? pathPart : prefix + '.' + pathPart;
        String fieldLabel = String.isEmpty(labelPrefix)
            ? i.label
            : labelPrefix + ' → ' + i.label;

        for (String j : i.referenceTargets) {
          if (j == 'User') {
            Map<String, Object> details = new Map<String, Object>{
              'fieldName' => i.apiName,
              'relationshipName' => i.relationshipName,
              'label' => fieldLabel,
              'isReference' => true
            };

            if (i.apiName == 'OwnerId' || i.apiName.endsWith('OwnerId')) {
              details.put('isOwnerField', true);
              result.put(fieldPath, details);

              String idPath = String.isEmpty(prefix) ? i.apiName : prefix + '.' + i.apiName;
              Map<String, Object> idDetails = new Map<String, Object>(details);
              idDetails.put('useIdField', true);
              result.put(idPath, idDetails);

              if (i.relationshipName != null) {
                String relIdPath = String.isEmpty(prefix)
                    ? i.relationshipName + '.Id'
                    : prefix + '.' + i.relationshipName + '.Id';
                Map<String, Object> relIdDetails = new Map<String, Object>(details);
                relIdDetails.put('useRelationshipWithId', true);
                result.put(relIdPath, relIdDetails);
              }
            } else {
              result.put(fieldPath, details);
            }
            break;
          }

          if (j == typeName
              || (denyObjects != null && denyObjects.contains(j))
              || DATE_TRAVERSAL_SKIP_OBJECTS.contains(j)) {
            continue;
          }

          if (currentDepth < maxDepth - 1) {
            findUserLookupFieldsWithRelationships(
                j,
                fieldPath,
                fieldLabel,
                result,
                currentDepth + 1,
                maxDepth,
                typePath,
                denyObjects
            );
          }
        }
      }
    } catch (Exception e) {
      System.debug(
          LoggingLevel.WARN,
          'findUserLookupFieldsWithRelationships error on ' + typeName + ': ' + e.getMessage()
      );
    } finally {
      typePath.remove(typeName);
    }
  }

  /**
   * Gets all date fields for a given object, up to 3 levels deep.
   * @param objectName The API name of the object
   * @return Map of field paths to field labels
   */
  @RemoteAction
  public static Map<String, String> getDateFieldsRemote(String objectName) {
    Map<String, String> result = new Map<String, String>();

    if (String.isBlank(objectName)) {
      return result;
    }

    try {
      ObjectFieldMeta rootMeta = getCachedObjectFieldMetaByName(objectName);
      if (rootMeta == null) {
        return result;
      }

      findDateFields(
          rootMeta.objectName,
          '',
          '',
          result,
          0,
          LEGACY_MAX_TRAVERSAL_DEPTH,
          new Set<String>()
      );
    } catch (Exception e) {
      System.debug(LoggingLevel.WARN, 'Error getting date fields: ' + e.getMessage());
    }

    return result;
  }

  /**
   * Gets all date fields for a given object with relationship metadata.
   * @param objectName The API name of the object
   * @return Map of field paths to field details (fieldName, relationshipName, label)
   */
  @RemoteAction
  public static Map<String, Map<String, Object>> getDateFieldsWithRelationshipsRemote(
      String objectName
  ) {
    Map<String, Map<String, Object>> result = new Map<String, Map<String, Object>>();

    if (String.isBlank(objectName)) {
      return result;
    }

    try {
      ObjectFieldMeta rootMeta = getCachedObjectFieldMetaByName(objectName);
      if (rootMeta == null) {
        return result;
      }

      findDateFieldsWithRelationships(
          rootMeta.objectName,
          '',
          '',
          result,
          0,
          LEGACY_MAX_TRAVERSAL_DEPTH,
          new Set<String>(),
          DEFAULT_DENY_OBJECTS
      );
    } catch (Exception e) {
      System.debug(
          LoggingLevel.ERROR,
          'Error getting date fields with relationships: ' + e.getMessage()
      );
    }

    return result;
  }

  private static Schema.DescribeSObjectResult getCachedObjectDescribe(
      Schema.SObjectType objectType
  ) {
    String objectName = String.valueOf(objectType);
    if (!objectDescribeCache.containsKey(objectName)) {
      Schema.DescribeSObjectResult describeResult = objectType.getDescribe();
      objectDescribeCache.put(objectName, describeResult);
      objectDescribeByNameCache.put(describeResult.getName().toLowerCase(), describeResult);
    }
    return objectDescribeCache.get(objectName);
  }

  private static Schema.DescribeSObjectResult getCachedObjectDescribeByName(String objectName) {
    if (String.isBlank(objectName)) {
      return null;
    }

    String lowerName = objectName.trim().toLowerCase();
    if (!objectDescribeByNameCache.containsKey(lowerName)) {
      loadObjectFieldMetadataBatch(new List<String>{ objectName.trim() });
    }
    return objectDescribeByNameCache.get(lowerName);
  }

  private static Map<String, Schema.SObjectField> getCachedFieldMap(
      Schema.DescribeSObjectResult describeResult
  ) {
    String objectName = describeResult.getName();
    if (!fieldMapCache.containsKey(objectName)) {
      fieldMapCache.put(objectName, describeResult.fields.getMap());
    }
    return fieldMapCache.get(objectName);
  }

  private static ObjectFieldMeta getCachedObjectFieldMetaByName(String objectName) {
    if (String.isBlank(objectName)) {
      return null;
    }

    String lowerName = objectName.trim().toLowerCase();
    if (!objectFieldMetaCache.containsKey(lowerName)) {
      loadObjectFieldMetadataBatch(new List<String>{ objectName.trim() });
    }
    return objectFieldMetaCache.get(lowerName);
  }

  private static void loadObjectFieldMetadataBatch(List<String> objectNames) {
    if (objectNames == null || objectNames.isEmpty()) {
      return;
    }

    List<Schema.DescribeSObjectResult> describes = new List<Schema.DescribeSObjectResult>();
    try {
      describes = Schema.describeSObjects(objectNames, SObjectDescribeOptions.DEFERRED);
    } catch (Exception batchEx) {
      System.debug(
          LoggingLevel.WARN,
          'Batch describeSObjects failed, falling back to single describe: ' + batchEx.getMessage()
      );
      for (String i : objectNames) {
        try {
          List<Schema.DescribeSObjectResult> singleResult = Schema.describeSObjects(
              new List<String>{ i },
              SObjectDescribeOptions.DEFERRED
          );
          if (!singleResult.isEmpty()) {
            describes.add(singleResult[0]);
          }
        } catch (Exception singleEx) {
          System.debug(
              LoggingLevel.WARN,
              'Could not describe object ' + i + ': ' + singleEx.getMessage()
          );
        }
      }
    }

    for (Schema.DescribeSObjectResult i : describes) {
      String canonicalName = i.getName();
      String lowerName = canonicalName.toLowerCase();
      objectDescribeByNameCache.put(lowerName, i);
      objectDescribeCache.put(canonicalName, i);

      if (!objectFieldMetaCache.containsKey(lowerName)) {
        objectFieldMetaCache.put(lowerName, buildObjectFieldMeta(i));
      }
    }
  }

  private static ObjectFieldMeta buildObjectFieldMeta(
      Schema.DescribeSObjectResult describeResult
  ) {
    ObjectFieldMeta meta = new ObjectFieldMeta(describeResult.getName());
    Map<String, Schema.SObjectField> fieldMap = getCachedFieldMap(describeResult);

    for (Schema.SObjectField i : fieldMap.values()) {
      Schema.DescribeFieldResult fieldDescribe = i.getDescribe();
      String apiName = fieldDescribe.getName();
      String relName = fieldDescribe.getRelationshipName();

      if (apiName == 'MasterRecordId' || relName == 'MasterRecord') {
        continue;
      }

      if (String.isNotBlank(relName)) {
        meta.relNameToApiName.put(relName.toLowerCase(), apiName);
      }

      Schema.DisplayType fieldType = fieldDescribe.getType();
      String label = fieldDescribe.getLabel();

      if (fieldType == Schema.DisplayType.DATE || fieldType == Schema.DisplayType.DATETIME) {
        meta.dateFields.add(new DateFieldMeta(apiName, label));
      } else if (fieldType == Schema.DisplayType.REFERENCE) {
        if (apiName == 'WhoId' || apiName == 'WhatId') {
          continue;
        }

        List<Schema.SObjectType> refs = fieldDescribe.getReferenceTo();
        if (refs == null || refs.isEmpty()) {
          continue;
        }

        List<String> targetNames = extractFilteredTargets(refs);
        if (!targetNames.isEmpty()) {
          meta.referenceFields.add(
              new ReferenceFieldMeta(apiName, relName, label, targetNames)
          );
        }
      }
    }

    return meta;
  }

  private static List<String> extractFilteredTargets(List<Schema.SObjectType> refs) {
    List<String> rawNames = new List<String>();
    for (Schema.SObjectType i : refs) {
      String targetName = String.valueOf(i);
      if (!DEFAULT_DENY_OBJECTS.contains(targetName)) {
        rawNames.add(targetName);
      }
    }

    if (rawNames.size() <= POLYMORPHIC_FANOUT_CAP) {
      return rawNames;
    }

    List<String> prioritized = new List<String>();
    for (String i : rawNames) {
      if (PRIORITY_POLYMORPHIC_TARGETS.contains(i)) {
        prioritized.add(i);
        if (prioritized.size() >= POLYMORPHIC_FANOUT_CAP) {
          break;
        }
      }
    }

    if (!prioritized.isEmpty()) {
      return prioritized;
    }

    List<String> capped = new List<String>();
    for (Integer i = 0; i < POLYMORPHIC_FANOUT_CAP && i < rawNames.size(); i++) {
      capped.add(rawNames[i]);
    }
    return capped;
  }

  private static void findDateFields(
      String objectName,
      String prefix,
      String labelPrefix,
      Map<String, String> result,
      Integer currentDepth,
      Integer maxDepth,
      Set<String> typePath
  ) {
    if (currentDepth >= maxDepth || String.isBlank(objectName)) {
      return;
    }

    if (DEFAULT_DENY_OBJECTS.contains(objectName) || typePath.contains(objectName)) {
      return;
    }

    ObjectFieldMeta meta = getCachedObjectFieldMetaByName(objectName);
    if (meta == null) {
      return;
    }

    String typeName = meta.objectName;
    if (DEFAULT_DENY_OBJECTS.contains(typeName) || typePath.contains(typeName)) {
      return;
    }

    typePath.add(typeName);
    try {
      for (DateFieldMeta i : meta.dateFields) {
        String fieldPath = String.isEmpty(prefix) ? i.apiName : prefix + '.' + i.apiName;
        String fieldLabel = String.isEmpty(labelPrefix)
            ? i.label
            : labelPrefix + ' → ' + i.label;
        result.put(fieldPath, fieldLabel);
      }

      if (currentDepth < maxDepth - 1) {
        for (ReferenceFieldMeta i : meta.referenceFields) {
          String pathPart = (String.isEmpty(prefix) && i.relationshipName != null)
              ? i.relationshipName
              : i.apiName;
          String fieldPath = String.isEmpty(prefix) ? pathPart : prefix + '.' + pathPart;
          String fieldLabel = String.isEmpty(labelPrefix)
              ? i.label
              : labelPrefix + ' → ' + i.label;

          for (String j : i.referenceTargets) {
            if (j == typeName
                || DEFAULT_DENY_OBJECTS.contains(j)
                || DATE_TRAVERSAL_SKIP_OBJECTS.contains(j)) {
              continue;
            }
            findDateFields(j, fieldPath, fieldLabel, result, currentDepth + 1, maxDepth, typePath);
          }
        }
      }
    } catch (Exception e) {
      System.debug(
          LoggingLevel.WARN,
          'Error in findDateFields on ' + typeName + ': ' + e.getMessage()
      );
    } finally {
      typePath.remove(typeName);
    }
  }

  private static void findDateFieldsWithRelationships(
      String objectName,
      String prefix,
      String labelPrefix,
      Map<String, Map<String, Object>> result,
      Integer currentDepth,
      Integer maxDepth,
      Set<String> typePath,
      Set<String> denyObjects
  ) {
    if (currentDepth >= maxDepth || String.isBlank(objectName)) {
      return;
    }

    if ((denyObjects != null && denyObjects.contains(objectName))
        || typePath.contains(objectName)) {
      return;
    }

    ObjectFieldMeta meta = getCachedObjectFieldMetaByName(objectName);
    if (meta == null) {
      return;
    }

    String typeName = meta.objectName;
    if ((denyObjects != null && denyObjects.contains(typeName)) || typePath.contains(typeName)) {
      return;
    }

    typePath.add(typeName);
    try {
      for (DateFieldMeta i : meta.dateFields) {
        String fieldPath = String.isEmpty(prefix) ? i.apiName : prefix + '.' + i.apiName;
        String fieldLabel = String.isEmpty(labelPrefix)
            ? i.label
            : labelPrefix + ' → ' + i.label;
        result.put(
            fieldPath,
            new Map<String, Object>{
              'fieldName' => i.apiName,
              'relationshipName' => null,
              'label' => fieldLabel,
              'isReference' => false
            }
        );
      }

      if (currentDepth < maxDepth - 1) {
        for (ReferenceFieldMeta i : meta.referenceFields) {
          String pathPart = i.relationshipName != null ? i.relationshipName : i.apiName;
          String fieldPath = String.isEmpty(prefix) ? pathPart : prefix + '.' + pathPart;
          String fieldLabel = String.isEmpty(labelPrefix)
              ? i.label
              : labelPrefix + ' → ' + i.label;

          for (String j : i.referenceTargets) {
            if (j == typeName
                || (denyObjects != null && denyObjects.contains(j))
                || DATE_TRAVERSAL_SKIP_OBJECTS.contains(j)) {
              continue;
            }
            findDateFieldsWithRelationships(
                j,
                fieldPath,
                fieldLabel,
                result,
                currentDepth + 1,
                maxDepth,
                typePath,
                denyObjects
            );
          }
        }
      }
    } catch (Exception e) {
      System.debug(
          LoggingLevel.WARN,
          'findDateFieldsWithRelationships error on ' + typeName + ': ' + e.getMessage()
      );
    } finally {
      typePath.remove(typeName);
    }
  }

  /**
   * Validates a related field path.
   * Can handle field paths with both field names and relationship names
   * (e.g., both "AccountId.OwnerId" and "Account.OwnerId" are valid).
   * @param objectName The API name of the starting object
   * @param fieldPath The field path to validate (e.g., "Account.CreatedDate")
   * @return Map with validation results (success, message, fieldType, fieldLabel, isUserLookup)
   */
  @RemoteAction
  public static Map<String, Object> validateFieldPathRemote(String objectName, String fieldPath) {
    Map<String, Object> result = new Map<String, Object>{
      'success' => false,
      'message' => '',
      'fieldType' => ''
    };

    if (String.isBlank(objectName) || String.isBlank(fieldPath)) {
      result.put('message', 'Object name and field path are required');
      return result;
    }

    try {
      List<String> pathParts = fieldPath.split('\\.');

      Schema.DescribeSObjectResult currentDescribe = getCachedObjectDescribeByName(objectName);
      if (currentDescribe == null) {
        result.put('message', 'Invalid object: ' + objectName);
        return result;
      }

      Schema.SObjectType finalType;
      Schema.DisplayType finalFieldType;
      String finalFieldLabel = '';

      for (Integer i = 0; i < pathParts.size(); i++) {
        String part = pathParts[i];
        Map<String, Schema.SObjectField> fieldMap = getCachedFieldMap(currentDescribe);
        Schema.DescribeFieldResult fieldDescribe = null;

        if (fieldMap.containsKey(part)) {
          fieldDescribe = fieldMap.get(part).getDescribe();
        } else {
          ObjectFieldMeta currentMeta = getCachedObjectFieldMetaByName(currentDescribe.getName());
          String mappedApiName = currentMeta != null
              ? currentMeta.relNameToApiName.get(part.toLowerCase())
              : null;
          if (mappedApiName != null && fieldMap.containsKey(mappedApiName)) {
            fieldDescribe = fieldMap.get(mappedApiName).getDescribe();
          }
        }

        if (fieldDescribe == null) {
          result.put(
              'message',
              'Field not found: ' + part + ' on object ' + currentDescribe.getName()
          );
          return result;
        }

        Schema.DisplayType cachedFieldType = fieldDescribe.getType();
        String cachedFieldLabel = fieldDescribe.getLabel();

        if (i == pathParts.size() - 1) {
          finalFieldType = cachedFieldType;
          finalFieldLabel = cachedFieldLabel;

          if (finalFieldType == Schema.DisplayType.REFERENCE) {
            List<Schema.SObjectType> referenceTo = fieldDescribe.getReferenceTo();
            Boolean referencesUser = false;
            if (referenceTo != null) {
              for (Schema.SObjectType j : referenceTo) {
                if (j == Schema.User.SObjectType) {
                  referencesUser = true;
                  break;
                }
              }
            }
            if (!referencesUser) {
              result.put('message', 'Field is not a User lookup: ' + part);
              return result;
            }
            finalType = Schema.User.SObjectType;
          } else if (finalFieldType != Schema.DisplayType.DATE
              && finalFieldType != Schema.DisplayType.DATETIME) {
            result.put('message', 'Field is not a Date or DateTime: ' + part);
            return result;
          }
        } else if (cachedFieldType != Schema.DisplayType.REFERENCE) {
          result.put('message', 'Field is not a lookup: ' + part);
          return result;
        } else {
          List<Schema.SObjectType> referenceTo = fieldDescribe.getReferenceTo();
          if (referenceTo == null || referenceTo.isEmpty()) {
            result.put('message', 'Field does not reference any object: ' + part);
            return result;
          }
          Schema.SObjectType nextType = referenceTo[0];
          if (referenceTo.size() > 1) {
            for (Schema.SObjectType j : referenceTo) {
              if (j == Schema.User.SObjectType) {
                nextType = j;
                break;
              }
            }
          }
          currentDescribe = getCachedObjectDescribe(nextType);
        }
      }

      result.put('success', true);
      result.put('message', 'Valid field path: ' + fieldPath);
      result.put('fieldType', String.valueOf(finalFieldType));
      result.put('fieldLabel', finalFieldLabel);
      result.put('isUserLookup', finalType == Schema.User.SObjectType);
    } catch (Exception e) {
      result.put('message', 'Error validating field path: ' + e.getMessage());
      System.debug(
          LoggingLevel.ERROR,
          'Exception during field path validation: ' + e.getMessage()
      );
    }

    return result;
  }

  /**
   * Resets cached user lookup fields and date fields when the Target Object API Name changes.
   * @return null PageReference
   */
  public PageReference updateFieldsForTargetObject() {
    userLookupFields = null;
    dateFields = null;
    return null;
  }
}