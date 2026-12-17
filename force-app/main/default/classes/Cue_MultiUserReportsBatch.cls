global class Cue_MultiUserReportsBatch implements Database.Batchable<SObject>,Database.Stateful {

    global List<List<String>> userRows = new List<List<String>>();
    global List<List<String>> permissionRows = new List<List<String>>();
    global List<List<String>> groupRows = new List<List<String>>();

    global Cue_MultiUserReportsBatch() {
        userRows.add(new List<String>{'First Name','Last Name','Profile','Username','Email','Active'});
        permissionRows.add(new List<String>{'First Name','Last Name','Profile','Username','Email','Active','Permission Set'});
        groupRows.add(new List<String>{'First Name','Last Name','Profile','Username','Email','Active','Public Group'});
    }

    global Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id,FirstName,LastName,Profile.Name,Username,Email,IsActive 
            FROM User ORDER BY Name ASC
        ]);
    }

    global void execute(Database.BatchableContext bc,List<SObject> scope) {
        List<User> users = (List<User>)scope;
        Map<Id,User> usersById = new Map<Id,User>(users);
        Set<Id> userIds = new Map<Id,User>(users).keySet();

        for(User u : users) userRows.add(
            new List<String>{
                u.FirstName,
                u.LastName,
                u.Profile.Name,
                u.Username,
                u.Email,
                String.valueOf(u.IsActive)
            }
        );

        List<PermissionSetAssignment> assignments = [
            SELECT AssigneeId,Assignee.FirstName,Assignee.LastName,Assignee.Profile.Name,Assignee.Username,Assignee.Email,Assignee.IsActive,PermissionSet.Label 
            FROM PermissionSetAssignment 
            WHERE AssigneeId IN :userIds AND PermissionSet.IsOwnedByProfile = false AND PermissionSet.Label LIKE 'Rise IEP %'
            Order By Assignee.Name ASC];

        for(PermissionSetAssignment psa : assignments) permissionRows.add(
            new List<String>{
                psa.Assignee.FirstName,
                psa.Assignee.LastName,
                psa.Assignee.Profile.Name,
               	psa.Assignee.Username,
                psa.Assignee.Email,
                String.valueOf(psa.Assignee.IsActive),
                psa.PermissionSet.Label
           }
        );

        List<GroupMember> memberships = [
            SELECT UserOrGroupId,Group.Name 
            FROM GroupMember
            WHERE UserOrGroupId IN :userIds AND Group.Type = 'Regular' AND Group.Name LIKE 'PG - %'
            Order By UserOrGroup.Name ASC];

        for(GroupMember gm : memberships) {
            User u = usersById.get(gm.UserOrGroupId);
            if(u != null) groupRows.add(
                new List<String>{
                	u.FirstName,
                    u.LastName,
                    u.Profile.Name,
                    u.Username,
                    u.Email,
                    String.valueOf(u.IsActive),
                   gm.Group.Name
              	}
            );
        }
    }

    global void finish(Database.BatchableContext bc) {
        Cue_MultiUserReportsEmail.sendReport(userRows,permissionRows,groupRows);
    }
}