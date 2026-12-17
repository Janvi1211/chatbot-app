public with sharing class SetupConstants {
    public static final String EXTERNAL_CREDENTIAL = 'SF_ToolingAPI_External_OAuth';
    public static final String NAMED_CREDENTIAL    = 'SF_Tooling_API';
    public static final String PRINCIPAL           = 'SF_ToolingAPI_Principal';
    public static final String PERMISSION_SET      = 'MTC_Permission_Set';
    // Apde generate kariye te test class: <ClassName>_MTest (customer na potana _Test ne overwrite na kare)
    public static final String TEST_SUFFIX         = '_MTest';
    // Lazy: class load thata callout NA thay (ConnectApi update pachhi callout error na aave)
    public static String apiVersion {
        get {
            return AITestGeneratorController.getToolingApiVersion();
        }
    }

    public static String ns {
        get {
            if (ns == null) {
                String full = SetupConstants.class.getName();      // 'myns.Constants' or 'Constants'
                ns = full.contains('.') ? full.substringBefore('.') : '';
            }
            return ns;
        }
        private set;
    }

    /** 'myns__SF_Self_API' in subscriber orgs, 'SF_Tooling_API' in dev org */
    public static String qualified(String developerName) {
        return String.isBlank(ns) ? developerName : ns + '__' + developerName;
    }
}