/**
 * Workflow editor entry points: WorkflowController -> WorkflowService. Project WFC (Simple
 * workflow) has one TODO item.
 */
@IsTest
private class WorkflowControllerTest {
  @TestSetup
  static void setup() {
    Project__c project = PmimpTestData.createTeamProject('Wfc', 'WFC');
    User owner = [
      SELECT Id
      FROM User
      WHERE LastName = 'WfcOwner'
      WITH SYSTEM_MODE
    ];
    PmimpTestData.createItems(owner, project, new List<String>{ 'TODO' });
  }

  private static User user(String lastName) {
    return [SELECT Id FROM User WHERE LastName = :lastName WITH SYSTEM_MODE];
  }

  private static Id projectId() {
    return [
      SELECT Id
      FROM Project__c
      WHERE Key_Prefix__c = 'WFC'
      WITH SYSTEM_MODE
    ]
    .Id;
  }

  // The ErrorDto payload of a failed call.
  private static Map<String, Object> errorOf(AuraHandledException e) {
    return (Map<String, Object>) JSON.deserializeUntyped(e.getMessage());
  }

  private static WorkflowSaveRequest request(String templateKey) {
    WorkflowSaveRequest request = new WorkflowSaveRequest();
    request.projectId = projectId();
    request.version = 1;
    request.templateKey = templateKey;
    return request;
  }

  @IsTest
  static void ownersMayEditMembersOnlyRead() {
    Id projectId = projectId();
    System.runAs(user('WfcOwner')) {
      WorkflowDto dto = WorkflowController.getWorkflow(projectId);
      Assert.isTrue(dto.canEdit);
      Assert.areEqual(3, dto.definition.statuses.size());
    }
    System.runAs(user('WfcMember')) {
      Assert.isFalse(WorkflowController.getWorkflow(projectId).canEdit);
    }
  }

  @IsTest
  static void savesADefinitionSentAsJson() {
    WorkflowDto loaded;
    System.runAs(user('WfcOwner')) {
      loaded = WorkflowController.getWorkflow(projectId());
    }
    loaded.definition.getStatus('IN_PROGRESS').label = 'Doing';
    WorkflowSaveRequest request = request(null);
    request.definitionJson = loaded.definition.serialize();
    WorkflowDto saved;
    System.runAs(user('WfcOwner')) {
      saved = WorkflowController.saveWorkflow(request);
    }
    Assert.areEqual(2, saved.version);
    Assert.areEqual('Doing', saved.definition.getStatus('IN_PROGRESS').label);
  }

  @IsTest
  static void removedStatusesInUseComeBackWithTheirCounts() {
    WorkflowSaveRequest request = request('Content');
    System.runAs(user('WfcOwner')) {
      try {
        WorkflowController.saveWorkflow(request);
        Assert.fail('TODO is still used');
      } catch (AuraHandledException e) {
        Map<String, Object> error = errorOf(e);
        Assert.areEqual(ErrorCodes.STATUS_IN_USE, error.get('code'));
        Map<String, Object> details = (Map<String, Object>) error.get(
          'details'
        );
        Assert.areEqual(
          1,
          ((Map<String, Object>) details.get('statuses')).get('TODO')
        );
        List<Object> targets = (List<Object>) details.get('targets');
        Assert.areEqual(4, targets.size(), 'the Content statuses');
        Assert.areEqual('IDEA', ((Map<String, Object>) targets[0]).get('key'));
      }
      request.statusMapping = new Map<String, String>{ 'TODO' => 'IDEA' };
      Assert.areEqual(
        'Content',
        WorkflowController.saveWorkflow(request).templateKey
      );
    }
  }

  // Error code of saving a request as the owner, or null.
  private static Object saveCode(WorkflowSaveRequest request) {
    try {
      System.runAs(user('WfcOwner')) {
        WorkflowController.saveWorkflow(request);
      }
      return null;
    } catch (AuraHandledException e) {
      return errorOf(e).get('code');
    }
  }

  @IsTest
  static void badRequestsAreValidationErrors() {
    WorkflowSaveRequest badJson = request(null);
    badJson.definitionJson = '{not json';
    Assert.areEqual(ErrorCodes.VALIDATION, saveCode(badJson), 'not JSON');
    Assert.areEqual(ErrorCodes.VALIDATION, saveCode(null), 'no request');
  }

  @IsTest
  static void membersCannotSave() {
    System.runAs(user('WfcMember')) {
      try {
        WorkflowController.saveWorkflow(request('Software'));
        Assert.fail('members cannot change the workflow');
      } catch (AuraHandledException e) {
        Assert.areEqual(ErrorCodes.FORBIDDEN, errorOf(e).get('code'));
      }
    }
  }

  @IsTest
  static void templatesComeInDisplayOrder() {
    List<String> keys = new List<String>();
    System.runAs(user('WfcMember')) {
      for (WorkflowTemplateDto template : WorkflowController.getTemplates()) {
        keys.add(template.key);
        Assert.isNotNull(template.label);
      }
    }
    Assert.areEqual(new List<String>{ 'Simple', 'Software', 'Content' }, keys);
  }

  @IsTest
  static void outsidersGetNotFound() {
    Id projectId = projectId();
    System.runAs(user('WfcOutsider')) {
      try {
        WorkflowController.getWorkflow(projectId);
        Assert.fail('outsiders cannot see the workflow');
      } catch (AuraHandledException e) {
        Assert.areEqual(ErrorCodes.NOT_FOUND, errorOf(e).get('code'));
      }
    }
  }
}
