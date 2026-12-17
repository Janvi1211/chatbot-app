// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class AITestGeneratorController {

    public class ApexClassWrapper {

        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public Decimal apiVersion;
        @AuraEnabled public Integer lineCount;
        @AuraEnabled public String namespacePrefix;
        @AuraEnabled public String sourceType;
        @AuraEnabled public String objectName;
        @AuraEnabled public String body;

        /*
         * The list does NOT send Body (saves heap and payload in large orgs).
         * Load the Body separately with getSourceBody(name) when needed.
         */
        public ApexClassWrapper(ApexClass cls) {
            id = cls.Id;
            name = cls.Name;
            apiVersion = cls.ApiVersion;
            namespacePrefix = cls.NamespacePrefix;
            body = '';
            lineCount = countLines(cls.Body);
            sourceType = 'Class';
        }

        public ApexClassWrapper(ApexTrigger trg) {
            id = trg.Id;
            name = trg.Name;
            apiVersion = trg.ApiVersion;
            namespacePrefix = trg.NamespacePrefix;
            body = '';
            lineCount = countLines(trg.Body);
            sourceType = 'Trigger';
            objectName = trg.TableEnumOrId;
        }
    }

    // countMatches instead of split(): no new list is created (less CPU + heap)
    private static Integer countLines(String body) {
        return String.isEmpty(body) ? 0 : body.countMatches('\n') + 1;
    }

    /*
     * A class is a test class when its DECLARATION carries @IsTest (text before the first '{'),
     * or it uses the old "testMethod" keyword. The name is not used: classes such as "ABTest" or
     * "ContestTest" can be normal classes, and "@IsTest" inside a string literal does not count.
     */
    private static final Pattern TEST_METHOD_KEYWORD = Pattern.compile('(?i)\\bstatic\\s+testmethod\\b|\\btestmethod\\s+static\\b');

    private static Boolean isTestSource(String name, String body) {
        if (String.isBlank(body)) {
            return false;
        }
        String declaration = body.substringBefore('{');
        return declaration.containsIgnoreCase('@istest') || TEST_METHOD_KEYWORD.matcher(body).find();
    }

    @AuraEnabled
    public static Map<String, Object> sfAPIConnection() {
        Map<String, Object> result = new Map<String, Object>();
        try {
            fixNamedCredentialUrl();
            ensurePrincipal();
        } catch (Exception e) {
            result.put('success', false);
            result.put('message', 'Error saving test class: ' + e.getMessage());
        }
        return result;
    }
    public static void fixNamedCredentialUrl() {
        String fullName = SetupConstants.qualified(SetupConstants.NAMED_CREDENTIAL);
        String domain   = URL.getOrgDomainUrl().toExternalForm();
        ConnectApi.NamedCredential current = ConnectApi.NamedCredentials.getNamedCredential(fullName);
        if (current.calloutUrl != null && current.calloutUrl.equalsIgnoreCase(domain)){ return; }

        ConnectApi.NamedCredentialInput nc = new ConnectApi.NamedCredentialInput();
        nc.developerName = SetupConstants.NAMED_CREDENTIAL;
        nc.masterLabel   = current.masterLabel;
        nc.type          = ConnectApi.NamedCredentialType.SecuredEndpoint;
        nc.calloutUrl    = domain;

        ConnectApi.ExternalCredentialInput ec = new ConnectApi.ExternalCredentialInput();
        ec.developerName = SetupConstants.qualified(SetupConstants.EXTERNAL_CREDENTIAL);
        nc.externalCredentials = new List<ConnectApi.ExternalCredentialInput>{ ec };

        ConnectApi.NamedCredentialCalloutOptionsInput opts = new ConnectApi.NamedCredentialCalloutOptionsInput();
        opts.generateAuthorizationHeader = false;   // Apex sets the Bearer header itself
        opts.allowMergeFieldsInHeader    = false;
        opts.allowMergeFieldsInBody      = false;
        nc.calloutOptions = opts;

        ConnectApi.NamedCredentials.updateNamedCredential(fullName, nc);
    }

    /** Custom external credential principal with no parameters. */
    public static void ensurePrincipal() {
        try {
            ConnectApi.NamedCredentials.getCredential(
                SetupConstants.qualified(SetupConstants.EXTERNAL_CREDENTIAL),
                SetupConstants.PRINCIPAL,
                ConnectApi.CredentialPrincipalType.NamedPrincipal);
        } catch (Exception notFound) {
            ConnectApi.CredentialInput ci = new ConnectApi.CredentialInput();
            ci.externalCredential = SetupConstants.qualified(SetupConstants.EXTERNAL_CREDENTIAL);
            ci.principalName      = SetupConstants.PRINCIPAL;
            ci.principalType      = ConnectApi.CredentialPrincipalType.NamedPrincipal;
            ci.credentials        = new Map<String, ConnectApi.CredentialValueInput>();
            ConnectApi.NamedCredentials.createCredential(ci);
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<ApexClassWrapper> getApexClasses() {
        if (!Schema.sObjectType.ApexClass.isAccessible()) {
            throw new AuraHandledException('No access to Apex classes.');
        }

        List<ApexClassWrapper> result = new List<ApexClassWrapper>();

        // SOQL for-loop (chunks of 200): each chunk's Body is released from the heap, so the whole org's
        // bodies are never in memory at once. Namespaced classes are excluded in the query.
        for (List<ApexClass> chunk : [
            SELECT Id, Name, ApiVersion, NamespacePrefix, Body
            FROM ApexClass
            WHERE NamespacePrefix = null
            WITH USER_MODE
            ORDER BY Name
        ]) {
            for (ApexClass cls : chunk) {
                if (!isTestSource(cls.Name, cls.Body)) {
                    result.add(new ApexClassWrapper(cls));
                }
            }
        }
        if (!Schema.sObjectType.ApexTrigger.isAccessible()) {
            throw new AuraHandledException('No access to Apex Trigger classes.');
        }
        for (List<ApexTrigger> chunk : [
            SELECT Id, NamespacePrefix, Name, TableEnumOrId, ApiVersion, Body
            FROM ApexTrigger
            WHERE NamespacePrefix = null
            WITH USER_MODE
            ORDER BY Name
        ]) {
            for (ApexTrigger tri : chunk) {
                if (!isTestSource(tri.Name, tri.Body)) {
                    result.add(new ApexClassWrapper(tri));
                }
            }
        }

        return result;
    }

    // Body of one class / trigger (the list does not include Body)
    @AuraEnabled
    public static String getSourceBody(String name) {
        SObject source = loadSource(name);
        if (source == null) {
            throw new AuraHandledException('Apex class/trigger not found: ' + name);
        }
        return (String) source.get('Body');
    }

    public static Map<String, SObject> loadSources(Set<String> names) {
        Map<String, SObject> result = new Map<String, SObject>();
        if (names == null || names.isEmpty()) {
            return result;
        }
        
        if (!Schema.sObjectType.ApexClass.isAccessible() || !Schema.sObjectType.ApexTrigger.isAccessible()) {
            throw new AuraHandledException('No access to Apex/Trigger classes.');
        }
        for (ApexTrigger trg : [SELECT Id, Name, Body, ApiVersion FROM ApexTrigger WHERE Name IN :names AND NamespacePrefix = null WITH USER_MODE]) {
            result.put(trg.Name, trg);
        }
        for (ApexClass cls : [SELECT Id, Name, Body, ApiVersion FROM ApexClass WHERE Name IN :names WITH USER_MODE]) {
            result.put(cls.Name, cls);   // a class wins if a trigger has the same name
        }
        return result;
    }

    public static SObject loadSource(String name) {
        return loadSources(new Set<String>{ name }).get(name);
    }

    public static String buildTestBody(String sourceName, String sourceBody) {
        if (TestClassBuilder.isTrigger(sourceBody)) {
            return TestClassBuilder.buildTrigger(sourceName, sourceBody, loadHandlerBodies(sourceBody));
        }
        // Source API version: 67+ runs in user mode => the generated test uses a runAs user
        SObject source = loadSource(sourceName);
        TestClassBuilder.sourceApiVersion = source == null ? null : (Decimal) source.get('ApiVersion');

        List<MethodInfo> methods = ApexParser.parseMethods(sourceBody);
        return TestClassBuilder.build(sourceName, sourceBody, methods);
    }

    private static Map<String, String> loadHandlerBodies(String triggerBody) {
        Map<String, String> bodies = new Map<String, String>();
        if (String.isBlank(triggerBody)) {
            return bodies;
        }
        Set<String> candidates = new Set<String>();
        Matcher m = Pattern.compile('\\b([A-Za-z_][A-Za-z0-9_]*)\\s*\\.\\s*[A-Za-z_][A-Za-z0-9_]*\\s*\\(').matcher(triggerBody);
        while (m.find()) {
            candidates.add(m.group(1));
        }
        m = Pattern.compile('(?i)\\bnew\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*\\(').matcher(triggerBody);
        while (m.find()) {
            candidates.add(m.group(1));
        }
        candidates.remove('Trigger');
        if (candidates.isEmpty()) {
            return bodies;
        }
        if (!Schema.sObjectType.ApexClass.isAccessible()) {
            throw new AuraHandledException('No access to Apex classes.');
        }
        for (ApexClass cls : [SELECT Name, Body FROM ApexClass WHERE Name IN :candidates AND NamespacePrefix = null WITH USER_MODE]) {
            if (cls.Body != null && !cls.Body.toLowerCase().contains('@istest')) {
                bodies.put(cls.Name, cls.Body);
            }
        }
        return bodies;
    }

    @AuraEnabled
    public static String generateTestClass(Map<String, Object> classInfo) {
        try {
            if (classInfo == null || classInfo.isEmpty()) {
                throw new AuraHandledException('Please select an Apex class or trigger first.');
            }

            String className = (String) classInfo.get('name');
            String classBody = (String) classInfo.get('body');

            // If the LWC does not send the body, load it on the server
            if (String.isNotBlank(className) && String.isBlank(classBody)) {
                SObject source = loadSource(className);
                classBody = source == null ? null : (String) source.get('Body');
            }

            if (String.isBlank(className) || String.isBlank(classBody)) {
                throw new AuraHandledException('Class name or body is empty.');
            }
            return buildTestBody(className, classBody);
            // List<MethodInfo> methods = ApexParser.parseMethods(classBody);

            // return TestClassBuilder.build(className, classBody, methods);

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR,
                e.getTypeName() + ': ' + e.getMessage() + '\n' + e.getStackTraceString()
            );
            throw new AuraHandledException(e.getMessage());
        }
    }

    /*
     * API version of the generated test class:
     * same version as the source class (66 / 67 / 68 ...), but at least 57.0
     * (AccessLevel.SYSTEM_MODE and WITH SYSTEM_MODE work from 57.0).
     */
    public static final Decimal MIN_TEST_API_VERSION = 57.0;
    public static final Decimal DEFAULT_TEST_API_VERSION = 66.0;

    public static Decimal resolveTestApiVersion(String sourceName) {
        Decimal version = DEFAULT_TEST_API_VERSION;

        if (String.isNotBlank(sourceName)) {
            SObject source = loadSource(sourceName);
            if (source != null && source.get('ApiVersion') != null) {
                version = (Decimal) source.get('ApiVersion');
            }
        }

        return version < MIN_TEST_API_VERSION ? MIN_TEST_API_VERSION : version;
    }

    // sourceName: the class/trigger this test is for (used for the API version)
    @AuraEnabled
    public static Map<String, Object> saveGeneratedTestClass(String className, String classBody, String sourceName){
        Map<String, Object> result = new Map<String, Object>();
        try{
            if(String.isBlank(className)){
                result.put('success', false);
                result.put('executionStatus', 'Error');
                result.put('testClassName', className);
                result.put('classId', null);
                result.put('message', 'Test class name is required.');
                return result;
            }
            if(String.isBlank(classBody)){
                result.put('success', false);
                result.put('executionStatus', 'Error');
                result.put('testClassName', className);
                result.put('classId', null);
                result.put('message', 'Test class code is required.');
                return result;
            }

            className = className.trim();
            if(className.endsWith('.cls')){
                className = className.substring(0,className.length() - 4);
            }
            Decimal apiVersion = resolveTestApiVersion(sourceName);
            if (!Schema.sObjectType.ApexClass.isAccessible()) {
                throw new AuraHandledException('No access to Apex classes.');
            }
            List<ApexClass> existingClasses = [SELECT Id,Name FROM ApexClass WHERE Name = :className WITH USER_MODE LIMIT 1];
            if(existingClasses.isEmpty()){
                /*
                 * New class: first create a small stub (always compiles),
                 * then put the real code through the same MetadataContainer path as an update.
                 * A direct POST /sobjects/ApexClass failed to compile User / Profile fields,
                 * while the update (MetadataContainer) path works correctly.
                 */
                String stubBody = '@IsTest\nprivate class ' + className + ' {\n}';
                Map<String, Object> stubResult = createApexClass(className, stubBody, apiVersion);

                if (stubResult.get('success') != true) {
                    return stubResult;
                }

                Id newClassId = (Id) String.valueOf(stubResult.get('classId'));
                result = updateApexClass(newClassId, className, classBody, apiVersion);
            }else {
                result = updateApexClass(existingClasses[0].Id, className, classBody, apiVersion);
            }
        }catch(Exception ex){
            result.put('success', false);
            result.put('executionStatus', 'Error');
            result.put('testClassName', className);
            result.put('classId', null);
            result.put('message', 'Error saving test class: ' + ex.getMessage());
        }
        
        return result;
    }

    public static Map<String,Object> createApexClass(String className,String classBody, Decimal apiVersion){
        Map<String, Object> result = new Map<String, Object>();

        try {
            Map<String,Object> body = new Map<String,Object>();
            body.put('Name',className);
            body.put('Body',classBody);
            body.put('ApiVersion', apiVersion == null ? DEFAULT_TEST_API_VERSION : apiVersion);

            HttpResponse response = sendToolingRequest('/sobjects/ApexClass', 'POST', JSON.serialize(body) );
            if(response.getStatusCode() >= 200 && response.getStatusCode() < 300){
                Map<String, Object> responseData = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
                result.put('success', true);
                result.put('pending', false);
                result.put('executionStatus', 'Generated');
                result.put('testClassName', className);
                result.put('classId', responseData.get('id'));
                result.put('message', 'Test class created successfully.');
            } else {
                result.put('success', false);
                result.put('pending', false);
                result.put('executionStatus', response.getStatus());
                result.put('testClassName', className);
                result.put('classId', null);
                result.put('message', 'HTTP ' + response.getStatusCode() + ': ' + response.getBody());
            }
        } catch (Exception ex) {
            result.put('success', false);
            result.put('pending', false);
            result.put('executionStatus', 'Error');
            result.put('testClassName', className);
            result.put('classId', null);
            result.put('message', ex.getMessage());
        }

        return result;
    }

    // When apiVersion != null, also align an existing test class's version with the source
    public static Map<String, Object> updateApexClass(Id classId,String className,String classBody, Decimal apiVersion){
        Map<String, Object> result = new Map<String, Object>();
        try{
            String containerId = null;
            String memberId = null;
            Map<String,Object> containerBody = new Map<String,Object>();
            containerBody.put('Name','AITestGenerator_' + String.valueOf(DateTime.now().getTime()));

            HttpResponse containerResponse = sendToolingRequest( '/sobjects/MetadataContainer', 'POST', JSON.serialize(containerBody) );
            if(containerResponse.getStatusCode() < 200 || containerResponse.getStatusCode() >= 300){
                result.put('success', false);
                result.put('executionStatus', containerResponse.getStatus());
                result.put('testClassName', className);
                result.put('classId', classId);
                result.put('message', 'Unable to create MetadataContainer: HTTP ' + containerResponse.getStatusCode() + ' ' + containerResponse.getStatus() + '. Response: ' + containerResponse.getBody() );
                return result;
            }

            Map<String,Object> containerData = (Map<String,Object>)JSON.deserializeUntyped(containerResponse.getBody());
            containerId = String.valueOf(containerData.get('id'));

            Map<String,Object> memberBody = new Map<String,Object>();
            memberBody.put('MetadataContainerId',containerId);
            memberBody.put('ContentEntityId',String.valueOf(classId));
            memberBody.put('Body',classBody);

            if (apiVersion != null) {
                memberBody.put('Metadata', new Map<String, Object>{
                    'apiVersion' => apiVersion,
                    'status' => 'Active'
                });
            }

            HttpResponse memberResponse = sendToolingRequest( '/sobjects/ApexClassMember', 'POST', JSON.serialize(memberBody) );
            if(memberResponse.getStatusCode() < 200 || memberResponse.getStatusCode() >= 300){
                result.put('success', false);
                result.put('executionStatus', memberResponse.getStatus());
                result.put('testClassName', className);
                result.put('classId', classId);
                result.put('message', 'Unable to create ApexClassMember: HTTP ' + memberResponse.getStatusCode() + ' ' + memberResponse.getStatus() + '. Response: ' + memberResponse.getBody() );
                return result;
            }
            Map<String,Object> memberData = (Map<String,Object>)JSON.deserializeUntyped(memberResponse.getBody());
            memberId = String.valueOf(memberData.get('id'));

            Map<String,Object> asyncBody = new Map<String,Object>();
            asyncBody.put('MetadataContainerId',containerId);

            HttpResponse asyncResponse = sendToolingRequest('/sobjects/ContainerAsyncRequest', 'POST', JSON.serialize(asyncBody) );
            if(asyncResponse.getStatusCode() < 200 || asyncResponse.getStatusCode() >= 300){
                result.put('success', false);
                result.put('executionStatus', asyncResponse.getStatus());
                result.put('testClassName', className);
                result.put('classId', classId);
                result.put('message', 'Unable to compile test class: HTTP ' + asyncResponse.getStatusCode() + ' ' + asyncResponse.getStatus() + '. Response: ' + asyncResponse.getBody());
                return result;
            }

            Map<String,Object> asyncData = (Map<String,Object>)JSON.deserializeUntyped(asyncResponse.getBody());
            String asyncId = String.valueOf(asyncData.get('id'));
            String compileResult = waitForCompilation(asyncId);
            if(compileResult.startsWith('PENDING')){
                // Compile still running: the LWC will poll
                result.put('success', true);
                result.put('pending', true);
                result.put('asyncId', asyncId);
                result.put('executionStatus', 'Compiling');
                result.put('testClassName', className);
                result.put('classId', classId);
                result.put('message', 'Compiling...');
                return result;
            }
            if(compileResult != 'SUCCESS'){
                result.put('success', false);
                result.put('executionStatus', 'Error');
                result.put('testClassName', className);
                result.put('classId', classId);
                result.put('message', compileResult);
                return result;
            }
            result.put('success', true);
            result.put('pending', false);
            result.put('executionStatus', 'Updated');
            result.put('testClassName', className);
            result.put('classId', classId);
            result.put('message', 'Test class updated successfully.');
        }catch(Exception ex){
            result.put('success', false);
            result.put('executionStatus', 'Error');
            result.put('testClassName', className);
            result.put('classId', classId);
            result.put('message', 'Error updating test class: ' + ex.getMessage());
        }
        return result;
    }

    // DeployDetails.componentFailures -> "Line 125, Col 15: Variable does not exist: x"
    private static String formatDeployFailures(Object deployDetails) {

        if (!(deployDetails instanceof Map<String, Object>)) {
            return '';
        }

        Map<String, Object> details = (Map<String, Object>) deployDetails;
        Object failuresRaw = details.get('componentFailures');

        if (!(failuresRaw instanceof List<Object>)) {
            return '';
        }

        List<Object> failures = (List<Object>) failuresRaw;
        List<String> lines = new List<String>();
        Set<String> seen = new Set<String>();

        for (Object item : failures) {

            Map<String, Object> f = (Map<String, Object>) item;

            String text =
                'Line ' + f.get('lineNumber') +
                ', Col ' + f.get('columnNumber') +
                ': ' + f.get('problem');

            if (seen.add(text)) {
                lines.add(text);
            }
        }

        return String.join(lines, '\n');
    }

    public static String waitForCompilation(String asyncId) {
        if (String.isBlank(asyncId)) {
            return 'ERROR: Compilation request ID is missing.';
        }

        try {
            HttpResponse response = sendToolingRequest(
                '/sobjects/ContainerAsyncRequest/' + EncodingUtil.urlEncode(asyncId, 'UTF-8'),
                'GET',
                null
            );

            if (response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
                return 'ERROR: Unable to check compilation status. HTTP ' +
                    response.getStatusCode() + ': ' + response.getBody();
            }

            Map<String, Object> data =
                (Map<String, Object>) JSON.deserializeUntyped(response.getBody());

            String state = data.get('State') == null ? '' : String.valueOf(data.get('State'));

            if (state == 'Queued' || state == 'InProgress' || state == '') {
                return 'PENDING: Compilation state is ' + state;
            }

            String deployErrors = formatDeployFailures(data.get('DeployDetails'));
            String compilerErrors = formatCompilerErrors(data.get('CompilerErrors'));
            String errorMsg = data.get('ErrorMsg') == null ? '' : String.valueOf(data.get('ErrorMsg'));

            if (state == 'Completed' &&
                String.isBlank(deployErrors) &&
                String.isBlank(compilerErrors) &&
                String.isBlank(errorMsg)) {
                return 'SUCCESS';
            }

            List<String> parts = new List<String>();

            if (String.isNotBlank(deployErrors)) {
                parts.add(deployErrors);
            }
            if (String.isNotBlank(compilerErrors)) {
                parts.add(compilerErrors);
            }
            if (String.isNotBlank(errorMsg) && errorMsg != 'null') {
                parts.add(errorMsg);
            }
            if (parts.isEmpty()) {
                parts.add('Compilation ' + state + '. No error details returned.');
            }

            return 'ERROR:\n' + String.join(parts, '\n');

        } catch (Exception e) {
            return 'ERROR: Unable to check compilation status: ' + e.getMessage();
        }
    }

    @AuraEnabled
    public static Map<String, Object> checkCompilationStatus(String asyncId) {
        Map<String, Object> result = new Map<String, Object>();

        try {
            if (String.isBlank(asyncId)) {
                result.put('success', false);
                result.put('pending', false);
                result.put('message', 'Compilation request ID is missing.');
                return result;
            }

            HttpResponse response = sendToolingRequest('/sobjects/ContainerAsyncRequest/' + asyncId, 'GET', null);

            if (response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
                result.put('success', false);
                result.put('pending', false);
                result.put('message', 'Unable to check compilation status: ' + response.getBody());
                return result;
            }

            Map<String, Object> responseData = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());

            String state = String.valueOf(responseData.get('State'));
            String errorMessage = responseData.get('ErrorMsg') == null ? '' : String.valueOf(responseData.get('ErrorMsg'));
            Object compilerErrors = responseData.get('CompilerErrors');
            String compilerErrorText = compilerErrors == null ? '' : String.valueOf(compilerErrors);
            Boolean hasCompilerErrors = !String.isBlank(compilerErrorText) && compilerErrorText != 'null' && compilerErrorText != '[]';

            if (state == 'Queued' || state == 'Processing') {
                result.put('success', true);
                result.put('pending', true);
                result.put('executionStatus', 'Compiling');
                result.put('message', 'Compiling...');
            } else if (state == 'Completed' && !hasCompilerErrors && String.isBlank(errorMessage)) {
                result.put('success', true);
                result.put('pending', false);
                result.put('executionStatus', 'Success');
                result.put('message', 'Compilation completed successfully.');
            } else {
                result.put('success', false);
                result.put('pending', false);
                result.put('executionStatus', 'Error');

                String actualError = !String.isBlank(errorMessage) ? errorMessage : !String.isBlank(compilerErrorText) ? compilerErrorText : 'Compilation failed. State: ' + state;
                result.put('message', actualError);
            }
        } catch (Exception ex) {
            result.put('success', false);
            result.put('pending', false);
            result.put('executionStatus', 'Error');
            result.put('message', ex.getMessage());
        }

        return result;
    }
    // CompilerErrors: JSON array (string or already-parsed list) -> "Class (line X, col Y): problem" lines
    private static String formatCompilerErrors(Object raw) {

        if (raw == null) {
            return '';
        }

        List<Object> items = null;

        if (raw instanceof List<Object>) {
            items = (List<Object>) raw;
        } else {
            String text = String.valueOf(raw);

            if (String.isBlank(text) || text == 'null') {
                return '';
            }

            try {
                items = (List<Object>) JSON.deserializeUntyped(text);
            } catch (Exception e) {
                return text;
            }
        }

        List<String> lines = new List<String>();

        for (Object item : items) {

            if (!(item instanceof Map<String, Object>)) {
                lines.add(String.valueOf(item));
                continue;
            }

            Map<String, Object> err = (Map<String, Object>) item;

            String location = '';

            if (err.get('line') != null) {
                location = ' (line ' + err.get('line') +
                    (err.get('column') != null ? ', col ' + err.get('column') : '') + ')';
            }

            lines.add(
                (err.get('name') == null ? '' : String.valueOf(err.get('name'))) +
                location + ': ' + err.get('problem')
            );
        }

        return String.join(lines, '\n');
    }

    /**
     * Generate a test class for every selected Apex class.
     * Create it if missing; update it if it already exists.
     */
    public static String cachedToolingVersion;
    public static String getToolingApiVersion() {

        if (String.isNotBlank(cachedToolingVersion)) {
            return cachedToolingVersion;
        }

        String version = 'v66.0';
        //Salesforce_Tooling_API
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:SF_Tooling_API/services/data/');
        // req.setEndpoint(URL.getOrgDomainUrl().toExternalForm() + '/services/data/');
        req.setMethod('GET');

        HttpResponse res;
        try {
            res = new Http().send(req);
        } catch (CalloutException e) {
            // Callout failed (e.g. Named Credential not set up yet): default version, not cached
            return version;
        }

        if (res.getStatusCode() == 200) {

            List<Object> versions = (List<Object>) JSON.deserializeUntyped(res.getBody());
            Decimal latestVersion = 0;

            for (Object item : versions) {
                Map<String, Object> info = (Map<String, Object>) item;
                Decimal no = Decimal.valueOf(String.valueOf(info.get('version')));

                if (no > latestVersion) {
                    latestVersion = no;
                }
            }

            if (latestVersion > 0) {
                version = 'v' + String.valueOf(latestVersion);
            }
        }

        cachedToolingVersion = version;
        return version;
    }

    @AuraEnabled
    public static List<Map<String, Object>> generateOrUpdateTestClasses(List<String> classNames) {
        List<Map<String, Object>> results = new List<Map<String, Object>>();

        if (classNames == null || classNames.isEmpty()) {
            return results;
        }

        System.debug('classNames--->'+ classNames);
        Set<String> requestedNames = new Set<String>();
        requestedNames.addAll(classNames);
        requestedNames.remove(null);

        // Map<String, ApexClass> sourceByName = new Map<String, ApexClass>();

        // for (ApexClass source : [ SELECT Id, Name, Body, ApiVersion FROM ApexClass WHERE Name IN :requestedNames ]) {
        //     System.debug('source--->'+ source);
        //     sourceByName.put(source.Name, source);
        // }

        Map<String, SObject> sourceByName = loadSources(requestedNames);

        for (String className : requestedNames) {
            Map<String, Object> outcome = new Map<String, Object>{
                'className' => className,
                'success' => false,
                'executionStatus' => 'Error',
                'errorMessage' => ''
            };

            try {
                // ApexClass source = sourceByName.get(className);

                // if (source == null) throw new AuraHandledException('Apex class not found: ' + className);
                // if (String.isBlank(source.Body)) throw new AuraHandledException('Apex source body is empty: ' + className);

                // // Use your existing parser and test-class generator.
                // List<MethodInfo> methods = ApexParser.parseMethods(source.Body);
                
                //String generatedBody = TestClassBuilder.build(source.Name, source.Body, methods);
                SObject source = sourceByName.get(className);

                if (source == null){ throw new AuraHandledException('Apex class/trigger not found: ' + className); }

                String sourceBody = (String) source.get('Body');
                if (String.isBlank(sourceBody)){ throw new AuraHandledException('Apex source body is empty: ' + className); }

                String generatedBody = buildTestBody((String) source.get('Name'), sourceBody);

                if (String.isBlank(generatedBody)) {
                    throw new AuraHandledException('TestClassBuilder returned empty code for ' + className);
                }

                String testClassName = resolveTestClassName(className);
                System.debug('testClassName--->'+ testClassName);
                // Create or update using the existing Named Credential.
                Map<String, Object> saveResult = saveGeneratedTestClass(testClassName, generatedBody, className);

                Boolean saved = (Boolean) saveResult.get('success');

                if (saved != true) {
                    throw new AuraHandledException(
                        String.valueOf(saveResult.get('message'))
                    );
                }

                outcome.put('success', true);
                outcome.put('executionStatus', 'Generated');
                outcome.put('testClassName', testClassName);
                outcome.put('pending', saveResult.get('pending') == true);
                outcome.put('asyncId', saveResult.get('asyncId'));
                outcome.put('message', String.valueOf(saveResult.get('message')));
            
            } catch (Exception e) {
                outcome.put('success', false);
                outcome.put('executionStatus', 'Error');
                outcome.put('errorMessage', e.getMessage());
            }

            results.add(outcome);
        }

        return results;
    }

    /*
     * Asynchronous generation for large classes (used when the synchronous call hits the CPU / heap limit).
     * Step 1: startAsyncGeneration enqueues MTCGenerateJob and returns the job Id.
     * Step 2: the LWC polls checkAsyncGeneration until the job is done. When saveResult is true the generated
     *         body is saved as <Source>_MTest here (synchronous call: Tooling API session available);
     *         otherwise the body is returned (AI Test Generator page preview).
     */
    @AuraEnabled
    public static Id startAsyncGeneration(String className) {
        if (String.isBlank(className)) {
            throw new AuraHandledException('Class name is required.');
        }
        return System.enqueueJob(new MTCGenerateJob(className));
    }

    @AuraEnabled
    public static Map<String, Object> checkAsyncGeneration(Id jobId, String className, Boolean saveResult) {
        Map<String, Object> outcome = new Map<String, Object>{
            'className' => className,
            'success' => false,
            'done' => false,
            'executionStatus' => 'Generating',
            'errorMessage' => ''
        };

        List<AsyncApexJob> jobs = [
            SELECT Id, Status, ExtendedStatus
            FROM AsyncApexJob
            WHERE Id = :jobId
            WITH SYSTEM_MODE
            LIMIT 1
        ];

        if (jobs.isEmpty()) {
            outcome.put('done', true);
            outcome.put('executionStatus', 'Error');
            outcome.put('errorMessage', 'Generation job not found.');
            return outcome;
        }

        AsyncApexJob job = jobs[0];

        if (job.Status == 'Queued' || job.Status == 'Preparing' || job.Status == 'Processing' || job.Status == 'Holding') {
            return outcome;
        }

        outcome.put('done', true);

        if (job.Status != 'Completed') {
            outcome.put('executionStatus', 'Error');
            outcome.put('errorMessage', String.isBlank(job.ExtendedStatus) ? 'Generation job ' + job.Status : job.ExtendedStatus);
            return outcome;
        }

        String fileTitle = MTCGenerateJob.TITLE_PREFIX + String.valueOf(jobId);
        List<ContentVersion> versions = [
            SELECT Id, ContentDocumentId, VersionData
            FROM ContentVersion
            WHERE Title = :fileTitle AND IsLatest = true
            WITH SYSTEM_MODE
            LIMIT 1
        ];

        if (versions.isEmpty()) {
            outcome.put('executionStatus', 'Error');
            outcome.put('errorMessage', 'Generated test class was not found.');
            return outcome;
        }

        String generatedBody = versions[0].VersionData.toString();

        // Temporary file is no longer needed
        Database.delete(new ContentDocument(Id = versions[0].ContentDocumentId), AccessLevel.SYSTEM_MODE);

        if (saveResult != true) {
            outcome.put('success', true);
            outcome.put('executionStatus', 'Generated');
            outcome.put('body', generatedBody);
            return outcome;
        }

        String testClassName = resolveTestClassName(className);
        Map<String, Object> saveResultMap = saveGeneratedTestClass(testClassName, generatedBody, className);

        if (saveResultMap.get('success') != true) {
            outcome.put('executionStatus', 'Error');
            outcome.put('errorMessage', String.valueOf(saveResultMap.get('message')));
            return outcome;
        }

        outcome.put('success', true);
        outcome.put('executionStatus', 'Generated');
        outcome.put('testClassName', testClassName);
        outcome.put('pending', saveResultMap.get('pending') == true);
        outcome.put('asyncId', saveResultMap.get('asyncId'));
        outcome.put('message', String.valueOf(saveResultMap.get('message')));
        return outcome;
    }

    @AuraEnabled
    public static Map<String, Object> checkCompilation(String asyncId){

        String status = waitForCompilation(asyncId);

        return new Map<String, Object>{
            'done' => !status.startsWith('PENDING'),
            'success' => status == 'SUCCESS',
            'message' => status
        };
    }

    /**
     * Queue the test class associated with each selected source class.
     *
     * Returns queue item IDs. Final pass/fail status must be retrieved
     * after the asynchronous test run finishes.
     */
    @AuraEnabled
    public static List<Map<String, Object>> runSelectedTests(List<String> classNames) {
        List<Map<String, Object>> results = new List<Map<String, Object>>();

        if (classNames == null || classNames.isEmpty()) {
            return results;
        }

        Set<String> requestedNames = new Set<String>();
        requestedNames.addAll(classNames);
        requestedNames.remove(null);

        // Run only our generated test class (<ClassName>_MTest)
        Set<String> candidateNames = new Set<String>();

        for (String className : requestedNames) {
            candidateNames.add(ourTestName(className));
        }

        Map<String, ApexClass> testByName = new Map<String, ApexClass>();
        if (!Schema.sObjectType.ApexClass.isAccessible()) {
            throw new AuraHandledException('No access to Apex classes.');
        }
        for (ApexClass testClass : [SELECT Id, Name FROM ApexClass WHERE Name IN :candidateNames WITH USER_MODE]) {
            testByName.put(testClass.Name, testClass);
        }

        // Queue all test classes in ONE callout (100-callout limit + speed); returns per-class queue item Ids
        Map<Id, Id> queueItemByTestId = queueAllTests(testByName.values());

        for (String className : requestedNames) {
            Map<String, Object> outcome = new Map<String, Object>{
                'className' => className,
                'success' => false,
                'executionStatus' => 'Error',
                'errorMessage' => ''
            };

            try {
                ApexClass testClass;

                if (testByName.containsKey(ourTestName(className))) {
                    testClass = testByName.get(ourTestName(className));
                }

                if (testClass == null) {
                    String message = 'Test class not created for ' + className + '. Please generate the test class first.';

                    outcome.put('success', false);
                    outcome.put('executionStatus', 'Not Created');
                    outcome.put('errorMessage', message);

                    results.add(outcome);
                    continue;
                }

                // Queued in the single run: its ApexTestQueueItem Id (the LWC polls this)
                if (queueItemByTestId.containsKey(testClass.Id)) {
                    outcome.put('success', true);
                    outcome.put('executionStatus', 'Success');
                    outcome.put('testClassName', testClass.Name);
                    outcome.put('testRunId', String.valueOf(queueItemByTestId.get(testClass.Id)));
                    outcome.put('message', 'Test queued successfully. Refresh results after completion.');
                    results.add(outcome);
                    continue;
                }

                // Fallback: queue this class on its own
                Map<String, Object> req = new Map<String, Object>{
                    'ApexClassId' => testClass.Id
                };

                HttpResponse res = sendToolingRequest('/sobjects/ApexTestQueueItem', 'POST', JSON.serialize(req));
                if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
                    throw new CalloutException(
                        'Unable to queue test for ' + className +
                        '. HTTP ' + res.getStatusCode() +
                        ': ' + res.getBody()
                    );
                }

                Map<String, Object> responseBody = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                outcome.put('success', true);
                outcome.put('executionStatus', 'Success');
                outcome.put('testClassName', testClass.Name);
                outcome.put('testRunId',  String.valueOf(responseBody.get('id')));
                outcome.put('message', 'Test queued successfully. Refresh results after completion.');
            } catch (Exception e) {
                String errorDetail = e.getMessage();

                if (String.isBlank(errorDetail)) {
                    errorDetail = 'Unknown error while running test for ' + className;
                }

                outcome.put('success', false);
                outcome.put('executionStatus', 'Error');
                outcome.put('errorMessage', errorDetail);
            }

            results.add(outcome);
        }

        return results;
    }

    /*
     * Tooling API runTestsAsynchronous: all test classes in a single AsyncApexJob.
     * Returns test class Id -> ApexTestQueueItem Id. On failure an empty map (then per-class fallback).
     */
    private static Map<Id, Id> queueAllTests(List<ApexClass> testClasses) {
        Map<Id, Id> result = new Map<Id, Id>();

        if (testClasses == null || testClasses.isEmpty()) {
            return result;
        }

        try {
            List<String> ids = new List<String>();
            for (ApexClass testClass : testClasses) {
                ids.add(String.valueOf(testClass.Id));
            }

            HttpResponse res = sendToolingRequest(
                '/runTestsAsynchronous/', 'POST',
                JSON.serialize(new Map<String, Object>{ 'classids' => String.join(ids, ',') })
            );

            if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
                System.debug(LoggingLevel.ERROR, 'runTestsAsynchronous failed: ' + res.getBody());
                return result;
            }

            // Response: "707..." (AsyncApexJob Id, JSON string)
            Id jobId = (Id) String.valueOf(JSON.deserializeUntyped(res.getBody()));

            for (ApexTestQueueItem q : [
                SELECT Id, ApexClassId
                FROM ApexTestQueueItem
                WHERE ParentJobId = :jobId
                WITH USER_MODE
            ]) {
                result.put(q.ApexClassId, q.Id);
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'queueAllTests failed: ' + e.getMessage());
        }

        return result;
    }

    /*
     * Test class naming:
     *   - Generate / Update / Run: only our <ClassName>_MTest (SetupConstants.TEST_SUFFIX)
     *   - Exists / Covered By / Coverage / Preview: _MTest, _Test, Test (in priority order)
     *     so the customer's own existing test is recognised but never overwritten.
     */
    public static String ourTestName(String sourceName) {
        return sourceName + SetupConstants.TEST_SUFFIX;
    }

    public static List<String> testNameCandidates(String sourceName) {
        return new List<String>{
            sourceName + SetupConstants.TEST_SUFFIX,   // ours: _MTest
            sourceName + '_Test',                      // customer's existing test
            sourceName + 'Test'
        };
    }

    // Is testName a test of this source? (case-insensitive)
    public static Boolean isTestNameFor(String testName, String sourceName) {
        if (String.isBlank(testName) || String.isBlank(sourceName)) {
            return false;
        }
        for (String candidate : testNameCandidates(sourceName)) {
            if (candidate.equalsIgnoreCase(testName)) {
                return true;
            }
        }
        return false;
    }

    private static Boolean hasAnyTestClass(Map<String, ApexClass> classByName, String sourceName) {
        for (String candidate : testNameCandidates(sourceName)) {
            if (classByName.containsKey(candidate)) {
                return true;
            }
        }
        return false;
    }

    // Generate / Update always target our _MTest (the customer's _Test is never overwritten)
    public static String resolveTestClassName(String sourceName) {
        return ourTestName(sourceName);
    }

    @AuraEnabled
    public static Map<String, Object> getClassCoverage(List<String> classNames) {
        Map<String, Object> results = new Map<String, Object>();

        if (classNames == null || classNames.isEmpty()) {
            return results;
        }

        Set<String> requestedNames = new Set<String>();
        requestedNames.addAll(classNames);
        requestedNames.remove(null);

        if (requestedNames.isEmpty()) {
            return results;
        }

        // Step 1: Prepare test class candidate names (_MTest, _Test, Test).
        Set<String> candidateNames = new Set<String>();

        for (String className : requestedNames) {
            candidateNames.addAll(testNameCandidates(className));
        }

        // Step 2: Fetch source and conventional test classes.
        Set<String> allNames = new Set<String>();
        allNames.addAll(requestedNames);
        allNames.addAll(candidateNames);

        Map<String, ApexClass> classByName = new Map<String, ApexClass>();

        if (!Schema.sObjectType.ApexClass.isAccessible() || !Schema.sObjectType.ApexTrigger.isAccessible()) {
            throw new AuraHandledException('No access to Apex/Trigger classes.');
        }
        for (ApexClass cls : [SELECT Id, Name, ApiVersion FROM ApexClass WHERE Name IN :allNames WITH USER_MODE]) {
            classByName.put(cls.Name, cls);
        }
        Map<String, Id> triggerIdByName = new Map<String, Id>();
        for (ApexTrigger trg : [SELECT Id, Name FROM ApexTrigger WHERE Name IN :requestedNames AND NamespacePrefix = null WITH USER_MODE]) {
            triggerIdByName.put(trg.Name, trg.Id);
        }

        // Step 3: Initialize result for every requested source class.
        Map<Id, String> sourceNameById = new Map<Id, String>();

        for (String className : requestedNames) {
            ApexClass sourceClass = classByName.get(className);

            Boolean hasTestClass = hasAnyTestClass(classByName, className);

            Map<String, Object> info = new Map<String, Object>{
                'className' => className,
                'hasTestClass' => hasTestClass,
                'coverage' => 0,
                'coveredLines' => 0,
                'uncoveredLines' => 0,
                'totalLines' => 0,
                'errorMessage' => ''
            };

            if (sourceClass != null) {
                sourceNameById.put(sourceClass.Id, className);
            } else if (triggerIdByName.containsKey(className)) {
                sourceNameById.put(triggerIdByName.get(className), className);
            } else {
                info.put('errorMessage', 'Apex class/trigger not found.');
            }

            results.put(className, info);
        }

        // Last run Pass / Fail (still shown in the Execution column after a refresh)
        applyLastRunStatus(results, classByName, requestedNames);

        if (sourceNameById.isEmpty()) {
            return results;
        }

        // Step 3b: show coverage only when some (existing) test class covers the class
        Set<Id> idsWithTests = new Set<Id>();
        Map<String, Id> idByName = new Map<String, Id>();
        List<String> needCoveringCheck = new List<String>();

        for (Id classId : sourceNameById.keySet()) {

            String name = sourceNameById.get(classId);
            idByName.put(name, classId);

            Boolean hasConventionTest = hasAnyTestClass(classByName, name);

            if (hasConventionTest) {
                idsWithTests.add(classId);
            } else {
                needCoveringCheck.add(name);
            }
        }

        // No naming-convention match: check whether a differently named test class covers it
        if (!needCoveringCheck.isEmpty()) {

            Map<String, Object> covering = getCoveringTestClassess(needCoveringCheck);

            for (String name : needCoveringCheck) {

                Object testNames = covering.get(name);

                if (testNames != null && String.isNotBlank(String.valueOf(testNames))) {
                    idsWithTests.add(idByName.get(name));
                }
            }
        }

        // No test class: coverage stays 0 (even if an old aggregate row remains)
        if (idsWithTests.isEmpty()) {
            return results;
        }

        // Step 4: Query actual coverage through Tooling API.
        List<String> classIdLiterals = new List<String>();

        for (Id classId : idsWithTests) {
            classIdLiterals.add('\'' + String.escapeSingleQuotes(
                String.valueOf(classId)
            ) + '\'');
        }

        String toolingQuery =
            'SELECT ApexClassOrTriggerId, NumLinesCovered, NumLinesUncovered FROM ApexCodeCoverageAggregate ' +
            'WHERE ApexClassOrTriggerId IN (' + String.join(classIdLiterals, ',') + ')';

        String endpoint = '/query/?q=' + EncodingUtil.urlEncode(toolingQuery, 'UTF-8');

        try {
            HttpResponse res = sendToolingRequest(endpoint, 'GET', null);
            if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
                String errorMessage = 'Coverage API failed. HTTP ' + res.getStatusCode() + ': ' + res.getBody();

                for (String className : requestedNames) {
                    Map<String, Object> info = (Map<String, Object>) results.get(className);
                    info.put('errorMessage', errorMessage);
                }
                return results;
            }

            Map<String, Object> responseData = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());

            List<Object> records = (List<Object>) responseData.get('records');

            if (records == null) {
                return results;
            }

            for (Object recordObject : records) {
                Map<String, Object> record = (Map<String, Object>) recordObject;

                Id classId = (Id) String.valueOf(record.get('ApexClassOrTriggerId'));
                String className = sourceNameById.get(classId);
                if (className == null) {
                    continue;
                }

                Integer covered = record.get('NumLinesCovered') == null ? 0 : Integer.valueOf(String.valueOf(record.get('NumLinesCovered')));
                Integer uncovered = record.get('NumLinesUncovered') == null ? 0 : Integer.valueOf(String.valueOf(record.get('NumLinesUncovered')));
                Integer total = covered + uncovered;

                // Zero executable lines means coverage is unavailable.
                Integer percentage = total > 0 ? Integer.valueOf( String.valueOf( Math.round((Decimal.valueOf(covered) * 100) / total) ) ) : 0;

                Map<String, Object> info = (Map<String, Object>) results.get(className);

                info.put('coveredLines', covered);
                info.put('uncoveredLines', uncovered);
                info.put('totalLines', total);
                info.put('coverage', percentage);
            }

            applyNameMatchedCoverage(results, sourceNameById, idsWithTests);
        } catch (Exception e) {
            for (String className : requestedNames) {
                Map<String, Object> info = (Map<String, Object>) results.get(className);
                info.put('errorMessage', e.getMessage());
            }
        }

        return results;
    }

    // Coverage % from lines covered by name-matched test classes (instead of the aggregate)
    private static void applyNameMatchedCoverage(Map<String, Object> results, Map<Id, String> sourceNameById, Set<Id> sourceIds) {
        try {
            List<Id> idList = new List<Id>(sourceIds);
            List<Map<String, Object>> allRecords = new List<Map<String, Object>>();
            Integer batchSize = 10;

            for (Integer start = 0; start < idList.size(); start += batchSize) {

                List<String> literals = new List<String>();

                for (Integer i = start; i < Math.min(start + batchSize, idList.size()); i++) {
                    literals.add('\'' + String.valueOf(idList[i]) + '\'');
                }

                String q =
                    'SELECT ApexClassOrTriggerId, ApexTestClassId, Coverage FROM ApexCodeCoverage ' +
                    'WHERE ApexClassOrTriggerId IN (' + String.join(literals, ',') + ')';

                HttpResponse res = sendToolingRequest(
                    '/query/?q=' + EncodingUtil.urlEncode(q, 'UTF-8'), 'GET', null
                );

                if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
                    continue;
                }

                Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                List<Object> records = (List<Object>) body.get('records');

                if (records != null) {
                    for (Object o : records) {
                        allRecords.add((Map<String, Object>) o);
                    }
                }
            }

            Set<Id> testIds = new Set<Id>();

            for (Map<String, Object> rec : allRecords) {
                if (rec.get('ApexTestClassId') != null) {
                    testIds.add((Id) String.valueOf(rec.get('ApexTestClassId')));
                }
            }

            Map<Id, String> testNameById = new Map<Id, String>();

            if (!Schema.sObjectType.ApexClass.isAccessible()) {
                throw new AuraHandledException('No access to ApexClass.');
            }
            for (ApexClass t : [SELECT Id, Name FROM ApexClass WHERE Id IN :testIds WITH USER_MODE]) {
                testNameById.put(t.Id, t.Name);
            }

            // source class -> lines covered by name-matched test classes (union of all methods)
            Map<String, Set<Integer>> matchedLines = new Map<String, Set<Integer>>();
            // source class -> lines covered by all tests that STILL EXIST in the org.
            // The aggregate keeps coverage from deleted tests too, so it is not counted.
            Map<String, Set<Integer>> liveLines = new Map<String, Set<Integer>>();

            for (Map<String, Object> rec : allRecords) {

                if (rec.get('ApexClassOrTriggerId') == null || rec.get('ApexTestClassId') == null) {
                    continue;
                }

                String sourceName = sourceNameById.get((Id) String.valueOf(rec.get('ApexClassOrTriggerId')));
                String testName = testNameById.get((Id) String.valueOf(rec.get('ApexTestClassId')));

                // testName == null: the test class was deleted -> do not count its coverage
                if (sourceName == null || testName == null) {
                    continue;
                }

                Set<Integer> recLines = new Set<Integer>();
                Object covRaw = rec.get('Coverage');

                if (covRaw instanceof Map<String, Object>) {
                    Object coveredRaw = ((Map<String, Object>) covRaw).get('coveredLines');

                    if (coveredRaw instanceof List<Object>) {
                        for (Object n : (List<Object>) coveredRaw) {
                            recLines.add(Integer.valueOf(String.valueOf(n)));
                        }
                    }
                }

                if (!liveLines.containsKey(sourceName)) {
                    liveLines.put(sourceName, new Set<Integer>());
                }
                liveLines.get(sourceName).addAll(recLines);

                if (isTestNameFor(testName, sourceName)) {
                    if (!matchedLines.containsKey(sourceName)) {
                        matchedLines.put(sourceName, new Set<Integer>());
                    }
                    matchedLines.get(sourceName).addAll(recLines);
                }
            }

            for (String sourceName : results.keySet()) {

                Object infoRaw = results.get(sourceName);

                if (!(infoRaw instanceof Map<String, Object>)) {
                    continue;
                }

                Map<String, Object> info = (Map<String, Object>) infoRaw;

                if (info.get('totalLines') == null) {
                    continue;
                }

                // Lines of name-matched tests if any, otherwise lines of all existing tests
                // (if all tests were deleted: empty set -> 0%)
                Set<Integer> lines = matchedLines.containsKey(sourceName) && !matchedLines.get(sourceName).isEmpty()
                    ? matchedLines.get(sourceName)
                    : (liveLines.containsKey(sourceName) ? liveLines.get(sourceName) : new Set<Integer>());

                Integer total = Integer.valueOf(String.valueOf(info.get('totalLines')));

                if (total <= 0) {
                    continue;
                }

                Integer covered = Math.min(lines.size(), total);

                info.put('coveredLines', covered);
                info.put('uncoveredLines', total - covered);
                info.put('coverage', Math.round((Decimal.valueOf(covered) * 100) / total));
            }
        } catch (Exception e) {
            // On failure the aggregate % is kept
            System.debug(LoggingLevel.ERROR, 'applyNameMatchedCoverage failed: ' + e.getMessage());
        }
    }

    @AuraEnabled
    public static List<Map<String, Object>> getTestRunStatus(List<String> queueItemIds) {

        List<Map<String, Object>> results = new List<Map<String, Object>>();

        if (queueItemIds == null || queueItemIds.isEmpty()) {
            return results;
        }

        Map<Id, Integer> passed = new Map<Id, Integer>();
        Map<Id, Integer> failed = new Map<Id, Integer>();
        Map<Id, String> firstFailure = new Map<Id, String>();

        if (!Schema.sObjectType.ApexTestResult.isAccessible()) {
            throw new AuraHandledException('No access to ApexTestResult.');
        }
        for (ApexTestResult r : [
            SELECT QueueItemId, Outcome, Message
            FROM ApexTestResult
            WHERE QueueItemId IN :queueItemIds
            WITH USER_MODE
        ]) {
            if (r.Outcome == 'Pass') {
                passed.put(r.QueueItemId, (passed.containsKey(r.QueueItemId) ? passed.get(r.QueueItemId) : 0) + 1);
            } else {
                failed.put(r.QueueItemId, (failed.containsKey(r.QueueItemId) ? failed.get(r.QueueItemId) : 0) + 1);

                if (!firstFailure.containsKey(r.QueueItemId)) {
                    firstFailure.put(r.QueueItemId, r.Message);
                }
            }
        }
        if (!Schema.sObjectType.ApexTestQueueItem.isAccessible()) {
            throw new AuraHandledException('No access to ApexTestQueueItem.');
        }
        for (ApexTestQueueItem q : [SELECT Id, Status, ExtendedStatus FROM ApexTestQueueItem WHERE Id IN :queueItemIds WITH USER_MODE]) {
            results.add(new Map<String, Object>{
                'id' => q.Id,
                'status' => q.Status,
                'extendedStatus' => q.ExtendedStatus,
                'done' => (q.Status == 'Completed' || q.Status == 'Failed' || q.Status == 'Aborted'),
                'passed' => passed.containsKey(q.Id) ? passed.get(q.Id) : 0,
                'failed' => failed.containsKey(q.Id) ? failed.get(q.Id) : 0,
                'failureMessage' => firstFailure.get(q.Id)
            });
        }

        return results;
    }

    @AuraEnabled
    public static Map<String, Object> getCoveringTestClassess(List<String> classNames) {

        Map<String, Object> results = new Map<String, Object>();

        if (classNames == null || classNames.isEmpty()) {
            return results;
        }

        Set<String> requestedNames = new Set<String>(classNames);
        requestedNames.remove(null);

        Map<Id, String> sourceNameById = new Map<Id, String>();

        if (!Schema.sObjectType.ApexClass.isAccessible() || !Schema.sObjectType.ApexTrigger.isAccessible()) {
            throw new AuraHandledException('No access to Apex/Trigger classes.');
        }
        for (ApexClass cls : [SELECT Id, Name FROM ApexClass WHERE Name IN :requestedNames WITH USER_MODE]) {
            sourceNameById.put(cls.Id, cls.Name);
            results.put(cls.Name, '');
        }
        for (ApexTrigger trg : [SELECT Id, Name FROM ApexTrigger WHERE Name IN :requestedNames AND NamespacePrefix = null WITH USER_MODE]) {
            if (!results.containsKey(trg.Name)) {
                sourceNameById.put(trg.Id, trg.Name);
                results.put(trg.Name, '');
            }
        }

        /*
         * Naming convention: if ClassName_MTest / ClassName_Test / ClassNameTest exists in the org,
         * it counts as this class's test. Even if it has not run yet (no coverage data),
         * its name is shown in "Covered By".
         */
        Map<String, List<String>> conventionTestBySource = findConventionTests(results.keySet());

        for (String sourceName : conventionTestBySource.keySet()) {
            results.put(sourceName, String.join(conventionTestBySource.get(sourceName), ', '));
        }

        if (sourceNameById.isEmpty()) {
            return results;
        }

        List<Id> sourceIds = new List<Id>(sourceNameById.keySet());
        List<Map<String, Object>> allRecords = new List<Map<String, Object>>();
        List<String> errors = new List<String>();
        Integer batchSize = 10;

        try {
            for (Integer start = 0; start < sourceIds.size(); start += batchSize) {

                List<String> idLiterals = new List<String>();

                for (Integer i = start; i < Math.min(start + batchSize, sourceIds.size()); i++) {
                    idLiterals.add('\'' + String.valueOf(sourceIds[i]) + '\'');
                }
                String toolingQuery =
                    'SELECT ApexClassOrTriggerId, ApexTestClassId, Coverage ' +
                    'FROM ApexCodeCoverage ' +
                    'WHERE ApexClassOrTriggerId IN (' + String.join(idLiterals, ',') + ')';

                HttpResponse res = sendToolingRequest( '/query/?q=' + EncodingUtil.urlEncode(toolingQuery, 'UTF-8'), 'GET', null );
                if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
                    String message = 'HTTP ' + res.getStatusCode() + ': ' + res.getBody();
                    System.debug(LoggingLevel.ERROR, 'getCoveringTestClassess ' + message);
                    errors.add(message);
                    continue;
                }

                Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                List<Object> records = (List<Object>) body.get('records');

                if (records != null) {
                    for (Object o : records) {
                        allRecords.add((Map<String, Object>) o);
                    }
                }
            }

            Set<Id> testIds = new Set<Id>();

            for (Map<String, Object> rec : allRecords) {
                Object testId = rec.get('ApexTestClassId');

                if (testId != null) {
                    testIds.add((Id) String.valueOf(testId));
                }
            }

            Map<Id, String> testNameById = new Map<Id, String>();
            if (!Schema.sObjectType.ApexClass.isAccessible()) {
                throw new AuraHandledException('No access to Apex classes.');
            }
            for (ApexClass t : [SELECT Id, Name FROM ApexClass WHERE Id IN :testIds WITH USER_MODE]) {
                testNameById.put(t.Id, t.Name);
            }

            // source class -> test class -> covered line numbers (union of all methods)
            Map<String, Map<String, Set<Integer>>> linesBySource = new Map<String, Map<String, Set<Integer>>>();

            for (Map<String, Object> rec : allRecords) {

                Object sourceRaw = rec.get('ApexClassOrTriggerId');
                Object testRaw = rec.get('ApexTestClassId');

                if (sourceRaw == null || testRaw == null) {
                    continue;
                }

                String sourceName = sourceNameById.get((Id) String.valueOf(sourceRaw));
                String testName = testNameById.get((Id) String.valueOf(testRaw));

                if (sourceName == null || testName == null) {
                    continue;
                }

                if (!linesBySource.containsKey(sourceName)) {
                    linesBySource.put(sourceName, new Map<String, Set<Integer>>());
                }

                Map<String, Set<Integer>> byTest = linesBySource.get(sourceName);

                if (!byTest.containsKey(testName)) {
                    byTest.put(testName, new Set<Integer>());
                }

                Object covRaw = rec.get('Coverage');

                if (covRaw instanceof Map<String, Object>) {
                    Object coveredRaw = ((Map<String, Object>) covRaw).get('coveredLines');

                    if (coveredRaw instanceof List<Object>) {
                        for (Object n : (List<Object>) coveredRaw) {
                            byTest.get(testName).add(Integer.valueOf(String.valueOf(n)));
                        }
                    }
                }
            }

            for (String sourceName : linesBySource.keySet()) {

                Map<String, Set<Integer>> byTest = linesBySource.get(sourceName);

                // Name-matched test class (_MTest / _Test / Test)
                String nameMatched = null;

                for (String testName : byTest.keySet()) {
                    if (isTestNameFor(testName, sourceName)) {
                        nameMatched = testName;
                        break;
                    }
                }

                // Test classes with the most covered lines first
                List<String> ordered = new List<String>(byTest.keySet());

                for (Integer i = 0; i < ordered.size() - 1; i++) {
                    for (Integer j = i + 1; j < ordered.size(); j++) {

                        Integer a = byTest.get(ordered[i]).size();
                        Integer b = byTest.get(ordered[j]).size();

                        Boolean swap =  b > a || (b == a && ordered[j] == nameMatched && ordered[i] != nameMatched);

                        // On a tie, the name-matched one first
                        if (b == a && ordered[j] == nameMatched) {
                            swap = true;
                        }

                        if (swap) {
                            String temp = ordered[i];
                            ordered[i] = ordered[j];
                            ordered[j] = temp;
                        }
                    }
                }

                // All name-matched tests (_MTest, _Test, Test) first, then other covering tests
                List<String> conventionTests = conventionTestBySource.get(sourceName);

                if (conventionTests != null) {
                    List<String> merged = new List<String>(conventionTests);

                    for (String testName : ordered) {
                        if (!merged.contains(testName)) {
                            merged.add(testName);
                        }
                    }
                    ordered = merged;
                }

                results.put(sourceName, String.join(ordered, ', '));
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'getCoveringTestClassess failed: ' + e.getMessage());
            errors.add(e.getMessage());
        }

        // So the reason shows in the LWC console (not a class name, so not shown in a column)
        if (!errors.isEmpty()) {
            results.put('__error', String.join(errors, ' | '));
        }

        return results;
    }

    /*
     * Source name -> test class names (by naming convention):
     *   1. <Source>_MTest  (generated by this tool)
     *   2. <Source>_Test   (customer's existing test)
     *   3. <Source>Test
     * ALL that exist, in this order (so the user sees which tests exist for the class).
     */
    private static Map<String, List<String>> findConventionTests(Set<String> sourceNames) {

        Map<String, List<String>> result = new Map<String, List<String>>();

        if (sourceNames == null || sourceNames.isEmpty()) {
            return result;
        }

        Set<String> candidateNames = new Set<String>();

        for (String sourceName : sourceNames) {
            if (String.isNotBlank(sourceName)) {
                candidateNames.addAll(testNameCandidates(sourceName));
            }
        }

        // SOQL Name matching is case-insensitive, so compare with lower-case keys
        Map<String, String> existingByLower = new Map<String, String>();

        for (ApexClass testClass : [SELECT Name FROM ApexClass WHERE Name IN :candidateNames WITH USER_MODE]) {
            existingByLower.put(testClass.Name.toLowerCase(), testClass.Name);
        }

        for (String sourceName : sourceNames) {
            if (String.isBlank(sourceName)) {
                continue;
            }

            List<String> found = new List<String>();

            for (String candidate : testNameCandidates(sourceName)) {
                String testName = existingByLower.get(candidate.toLowerCase());

                if (testName != null && !found.contains(testName)) {
                    found.add(testName);
                }
            }

            if (!found.isEmpty()) {
                result.put(sourceName, found);
            }
        }

        return result;
    }

    @AuraEnabled
    public static Map<String, Object> getClassPreview(String className, String coveredBy) {

        Map<String, Object> result = new Map<String, Object>{
            'className' => className,
            'body' => '',
            'coveredLines' => new List<Integer>(),
            'uncoveredLines' => new List<Integer>(),
            'tests' => new List<Map<String, Object>>(),
            'message' => ''
        };

        SObject source = loadSource(className);

        if (source == null) {
            result.put('message', 'Apex class/trigger not found.');
            return result;
        }

        List<SObject> sources = new List<SObject>{ source };
        result.put('body', (String) source.get('Body'));

        // ---- Test classes: coveredBy list + naming convention ----
        Set<String> testNames = new Set<String>(testNameCandidates(className));

        if (String.isNotBlank(coveredBy)) {
            for (String n : coveredBy.split(',')) {
                if (String.isNotBlank(n.trim())) {
                    testNames.add(n.trim());
                }
            }
        }
        
        Map<String, Set<Integer>> coveredByTest = new Map<String, Set<Integer>>();

        // Lines covered by all test classes that STILL EXIST in the org (not deleted ones)
        Set<Integer> liveCovered = new Set<Integer>();
        Boolean perTestLoaded = false;

        try {
            String q =
                'SELECT ApexTestClassId, Coverage FROM ApexCodeCoverage ' +
                'WHERE ApexClassOrTriggerId = \'' + sources[0].Id + '\'';

            HttpResponse r = sendToolingRequest( '/query/?q=' + EncodingUtil.urlEncode(q, 'UTF-8'), 'GET', null );  
            if (r.getStatusCode() >= 200 && r.getStatusCode() < 300) {
                Map<String, Object> b = (Map<String, Object>) JSON.deserializeUntyped(r.getBody());
                List<Object> recs = (List<Object>) b.get('records');

                Map<Id, String> idToName = new Map<Id, String>();
                if (!Schema.sObjectType.ApexClass.isAccessible()) {
                    throw new AuraHandledException('No access to Apex classes.');
                }
                for (ApexClass t : [SELECT Id, Name FROM ApexClass WHERE Name IN :testNames WITH USER_MODE]) {
                    idToName.put(t.Id, t.Name);
                }

                // Which of the test Ids in the coverage data still exist in the org
                Set<Id> recTestIds = new Set<Id>();
                for (Object o : (recs == null ? new List<Object>() : recs)) {
                    Object tid = ((Map<String, Object>) o).get('ApexTestClassId');
                    if (tid != null) {
                        recTestIds.add((Id) String.valueOf(tid));
                    }
                }
                Set<Id> liveTestIds = new Map<Id, ApexClass>(
                    [SELECT Id FROM ApexClass WHERE Id IN :recTestIds WITH USER_MODE]
                ).keySet();
                perTestLoaded = true;

                for (Object o : (recs == null ? new List<Object>() : recs)) {

                    Map<String, Object> rec = (Map<String, Object>) o;
                    Object tid = rec.get('ApexTestClassId');
                    Map<String, Object> cov = (Map<String, Object>) rec.get('Coverage');

                    if (tid == null || cov == null) {
                        continue;
                    }

                    if (liveTestIds.contains((Id) String.valueOf(tid))) {
                        liveCovered.addAll(toIntegers((List<Object>) cov.get('coveredLines')));
                    }

                    String testName = idToName.get((Id) String.valueOf(tid));

                    if (testName == null) {
                        continue;
                    }

                    if (!coveredByTest.containsKey(testName)) {
                        coveredByTest.put(testName, new Set<Integer>());
                    }

                    coveredByTest.get(testName).addAll(toIntegers((List<Object>) cov.get('coveredLines')));
                }
            }else {
                result.put('message', 'Per-test coverage failed: HTTP ' + r.getStatusCode() + ' ' + r.getBody());
            }
        } catch (Exception e) {
            // when r.getStatusCode() is non-2xx
            System.debug(LoggingLevel.ERROR, 'per-test coverage failed: ' + e.getMessage());
        }

        List<Map<String, Object>> tests = new List<Map<String, Object>>();
        if (!Schema.sObjectType.ApexClass.isAccessible()) {
            throw new AuraHandledException('No access to Apex classes.');
        }
        for (ApexClass t : [SELECT Name, Body FROM ApexClass WHERE Name IN :testNames WITH USER_MODE ORDER BY Name]) {
            Set<Integer> lines = coveredByTest.get(t.Name);
            tests.add(new Map<String, Object>{ 
                'name' => t.Name, 
                'body' => t.Body,
                'hasCoverageData' => coveredByTest.containsKey(t.Name),
                'coveredSourceLines' => lines == null ? new List<Integer>() : new List<Integer>(lines)
            });
        }

        result.put('tests', tests);

        // ---- Line-wise coverage (1 Tooling callout) ----
        try {
            String q =
                'SELECT ApexClassOrTriggerId, Coverage FROM ApexCodeCoverageAggregate ' +
                'WHERE ApexClassOrTriggerId = \'' + sources[0].Id + '\'';

            HttpResponse res = sendToolingRequest( '/query/?q=' + EncodingUtil.urlEncode(q, 'UTF-8'), 'GET', null );  
            if (res.getStatusCode() >= 200 && res.getStatusCode() < 300) {
                Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                List<Object> records = (List<Object>) body.get('records');

                Map<Id, String> idToName = new Map<Id, String>();
                if (records != null && !records.isEmpty()) {

                    Map<String, Object> rec = (Map<String, Object>) records[0];
                    Map<String, Object> cov = (Map<String, Object>) rec.get('Coverage');

                    if (cov != null) {
                        List<Integer> aggCovered = toIntegers((List<Object>) cov.get('coveredLines'));
                        List<Integer> aggUncovered = toIntegers((List<Object>) cov.get('uncoveredLines'));

                        if (!perTestLoaded) {
                            result.put('coveredLines', aggCovered);
                            result.put('uncoveredLines', aggUncovered);
                        } else {
                            // The aggregate includes lines from deleted tests: only lines of existing tests are green
                            List<Integer> coveredNow = new List<Integer>();
                            List<Integer> uncoveredNow = new List<Integer>(aggUncovered);

                            for (Integer line : aggCovered) {
                                if (liveCovered.contains(line)) {
                                    coveredNow.add(line);
                                } else {
                                    uncoveredNow.add(line);
                                }
                            }
                            uncoveredNow.sort();

                            result.put('coveredLines', coveredNow);
                            result.put('uncoveredLines', uncoveredNow);

                            if (coveredNow.isEmpty() && !aggCovered.isEmpty()) {
                                result.put('message', 'No coverage from existing test classes. Run the test class first.');
                            }
                        }
                    }
                } else {
                    result.put('message', 'No coverage data yet. Run the test class first.');
                }
            } else {
                result.put('message', 'Coverage API failed. HTTP ' + res.getStatusCode() + ': ' + res.getBody());
            }
        } catch (Exception e) {
            result.put('message', 'Coverage unavailable: ' + e.getMessage());
        }

        return result;
    }

    private static List<Integer> toIntegers(List<Object> raw) {

        List<Integer> values = new List<Integer>();

        if (raw != null) {
            for (Object o : raw) {
                values.add(Integer.valueOf(String.valueOf(o)));
            }
        }

        return values;
    }

    // Named Credential (callout:SF_Tooling_API) points only to this org's My Domain.
    // The header carries the current user's API session Id (zero setup, no stored secret).
    @SuppressWarnings('PMD.ApexSuggestUsingNamedCred')
    public static HttpResponse sendToolingRequest(String endpoint, String method, String requestBody) {
        if (String.isBlank(cachedToolingVersion)) {
            getToolingApiVersion();
        }

        HttpRequest request = new HttpRequest();
        request.setEndpoint('callout:SF_Tooling_API/services/data/' + cachedToolingVersion + '/tooling' + endpoint);
        request.setMethod(method);
        request.setHeader('Authorization', 'Bearer ' + SetupSessionUtil.getApiSessionId());
        request.setHeader('Content-Type', 'application/json');
        request.setTimeout(120000);

        if (requestBody != null) {
            request.setBody(requestBody);
        }

        HttpResponse response = new Http().send(request);

        if (response.getStatusCode() == 401) {
            throw new AuraHandledException(
                'Salesforce Tooling API authentication failed (401). ' +
                'Your session may have expired: refresh the page and try again.'
            );
        }

        return response;
    }

    private static final String AI_SYSTEM_PROMPT =
    'You are a senior Salesforce Apex developer. You write production-quality Apex test classes. ' +
    'Output only valid Apex code for the requested test class, with no explanation and no markdown.';
    @AuraEnabled
    public static Map<String, Object> aiGenerateTestClass(String className, String feedback) {
        System.debug('className===>' +className);
        System.debug('feedback===>' +feedback);
        Map<String, Object> result = new Map<String, Object>{
            'success' => false, 'className' => className, 'message' => ''
        };

        try {
            SObject source = loadSource(className);

            if (source == null) {
                result.put('message', 'Apex class/trigger not found.');
                return result;
            }

            List<SObject> sources = new List<SObject>{ source };

            String testName = resolveTestClassName(className);
             System.debug('testName===>' +testName);
             if (!Schema.sObjectType.ApexClass.isAccessible()) {
                throw new AuraHandledException('No access to Apex classes.');
            }
            List<ApexClass> tests = [SELECT Body FROM ApexClass WHERE Name = :testName WITH USER_MODE LIMIT 1];
            String existingTest = tests.isEmpty() ? '' : tests[0].Body;

            // Uncovered lines (1 Tooling callout)
            List<Integer> uncovered = getUncoveredLines(sources[0].Id, className);

            String prompt = buildAiPrompt(className, testName, (String) source.get('Body'), existingTest, uncovered, feedback);
            String raw = AIService.generate(AI_SYSTEM_PROMPT, prompt);
            String code = extractCode(raw);

            // Large existing test: the AI only returned new / fixed methods -> merge them into the class
            if (isLargeTest(existingTest) && String.isNotBlank(code) && !code.containsIgnoreCase('class ' + testName)) {
                code = mergeTestMethods(existingTest, code);
            }

            // Never send duplicate methods / inner classes to the compiler
            if (String.isNotBlank(code)) {
                code = removeDuplicateMembers(code);
            }

            if (String.isBlank(code) || !code.containsIgnoreCase('@isTest') || !code.containsIgnoreCase('class ' + testName)) {
                result.put('message', 'AI response invalid (missing @IsTest or class ' + testName + ').');
                return result;
            }

            result.put('success', true);
            result.put('testClassName', testName);
            result.put('code', code);
            result.put('previousBody', existingTest);
            result.put('uncoveredCount', uncovered.size());
        } catch (AIService.AIException e) {
            // AI platform (Claude / OpenAI / Gemini) API error: the LWC does not retry and shows it in the Error column
            String message = e.getMessage();
            if (message == 'AI_KEY_MISSING') {
                message = 'AI API key is not configured. Open AI setup and save the API key.';
            }
            result.put('apiError', true);
            result.put('message', message);
        } catch (Exception e) {
            result.put('message', e.getMessage());
        }

        return result;
    }

    /*
     * Uncovered lines computed the SAME way as the coverage % in the list (applyNameMatchedCoverage):
     *   executable lines = aggregate covered + uncovered lines
     *   covered          = lines covered by name-matched tests (_MTest / _Test / Test) that still exist,
     *                      otherwise by any test that still exists
     * The aggregate alone also counts other (or deleted) tests, so the AI was told some lines were
     * covered while the % shown did not count them - the AI never targeted them and stayed below 95%.
     */
    private static List<Integer> getUncoveredLines(Id classId, String className) {

        Set<Integer> executable = new Set<Integer>();
        List<Integer> aggregateUncovered = new List<Integer>();
        String q = 'SELECT Coverage FROM ApexCodeCoverageAggregate WHERE ApexClassOrTriggerId = \'' + classId + '\'';

        HttpResponse res = sendToolingRequest('/query/?q=' + EncodingUtil.urlEncode(q, 'UTF-8'), 'GET', null);

        if (res.getStatusCode() >= 200 && res.getStatusCode() < 300) {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            List<Object> records = (List<Object>) body.get('records');

            if (records != null && !records.isEmpty()) {
                Map<String, Object> cov = (Map<String, Object>) ((Map<String, Object>) records[0]).get('Coverage');

                if (cov != null) {
                    aggregateUncovered = toIntegers((List<Object>) cov.get('uncoveredLines'));
                    executable.addAll(aggregateUncovered);
                    executable.addAll(toIntegers((List<Object>) cov.get('coveredLines')));
                }
            }
        }

        if (executable.isEmpty()) {
            return aggregateUncovered;
        }

        Set<Integer> covered = coveredByExistingTests(classId, className);

        if (covered == null) {
            // Per-test coverage not available: fall back to the aggregate
            return aggregateUncovered;
        }

        List<Integer> lines = new List<Integer>();
        for (Integer line : executable) {
            if (!covered.contains(line)) {
                lines.add(line);
            }
        }
        lines.sort();
        return lines;
    }

    // Lines covered by name-matched existing tests, else by any existing test; null if the query fails
    private static Set<Integer> coveredByExistingTests(Id classId, String className) {
        try {
            String q = 'SELECT ApexTestClassId, Coverage FROM ApexCodeCoverage WHERE ApexClassOrTriggerId = \'' + classId + '\'';
            HttpResponse res = sendToolingRequest('/query/?q=' + EncodingUtil.urlEncode(q, 'UTF-8'), 'GET', null);

            if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
                return null;
            }

            List<Object> records = (List<Object>) ((Map<String, Object>) JSON.deserializeUntyped(res.getBody())).get('records');
            Set<Id> testIds = new Set<Id>();

            for (Object o : (records == null ? new List<Object>() : records)) {
                Object tid = ((Map<String, Object>) o).get('ApexTestClassId');
                if (tid != null) {
                    testIds.add((Id) String.valueOf(tid));
                }
            }

            Map<Id, String> testNameById = new Map<Id, String>();
            for (ApexClass t : [SELECT Id, Name FROM ApexClass WHERE Id IN :testIds WITH USER_MODE]) {
                testNameById.put(t.Id, t.Name);
            }

            Set<Integer> matched = new Set<Integer>();
            Set<Integer> live = new Set<Integer>();

            for (Object o : (records == null ? new List<Object>() : records)) {
                Map<String, Object> rec = (Map<String, Object>) o;
                Object tid = rec.get('ApexTestClassId');
                Map<String, Object> cov = (Map<String, Object>) rec.get('Coverage');
                String testName = tid == null ? null : testNameById.get((Id) String.valueOf(tid));

                if (testName == null || cov == null) {
                    continue;   // deleted test
                }

                List<Integer> recLines = toIntegers((List<Object>) cov.get('coveredLines'));
                live.addAll(recLines);
                if (isTestNameFor(testName, className)) {
                    matched.addAll(recLines);
                }
            }

            return matched.isEmpty() ? live : matched;
        } catch (Exception e) {
            return null;
        }
    }

    // Mark uncovered lines in the source so the AI knows the exact branches
    private static String markUncovered(String body, List<Integer> uncovered) {

        Set<Integer> marks = new Set<Integer>(uncovered);
        List<String> out = new List<String>();
        Integer n = 1;

        for (String line : body.split('\n')) {
            out.add((marks.contains(n) ? '/*UNCOVERED*/ ' : '') + line);
            n++;
        }

        return String.join(out, '\n');
    }

    /*
     * Prompt size limits (characters, roughly 4 characters per token).
     *   Source larger than SOURCE_FULL_LIMIT: only the class header and windows around uncovered lines.
     *   Existing test larger than TEST_FULL_LIMIT: an outline (helpers + test method names + failing
     *   methods) instead of the whole class; the AI returns only new / fixed methods, merged by mergeTestMethods().
     */
    private static final Integer SOURCE_FULL_LIMIT = 40000;
    private static final Integer TEST_FULL_LIMIT = 30000;
    private static final Integer SOURCE_WINDOW = 12;
    private static final Integer TEST_HEADER_LINES = 120;

    private static Boolean isLargeTest(String existingTest) {
        return String.isNotBlank(existingTest) && existingTest.length() > TEST_FULL_LIMIT;
    }

    private static String buildAiPrompt( String className, String testName, String sourceBody, String existingTest, List<Integer> uncovered, String feedback) {
        Boolean mergeMode = isLargeTest(existingTest);
        String outputRule = mergeMode
            ? '- The existing test class is large, so it is only outlined below. Return ONLY the new @IsTest methods ' +
              'for source methods that have no test yet, and complete replacements (same method name) for existing test methods ' +
              'that you extend with more scenarios or that are failing. ' +
              'Do not repeat unchanged methods and do not return the class declaration. No explanations, no markdown fences.\n'
            : '- Return ONLY the complete Apex test class code. No explanations, no markdown fences.\n';

        String p = 'You are a Salesforce Apex expert. Write or improve the Apex test class "' + testName +
            '" for the class "' + className + '" so that code coverage is at least 95%.\n\n' +
            'RULES:\n' +
            outputRule +
            '- Class name must be exactly ' + testName + ', annotated @IsTest.\n' +
            '- Do NOT modify the source class. Do not use SeeAllData=true.\n' +
            '- Create all test data inside the test. Use Test.startTest()/Test.stopTest().\n' +
            '- Use HttpCalloutMock for callouts; do not call real endpoints.\n' +
            '- Cover every branch: if/else, switch, loops, try/catch (trigger exceptions on purpose), DML, SOQL.\n' +
            '- Use valid picklist values and required fields. Every test method must pass.\n' +
            '- The test must pass on API versions 66.0, 67.0 and 68.0 (67.0+ runs DML/SOQL in user mode by default): ' +
            'do all test DML with Database methods and AccessLevel.SYSTEM_MODE (e.g. Database.insert(records, true, AccessLevel.SYSTEM_MODE)) ' +
            'and add WITH SYSTEM_MODE to every SOQL query in the test.\n' +
            '- Never depend on existing org data (UserRole, specific Profile names, RecordType names, hard-coded Ids): it must pass in a new empty org (2GP package build).\n' +
            '- Do not use WITH SECURITY_ENFORCED.\n' +
            '- If the source class uses WITH USER_MODE / AccessLevel.USER_MODE / "as user", or its API version is 67.0+, ' +
            'create a test user with an admin profile found via [SELECT ProfileId FROM PermissionSet WHERE IsOwnedByProfile = true AND PermissionsModifyAllData = true] ' +
            '(never filter Profile on Permissions* fields: they do not exist on Profile in every org; fall back to UserInfo.getProfileId()) (inside System.runAs(new User(Id = UserInfo.getUserId())) to avoid MIXED_DML), ' +
            'assign the permission sets needed for its custom objects/fields, and call the source methods inside System.runAs(thatUser).\n' +
            '- Keep all existing passing tests.\n' +
            '- ONE test method per source method, named test_<sourceMethodName> (e.g. test_mergeAccounts). ' +
            'If test_<sourceMethodName> already exists, cover the missing branches INSIDE that method (add scenarios to it) ' +
            'and return the complete updated method with the same name. Create a new test method only for a source method ' +
            'that has no test_<sourceMethodName> yet. Never create extra methods such as test_x_Coverage, test_x_Branch, ' +
            'test_x_Exception, test_x_Logic or test_coverage_Fillers.\n' +
            '- A test method may call Test.startTest() / Test.stopTest() only once: put new calls between the existing ones.\n' +
            helperRule(existingTest) +
            '- Lines marked /*UNCOVERED*/ in the source are not covered yet. Target those first.\n\n' +
            (TestClassBuilder.isTrigger(sourceBody)
                ? '- The source is an Apex TRIGGER: it cannot be called directly. Cover it by inserting/updating/deleting/undeleting records of its object (one test per trigger event), including a bulk test with 200 records.\n'
                : '') +
            'SOURCE CLASS:\n' + compactSource(markUncovered(sourceBody, uncovered), uncovered) + '\n\n';

        p += buildSchemaHints(sourceBody);

        // If the last run of the existing test failed, send ALL failing methods (fixed in the first attempt)
        List<String> currentFailures = currentTestFailures(testName);

        if (String.isNotBlank(existingTest)) {
            p += mergeMode
                ? 'EXISTING TEST CLASS OUTLINE (add to this class):\n' +
                  outlineTest(existingTest, currentFailures, uncoveredMethodNames(sourceBody, uncovered)) + '\n\n'
                : 'EXISTING TEST CLASS (update this):\n' + existingTest + '\n\n';
        }

        if (!currentFailures.isEmpty()) {
            p += 'CURRENT TEST FAILURES of ' + testName + ' (every test method must pass, fix all of these):\n' +
                String.join(currentFailures, '\n') + '\n\n';
        }

        if (String.isNotBlank(feedback)) {
            p += 'PREVIOUS ATTEMPT PROBLEMS (fix these):\n' + feedback + '\n';
        }

        return p;
    }

    /*
     * Small source: unchanged. Large source: the first lines (class declaration, fields, constructor)
     * and +/- SOURCE_WINDOW lines around every uncovered line, with original line numbers.
     */
    private static String compactSource(String markedSource, List<Integer> uncovered) {
        if (markedSource.length() <= SOURCE_FULL_LIMIT || uncovered == null || uncovered.isEmpty()) {
            return markedSource;
        }

        List<String> lines = markedSource.split('\n');
        Set<Integer> keep = new Set<Integer>();

        for (Integer i = 0; i < Math.min(40, lines.size()); i++) {
            keep.add(i);
        }
        for (Integer line : uncovered) {
            for (Integer i = Math.max(0, line - 1 - SOURCE_WINDOW); i <= Math.min(lines.size() - 1, line - 1 + SOURCE_WINDOW); i++) {
                keep.add(i);
            }
        }

        List<String> out = new List<String>{ '// Large class: only the header and the code around uncovered lines are shown (line numbers kept).' };
        Boolean skipped = false;

        for (Integer i = 0; i < lines.size(); i++) {
            if (keep.contains(i)) {
                out.add((i + 1) + ': ' + lines[i]);
                skipped = false;
            } else if (!skipped) {
                out.add('    ...');
                skipped = true;
            }
        }

        return String.join(out, '\n');
    }

    /*
     * Outline of a large existing test: its first lines (helpers, @testSetup), the names of all
     * test methods, and the full code of failing methods so the AI can fix them.
     */
    /*
     * Tells the AI which helpers it may reuse: only the ones that really exist in the existing test class
     * (a helper named in the prompt but missing in the class caused "Invalid type" compile errors).
     */
    private static String helperRule(String existingTest) {
        if (String.isBlank(existingTest)) {
            return '- Define every helper / mock class you use inside the test class.\n';
        }

        List<String> helpers = new List<String>();
        for (String candidate : new List<String>{ 'generatedInsert', 'generatedUpdate', 'getRunAsUser', 'GeneratedHttpCalloutMock' }) {
            if (existingTest.contains(candidate)) {
                helpers.add(candidate);
            }
        }

        return helpers.isEmpty()
            ? '- Define every helper / mock class you use inside the test class.\n'
            : '- Reuse these existing helpers of the test class instead of creating new ones: ' + String.join(helpers, ', ') +
              '. Do not use any other helper or mock class unless you define it yourself.\n';
    }

    // Names of the source methods that contain uncovered lines
    private static Set<String> uncoveredMethodNames(String sourceBody, List<Integer> uncovered) {
        Set<String> names = new Set<String>();
        if (String.isBlank(sourceBody) || uncovered == null || uncovered.isEmpty()) {
            return names;
        }

        List<String> lines = sourceBody.split('\n');
        Pattern header = Pattern.compile('(?i)^\\s*(?:@\\w+(?:\\([^)]*\\))?\\s*)*(?:(?:public|private|global|protected|static|override|virtual|webservice)\\s+)+[\\w<>,\\[\\]\\. ]+?\\s+(\\w+)\\s*\\(');

        for (Integer line : uncovered) {
            for (Integer i = Math.min(line - 1, lines.size() - 1); i >= 0; i--) {
                Matcher m = header.matcher(lines[i]);
                if (m.find() && !lines[i].containsIgnoreCase(' class ')) {
                    names.add(m.group(1));
                    break;
                }
            }
        }
        return names;
    }

    private static String outlineTest(String existingTest, List<String> failures, Set<String> sourceMethodsToExtend) {
        List<String> lines = existingTest.split('\n');
        List<String> out = new List<String>();

        for (Integer i = 0; i < Math.min(TEST_HEADER_LINES, lines.size()); i++) {
            out.add(lines[i]);
        }

        List<String> names = new List<String>();
        Matcher m = Pattern.compile('(?i)static\\s+void\\s+(\\w+)\\s*\\(').matcher(existingTest);
        while (m.find()) {
            names.add(m.group(1));
        }
        out.add('    // ... existing test methods (do not repeat them): ' + String.join(names, ', '));

        Set<String> shown = new Set<String>();

        for (String failure : failures) {
            String method = failure.substringBefore(':').substringAfterLast('.');
            Integer[] range = findMethodRange(existingTest, method);
            if (range != null && shown.add(method.toLowerCase())) {
                out.add('    // FAILING method, return a fixed version:');
                out.add(existingTest.substring(range[0], range[1]));
            }
        }

        // Existing tests of source methods with uncovered lines: extend these (same name) instead of new methods
        Integer budget = 20000;
        for (String sourceMethod : sourceMethodsToExtend) {
            String testMethodName = 'test_' + sourceMethod;
            Integer[] range = findMethodRange(existingTest, testMethodName);
            if (range == null || !shown.add(testMethodName.toLowerCase())) {
                continue;
            }
            String code = existingTest.substring(range[0], range[1]);
            if (code.length() > budget) {
                break;
            }
            budget -= code.length();
            out.add('    // EXTEND this method with scenarios for the uncovered lines of ' + sourceMethod + '() (return it complete, same name):');
            out.add(code);
        }

        out.add('}');
        return String.join(out, '\n');
    }

    /*
     * Merges the AI-returned members into the existing test class. The snippet is read member by member
     * at top level (methods AND inner classes, e.g. a mock class):
     *   - a member whose name already exists (method or inner class) REPLACES it
     *   - a new member is added before the class's closing brace
     *   - the same member returned twice by the AI: the last one wins
     * This avoids "Method already defined" / "Type name already in use" compile errors.
     */
    private static final String MEMBER_PREFIX = '(?im)^[ \\t]*(?:@\\w+(?:\\([^)]*\\))?\\s*)*';
    private static final Pattern SNIPPET_METHOD = Pattern.compile(MEMBER_PREFIX +
        '(?:(?:public|private|global|protected|static|testmethod|override|virtual)\\s+)+[\\w<>,\\[\\]\\. ]+?\\s+(\\w+)\\s*\\(');
    private static final Pattern SNIPPET_CLASS = Pattern.compile(MEMBER_PREFIX +
        '(?:(?:public|private|global|protected|static|virtual|abstract|with\\s+sharing|without\\s+sharing|inherited\\s+sharing)\\s+)*class\\s+(\\w+)');

    private static String mergeTestMethods(String existingTest, String snippet) {
        // Ordered members of the snippet: key = 'class:Name' / 'method:name', value = code
        Map<String, String> members = new Map<String, String>();
        List<String> order = new List<String>();
        Integer cursor = 0;

        while (cursor < snippet.length()) {
            Matcher methodMatch = SNIPPET_METHOD.matcher(snippet);
            Matcher classMatch = SNIPPET_CLASS.matcher(snippet);
            Boolean hasMethod = methodMatch.find(cursor);
            Boolean hasClass = classMatch.find(cursor);

            if (!hasMethod && !hasClass) {
                break;
            }

            // Take whichever member starts first
            Boolean isClass = hasClass && (!hasMethod || classMatch.start() <= methodMatch.start());
            Matcher m = isClass ? classMatch : methodMatch;
            Integer open = snippet.indexOf('{', m.end());
            Integer close = open < 0 ? -1 : matchingBrace(snippet, open);

            if (close < 0) {
                break;
            }

            String key = (isClass ? 'class:' : 'method:') + m.group(1).toLowerCase();
            if (!members.containsKey(key)) {
                order.add(key);
            }
            members.put(key, snippet.substring(m.start(), close + 1).trim());
            cursor = close + 1;
        }

        String result = existingTest;
        String additions = '';

        for (String key : order) {
            String name = key.substringAfter(':');
            Integer[] range = key.startsWith('class:') ? findClassRange(result, name) : findMethodRange(result, name);

            if (range != null) {
                result = result.substring(0, range[0]) + '\t' + members.get(key) + result.substring(range[1]);
            } else {
                additions += '\n\n\t' + members.get(key);
            }
        }

        Integer lastBrace = result.lastIndexOf('}');
        return lastBrace < 0 ? result : result.substring(0, lastBrace).trim() + additions + '\n}\n';
    }

    /*
     * Safety net for any AI result: when the same method (name + parameters) or the same inner class
     * appears twice at the top level of the test class, only the LAST one is kept.
     */
    private static String removeDuplicateMembers(String code) {
        Integer outerOpen = code.indexOf('{');
        Integer outerClose = outerOpen < 0 ? -1 : matchingBrace(code, outerOpen);
        if (outerClose < 0) {
            return code;
        }

        List<Integer[]> ranges = new List<Integer[]>();
        List<String> keys = new List<String>();
        Integer cursor = outerOpen + 1;

        while (cursor < outerClose) {
            Matcher methodMatch = SNIPPET_METHOD.matcher(code);
            Matcher classMatch = SNIPPET_CLASS.matcher(code);
            Boolean hasMethod = methodMatch.find(cursor) && methodMatch.start() < outerClose;
            Boolean hasClass = classMatch.find(cursor) && classMatch.start() < outerClose;

            if (!hasMethod && !hasClass) {
                break;
            }

            Boolean isClass = hasClass && (!hasMethod || classMatch.start() <= methodMatch.start());
            Matcher m = isClass ? classMatch : methodMatch;
            Integer open = code.indexOf('{', m.end());
            Integer close = open < 0 ? -1 : matchingBrace(code, open);

            if (close < 0 || close > outerClose) {
                break;
            }

            String signature = isClass ? '' : code.substring(m.end(), open).replaceAll('\\s+', '');
            keys.add((isClass ? 'class:' : 'method:') + m.group(1).toLowerCase() + signature.toLowerCase());
            ranges.add(new Integer[]{ m.start(), close + 1 });
            cursor = close + 1;
        }

        // Remove earlier duplicates, from the end so indexes stay valid
        Set<String> seen = new Set<String>();
        String result = code;

        for (Integer i = keys.size() - 1; i >= 0; i--) {
            if (!seen.add(keys[i])) {
                result = result.substring(0, ranges[i][0]) + result.substring(ranges[i][1]);
            }
        }

        return result;
    }

    // [start, end) of an inner class in the test class body, or null
    private static Integer[] findClassRange(String body, String className) {
        Matcher m = Pattern.compile(MEMBER_PREFIX +
            '(?:(?:public|private|global|protected|static|virtual|abstract|with\\s+sharing|without\\s+sharing|inherited\\s+sharing)\\s+)*class\\s+' +
            className + '\\b').matcher(body);

        // Search inside the outer test class only (after its opening brace)
        Integer outerOpen = body.indexOf('{');
        if (outerOpen < 0 || !m.find(outerOpen + 1)) {
            return null;
        }
        Integer open = body.indexOf('{', m.end());
        Integer close = open < 0 ? -1 : matchingBrace(body, open);
        return close < 0 ? null : new Integer[]{ m.start(), close + 1 };
    }

    // [start, end) of a method (annotations included) in a class body, or null
    private static Integer[] findMethodRange(String body, String methodName) {
        if (String.isBlank(methodName)) {
            return null;
        }
        Matcher m = Pattern.compile('(?im)^[ \\t]*(?:@\\w+(?:\\([^)]*\\))?\\s*)*(?:(?:public|private|global|protected|static|testmethod)\\s+)+[\\w<>,\\[\\]\\. ]+?\\s+' + methodName + '\\s*\\(').matcher(body);
        if (!m.find()) {
            return null;
        }
        Integer open = body.indexOf('{', m.end());
        Integer close = open < 0 ? -1 : matchingBrace(body, open);
        return close < 0 ? null : new Integer[]{ m.start(), close + 1 };
    }

    // Index of the brace closing the one at openIndex (skips string literals), or -1
    private static Integer matchingBrace(String text, Integer openIndex) {
        Integer depth = 0;
        Boolean inString = false;

        for (Integer i = openIndex; i < text.length(); i++) {
            String c = text.substring(i, i + 1);
            if (inString) {
                if (c == '\\') { i++; }
                else if (c == '\'') { inString = false; }
                continue;
            }
            if (c == '\'') { inString = true; }
            else if (c == '{') { depth++; }
            else if (c == '}') {
                depth--;
                if (depth == 0) { return i; }
            }
        }
        return -1;
    }

    private static List<String> currentTestFailures(String testName) {
        try {
            Map<Id, ApexClass> tests = new Map<Id, ApexClass>([SELECT Id FROM ApexClass WHERE Name = :testName WITH USER_MODE LIMIT 1]);
            if (tests.isEmpty()) {
                return new List<String>();
            }
            List<String> failures = latestFailuresByTest(tests.keySet()).get(testName);
            if (failures == null) {
                return new List<String>();
            }
            // Keep the prompt small: at most 15
            while (failures.size() > 15) {
                failures.remove(failures.size() - 1);
            }
            return failures;
        } catch (Exception e) {
            return new List<String>();
        }
    }

    /*
     * For each source class, the LAST run of its test classes (_MTest, _Test, Test):
     *   lastRunStatus  = 'Passed' / 'Failed'
     *   lastRunMessage = failing methods (TestClass.method: message)
     * If the test never ran, nothing is set (the LWC keeps 'Not Run').
     */
    private static void applyLastRunStatus(Map<String, Object> results, Map<String, ApexClass> classByName, Set<String> sourceNames) {
        try {
            Map<Id, String> testNameById = new Map<Id, String>();

            for (String sourceName : sourceNames) {
                for (String candidate : testNameCandidates(sourceName)) {
                    ApexClass testClass = classByName.get(candidate);
                    if (testClass != null) {
                        testNameById.put(testClass.Id, testClass.Name);
                    }
                }
            }

            if (testNameById.isEmpty()) {
                return;
            }

            Map<String, List<String>> failuresByTest = latestFailuresByTest(testNameById.keySet());

            for (String sourceName : sourceNames) {
                Object infoRaw = results.get(sourceName);
                if (!(infoRaw instanceof Map<String, Object>)) {
                    continue;
                }

                Boolean anyRun = false;
                List<String> failures = new List<String>();

                for (String candidate : testNameCandidates(sourceName)) {
                    if (failuresByTest.containsKey(candidate)) {
                        anyRun = true;
                        failures.addAll(failuresByTest.get(candidate));
                    }
                }

                if (anyRun) {
                    Map<String, Object> info = (Map<String, Object>) infoRaw;
                    info.put('lastRunStatus', failures.isEmpty() ? 'Passed' : 'Failed');
                    info.put('lastRunMessage', String.join(failures, '\n'));
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'applyLastRunStatus failed: ' + e.getMessage());
        }
    }

    // Test class name -> failing methods of its last run (AsyncApexJob); the key exists whenever it ran
    private static Map<String, List<String>> latestFailuresByTest(Set<Id> testClassIds) {
        Map<String, List<String>> result = new Map<String, List<String>>();
        Map<Id, Id> latestJobByTest = new Map<Id, Id>();

        if (!Schema.sObjectType.ApexTestResult.isAccessible()) {
            return result;
        }

        for (ApexTestResult r : [
            SELECT ApexClassId, ApexClass.Name, MethodName, Outcome, Message, AsyncApexJobId
            FROM ApexTestResult
            WHERE ApexClassId IN :testClassIds
            WITH USER_MODE
            ORDER BY TestTimestamp DESC
            LIMIT 2000
        ]) {
            // First (newest) row: the last job of that test class
            if (!latestJobByTest.containsKey(r.ApexClassId)) {
                latestJobByTest.put(r.ApexClassId, r.AsyncApexJobId);
                result.put(r.ApexClass.Name, new List<String>());
            }

            if (r.AsyncApexJobId != latestJobByTest.get(r.ApexClassId)) {
                continue;
            }

            if (r.Outcome == 'Fail' || r.Outcome == 'CompileFail') {
                result.get(r.ApexClass.Name).add(
                    r.ApexClass.Name + '.' + r.MethodName + ': ' + (r.Message == null ? r.Outcome : r.Message)
                );
            }
        }

        return result;
    }

    /*
     * Give the AI correct data for the first attempt: for objects used in the source,
     * their required fields and valid values of picklist fields used in the source.
     */
    private static String buildSchemaHints(String sourceBody) {
        if (String.isBlank(sourceBody)) {
            return '';
        }

        Map<String, Schema.SObjectType> globalDescribe = Schema.getGlobalDescribe();
        Set<String> tokens = new Set<String>();
        Matcher m = Pattern.compile('\\b([A-Za-z][A-Za-z0-9_]*)\\b').matcher(sourceBody);

        while (m.find()) {
            tokens.add(m.group(1).toLowerCase());
        }

        // Custom objects first, then standard; at most 8
        List<String> objects = new List<String>();
        for (String t : tokens) {
            if (t.endsWith('__c') && globalDescribe.containsKey(t)) {
                objects.add(t);
            }
        }
        for (String t : tokens) {
            if (!t.endsWith('__c') && globalDescribe.containsKey(t) && !t.endsWith('__share') && !t.endsWith('history') && !t.endsWith('feed')) {
                objects.add(t);
            }
        }

        List<String> lines = new List<String>();
        Integer count = 0;

        for (String objectKey : objects) {
            if (count >= 8) {
                break;
            }

            Schema.DescribeSObjectResult d = globalDescribe.get(objectKey).getDescribe();
            if (!d.isCreateable() || d.isCustomSetting()) {
                continue;
            }
            count++;

            List<String> required = new List<String>();
            List<String> picklists = new List<String>();

            for (Schema.SObjectField f : d.fields.getMap().values()) {
                Schema.DescribeFieldResult fd = f.getDescribe();

                if (fd.isCreateable() && !fd.isNillable() && !fd.isDefaultedOnCreate()
                    && fd.getType() != Schema.DisplayType.Boolean) {
                    required.add(fd.getName() + ' (' + String.valueOf(fd.getType()) + ')');
                }

                Boolean isPick = fd.getType() == Schema.DisplayType.Picklist || fd.getType() == Schema.DisplayType.MultiPicklist;
                if (isPick && tokens.contains(fd.getName().toLowerCase())) {
                    List<String> values = new List<String>();
                    for (Schema.PicklistEntry pe : fd.getPicklistValues()) {
                        if (pe.isActive() && values.size() < 12) {
                            values.add(pe.getValue());
                        }
                    }
                    picklists.add(fd.getName() + ' = [' + String.join(values, ', ') + ']');
                }
            }

            lines.add('- ' + d.getName() +
                (required.isEmpty() ? '' : ' | required: ' + String.join(required, ', ')) +
                (picklists.isEmpty() ? '' : ' | picklists: ' + String.join(picklists, '; ')));
        }

        return lines.isEmpty() ? '' : 'ORG SCHEMA (use only these valid values and fill required fields):\n' + String.join(lines, '\n') + '\n\n';
    }

    // Strip a ```apex ... ``` fence if present
    private static String extractCode(String raw) {

        if (String.isBlank(raw)) {
            return '';
        }

        String t = raw.trim();
        Matcher m = Pattern.compile('(?s)```(?:apex|java)?\\s*(.*?)```').matcher(t);

        return m.find() ? m.group(1).trim() : t;
    }

    @AuraEnabled
    public static Map<String, Object> getAiSetup() {

        MTC_Setting__c s = MTC_Setting__c.getOrgDefaults();

        // Never returns the key, only flags
        return new Map<String, Object>{
            'configured' => AIService.isConfigured(),
            'provider' => AIService.activeProvider(s),
            'hasKey' => s != null && String.isNotBlank(s.AI_API_Key__c)
        };
    }

    /*
     * Saved Provider and Model for the settings popup.
     * The API key is NEVER sent back to the browser: only its last 4 characters (keyHint).
     * Admins only (Customize Application); anyone else gets an exception -> LWC falls back to getAiSetup().
     */
    @AuraEnabled
    public static Map<String, Object> getAiSettingsForEdit() {

        if (!canManageAiSettings()) {
            throw new AuraHandledException('Only admins can change AI settings.');
        }

        MTC_Setting__c s = MTC_Setting__c.getOrgDefaults();
        Boolean hasKey = s != null && String.isNotBlank(s.AI_API_Key__c);

        return new Map<String, Object>{
            'provider' => AIService.activeProvider(s),
            'model'    => s == null ? '' : s.AI_Model__c,
            'keyHint'  => hasKey ? maskKey(s.AI_API_Key__c) : '',
            'hasKey'   => hasKey
        };
    }

    // "••••abcd": never the full key
    private static String maskKey(String key) {
        String trimmed = key.trim();
        return '••••' + (trimmed.length() > 8 ? trimmed.right(4) : '');
    }

    // True only if a profile or permission set grants "Customize Application"
    private static Boolean canManageAiSettings() {
        if (!Schema.sObjectType.PermissionSetAssignment.isAccessible()) {
            throw new AuraHandledException('No access to PermissionSetAssignment.');
        }
        return ![
            SELECT Id
            FROM PermissionSetAssignment
            WHERE AssigneeId = :UserInfo.getUserId()
            AND PermissionSet.PermissionsCustomizeApplication = true
            WITH USER_MODE
            LIMIT 1
        ].isEmpty();
    }

    @AuraEnabled
    public static void saveAiSetup(String provider, String apiKey, String model) {

        if (!canManageAiSettings()) {
            throw new AuraHandledException('Only admins (Customize Application) can save AI settings.');
        }

        if (provider != AIService.CLAUDE && provider != AIService.OPENAI && provider != AIService.GEMINI) {
            throw new AuraHandledException('Select Gemini, Claude or ChatGPT.');
        }

        MTC_Setting__c s = MTC_Setting__c.getOrgDefaults();

        // Blank key: keep the saved key for the same platform (the browser never has the old key)
        Boolean keepSavedKey = String.isBlank(apiKey)
            && String.isNotBlank(s.AI_API_Key__c)
            && provider == AIService.activeProvider(s);

        if (String.isBlank(apiKey) && !keepSavedKey) {
            throw new AuraHandledException('API key is required.');
        }

        if (s.Id == null) {
            s.SetupOwnerId = UserInfo.getOrganizationId();
        }

        s.Provider__c = provider;
        if (!keepSavedKey) {
            s.AI_API_Key__c = apiKey.trim();
        }

        if (String.isNotBlank(model)) {
            s.AI_Model__c = model.trim();
        }

        try {
            // Protected setting: subscriber users have no object access, so system mode
            // (canManageAiSettings() above already limits this to admins)
            Database.upsert(s, AccessLevel.SYSTEM_MODE);
        } catch (Exception e) {
            throw new AuraHandledException('Unable to save settings: ' + e.getMessage());
        }
    }

     public static String siteName(String provider) {
        string returnValue = '';
        switch on provider {
            when 'OpenAI' {
                returnValue = 'OpenAI_API';
            } when 'Claude' {
                returnValue = 'Anthropic_API';
            } when 'Gemini' {
                returnValue = 'Gemini_API';
            } when else {
                returnValue = '';
            }
        }
        return returnValue;
        // return provider == 'OpenAI' ? 'OpenAI_API' : 'Anthropic_API';
    }

    public static String siteUrl(String provider) {
        string returnValue = '';
        switch on provider {
            when 'OpenAI' {
                returnValue = 'https://api.openai.com';
            } when 'Claude' {
                returnValue = 'https://api.anthropic.com';
            } when 'Gemini' {
                returnValue = 'https://generativelanguage.googleapis.com';
            } when else {
                returnValue = '';
            }
        }
        return returnValue;
        // return provider == 'OpenAI' ? 'https://api.openai.com' : 'https://api.anthropic.com';
    }

    @AuraEnabled
    public static Map<String, Object> checkAiConnection(String provider) {

        Map<String, Object> result = new Map<String, Object>{
            'ready' => true,
            'siteName' => siteName(provider),
            'siteUrl' => siteUrl(provider),
            'message' => ''
        };

        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(siteUrl(provider));
            req.setMethod('GET');
            req.setTimeout(10000);
            new Http().send(req);   // any HTTP response = endpoint allowed
        } catch (CalloutException e) {
            if (e.getMessage() != null && e.getMessage().containsIgnoreCase('Unauthorized endpoint')) {
                result.put('ready', false);
                result.put('message', e.getMessage());
            }
        }

        return result;
    }
}