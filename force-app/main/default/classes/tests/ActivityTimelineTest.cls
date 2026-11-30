/**
 * Work item history for the timeline: ActivityController -> ActivityService. Values come
 * back readable (status labels, names, keys). Saves run outside System.runAs so their
 * activity events are delivered (see ActivityLogTest). Project TML (Simple workflow).
 */
@IsTest
private class ActivityTimelineTest {
  @TestSetup
  static void setup() {
    PmimpTestData.createTeamProject('Tml', 'TML');
  }

  private static User user(String lastName) {
    return [
      SELECT Id, Name
      FROM User
      WHERE LastName = :lastName
      WITH SYSTEM_MODE
    ];
  }

  // An item created, then changed in one save: status, assignee, due date, parent.
  private static Work_Item__c itemWithHistory() {
    Id projectId = [
      SELECT Id
      FROM Project__c
      WHERE Key_Prefix__c = 'TML'
      WITH SYSTEM_MODE
    ]
    .Id;
    Work_Item__c parent = new Work_Item__c(
      Title__c = 'Parent',
      Project__c = projectId
    );
    Work_Item__c item = new Work_Item__c(
      Title__c = 'Child',
      Project__c = projectId
    );
    Test.startTest();
    Database.insert(
      new List<Work_Item__c>{ parent, item },
      System.AccessLevel.SYSTEM_MODE
    );
    Database.update(
      new Work_Item__c(
        Id = item.Id,
        Status_Key__c = 'IN_PROGRESS',
        Assignee__c = user('TmlMember').Id,
        Due_At__c = Datetime.newInstanceGmt(2027, 1, 15, 9, 0, 0),
        Parent__c = parent.Id
      ),
      System.AccessLevel.SYSTEM_MODE
    );
    Test.stopTest();
    return item;
  }

  private static ActivityPageDto historyAs(
    String lastName,
    Id itemId,
    Integer pageSize
  ) {
    ActivityPageDto page;
    System.runAs(user(lastName)) {
      page = ActivityController.getItemActivity(itemId, pageSize, null);
    }
    return page;
  }

  @IsTest
  static void theHistoryIsNewestFirstAndReadable() {
    Work_Item__c item = itemWithHistory();
    ActivityPageDto page = historyAs('TmlMember', item.Id, null);
    Assert.areEqual(5, page.entries.size(), String.valueOf(page.entries));
    Assert.isFalse(page.hasMore);
    Assert.areEqual('Created', page.entries[4].action, 'oldest last');

    Map<String, ActivityDto> byField = new Map<String, ActivityDto>();
    for (ActivityDto entry : page.entries) {
      byField.put(entry.fieldName, entry);
    }
    ActivityDto status = byField.get('Status_Key__c');
    Assert.areEqual('Status_Changed', status.action);
    Assert.areEqual('To Do', status.oldValue, 'workflow label, not the key');
    Assert.areEqual('In Progress', status.newValue);

    ActivityDto assignee = byField.get('Assignee__c');
    Assert.areEqual('Assigned', assignee.action);
    Assert.areEqual(user('TmlMember').Name, assignee.newValue);

    ActivityDto due = byField.get('Due_At__c');
    Assert.areEqual('datetime', due.valueType);
    Assert.areEqual('2027-01-15T09:00:00.000Z', due.newValue);
    Assert.isNotNull(due.fieldLabel);

    Assert.areEqual(
      'TML-1',
      byField.get('Parent__c').newValue,
      'the parent key'
    );
    Assert.isNotNull(page.entries[0].actorName);
    Assert.isNotNull(page.entries[0].occurredAt);
  }

  @IsTest
  static void theHistoryComesInPages() {
    Work_Item__c item = itemWithHistory();
    ActivityPageDto first = historyAs('TmlMember', item.Id, 2);
    Assert.areEqual(2, first.entries.size());
    Assert.isTrue(first.hasMore);
    Assert.areEqual(2, first.nextOffset);
    ActivityPageDto rest;
    System.runAs(user('TmlMember')) {
      rest = ActivityController.getItemActivity(item.Id, 10, first.nextOffset);
    }
    Assert.areEqual(3, rest.entries.size());
    Assert.isFalse(rest.hasMore);
  }

  @IsTest
  static void viewersSeeTheHistoryOutsidersDoNot() {
    Work_Item__c item = itemWithHistory();
    Assert.areEqual(5, historyAs('TmlViewer', item.Id, null).entries.size());
    System.runAs(user('TmlOutsider')) {
      try {
        ActivityController.getItemActivity(item.Id, null, null);
        Assert.fail('outsiders cannot see the item');
      } catch (AuraHandledException e) {
        Assert.isTrue(e.getMessage().contains(ErrorCodes.NOT_FOUND));
      }
    }
  }
}
