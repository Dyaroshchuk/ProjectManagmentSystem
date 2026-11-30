/**
 * Bulk and concurrency behaviour of the Work Item trigger (rule 6: 200 records without
 * per-record SOQL/DML): mixed projects and statuses in one save, keys without gaps or
 * overlaps, bottom positions per column, partial success.
 */
@IsTest
private class WorkItemBulkTest {
  private static final List<String> PREFIXES = new List<String>{
    'BLKA',
    'BLKB',
    'BLKC'
  };
  private static final List<String> STATUSES = new List<String>{
    'TODO',
    'IN_PROGRESS',
    'DONE'
  };

  @TestSetup
  static void setup() {
    User owner = PmimpTestData.createUser('BlkOwner', PmimpTestData.CREATOR);
    User member = PmimpTestData.createUser('BlkMember', PmimpTestData.USER);
    Workspace__c ws = PmimpTestData.createWorkspace(owner, 'Bulk');
    System.runAs(owner) {
      MembershipService.instance.addMembers(
        new List<MembershipService.NewMember>{
          new MembershipService.NewMember(ws.Id, member.Id, 'Member')
        }
      );
    }
    PmimpTestData.syncMemberGroups(
      new Map<Id, Workspace_Member__c>(
          [
            SELECT Id
            FROM Workspace_Member__c
            WHERE Workspace__c = :ws.Id
            WITH SYSTEM_MODE
          ]
        )
        .keySet()
    );
    for (String prefix : PREFIXES) {
      PmimpTestData.createProject(owner, ws.Id, prefix);
    }
  }

  private static User user(String lastName) {
    return [SELECT Id FROM User WHERE LastName = :lastName WITH SYSTEM_MODE];
  }

  private static Map<String, Id> projectIds() {
    Map<String, Id> ids = new Map<String, Id>();
    for (Project__c project : [
      SELECT Id, Key_Prefix__c
      FROM Project__c
      WHERE Key_Prefix__c IN :PREFIXES
      WITH SYSTEM_MODE
    ]) {
      ids.put(project.Key_Prefix__c, project.Id);
    }
    return ids;
  }

  private static List<Work_Item__c> savedItems() {
    return [
      SELECT
        Name,
        Unique_Key__c,
        Item_Number__c,
        Project__r.Key_Prefix__c,
        Status_Key__c,
        Status_Category__c,
        Position__c,
        Completed_At__c,
        Status_Changed_At__c
      FROM Work_Item__c
      WHERE Project__r.Key_Prefix__c IN :PREFIXES
      WITH SYSTEM_MODE
      ORDER BY Item_Number__c
    ];
  }

  // Numbers per project (or positions per column) must be exactly 1..n.
  private static void assertOneToN(Map<String, List<Decimal>> valuesByGroup) {
    for (String groupName : valuesByGroup.keySet()) {
      List<Decimal> values = valuesByGroup.get(groupName);
      values.sort();
      for (Integer i = 0; i < values.size(); i++) {
        Assert.areEqual(i + 1, values[i], groupName + ' at ' + i);
      }
    }
  }

  private static void addTo(
    Map<String, List<Decimal>> valuesByGroup,
    String groupName,
    Decimal value
  ) {
    if (!valuesByGroup.containsKey(groupName)) {
      valuesByGroup.put(groupName, new List<Decimal>());
    }
    valuesByGroup.get(groupName).add(value);
  }

  private static void assertKeysAndPositions() {
    Map<String, List<Decimal>> numbersByProject = new Map<String, List<Decimal>>();
    Map<String, List<Decimal>> positionsByColumn = new Map<String, List<Decimal>>();
    Set<String> uniqueKeys = new Set<String>();
    List<Work_Item__c> items = savedItems();
    for (Work_Item__c item : items) {
      String prefix = item.Project__r.Key_Prefix__c;
      Assert.areEqual(prefix + '-' + item.Item_Number__c, item.Name);
      uniqueKeys.add(item.Unique_Key__c);
      addTo(numbersByProject, prefix, item.Item_Number__c);
      addTo(
        positionsByColumn,
        prefix + ':' + item.Status_Key__c,
        item.Position__c
      );
    }
    Assert.areEqual(items.size(), uniqueKeys.size(), 'unique keys');
    assertOneToN(numbersByProject);
    assertOneToN(positionsByColumn);
  }

