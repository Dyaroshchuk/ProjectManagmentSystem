/**
 * Work item keys: per-project numbering, one block per insert, members without edit
 * access to the project, lock retry and CONFLICT.
 */
@IsTest
private class KeyServiceTest {
  @TestSetup
  static void setup() {
    User owner = PmimpTestData.createUser('KeyOwner', PmimpTestData.CREATOR);
    User member = PmimpTestData.createUser('KeyMember', PmimpTestData.USER);
    Workspace__c ws = PmimpTestData.createWorkspace(owner, 'Keys');
    List<Workspace_Member__c> added;
    System.runAs(owner) {
      added = MembershipService.instance.addMembers(
        new List<MembershipService.NewMember>{
          new MembershipService.NewMember(ws.Id, member.Id, 'Member')
        }
      );
    }
    PmimpTestData.syncMemberGroups(new Set<Id>{ added[0].Id });
    PmimpTestData.createProject(owner, ws.Id, 'PRJ');
    PmimpTestData.createProject(owner, ws.Id, 'WEB');
  }

  private static User user(String lastName) {
    return [SELECT Id FROM User WHERE LastName = :lastName WITH SYSTEM_MODE];
  }

  private static Project__c project(String prefix) {
    return [
      SELECT Id, Workspace__c, Last_Item_Number__c
      FROM Project__c
      WHERE Key_Prefix__c = :prefix
      WITH SYSTEM_MODE
    ];
  }

  private static Work_Item__c item(String prefix) {
    return new Work_Item__c(
      Title__c = 'Item',
      Project__c = project(prefix).Id,
      Status_Key__c = 'TODO'
    );
  }

  private static List<String> keysOf(List<Work_Item__c> items) {
    Map<Id, Work_Item__c> saved = new Map<Id, Work_Item__c>(
      [SELECT Name FROM Work_Item__c WHERE Id IN :items WITH SYSTEM_MODE]
    );
    List<String> keys = new List<String>();
    for (Work_Item__c item : items) {
      keys.add(saved.get(item.Id).Name);
    }
    return keys;
  }

  private static void insertAs(String lastName, List<Work_Item__c> items) {
    System.runAs(user(lastName)) {
      insert items;
    }
  }

  @IsTest
  static void keysCountUpPerProjectAcrossInserts() {
    List<Work_Item__c> first = new List<Work_Item__c>{
      item('PRJ'),
      item('PRJ'),
      item('PRJ')
    };
    insertAs('KeyOwner', first);
    List<Work_Item__c> second = new List<Work_Item__c>{
      item('PRJ'),
      item('PRJ')
    };
    insertAs('KeyOwner', second);

    Assert.areEqual(
      new List<String>{ 'PRJ-1', 'PRJ-2', 'PRJ-3' },
      keysOf(first)
    );
    Assert.areEqual(new List<String>{ 'PRJ-4', 'PRJ-5' }, keysOf(second));
    Project__c project = project('PRJ');
    Assert.areEqual(5, project.Last_Item_Number__c);
    Work_Item__c saved = [
      SELECT Item_Number__c, Unique_Key__c
      FROM Work_Item__c
      WHERE Id = :first[0].Id
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(1, saved.Item_Number__c);
    Assert.areEqual(project.Workspace__c + ':PRJ-1', saved.Unique_Key__c);
  }

  @IsTest
  static void oneInsertNumbersEachProjectInListOrder() {
    List<Work_Item__c> items = new List<Work_Item__c>{
      item('PRJ'),
      item('WEB'),
      item('PRJ'),
      item('WEB'),
      item('WEB')
    };
    insertAs('KeyOwner', items);
    Assert.areEqual(
      new List<String>{ 'PRJ-1', 'WEB-1', 'PRJ-2', 'WEB-2', 'WEB-3' },
      keysOf(items)
    );
    Assert.areEqual(3, project('WEB').Last_Item_Number__c);
  }

  @IsTest
  static void clientKeysAreReplaced() {
    Work_Item__c forged = item('PRJ');
    forged.Name = 'WEB-99';
    insertAs('KeyOwner', new List<Work_Item__c>{ forged });
    Assert.areEqual(
      new List<String>{ 'PRJ-1' },
      keysOf(new List<Work_Item__c>{ forged })
    );
  }

  @IsTest
  static void aMemberCanAddItemsWithoutEditingTheProject() {
    List<Work_Item__c> items = new List<Work_Item__c>{
      item('PRJ'),
      item('PRJ')
    };
    insertAs('KeyMember', items);
    Assert.areEqual(new List<String>{ 'PRJ-1', 'PRJ-2' }, keysOf(items));
    Assert.areEqual(2, project('PRJ').Last_Item_Number__c);
  }

  @IsTest
  static void twoHundredItemsGetUniqueKeys() {
    List<Work_Item__c> items = new List<Work_Item__c>();
    Work_Item__c prj = item('PRJ');
    Work_Item__c web = item('WEB');
    for (Integer i = 0; i < 200; i++) {
      items.add(Math.mod(i, 2) == 0 ? prj.clone() : web.clone());
    }
    Test.startTest();
    insertAs('KeyOwner', items);
    Test.stopTest();
    Set<String> keys = new Set<String>(keysOf(items));
    Assert.areEqual(200, keys.size(), 'no duplicates');
    Assert.isTrue(keys.contains('PRJ-100') && keys.contains('WEB-100'));
    Assert.isFalse(keys.contains('PRJ-101'), 'no gaps or extra numbers');
  }

  @IsTest
  static void aLockTimeoutIsRetriedOnce() {
    KeyService.simulatedLockTimeouts = 1;
    List<Work_Item__c> items = new List<Work_Item__c>{ item('PRJ') };
    insertAs('KeyOwner', items);
    Assert.areEqual(new List<String>{ 'PRJ-1' }, keysOf(items));
    Assert.areEqual(0, KeyService.simulatedLockTimeouts);
  }

  @IsTest
  static void aProjectThatStaysLockedIsAConflict() {
    KeyService.simulatedLockTimeouts = 2;
    try {
      insertAs('KeyOwner', new List<Work_Item__c>{ item('PRJ'), item('PRJ') });
      Assert.fail('expected a CONFLICT');
    } catch (DmlException e) {
      Assert.areEqual(
        '[CONFLICT] ' + Label.PMIMP_Error_Key_Locked,
        e.getDmlMessage(0)
      );
      ErrorDto dto = ErrorDto.fromDmlException(e)[0];
      Assert.areEqual(ErrorCodes.CONFLICT, dto.code);
    }
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Work_Item__c WITH SYSTEM_MODE],
      'nothing inserted'
    );
    Assert.isNull(project('PRJ').Last_Item_Number__c, 'no numbers used');
  }

  @IsTest
  static void itemsWithoutAProjectAreLeftToTheValidator() {
    Work_Item__c orphan = new Work_Item__c(Title__c = 'No project');
    KeyService.instance.assignKeys(new List<Work_Item__c>{ orphan });
    KeyService.instance.assignKeys(new List<Work_Item__c>());
    Assert.isNull(orphan.Name);
    Assert.isNull(orphan.Item_Number__c);
  }
}
