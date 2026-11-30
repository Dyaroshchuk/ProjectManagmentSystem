// PMIMP sample data.
//
//   sf apex run -o pmimp -f scripts/apex/create-demo-users.apex   (first)
//   sf apex run -o pmimp -f scripts/apex/seed-data.apex
//   (or: npm run seed)
//
// Rerunnable: every record is matched on a deterministic key and upserted, never
// blindly inserted (Workspace by Name, members by Unique_Key__c = WorkspaceId:UserId,
// projects by Prefix_Unique_Key__c = WorkspaceId:PREFIX, work items by their key).
//
// Skeleton (task 0.4). The data model doesn't exist yet, and anonymous Apex fails to
// compile if it references a missing object, so sections are added as objects land:
//   1.5 / 1.6  Workspace "PMIMP Demo" + members: owner (running admin) = Owner,
//              admin = Admin, member = Member, viewer = Viewer. Outsider gets nothing.
//   2.x        Project DEMO (Software template) with work items across all statuses,
//              a parent with subtasks, an archived item.
//   3.x        Positions spread so the board shows a realistic order.

// ---- Demo users (from create-demo-users.apex) -------------------------------
String domain = UserInfo.getOrganizationId().toLowerCase() + '.pmimp.example.com';
List<String> personas = new List<String>{ 'admin', 'member', 'viewer', 'outsider' };

Map<String, String> usernameByPersona = new Map<String, String>();
for (String persona : personas) {
    usernameByPersona.put(persona, 'pmimp.' + persona + '@' + domain);
}

Map<String, Id> userIdByPersona = new Map<String, Id>{ 'owner' => UserInfo.getUserId() };
for (User u : [SELECT Id, Username FROM User WHERE Username IN :usernameByPersona.values() AND IsActive = TRUE]) {
    for (String persona : personas) {
        if (usernameByPersona.get(persona) == u.Username) {
            userIdByPersona.put(persona, u.Id);
        }
    }
}

List<String> missing = new List<String>();
for (String persona : personas) {
    if (!userIdByPersona.containsKey(persona)) {
        missing.add(persona);
    }
}
if (!missing.isEmpty()) {
    throw new IllegalArgumentException(
        'Demo users missing: ' + missing + '. Run scripts/apex/create-demo-users.apex first.'
    );
}

// ---- Workspaces (task 1.5) ---------------------------------------------------
// Created through WorkspaceService (needs PMIMP_User + PMIMP_Workspace_Creator, which
// create-demo-users.apex assigns to the admin). The trigger adds the Owner member and a
// queueable sets up the groups and sharing a few seconds later.
String demoWorkspaceName = 'PMIMP Demo';
List<Workspace__c> demoWorkspaces = [
    SELECT Id
    FROM Workspace__c
    WHERE Name = :demoWorkspaceName AND OwnerId = :UserInfo.getUserId()
    WITH USER_MODE
    LIMIT 1
];
Workspace__c demoWorkspace;
if (demoWorkspaces.isEmpty()) {
    demoWorkspace = WorkspaceService.instance.createWorkspaces(
        new List<WorkspaceService.NewWorkspace>{
            new WorkspaceService.NewWorkspace(demoWorkspaceName, 'Sample workspace for the PMIMP demo.')
        }
    )[0];
    System.debug(LoggingLevel.ERROR, 'PMIMP seed data: created workspace ' + demoWorkspace.Id);
} else {
    demoWorkspace = demoWorkspaces[0];
    System.debug(LoggingLevel.ERROR, 'PMIMP seed data: workspace exists ' + demoWorkspace.Id);
}

// ---- Members (task 1.6) ------------------------------------------------------
// admin = Admin, member = Member, viewer = Viewer. The outsider stays out (isolation demo).
// Users who are already active members are skipped; removed ones are reactivated.
Map<String, String> roleByPersona = new Map<String, String>{
    'admin' => 'Admin',
    'member' => 'Member',
    'viewer' => 'Viewer'
};
Set<Id> activeMemberIds = new Set<Id>();
for (Workspace_Member__c m : [
    SELECT User__c
    FROM Workspace_Member__c
    WHERE Workspace__c = :demoWorkspace.Id AND Status__c = 'Active'
    WITH USER_MODE
]) {
    activeMemberIds.add(m.User__c);
}
List<MembershipService.NewMember> memberRequests = new List<MembershipService.NewMember>();
for (String persona : roleByPersona.keySet()) {
    Id userId = userIdByPersona.get(persona);
    if (!activeMemberIds.contains(userId)) {
        memberRequests.add(new MembershipService.NewMember(demoWorkspace.Id, userId, roleByPersona.get(persona)));
    }
}
if (!memberRequests.isEmpty()) {
    MembershipService.instance.addMembers(memberRequests);
}
System.debug(LoggingLevel.ERROR, 'PMIMP seed data: members added ' + memberRequests.size());

// ---- Projects and workflows (task 2.4) --------------------------------------
// Project DEMO with the Software workflow, through ProjectService: the Project trigger
// checks the prefix and copies the template into the project's Workflow__c.
String demoPrefixKey = ProjectTriggerHandler.prefixUniqueKey(demoWorkspace.Id, 'DEMO');
List<Project__c> demoProjects = [
    SELECT Id
    FROM Project__c
    WHERE Prefix_Unique_Key__c = :demoPrefixKey
    WITH USER_MODE
    LIMIT 1
];
if (demoProjects.isEmpty()) {
    ProjectService.NewProject demoProject = new ProjectService.NewProject();
    demoProject.workspaceId = demoWorkspace.Id;
    demoProject.name = 'Demo project';
    demoProject.keyPrefix = 'DEMO';
    demoProject.description = 'Sample project on the Software workflow.';
    demoProject.templateKey = 'Software';
    Project__c created = ProjectService.instance.createProjects(
        new List<ProjectService.NewProject>{ demoProject }
    )[0];
    System.debug(LoggingLevel.ERROR, 'PMIMP seed data: created project DEMO ' + created.Id);
} else {
    System.debug(LoggingLevel.ERROR, 'PMIMP seed data: project DEMO exists ' + demoProjects[0].Id);
}

// ---- Work items (task 2.x / 3.x) --------------------------------------------
// TODO

System.debug(LoggingLevel.ERROR, 'PMIMP seed data: demo users found ' + userIdByPersona.size() + ' (incl. owner).');