  @IsTest
  static void twoHundredItemsAcrossProjectsAndStatusesInOneInsert() {
    Map<String, Id> projects = projectIds();
    Id memberId = user('BlkMember').Id;
    List<Work_Item__c> items = new List<Work_Item__c>();
    for (Integer i = 0; i < 200; i++) {
      items.add(
        new Work_Item__c(
          Title__c = 'Bulk ' + i,
          Project__c = projects.get(PREFIXES[Math.mod(i, 3)]),
          Status_Key__c = STATUSES[Math.mod(i / 3, 3)],
          Assignee__c = Math.mod(i, 2) == 0 ? memberId : null
        )
      );
    }
    Test.startTest();
    System.runAs(user('BlkMember')) {
      insert items;
    }
    Test.stopTest();

    assertKeysAndPositions();
    for (Work_Item__c item : savedItems()) {
      Boolean done = item.Status_Key__c == 'DONE';
      Assert.areEqual(
        done
          ? 'DONE'
          : (item.Status_Key__c == 'TODO' ? 'NOT_STARTED' : 'IN_PROGRESS'),
        item.Status_Category__c
      );
      Assert.areEqual(done, item.Completed_At__c != null, item.Name);
    }
  }

  // Separate saves in a loop are the point: each is its own trigger run.
  @SuppressWarnings('PMD.OperationWithLimitsInLoop')
  @IsTest
  static void twoHundredItemsMoveThroughTheWorkflowTogether() {
    Map<String, Id> projects = projectIds();
    List<Work_Item__c> items = new List<Work_Item__c>();
    for (Integer i = 0; i < 200; i++) {
      items.add(
        new Work_Item__c(
          Title__c = 'Bulk ' + i,
          Project__c = projects.get(PREFIXES[Math.mod(i, 2)])
        )
      );
    }
    Test.startTest();
    System.runAs(user('BlkOwner')) {
      insert items;
      for (String status : new List<String>{ 'IN_PROGRESS', 'DONE' }) {
        List<Work_Item__c> moves = new List<Work_Item__c>();
        for (Work_Item__c item : items) {
          moves.add(new Work_Item__c(Id = item.Id, Status_Key__c = status));
        }
        update moves;
      }
    }
    Test.stopTest();

    assertKeysAndPositions();
    for (Work_Item__c item : savedItems()) {
      Assert.areEqual('DONE', item.Status_Category__c);
      Assert.isNotNull(item.Completed_At__c);
    }
  }

  @IsTest
  static void partialSuccessLeavesNoGapsInKeys() {
    Id projectId = projectIds().get('BLKA');
    List<Work_Item__c> items = new List<Work_Item__c>();
    for (Integer i = 0; i < 200; i++) {
      items.add(
        new Work_Item__c(
          Title__c = 'Bulk ' + i,
          Project__c = projectId,
          Status_Key__c = i == 100 ? 'NOPE' : 'TODO'
        )
      );
    }
    List<Database.SaveResult> results;
    Test.startTest();
    System.runAs(user('BlkOwner')) {
      results = Database.insert(items, false);
    }
    Test.stopTest();

    Integer saved = 0;
    for (Database.SaveResult result : results) {
      saved += result.isSuccess() ? 1 : 0;
    }
    Assert.areEqual(199, saved);
    Assert.isFalse(results[100].isSuccess(), 'the unknown status');
    assertKeysAndPositions(); // BLKA-1 .. BLKA-199, no gap where the bad row was
    Assert.areEqual(
      199,
      [
        SELECT Last_Item_Number__c
        FROM Project__c
        WHERE Id = :projectId
        WITH SYSTEM_MODE
      ]
      .Last_Item_Number__c
    );
  }

  // Separate saves in a loop are the point: each is its own trigger run.
  @SuppressWarnings('PMD.OperationWithLimitsInLoop')
  @IsTest
  static void consecutiveInsertsNeverOverlap() {
    Id projectId = projectIds().get('BLKB');
    Test.startTest();
    System.runAs(user('BlkMember')) {
      for (Integer batch = 0; batch < 3; batch++) {
        List<Work_Item__c> items = new List<Work_Item__c>();
        for (Integer i = 0; i < 50; i++) {
          items.add(
            new Work_Item__c(
              Title__c = 'Batch ' + batch,
              Project__c = projectId
            )
          );
        }
        insert items;
      }
    }
    Test.stopTest();
    assertKeysAndPositions(); // BLKB-1 .. BLKB-150
    Assert.areEqual(150, savedItems().size());
  }
}
