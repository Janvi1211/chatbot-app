/**
 * Zero-setup connection (Test_gen jevu): Tooling / Metadata API callouts current user na
 * API session thi thay chhe (SetupSessionUtil). Named Credential fakt endpoint mate
 * (Remote Site Setting vagar potani org no My Domain).
 *
 *  - ensureUrl: Named Credential nu URL = aa org nu My Domain, "Generate Authorization Header" = false
 *  - ensurePrincipal: Custom External Credential no Named Principal (parameter vagar) subscriber org ma banave
 *
 * Install / upgrade (MTCPostInstall) ane home page load (ensureConnected) par chale chhe. Varamvar call karvu safe chhe.
 */
public with sharing class MTCConnectionService {

    /** Point a packaged Named Credential at THIS org's My Domain. Safe to call repeatedly. */
    public static Boolean ensureUrl(String ncDeveloperName, String ecDeveloperName, Boolean generateAuthHeader) {
        String fullName = SetupConstants.qualified(ncDeveloperName);
        String domain   = URL.getOrgDomainUrl().toExternalForm();
        ConnectApi.NamedCredential current = ConnectApi.NamedCredentials.getNamedCredential(fullName);

        Boolean urlOk = current.calloutUrl != null && current.calloutUrl.equalsIgnoreCase(domain);
        // Header option pan saachu joie (OAuth version thi pachha aavta true rahi gayu hoy)
        Boolean headerOk = current.calloutOptions != null &&
            current.calloutOptions.generateAuthorizationHeader == generateAuthHeader;
        if (urlOk && headerOk){ return false; }

        ConnectApi.NamedCredentialInput nc = new ConnectApi.NamedCredentialInput();
        nc.developerName = ncDeveloperName;
        nc.masterLabel   = current.masterLabel;
        nc.type          = ConnectApi.NamedCredentialType.SecuredEndpoint;
        nc.calloutUrl    = domain;

        ConnectApi.ExternalCredentialInput ec = new ConnectApi.ExternalCredentialInput();
        ec.developerName = SetupConstants.qualified(ecDeveloperName);
        nc.externalCredentials = new List<ConnectApi.ExternalCredentialInput>{ ec };

        ConnectApi.NamedCredentialCalloutOptionsInput opts = new ConnectApi.NamedCredentialCalloutOptionsInput();
        opts.generateAuthorizationHeader = generateAuthHeader;
        opts.allowMergeFieldsInHeader    = false;
        opts.allowMergeFieldsInBody      = false;
        nc.calloutOptions = opts;

        ConnectApi.NamedCredentials.updateNamedCredential(fullName, nc);
        return true;
    }

    /** Custom External Credential principal (parameter vagar). Subscriber org ma install pachhi na hoy to banave. */
    public static Boolean ensurePrincipal() {
        try {
            ConnectApi.NamedCredentials.getCredential(
                SetupConstants.qualified(SetupConstants.EXTERNAL_CREDENTIAL),
                SetupConstants.PRINCIPAL,
                ConnectApi.CredentialPrincipalType.NamedPrincipal);
            return false;
        } catch (Exception notFound) {
            ConnectApi.CredentialInput ci = new ConnectApi.CredentialInput();
            ci.externalCredential = SetupConstants.qualified(SetupConstants.EXTERNAL_CREDENTIAL);
            ci.principalName      = SetupConstants.PRINCIPAL;
            ci.principalType      = ConnectApi.CredentialPrincipalType.NamedPrincipal;
            ci.credentials        = new Map<String, ConnectApi.CredentialValueInput>();
            ConnectApi.NamedCredentials.createCredential(ci);
            return true;
        }
    }

    // ---------- called from the app's home page LWC ----------
    public class State {
        @AuraEnabled public Boolean ready;
        @AuraEnabled public String  authUrl;   // session mode ma hamesha null (Authorize button nathi)
    }

    /**
     * Home page (apexTestClassManager) load par: URL / header / principal sudhare.
     * Koi user action nathi. Error hoy to j LWC banner batave.
     */
    @AuraEnabled
    public static State ensureConnected() {
        try {
            ensureUrl(SetupConstants.NAMED_CREDENTIAL, SetupConstants.EXTERNAL_CREDENTIAL, false);
            ensurePrincipal();
            State s = new State();
            s.ready = true;
            return s;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }
}