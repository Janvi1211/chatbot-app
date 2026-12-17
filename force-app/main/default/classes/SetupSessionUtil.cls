public with sharing class SetupSessionUtil {
    public static final String NAMED_CREDENTIAL    = SetupConstants.NAMED_CREDENTIAL;
    public static final String EXTERNAL_CREDENTIAL = SetupConstants.EXTERNAL_CREDENTIAL;

    public class SessionApiException extends Exception {}

    private static String cachedSid;

    /** Gets an API-enabled session ID for the current user.
     *  Works only in user-initiated, synchronous code (LWC button → @AuraEnabled).
     *  Doesn't work in Batch, Queueable, Future, Scheduled or triggers. */
    public static String getApiSessionId() {
        if (cachedSid != null){ return cachedSid; }
        if (Test.isRunningTest()){ return 'TEST_SESSION'; }
        String content = Page.SetupSessionHelper.getContent().toString();
        cachedSid = content.substringBetween('START_SID', 'END_SID');
        if (String.isBlank(cachedSid)) {
            throw new SessionApiException('No API session available in this context (async/system context?)');
        }
        return cachedSid;
    }

    // Named Credential (callout:) fakt potani org na My Domain mate; header ma current user nu
    // API session Id (zero-setup, koi stored secret nathi).
    @SuppressWarnings('PMD.ApexSuggestUsingNamedCred')
    public static HttpResponse send(String method, String path, String body) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:' + SetupConstants.qualified(NAMED_CREDENTIAL) + path);
        req.setMethod(method);
        req.setTimeout(120000);
        req.setHeader('Authorization', 'Bearer ' + getApiSessionId());
        req.setHeader('Content-Type', 'application/json');
        if (body != null){ req.setBody(body); }
        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() >= 400) {
            throw new SessionApiException(res.getStatusCode() + ': ' + res.getBody());
        }
        return res;
    }

}