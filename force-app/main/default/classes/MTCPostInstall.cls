/**
 * Runs automatically on every install AND upgrade - no screen.
 *  - assigns the permission set to the installing admin
 *  - points the packaged Named Credential at this org's My Domain
 *    ("Generate Authorization Header" = false: Apex current user nu session muke chhe)
 *  - creates the Custom External Credential principal (no parameters)
 * Zero-setup: koi Authorize / login nathi. Install user ne ConnectApi ni permission
 * na male to e j fix home page load par (MTCConnectionService.ensureConnected) pharithi chale chhe.
 */
global without sharing class MTCPostInstall implements InstallHandler {

    global void onInstall(InstallContext ctx) {
        assignPermSet(ctx.installerId());
        fixConnection();
    }

    private static void assignPermSet(Id userId) {
        try {
            if (userId == null){ return; }
            PermissionSet ps = [SELECT Id FROM PermissionSet
                                WHERE Name = :SetupConstants.PERMISSION_SET
                                AND NamespacePrefix = :SetupConstants.ns LIMIT 1];
            if ([SELECT COUNT() FROM PermissionSetAssignment
                 WHERE AssigneeId = :userId AND PermissionSetId = :ps.Id] == 0) {
                insert new PermissionSetAssignment(AssigneeId = userId, PermissionSetId = ps.Id);
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'MTCPostInstall perm set: ' + e.getMessage());
        }
    }

    private static void fixConnection() {
        try {
            MTCConnectionService.ensureUrl(SetupConstants.NAMED_CREDENTIAL, SetupConstants.EXTERNAL_CREDENTIAL, false);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'MTCPostInstall NC: ' + e.getMessage());
        }
        try {
            MTCConnectionService.ensurePrincipal();
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'MTCPostInstall principal: ' + e.getMessage());
        }
    }
}