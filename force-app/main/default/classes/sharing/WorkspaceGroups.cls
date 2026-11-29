/**
 * @description The three public groups of one workspace (Admins ⊂ Editors ⊂ Viewers) and
 * the rules around them: naming, nesting, and which group a member belongs in. Pure
 * logic, no SOQL or DML; {@link SharingService} reads and writes the records.
 */
public with sharing class WorkspaceGroups {
  /** @description Group suffixes, from most to least privileged. */
  public static final List<String> SUFFIXES = new List<String>{
    'Admins',
    'Editors',
    'Viewers'
  };

  private static final Map<String, String> SUFFIX_BY_ROLE = new Map<String, String>{
    'Owner' => 'Admins',
    'Admin' => 'Admins',
    'Member' => 'Editors',
    'Viewer' => 'Viewers'
  };

  private final Map<String, Id> idBySuffix = new Map<String, Id>();

  /** @description Workspace the groups belong to. */
  public Id workspaceId { get; private set; }

  /** @description Admins group (Owner and Admins). */
  public Id adminsId {
    get {
      return idBySuffix.get('Admins');
    }
  }

  /** @description Editors group (Members; contains Admins). */
  public Id editorsId {
    get {
      return idBySuffix.get('Editors');
    }
  }

  /** @description Viewers group (Viewers; contains Editors). */
  public Id viewersId {
    get {
      return idBySuffix.get('Viewers');
    }
  }

  /**
   * @description Collects a workspace's groups by developer name (missing ones stay null).
   * @param workspaceId workspace
   * @param groupByDeveloperName groups with IDs
   */
  public WorkspaceGroups(
    Id workspaceId,
    Map<String, Group> groupByDeveloperName
  ) {
    this.workspaceId = workspaceId;
    for (String suffix : SUFFIXES) {
      Group g = groupByDeveloperName.get(developerName(workspaceId, suffix));
      if (g != null) {
        idBySuffix.put(suffix, g.Id);
      }
    }
  }

  /**
   * @description Unique developer name of a workspace group, e.g. PMIMP_a01..._Admins.
   * @param workspaceId workspace
   * @param suffix Admins, Editors or Viewers
   * @return developer name
   */
  public static String developerName(Id workspaceId, String suffix) {
    return 'PMIMP_' + workspaceId + '_' + suffix;
  }

  /**
   * @description Developer names of all groups of these workspaces.
   * @param workspaceIds workspaces
   * @return developer names
   */
  public static Set<String> developerNames(Set<Id> workspaceIds) {
    Set<String> names = new Set<String>();
    for (Id workspaceId : workspaceIds) {
      for (String suffix : SUFFIXES) {
        names.add(developerName(workspaceId, suffix));
      }
    }
    return names;
  }

  /**
   * @description Group label (max 40 characters).
   * @param workspaceName workspace name
   * @param suffix Admins, Editors or Viewers
   * @return label
   */
  public static String label(String workspaceName, String suffix) {
    return 'PMIMP ' + workspaceName.abbreviate(25) + ' ' + suffix;
  }

  /**
   * @description Group ID for a suffix (Admins, Editors, Viewers).
   * @param suffix group suffix
   * @return group ID or null
   */
  public Id idForSuffix(String suffix) {
    return suffix == null ? null : idBySuffix.get(suffix);
  }

  /**
   * @description IDs of the groups that exist.
   * @return group IDs
   */
  public List<Id> allIds() {
    return idBySuffix.values();
  }

  /**
   * @description Whether all three groups exist.
   * @return true when complete
   */
  public Boolean isComplete() {
    return idBySuffix.size() == SUFFIXES.size();
  }

  /**
   * @description Nesting rows: Admins in Editors, Editors in Viewers.
   * @return group memberships between the groups
   */
  public List<GroupMember> nesting() {
    return new List<GroupMember>{
      new GroupMember(GroupId = editorsId, UserOrGroupId = adminsId),
      new GroupMember(GroupId = viewersId, UserOrGroupId = editorsId)
    };
  }

  /**
   * @description Group membership a member of this workspace should have.
   * @param member workspace member
   * @return GroupMember to have, or null when removed or the role is unknown
   */
  public GroupMember membershipFor(Workspace_Member__c member) {
    Id groupId = member.Status__c == 'Active'
      ? idForSuffix(SUFFIX_BY_ROLE.get(member.Role__c))
      : null;
    return groupId == null
      ? null
      : new GroupMember(GroupId = groupId, UserOrGroupId = member.User__c);
  }
}
