// Design rules (class/method size, complexity) intentionally suppressed: code-generator class.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class TestClassBuilder {

    /*
     * So each object is generated only once in the batch @testSetup
     * (object name -> variable name). Combined with generatedVariables
     * at the start of buildBatchSetup().
     */
    private static Map<String, String> setupVariables = new Map<String, String>();

    // ============================================================
    // RUN-AS USER (when the source class runs in user mode)
    // ============================================================
    /*
     * If the source class uses WITH USER_MODE / AccessLevel.USER_MODE / "as user",
     * or is API 67+ (DML/SOQL default to user mode), the method is called
     * inside System.runAs(a user with an admin profile + permission sets),
     * so there are no FLS / CRUD errors even in the 2GP package build org.
     *
     * sourceApiVersion: set by the controller (buildTestBody); null = only check for explicit USER_MODE.
     */
    public static Decimal sourceApiVersion;
    public static Boolean runAsEnabled = false;
    public static List<String> runAsPermissionSets = new List<String>();

    public static Boolean requiresRunAs(String classBody, Decimal apiVersion){

        if(String.isBlank(classBody)){
            return false;
        }

        String body = classBody
            .replaceAll('(?s)/\\*.*?\\*/', ' ')
            .replaceAll('(?m)//.*$', ' ');

        // Explicit user mode
        if(Pattern.compile(
            '(?i)WITH\\s+USER_MODE|AccessLevel\\s*\\.\\s*USER_MODE|\\b(insert|update|upsert|delete|undelete|merge)\\s+as\\s+user\\b'
        ).matcher(body).find()){
            return true;
        }

        // API 67+: SOQL / DML default user mode
        if(apiVersion != null && apiVersion >= 67){
            return Pattern.compile(
                '(?i)\\[\\s*SELECT\\b|Database\\s*\\.\\s*(query|queryWithBinds|countQuery|getQueryLocator|insert|update|upsert|delete|undelete|merge)\\b|\\b(insert|update|upsert|delete|undelete|merge)\\s+[A-Za-z_]'
            ).matcher(body).find();
        }

        return false;
    }

    /*
     * "Regular" permission sets (not profile / group / session) that grant access to the
     * custom objects / custom fields used in the source. Max 20.
     * Ones missing in the package build org are skipped by the generated test.
     */
    public static List<String> resolveRunAsPermissionSets(String classBody){

        Set<String> names = new Set<String>();

        if(String.isBlank(classBody)){
            return new List<String>();
        }

        Map<String, Schema.SObjectType> gd = Schema.getGlobalDescribe();
        Set<String> objects = new Set<String>();
        Set<String> customTokens = new Set<String>();

        Matcher m = Pattern.compile('\\b([A-Za-z][A-Za-z0-9_]*)\\b').matcher(classBody);
        while(m.find()){
            String token = m.group(1);
            if(gd.containsKey(token)){
                objects.add(gd.get(token).getDescribe().getName());
            }
            else if(token.endsWithIgnoreCase('__c')){
                customTokens.add(token.toLowerCase());
            }
        }

        Set<String> customObjects = new Set<String>();
        Set<String> customFields = new Set<String>();

        for(String obj : objects){
            Schema.DescribeSObjectResult d = gd.get(obj).getDescribe();
            if(d.isCustom()){
                customObjects.add(d.getName());
            }
            Map<String, Schema.SObjectField> fields = d.fields.getMap();
            for(String token : customTokens){
                if(fields.containsKey(token)){
                    customFields.add(d.getName() + '.' + fields.get(token).getDescribe().getName());
                }
            }
        }

        if(!customObjects.isEmpty()){
            for(ObjectPermissions op : [
                SELECT Parent.Name FROM ObjectPermissions
                WHERE SobjectType IN :customObjects AND PermissionsRead = true AND Parent.Type = 'Regular'
                WITH SYSTEM_MODE LIMIT 200
            ]){
                names.add(op.Parent.Name);
            }
        }

        if(!customFields.isEmpty()){
            for(FieldPermissions fp : [
                SELECT Parent.Name FROM FieldPermissions
                WHERE Field IN :customFields AND PermissionsRead = true AND Parent.Type = 'Regular'
                WITH SYSTEM_MODE LIMIT 200
            ]){
                names.add(fp.Parent.Name);
            }
        }

        List<String> result = new List<String>(names);
        result.sort();

        while(result.size() > 20){
            result.remove(result.size() - 1);
        }

        return result;
    }

    // Helper in the generated test: a user with an admin profile + permission sets
    public static String buildRunAsHelper(){

        List<String> quoted = new List<String>();
        for(String name : runAsPermissionSets){
            quoted.add('\'' + String.escapeSingleQuotes(name) + '\'');
        }

        String code = '';
        code += '\t// The source class runs in user mode: methods are called as this user (FLS / CRUD also available in the 2GP build org)\n';
        code += '\tprivate static final Set<String> RUN_AS_PERMISSION_SETS = new Set<String>{ ' + String.join(quoted, ', ') + ' };\n';
        code += '\tprivate static User generatedRunAsUser;\n\n';
        code += '\tprivate static User getRunAsUser(){\n';
        code += '\t\tif(generatedRunAsUser != null){ return generatedRunAsUser; }\n';
        code += '\n';
        code += '\t\t// Created once in @testSetup: every test method only queries it\n';
        code += '\t\tList<User> existing = [SELECT Id FROM User WHERE Username LIKE \'generated.test.%@example.com.test\' WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 1];\n';
        code += '\t\tif(!existing.isEmpty()){\n';
        code += '\t\t\tgeneratedRunAsUser = existing[0];\n';
        code += '\t\t\treturn generatedRunAsUser;\n';
        code += '\t\t}\n';
        code += '\n';
        code += '\t\t// All fields are dynamic (put / Database.query): no compile errors caused by user access or org metadata\n';
        code += '\t\tId adminProfileId = UserInfo.getProfileId();\n';
        code += '\t\tfor(SObject profilePs : Database.query(\'SELECT ProfileId FROM PermissionSet WHERE IsOwnedByProfile = true AND PermissionsModifyAllData = true AND Profile.UserType = \\\'Standard\\\' ORDER BY CreatedDate LIMIT 1\', AccessLevel.SYSTEM_MODE)){\n';
        code += '\t\t\tadminProfileId = (Id) profilePs.get(\'ProfileId\');\n';
        code += '\t\t}\n';
        code += '\t\tString unique = String.valueOf(Math.abs(Crypto.getRandomInteger())) + String.valueOf(DateTime.now().getTime());\n';
        code += '\t\tUser u = new User();\n';
        code += '\t\tu.put(\'Alias\', \'gtest\');\n';
        code += '\t\tu.put(\'Email\', \'generated.test@example.com\');\n';
        code += '\t\tu.put(\'EmailEncodingKey\', \'UTF-8\');\n';
        code += '\t\tu.put(\'LastName\', \'Generated Test User\');\n';
        code += '\t\tu.put(\'LanguageLocaleKey\', \'en_US\');\n';
        code += '\t\tu.put(\'LocaleSidKey\', \'en_US\');\n';
        code += '\t\tu.put(\'ProfileId\', adminProfileId);\n';
        code += '\t\tu.put(\'TimeZoneSidKey\', UserInfo.getTimeZone().getID());\n';
        code += '\t\tu.put(\'Username\', \'generated.test.\' + unique + \'@example.com.test\');\n';
        code += '\n';
        code += '\t\t// Setup-object DML in a separate runAs: avoids MIXED_DML_OPERATION\n';
        code += '\t\tSystem.runAs(new User(Id = UserInfo.getUserId())){\n';
        code += '\t\t\tDatabase.insert(u, true, AccessLevel.SYSTEM_MODE);\n';
        code += '\t\t\tList<SObject> assignments = new List<SObject>();\n';
        code += '\t\t\tfor(SObject ps : Database.queryWithBinds(\'SELECT Id FROM PermissionSet WHERE Name IN :names\', new Map<String, Object>{ \'names\' => RUN_AS_PERMISSION_SETS }, AccessLevel.SYSTEM_MODE)){\n';
        code += '\t\t\t\tSObject psa = Schema.getGlobalDescribe().get(\'PermissionSetAssignment\').newSObject();\n';
        code += '\t\t\t\tpsa.put(\'AssigneeId\', u.Id);\n';
        code += '\t\t\t\tpsa.put(\'PermissionSetId\', ps.Id);\n';
        code += '\t\t\t\tassignments.add(psa);\n';
        code += '\t\t\t}\n';
        code += '\t\t\tif(!assignments.isEmpty()){\n';
        code += '\t\t\t\t// Skip ones whose license does not match (allOrNone = false)\n';
        code += '\t\t\t\tDatabase.insert(assignments, false, AccessLevel.SYSTEM_MODE);\n';
        code += '\t\t\t}\n';
        code += '\t\t}\n';
        code += '\n';
        code += '\t\tgeneratedRunAsUser = u;\n';
        code += '\t\treturn u;\n';
        code += '\t}\n\n';
        return code;
    }

    public static String build(String className, String classBody, List<MethodInfo> methods){
        TestDataBuilder.setClassContext(methods, classBody);

        runAsEnabled = requiresRunAs(classBody, sourceApiVersion);
        runAsPermissionSets = runAsEnabled ? resolveRunAsPermissionSets(classBody) : new List<String>();
        RestTestBuilder.configure(classBody);
        TypeQualifier.configure(className, classBody);
        if(methods != null){
            for(MethodInfo mi : methods){
                if(mi == null){
                    continue;
                }
                mi.returnType = TypeQualifier.qualify(mi.returnType);
                if(mi.parameters != null){
                    for(ParameterInfo p : mi.parameters){
                        if(p != null){
                            p.type = TypeQualifier.qualify(p.type);
                        }
                    }
                }
            }
        }

        propagateCallouts(methods);

        Boolean isQueueableClass =  !isBatchClass(classBody) && !isSchedulerClass(classBody) && isQueueableClass(classBody);

        // Keeps test names of overloaded methods unique
        MethodCodeBuilder.reset();

        String code = '';
        Boolean isBatchClass = isBatchClass(classBody);
        Boolean isSchedulerClass = isSchedulerClass(classBody);

        /* Add the batch's dynamic query string (DynamicSOQLAnalyzer) to the queries of
         * start()/execute(): used for @testSetup data, dependencies and assertions.
         */
        if(isBatchClass){
            DynamicSOQLAnalyzer.addDynamicQueries(methods);
        }

        code += '@IsTest\n';
        code += 'private class ' + className + SetupConstants.TEST_SUFFIX + ' {\n\n';

        /*
         * AccessLevel.SYSTEM_MODE: same behaviour on API 66 / 67 / 68.
         * (67+ runs DML in user mode by default: without FLS the test fails in the 2GP build)
         */
        // DMLOptions passed straight to insert/update: Duplicate Rule (Alert) bypass + allOrNone
        code += '\tprivate static Database.DMLOptions generatedDmlOptions(){\n';
        code += '\t\tDatabase.DMLOptions options = new Database.DMLOptions();\n';
        code += '\t\toptions.DuplicateRuleHeader.allowSave = true;\n';
        code += '\t\toptions.DuplicateRuleHeader.runAsCurrentUser = true;\n';
        code += '\t\toptions.OptAllOrNone = true;\n';
        code += '\t\treturn options;\n';
        code += '\t}\n\n';
        code += '\tprivate static void generatedInsert(SObject record){\n';
        code += '\t\tDatabase.insert(record, generatedDmlOptions(), AccessLevel.SYSTEM_MODE);\n';
        code += '\t}\n\n';
        code += '\tprivate static void generatedUpdate(SObject record){\n';
        code += '\t\tDatabase.update(record, generatedDmlOptions(), AccessLevel.SYSTEM_MODE);\n';
        code += '\t}\n\n';

        if(runAsEnabled){
            code += buildRunAsHelper();
        }

        /* Test Setup */
        code += '\t@testSetup\n';
        code += '\tstatic void setup(){\n';

        // The runAs user (+ permission sets) is inserted once for the whole class, not in every method
        if(runAsEnabled){
            code += '\t\tgetRunAsUser();\n';
        }

        /* Generate the test records required by the batch start() query. */
        if(isBatchClass){
            code += buildBatchSetup(methods);
        }
        code += '\t}\n';

        // Batch Class
        if(isBatchClass){
            // End-to-end Database.executeBatch(...) test
            code += buildBatchTest(className, classBody, methods);
            // Tests start() / execute() / finish() like methods of a normal class:
            code += DynamicSOQLAnalyzer.build(className, classBody, methods);
        }
        // Scheduler Class
        else if(isSchedulerClass){
            code += buildSchedulerTest(className, methods);
        }
        // Queueable Class
        else if(isQueueableClass){
            code += buildQueueableTest(className, classBody, methods);
            code += DynamicSOQLAnalyzer.buildQueueable(className, classBody, methods);
        }
        // Normal Class
        else{
            code += buildNormalMethodTests(className, methods);
        }

        /* Callout Mock */
        if(hasCalloutMethods(methods)){
            code += buildHttpCalloutMock();
        }
        code += '}';
        return code;
    }

    private static Boolean isQueueableClass(String classBody){
        return String.isNotBlank(classBody) && Pattern.compile('(?is)\\bimplements\\b[^{]*\\bQueueable\\b').matcher(classBody).find();
    }

    // If A() calls B() and B() makes a callout, A() needs the mock too
    private static void propagateCallouts(List<MethodInfo> methods){

        if(methods == null){
            return;
        }

        Boolean changed = true;
        Integer guard = 0;

        while(changed && guard < 10){

            changed = false;
            guard++;

            for(MethodInfo caller : methods){
                if(caller == null || caller.hasCallout == true || String.isBlank(caller.methodBody)){
                    continue;
                }

                String body = caller.methodBody.toLowerCase();
                for(MethodInfo callee : methods){
                    if(callee == null || callee == caller || callee.hasCallout != true || String.isBlank(callee.methodName)){
                        continue;
                    }

                    if(Pattern.compile('\\b' + callee.methodName.toLowerCase() + '\\s*\\(').matcher(body).find()){
                        caller.hasCallout = true;
                        changed = true;
                        break;
                    }
                }
            }
        }
    }

    private static String buildQueueableTest(String className, String classBody, List<MethodInfo> methods){

        String code = '\n\t@IsTest\n\tstatic void test_enqueue(){\n';

        if(hasCalloutMethods(methods)){
            code += '\t\tTest.setMock(HttpCalloutMock.class, new GeneratedHttpCalloutMock());\n';
        }

        if(runAsEnabled){
            code += '\t\tUser runAsUser = getRunAsUser();\n';
        }
        code += '\t\tTest.startTest();\n';
        if(runAsEnabled){
            code += '\t\tId jobId;\n';
            code += '\t\tSystem.runAs(runAsUser){\n';
            code += '\t\t\tjobId = System.enqueueJob(' + DynamicSOQLAnalyzer.defaultConstructorCall(className, classBody) + ');\n';
            code += '\t\t}\n';
        }
        else{
            code += '\t\tId jobId = System.enqueueJob(' +
            DynamicSOQLAnalyzer.defaultConstructorCall(className, classBody) + ');\n';
        }

        code += '\t\tTest.stopTest();\n';
        code += '\t\tAssert.isNotNull(jobId);\n';
        code += '\t}\n';

        return code;
    }

    // NORMAL CLASS
    private static String buildNormalMethodTests(String className, List<MethodInfo> methods){

        String code = '';
        if(methods == null){
            return code;
        }

        for(MethodInfo methodInfo : methods){
            if(methodInfo == null){
                continue;
            }
            if(String.isBlank(methodInfo.methodName)){
                continue;
            }
            // Skip constructor
            if(methodInfo.methodName == className){
                continue;
            }
            //  Static methods only
            if(!methodInfo.modifiers.contains('static')){
                continue;
            }
            code += MethodCodeBuilder.buildMethod(className, methodInfo);
        }

        return code;
    }

    // BATCH EXECUTE SETUP
    private static String buildBatchExecuteSetup(MethodInfo executeMethod, Map<String, String> generatedVariables, Set<String> generatedObjects, List<BatchDependencyInfo> dependencies){

        String code = '';

        if(executeMethod == null || executeMethod.queries == null || executeMethod.queries.isEmpty()){
            return code;
        }


        /*
        * Dependency target 
        * Example:
        * PermissionSetAssignment
        * GroupMember
        * These must NOT be generated here.
        */
        Set<String> dependencyTargetObjects = new Set<String>();

        if(dependencies != null && !dependencies.isEmpty()){

            for(BatchDependencyInfo dependency : dependencies){

                if(dependency == null || String.isBlank(dependency.targetObject)){
                    continue;
                }

                dependencyTargetObjects.add(dependency.targetObject);
            }
        }


        // Process execute query objects
        for(QueryInfo query : executeMethod.queries){

            if(query == null || String.isBlank(query.objectName)){
                continue;
            }
            String objectName = query.objectName;


            /*
            * -----------------------------------------------------
            * Dependency target object already handled by
            * buildBatchDependencySetup()
            *
            * Example:
            *
            * PermissionSetAssignment
            * GroupMember
            *
            * DO NOT create them again.
            * -----------------------------------------------------
            */
            if(dependencyTargetObjects.contains(objectName)){
                continue;
            }
            //Invalid object
            if(!Schema.getGlobalDescribe().containsKey(objectName)){
                continue;
            }
            if(generatedVariables != null && generatedVariables.containsKey(objectName)){
                continue;
            }
            // Already generated
            if(generatedObjects != null && generatedObjects.contains(objectName)){
                continue;
            }


            // Build object dynamically
            ObjectBuildInfo buildInfo = ObjectBuildInfoBuilder.build(objectName, executeMethod);

            if(buildInfo == null){
                continue;
            }
            if(String.isBlank(buildInfo.variableName)){
                buildInfo.variableName = 'batchExecute' + objectName;
            }

            // Generate setup
            code += buildSetupObject(buildInfo);


            // Track generated object
            if(generatedObjects != null){
                generatedObjects.add(objectName);
            }

            if(generatedVariables != null){
                generatedVariables.put(objectName, buildInfo.variableName);
            }
        }
        return code;
    }

    // BATCH SETUP
    private static String buildBatchSetup(List<MethodInfo> methods){

        String code = '';

        if(methods == null || methods.isEmpty()){
            return code;
        }

        MethodInfo startMethod = findMethod(methods, 'start');
        MethodInfo executeMethod = findMethod(methods, 'execute');
        Set<String> generatedObjects = new Set<String>();
        Map<String, String> generatedVariables = new Map<String, String>();


        /*
        * 1. Analyze execute dependencies FIRST
        * PermissionSetAssignment.AssigneeId -> User
        * GroupMember.UserOrGroupId         -> User
        * GroupMember.GroupId               -> Group
        */
        setupVariables = generatedVariables;

        List<BatchDependencyInfo> dependencies = new List<BatchDependencyInfo>();

        if(executeMethod != null){
            dependencies =  BatchDependencyAnalyzer.analyze(executeMethod);
        }


        /* 2. START QUERY OBJECTS */
        if(startMethod != null && startMethod.queries != null && !startMethod.queries.isEmpty()){
            for(QueryInfo query : startMethod.queries){
                if( query == null || String.isBlank(query.objectName) ){
                    continue;
                }

                String objectName = query.objectName;

                if(generatedObjects.contains(objectName)){
                    continue;
                }

                if(!Schema.getGlobalDescribe().containsKey(objectName)){
                    continue;
                }

                ObjectBuildInfo buildInfo = ObjectBuildInfoBuilder.build(objectName, startMethod);

                if(buildInfo == null){
                    continue;
                }

                if(String.isBlank(buildInfo.variableName)){
                    buildInfo.variableName = 'batch' + objectName;
                }

                code += buildSetupObject(buildInfo);
                generatedObjects.add(objectName);
                generatedVariables.put(objectName,  buildInfo.variableName);
            }
        }


        /* 2b. DYNAMIC START QUERY OBJECTS
        * A string like query = 'SELECT ... FROM Account' is invisible to the static SOQL analyzer,
        * so records are generated from 'FROM <Object>'.
        */
        code += buildDynamicStartObjects(startMethod, generatedObjects, generatedVariables);


        /* 3. BUILD DEPENDENCY OBJECTS
        * This creates:
        * User
        * Group
        * PermissionSet
        * before:
        * PermissionSetAssignment
        * GroupMember
        */
        if(dependencies != null && !dependencies.isEmpty()){
            code += buildBatchDependencySetup(dependencies, generatedVariables, generatedObjects, executeMethod);
        }


        /* 4. EXECUTE QUERY OBJECTS Dependency target objects are skipped here.
        * Example:
        * PermissionSetAssignment
        * GroupMember
        * are already created by
        * buildBatchDependencySetup().
        */
        if(executeMethod != null){
            code += buildBatchExecuteSetup(executeMethod, generatedVariables, generatedObjects, dependencies);
        }
        return code;
    }
    
    private static String buildDynamicStartObjects(MethodInfo startMethod, Set<String> generatedObjects, Map<String, String> generatedVariables){

        String code = '';

        if(startMethod == null){
            return code;
        }

        for(String objectName : DynamicSOQLAnalyzer.getDynamicQueryObjects(startMethod)){

            if(generatedObjects.contains(objectName)){
                continue;
            }

            ObjectBuildInfo buildInfo = ObjectBuildInfoBuilder.build(objectName, startMethod);

            if(buildInfo == null){
                continue;
            }

            if(String.isBlank(buildInfo.variableName)){
                buildInfo.variableName = 'batch' + objectName;
            }

            code += buildSetupObject(buildInfo);
            generatedObjects.add(objectName);
            generatedVariables.put(objectName, buildInfo.variableName);
        }
        return code;
    }

   private static String buildBatchDependencySetup(List<BatchDependencyInfo> dependencies, Map<String, String> generatedVariables, Set<String> generatedObjects, MethodInfo executeMethod){
        String code = '';

        if(dependencies == null || dependencies.isEmpty()){
            return code;
        }

        if(generatedVariables == null){
            generatedVariables = new Map<String, String>();
        }

        if(generatedObjects == null){
            generatedObjects = new Set<String>();
        }


        //  1. Generate ALL source objects first
        for(BatchDependencyInfo dependency : dependencies){
            if(dependency == null){
                continue;
            }

            String sourceObject = dependency.sourceObject;
            if(String.isBlank(sourceObject)){
                continue;
            }
            if(generatedVariables.containsKey(sourceObject)){
                continue;
            }

            ObjectBuildInfo sourceBuildInfo = ObjectBuildInfoBuilder.build(sourceObject, executeMethod);

            if(sourceBuildInfo == null){
                continue;
            }

            if(String.isBlank(sourceBuildInfo.variableName)){
                sourceBuildInfo.variableName = VariableNameBuilder.getVariableName(sourceObject);
            }

            code += buildSetupObject(sourceBuildInfo);

            generatedVariables.put(sourceObject, sourceBuildInfo.variableName);

            generatedObjects.add(sourceObject);
        }

        // 2. Generate target objects
        Set<String> processedTargets = new Set<String>();

        for(BatchDependencyInfo dependency : dependencies){
            if(dependency == null){
                continue;
            }

            if(String.isBlank(dependency.targetObject) || String.isBlank(dependency.targetField) || String.isBlank(dependency.sourceObject)){
                continue;
            }

            String targetObject = dependency.targetObject;


            /*
            * One target object may have multiple dependencies.
            * Example:
            * PermissionSetAssignment
            *   AssigneeId     -> User
            *   PermissionSetId -> PermissionSet
            * Therefore we must process ALL dependencies
            * belonging to the same target before insert.
            */
            if(processedTargets.contains(targetObject)){
                continue;
            }

            Schema.SObjectType targetType = Schema.getGlobalDescribe().get(targetObject);

            if(targetType == null){
                continue;
            }

            Schema.DescribeSObjectResult targetDescribe = targetType.getDescribe();

            if(!targetDescribe.isCreateable()){
                continue;
            }

            ObjectBuildInfo targetBuildInfo = ObjectBuildInfoBuilder.build(targetObject, executeMethod);

            if(targetBuildInfo == null){
                continue;
            }

            if(String.isBlank(targetBuildInfo.variableName)){
                targetBuildInfo.variableName = VariableNameBuilder.getVariableName(targetObject);
            }


            // Apply EVERY dependency for this target
            for(BatchDependencyInfo targetDependency : dependencies){
                if(targetDependency == null){
                    continue;
                }
                if(targetDependency.targetObject != targetObject){
                    continue;
                }

                String sourceVariable = generatedVariables.get(targetDependency.sourceObject);

                if(String.isBlank(sourceVariable)){
                    continue;
                }


                // Find target reference field.
                AssignmentInfo assignment = findAssignment(targetBuildInfo, targetDependency.targetField);

                // If RequiredFieldBuilder didn't add the reference field, create it here.
                if(assignment == null){

                    Schema.SObjectField field = targetType.getDescribe().fields.getMap().get(targetDependency.targetField);

                    if(field != null){
                        Schema.DescribeFieldResult fieldDescribe = field.getDescribe();
                        if(fieldDescribe.getType() == Schema.DisplayType.Reference){
                            assignment = new AssignmentInfo();
                            assignment.fieldApiName =  targetDependency.targetField;
                            assignment.fieldType = fieldDescribe.getType();
                            assignment.isLookup = true;
                            assignment.generateLookup = false;
                            targetBuildInfo.assignments.add(assignment);
                        }
                    }
                }

                if(assignment == null){
                    continue;
                }


                /* CRITICAL
                * Force dependency assignment to use
                * generated source variable.
                * Example:
                * AssigneeId = user.Id
                * GroupId = groupRecord.Id
                * UserOrGroupId = user.Id
                */
                assignment.useGeneratedVariable = true;
                assignment.generatedVariableName = sourceVariable;

                // Remove any normal/default value. This prevents: AssigneeId = null; from being generated.
                assignment.apexValue = null;
                assignment.useExistingRecord = false;
                assignment.lookupObjectName = null;
            }


            // Generate target AFTER ALL dependencies are applied.
            // Remaining required reference fields (e.g. PermissionSetId)
            code += buildMissingRequiredReferences(targetBuildInfo, targetType, executeMethod);
            code += buildSetupObject(targetBuildInfo);

            generatedObjects.add(targetObject);
            generatedVariables.put(targetObject, targetBuildInfo.variableName);
            processedTargets.add(targetObject);
        }
        return code;
    }

    private static AssignmentInfo findAssignment(ObjectBuildInfo buildInfo, String fieldName){
        if(buildInfo == null || String.isBlank(fieldName) || buildInfo.assignments == null){
            return null;
        }

        for(AssignmentInfo assignment : buildInfo.assignments){
            if(assignment == null){
                continue;
            }
            if(assignment.fieldApiName == fieldName){
                return assignment;
            }
        }
        return null;
    }
    
    // BATCH SETUP OBJECT
    private static String buildSetupObject(ObjectBuildInfo buildInfo){

        if(buildInfo == null){
            return '';
        }

        String code = '';

        /*
        * --------------------------------------------------
        * 0. Parent lookup records (generateLookup)
        *
        * Example: PermissionSetAssignment.PermissionSetId -> PermissionSet
        *
        * Previously only TestDataBuilder did this, not the batch @testSetup,
        * so PermissionSetId stayed empty and the insert failed with
        * INVALID_CROSS_REFERENCE_KEY.
        * --------------------------------------------------
        */
        code += buildParentLookups(buildInfo);

        /*
        * --------------------------------------------------
        * 1. Existing lookup records
        * --------------------------------------------------
        */
        if(buildInfo.assignments != null){

            for(AssignmentInfo assignment :
                buildInfo.assignments
            ){

                if(
                    assignment == null ||
                    !assignment.isLookup ||
                    !assignment.useExistingRecord ||
                    String.isBlank(
                        assignment.lookupObjectName
                    )
                ){
                    continue;
                }

                code += buildExistingLookup(
                    assignment.lookupObjectName
                );
            }
        }

        /*
        * --------------------------------------------------
        * 2. Object declaration
        * --------------------------------------------------
        */
        code += '\t\t' +
            buildInfo.objectName +
            ' ' +
            buildInfo.variableName +
            ' = new ' +
            buildInfo.objectName +
            '();\n';

        /*
        * --------------------------------------------------
        * 3. Field assignments
        * --------------------------------------------------
        */
        if(buildInfo.assignments != null){

            for(AssignmentInfo assignment :
                buildInfo.assignments
            ){

                if(assignment == null){
                    continue;
                }

                String fieldName =
                    assignment.fieldApiName;

                if(String.isBlank(fieldName)){
                    continue;
                }

                /*
                * Generated variable lookup
                */
                if(
                    assignment.isLookup &&
                    assignment.useGeneratedVariable &&
                    String.isNotBlank(
                        assignment.generatedVariableName
                    )
                ){

                    code += '\t\t' +
                        buildInfo.variableName +
                        '.' +
                        fieldName +
                        ' = ' +
                        assignment.generatedVariableName +
                        '.Id;\n';

                    continue;
                }

                /*
                * Existing record lookup
                */
                if(
                    assignment.isLookup &&
                    assignment.useExistingRecord &&
                    String.isNotBlank(
                        assignment.lookupObjectName
                    )
                ){

                    String lookupVariable =
                        getLookupVariableName(
                            assignment.lookupObjectName
                        );

                    code += '\t\t' +
                        buildInfo.variableName +
                        '.' +
                        fieldName +
                        ' = ' +
                        lookupVariable +
                        '.Id;\n';

                    continue;
                }

                /*
                * Normal field
                */
                if(
                    String.isNotBlank(
                        assignment.apexValue
                    )
                ){

                    code += '\t\t' +
                        buildInfo.variableName +
                        '.' +
                        fieldName +
                        ' = ' +
                        assignment.apexValue +
                        ';\n';
                }
            }
        }

        /*
        * --------------------------------------------------
        * 4. Insert
        * --------------------------------------------------
        */
        code += '\t\t' +
            'generatedInsert(' +
            buildInfo.variableName +
            ');\n\n';

        return code;
    }

    // ============================================================
    // PARENT LOOKUPS (batch setup)
    // ============================================================
    private static String buildParentLookups(
        ObjectBuildInfo buildInfo
    ){

        String code = '';

        if(
            buildInfo == null ||
            buildInfo.assignments == null
        ){
            return code;
        }

        for(AssignmentInfo assignment : buildInfo.assignments){

            if(
                assignment == null ||
                !assignment.generateLookup ||
                assignment.lookupObject == null ||
                assignment.useGeneratedVariable
            ){
                continue;
            }

            ObjectBuildInfo parent =
                assignment.lookupObject;

            // Profile / UserRole cannot be inserted; they come from the existing-record lookup
            if(
                String.isBlank(parent.objectName) ||
                parent.objectName == 'Profile' ||
                parent.objectName == 'UserRole'
            ){
                continue;
            }

            String parentVariable =
                setupVariables.get(parent.objectName);

            if(String.isBlank(parentVariable)){

                if(String.isBlank(parent.variableName)){

                    parent.variableName =
                        VariableNameBuilder.getVariableName(
                            parent.objectName
                        );
                }

                code += buildSetupObject(parent);

                setupVariables.put(
                    parent.objectName,
                    parent.variableName
                );

                parentVariable = parent.variableName;
            }

            assignment.apexValue =
                parentVariable + '.Id';
        }

        return code;
    }

    /*
     * For required reference fields of a dependency target (PermissionSetAssignment, GroupMember)
     * that got no value (not detected by the analyzer),
     * creates a parent record and assigns its Id.
     *
     * Skips Profile/UserRole, polymorphic fields (UserOrGroupId) and fields
     * already set by a dependency.
     */
    private static String buildMissingRequiredReferences(
        ObjectBuildInfo targetBuildInfo,
        Schema.SObjectType targetType,
        MethodInfo executeMethod
    ){

        String code = '';

        if(
            targetBuildInfo == null ||
            targetType == null
        ){
            return code;
        }

        if(targetBuildInfo.assignments == null){

            targetBuildInfo.assignments =
                new List<AssignmentInfo>();
        }

        Map<String, Schema.SObjectField> fieldMap =
            targetType.getDescribe().fields.getMap();

        String targetObjectName =
            targetType.getDescribe().getName();

        for(String key : fieldMap.keySet()){

            Schema.DescribeFieldResult field =
                fieldMap.get(key).getDescribe();

            if(
                field.getType() != Schema.DisplayType.Reference ||
                !isRequiredReference(targetObjectName, field) ||
                !field.isCreateable()
            ){
                continue;
            }

            List<Schema.SObjectType> references =
                field.getReferenceTo();

            if(
                references == null ||
                references.size() != 1
            ){
                continue;
            }

            Schema.DescribeSObjectResult referenceDescribe =
                references[0].getDescribe();

            String referenceObject =
                referenceDescribe.getName();

            if(
                referenceObject == 'Profile' ||
                referenceObject == 'UserRole' ||
                !referenceDescribe.isCreateable()
            ){
                continue;
            }

            AssignmentInfo assignment =
                findAssignment(
                    targetBuildInfo,
                    field.getName()
                );

            if(assignment != null){

                Boolean hasValue =
                    String.isNotBlank(assignment.apexValue) &&
                    assignment.apexValue != 'null';

                Boolean hasExistingLookup =
                    assignment.isLookup &&
                    assignment.useExistingRecord &&
                    String.isNotBlank(assignment.lookupObjectName);

                if(
                    assignment.useGeneratedVariable ||
                    hasValue ||
                    hasExistingLookup
                ){
                    continue;
                }
            }

            String variableName =
                setupVariables.get(referenceObject);

            if(String.isBlank(variableName)){

                ObjectBuildInfo referenceInfo =
                    ObjectBuildInfoBuilder.build(
                        referenceObject,
                        executeMethod
                    );

                if(referenceInfo == null){
                    continue;
                }

                if(String.isBlank(referenceInfo.variableName)){

                    referenceInfo.variableName =
                        VariableNameBuilder.getVariableName(
                            referenceObject
                        );
                }

                code += buildSetupObject(referenceInfo);

                setupVariables.put(
                    referenceObject,
                    referenceInfo.variableName
                );

                variableName = referenceInfo.variableName;
            }

            if(assignment == null){

                assignment = new AssignmentInfo();

                assignment.fieldApiName = field.getName();
                assignment.fieldType = field.getType();
                assignment.isLookup = true;

                targetBuildInfo.assignments.add(assignment);
            }

            assignment.generateLookup = false;
            assignment.useExistingRecord = false;
            assignment.apexValue = variableName + '.Id';
        }

        return code;
    }

    /*
     * Required reference: non-nillable in the describe, or required by a validation
     * although the describe shows it as nillable.
     *
     * PermissionSetAssignment.PermissionSetId and PermissionSetGroupId are both
     * nillable (one of them is required), so RequiredFieldBuilder does not treat
     * PermissionSetId as required, and the insert fails with
     * INVALID_CROSS_REFERENCE_KEY.
     */
    private static Boolean isRequiredReference(
        String objectName,
        Schema.DescribeFieldResult field
    ){

        if(!field.isNillable()){
            return true;
        }

        return
            objectName == 'PermissionSetAssignment' &&
            field.getName() == 'PermissionSetId';
    }

    private static String buildExistingLookup(
        String objectName
    ){

        if(String.isBlank(objectName)){
            return '';
        }

        String variableName =
            getLookupVariableName(objectName);

        if(objectName == 'Profile'){

            return
                'Profile ' +
                variableName +
                ' = [' +
                'SELECT Id ' +
                'FROM Profile ' +
                'WHERE UserType = \'Standard\' ' +
                'WITH SYSTEM_MODE ' +
                'LIMIT 1' +
                '];\n';
        }

        if(objectName == 'UserRole'){

            // A new org (2GP build / scratch) may have no UserRole: avoid a QueryException
            return
                'List<UserRole> ' + variableName + 'List = [' +
                'SELECT Id ' +
                'FROM UserRole ' +
                'WITH SYSTEM_MODE ' +
                'LIMIT 1' +
                '];\n' +
                'UserRole ' + variableName + ' = ' +
                variableName + 'List.isEmpty() ? new UserRole() : ' + variableName + 'List[0];\n';
        }

        return '';
    }

    private static String getLookupVariableName(
        String objectName
    ){

        if(objectName == 'Profile'){
            return 'profile';
        }

        if(objectName == 'UserRole'){
            return 'userRole';
        }

        if(objectName == 'PermissionSet'){
            return 'permissionSet';
        }

        if(objectName == 'Group'){
            return 'groupRecord';
        }

        return
            VariableNameBuilder.getVariableName(
                objectName
            );
    }

    // ============================================================
    // BATCH CLASS
    // ============================================================
    private static String buildBatchTest(
        String className,
        String classBody,
        List<MethodInfo> methods
    ){

        String code = '';

        MethodInfo startMethod =
            findMethod(
                methods,
                'start'
            );

        MethodInfo executeMethod =
            findMethod(
                methods,
                'execute'
            );

        code += '\n';
        code += '\t@IsTest\n';
        code += '\tstatic void test_batch_execution(){\n';

        /*
        * --------------------------------------------------------
        * Validate that start() has test data.
        * --------------------------------------------------------
        */
        if(
            startMethod != null &&
            startMethod.queries != null &&
            !startMethod.queries.isEmpty()
        ){

            QueryInfo startQuery =
                startMethod.queries[0];

            if(
                startQuery != null &&
                String.isNotBlank(
                    startQuery.objectName
                )
            ){
                code += '\n';
                code += '\t\tInteger batchRecordCount = [SELECT COUNT() FROM ' + startQuery.objectName +' WITH SYSTEM_MODE];\n';
                code += '\n';
                code += '\t\tAssert.isTrue(batchRecordCount > 0, \'Expected test data for batch start()\');\n';
            }
        }

        /*
        * --------------------------------------------------------
        * When start() has no static query (dynamic query string),
        * check the test data via 'FROM <Object>'.
        * --------------------------------------------------------
        */
        if(
            startMethod != null &&
            (
                startMethod.queries == null ||
                startMethod.queries.isEmpty()
            )
        ){

            Set<String> dynamicObjects =
                DynamicSOQLAnalyzer.getDynamicQueryObjects(startMethod);

            if(!dynamicObjects.isEmpty()){

                String dynamicObject = new List<String>(dynamicObjects)[0];

                code += '\n';
                code += '\t\tInteger batchRecordCount = [SELECT COUNT() FROM ' + dynamicObject +' WITH SYSTEM_MODE];\n';
                code += '\n';
                code += '\t\tAssert.isTrue(batchRecordCount > 0, \'Expected test data for batch start()\');\n';
            }
        }

        /*
        * --------------------------------------------------------
        * Execute actual batch.
        * --------------------------------------------------------
        */
        code += '\n';
        if(runAsEnabled){
            code += '\t\tUser runAsUser = getRunAsUser();\n';
        }
        code += '\t\tTest.startTest();\n';

        code += '\n';

        if(hasCalloutMethods(methods)){
            code += '\t\tTest.setMock(HttpCalloutMock.class, new GeneratedHttpCalloutMock());\n\n';
        }

        if(runAsEnabled){
            code += '\t\tId batchJobId;\n';
            code += '\t\tSystem.runAs(runAsUser){\n';
            code += '\t\tbatchJobId = Database.executeBatch(\n';
        }
        else{
            code += '\t\tId batchJobId = Database.executeBatch(\n';
        }

        code +=
            '\t\t\t' +
            DynamicSOQLAnalyzer.defaultConstructorCall(
                className,
                classBody
            ) +
            ',\n';

        code +=
            '\t\t\t200\n';

        code += '\t\t);\n';

        if(runAsEnabled){
            code += '\t\t}\n';
        }

        code += '\n';
        code += '\t\tTest.stopTest();\n';

        /*
        * --------------------------------------------------------
        * Batch job assertion.
        * --------------------------------------------------------
        */
        code += '\n';
        code += '\t\tAssert.isNotNull(batchJobId, \'Batch job should be created\');\n';

        /*
        * --------------------------------------------------------
        * Async job verification.
        * --------------------------------------------------------
        */
        code += '\n';
        code += '\t\tAsyncApexJob batchJob = [SELECT Id, Status, NumberOfErrors FROM AsyncApexJob WHERE Id = :batchJobId WITH SYSTEM_MODE];\n';
        code += '\n';
        code += '\t\tAssert.areEqual(\'Completed\', batchJob.Status,\'Batch should complete successfully\');\n';
        code += '\n';
        code += '\t\tAssert.areEqual(0, batchJob.NumberOfErrors, \'Batch should not have execution errors\');\n';

        /*
        * executeMethod currently only tells us that
        * execute() exists. Actual execution happens automatically
        * during Test.stopTest().
        */
        if(executeMethod != null){
            code += '\n\t\t// execute() is invoked automatically by Test.stopTest().\n';
        }
        code += '\t}\n';

        return code;
    }

    // ============================================================
    // SCHEDULER CLASS
    // ============================================================
    private static String buildSchedulerTest(
        String className,
        List<MethodInfo> methods
    ){

        String code = '';

        MethodInfo executeMethod =
            findMethod(
                methods,
                'execute'
            );

        code += '\n';
        code += '\t@IsTest\n';
        code += '\tstatic void test_scheduler_execution(){\n';

        code += '\n';
        if(runAsEnabled){
            code += '\t\tUser runAsUser = getRunAsUser();\n';
        }
        code += '\t\tTest.startTest();\n';

        code += '\n';
        if(runAsEnabled){
            code += '\t\tString jobId;\n';
            code += '\t\tSystem.runAs(runAsUser){\n';
            code += '\t\t\tjobId = System.schedule(\'Test ' + className + '\', \'0 0 0 1 1 ? 2099\', new ' + className + '());\n';
            code += '\t\t}\n';
        }
        else{
            code += '\t\tString jobId = System.schedule(\'Test ' + className + '\', \'0 0 0 1 1 ? 2099\', new ' + className + '());\n';
        }

        code += '\n';
        code += '\t\tTest.stopTest();\n';

        code += '\n';
        code += '\t\tAssert.isNotNull(jobId);\n';

        /*
         * execute() exists.
         * Actual execute() automatically runs when
         * Test.stopTest() is called.
         */
        if(executeMethod != null){
            code += '\n';
            code += '\t\tCronTrigger cronJob = [SELECT Id, CronJobDetail.Name FROM CronTrigger WHERE Id = :jobId WITH SYSTEM_MODE];\n';

            code += '\n';
            code += '\t\tAssert.isNotNull(cronJob);\n';
        }

        code += '\t}\n';

        return code;
    }

    // ============================================================
    // FIND METHOD
    // ============================================================
    private static MethodInfo findMethod(
        List<MethodInfo> methods,
        String methodName
    ){

        if(methods == null){
            return null;
        }

        for(MethodInfo methodInfo : methods){

            if(
                methodInfo != null &&
                methodInfo.methodName == methodName
            ){

                return methodInfo;
            }
        }

        return null;
    }

    // ============================================================
    // CLASS DETECTION
    // ============================================================
    private static Boolean isBatchClass(
        String classBody
    ){

        if(String.isBlank(classBody)){
            return false;
        }

        String normalized =
            classBody
                .replace('\n', ' ')
                .replace('\r', ' ')
                .replace('\t', ' ')
                .toLowerCase();

        return normalized.contains(
            'database.batchable'
        );
    }

    private static Boolean isSchedulerClass(
        String classBody
    ){

        if(String.isBlank(classBody)){
            return false;
        }

        String normalized =
            classBody
                .replace('\n', ' ')
                .replace('\r', ' ')
                .replace('\t', ' ')
                .toLowerCase();

        return normalized.contains(
            'implements schedulable'
        );
    }

    // ============================================================
    // CALLOUT
    // ============================================================
    private static Boolean hasCalloutMethods(
        List<MethodInfo> methods
    ){

        if(methods == null){
            return false;
        }

        for(MethodInfo methodInfo : methods){

            if(
                methodInfo != null &&
                methodInfo.hasCallout == true
            ){

                return true;
            }
        }

        return false;
    }

    // ============================================================
    // HTTP MOCK
    // ============================================================
    private static String buildHttpCalloutMock(){

        List<String> lines = new List<String>{
            '',
            '\tprivate class GeneratedHttpCalloutMock implements HttpCalloutMock {',
            '\t\tprivate Integer statusCode;',
            '\t\tprivate String responseBody;',
            '\t\tprivate Boolean throwError;',
            '',
            '\t\tpublic GeneratedHttpCalloutMock(){',
            '\t\t\tthis(200, null, false);',
            '\t\t}',
            '',
            '\t\tpublic GeneratedHttpCalloutMock(Integer statusCode, String responseBody, Boolean throwError){',
            '\t\t\tthis.statusCode = statusCode;',
            '\t\t\tthis.responseBody = responseBody;',
            '\t\t\tthis.throwError = throwError;',
            '\t\t}',
            '',
            '\t\tpublic HttpResponse respond(HttpRequest req) {',
            '\t\t\tif(throwError == true){',
            '\t\t\t\tthrow new CalloutException(\'Mock callout failure\');',
            '\t\t\t}',
            '\t\t\tHttpResponse res = new HttpResponse();',
            '\t\t\tres.setStatusCode(statusCode);',
            '\t\t\tres.setHeader(\'Content-Type\', \'application/json\');',
            '\t\t\tres.setBody(responseBody != null ? responseBody : ' +
                '\'{"output":[{"content":[{"type":"output_text","text":"Test response"}]}]}\');',
            '\t\t\treturn res;',
            '\t\t}',
            '\t}',
            ''
        };

        return String.join(lines, '\n');
    }

    // ============================================================
    // APEX TRIGGER
    // ============================================================
    /*
     * There is no separate parser/data builder for triggers. The trigger body is turned
     * into a "synthetic method" and the existing pipeline is reused:
     *   MethodAnalyzer -> ScenarioBuilder -> TestDataBuilder -> CodeWriter
     * Only the method call is replaced by DML (insert/update/delete/undelete).
     *
     * relatedClassBodies: bodies of the handler class(es) the trigger calls
     * (name -> body). The handler's if-conditions also become scenarios.
     */
    public class TriggerDefinition {
        public String triggerName;
        public String objectName;
        public Set<String> events = new Set<String>();   // 'before insert', 'after update' ...
        public String block;                              // { ... } trigger body
    }

    public static TriggerDefinition parseTrigger(String triggerBody){

        if(String.isBlank(triggerBody)){
            return null;
        }

        String source = triggerBody
            .replaceAll('(?s)/\\*.*?\\*/', ' ')
            .replaceAll('(?m)//.*$', ' ');

        Matcher m = Pattern.compile(
            '(?is)\\btrigger\\s+([A-Za-z_][A-Za-z0-9_]*)\\s+on\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*\\(([^)]*)\\)\\s*\\{'
        ).matcher(source);

        if(!m.find()){
            return null;
        }

        TriggerDefinition def = new TriggerDefinition();
        def.triggerName = m.group(1);
        def.objectName = m.group(2);

        for(String evt : m.group(3).split(',')){
            String normalized = evt.trim().toLowerCase().replaceAll('\\s+', ' ');
            if(String.isNotBlank(normalized)){
                def.events.add(normalized);
            }
        }

        Integer open = m.end() - 1;
        Integer close = triggerClosingBrace(source, open);
        def.block = close > open
            ? source.substring(open, close + 1)
            : source.substring(open);

        // Use the exact API name (case) from the describe
        Schema.SObjectType sType = Schema.getGlobalDescribe().get(def.objectName);
        if(sType != null){
            def.objectName = sType.getDescribe().getName();
        }

        return def;
    }

    public static Boolean isTrigger(String body){
        return String.isNotBlank(body) &&
            Pattern.compile('(?is)^\\s*(/\\*.*?\\*/\\s*|//[^\\n]*\\n\\s*)*trigger\\s+\\w+\\s+on\\s+\\w+').matcher(body).find();
    }

    public static String buildTrigger(String triggerName, String triggerBody){
        return buildTrigger(triggerName, triggerBody, null);
    }

    public static String buildTrigger(
        String triggerName,
        String triggerBody,
        Map<String, String> relatedClassBodies
    ){

        TriggerDefinition def = parseTrigger(triggerBody);

        if(def == null){
            throw new IllegalArgumentException('Trigger header not found: ' + triggerName);
        }

        if(!Schema.getGlobalDescribe().containsKey(def.objectName)){
            throw new IllegalArgumentException('Trigger object not supported: ' + def.objectName);
        }

        MethodInfo methodInfo = buildTriggerMethodInfo(def, relatedClassBodies);
        List<MethodInfo> methods = new List<MethodInfo>{ methodInfo };

        // Same class context as build()
        TestDataBuilder.setClassContext(methods, triggerBody);
        RestTestBuilder.configure(triggerBody);
        TypeQualifier.configure(triggerName, triggerBody);
        MethodCodeBuilder.reset();

        for(ParameterInfo p : methodInfo.parameters){
            p.type = TypeQualifier.qualify(p.type);
        }

        Schema.DescribeSObjectResult describe =
            Schema.getGlobalDescribe().get(def.objectName).getDescribe();

        Boolean hasInsert   = hasEvent(def, 'insert');
        Boolean hasUpdate   = hasEvent(def, 'update');
        Boolean hasDelete   = hasEvent(def, 'delete') && describe.isDeletable();
        Boolean hasUndelete = hasEvent(def, 'undelete') && describe.isDeletable() && describe.isUndeletable();

        // With addError / throw the record may not be saved: no strict assert
        String lowered = methodInfo.methodBody == null ? '' : methodInfo.methodBody.toLowerCase();
        Boolean mayBlock = lowered.contains('adderror') || lowered.contains('throw ');

        List<ScenarioInfo> scenarios = ScenarioBuilder.build(methodInfo);
        if(scenarios.isEmpty()){
            ScenarioInfo base = new ScenarioInfo();
            base.name = 'Default';
            scenarios.add(base);
        }

        Boolean callout = hasCalloutMethods(methods);
        String obj = def.objectName;

        String code = '';
        code += '@IsTest\n';
        code += 'private class ' + triggerName + SetupConstants.TEST_SUFFIX + ' {\n\n';

        /*
         * OptAllOrNone = false on the trigger object: if the trigger calls addError
         * the test does not fail, the error goes to dmlErrors. Parent records are inserted normally.
         */
        code += '\tprivate static List<Database.Error> dmlErrors = new List<Database.Error>();\n\n';
        code += '\tprivate static Database.DMLOptions prepare(SObject record){\n';
        code += '\t\tDatabase.DMLOptions options = new Database.DMLOptions();\n';
        code += '\t\toptions.DuplicateRuleHeader.allowSave = true;\n';
        code += '\t\toptions.DuplicateRuleHeader.runAsCurrentUser = true;\n';
        code += '\t\t// Trigger object: partial success (addError does not fail the test)\n';
        code += '\t\toptions.OptAllOrNone = record.getSObjectType() != ' + obj + '.SObjectType;\n';
        code += '\t\treturn options;\n';
        code += '\t}\n\n';
        code += '\tprivate static void collect(Database.SaveResult result){\n';
        code += '\t\tif(result != null && !result.isSuccess()){ dmlErrors.addAll(result.getErrors()); }\n';
        code += '\t}\n\n';
        code += '\tprivate static void generatedInsert(SObject record){\n';
        code += '\t\tcollect(Database.insert(record, prepare(record), AccessLevel.SYSTEM_MODE));\n';
        code += '\t}\n\n';
        code += '\tprivate static void generatedUpdate(SObject record){\n';
        code += '\t\tcollect(Database.update(record, prepare(record), AccessLevel.SYSTEM_MODE));\n';
        code += '\t}\n\n';
        code += '\tprivate static List<SObject> withIds(List<SObject> records){\n';
        code += '\t\tList<SObject> result = new List<SObject>();\n';
        code += '\t\tSet<Id> seen = new Set<Id>();\n';
        code += '\t\tfor(SObject record : records){\n';
        code += '\t\t\tif(record != null && record.Id != null && seen.add(record.Id)){ result.add(record); }\n';
        code += '\t\t}\n';
        code += '\t\treturn result;\n';
        code += '\t}\n';

        if(hasInsert){
            code += buildTriggerDmlTest('insert', def, methodInfo, scenarios, callout, mayBlock);
            code += buildTriggerBulkTest(def, methodInfo, scenarios, callout, hasUpdate);
        }
        if(hasUpdate){
            code += buildTriggerDmlTest('update', def, methodInfo, scenarios, callout, mayBlock);
        }
        if(hasDelete){
            code += buildTriggerDmlTest('delete', def, methodInfo, scenarios, callout, mayBlock);
        }
        if(hasUndelete){
            code += buildTriggerDmlTest('undelete', def, methodInfo, scenarios, callout, mayBlock);
        }

        if(callout){
            code += buildHttpCalloutMock();
        }

        code += '}';
        return code;
    }

    /*
     * Trigger + handler body -> one MethodInfo.
     * Loop variables like for(Account acc : Trigger.new) become SObject parameters,
     * so FieldUsageAnalyzer / ConditionAnalyzer / TestDataBuilder
     * handle them like normal method parameters.
     */
    @TestVisible
    private static MethodInfo buildTriggerMethodInfo(
        TriggerDefinition def,
        Map<String, String> relatedClassBodies
    ){

        String combined = def.block;
        String extra = collectHandlerBodies(def.block, relatedClassBodies);

        if(String.isNotBlank(extra)){
            // add the handler bodies before the closing brace
            combined = def.block.substring(0, def.block.lastIndexOf('}')) + '\n' + extra + '\n}';
        }

        List<String> params = new List<String>();
        Set<String> names = new Set<String>();

        Matcher loops = Pattern.compile(
            '(?i)\\bfor\\s*\\(\\s*([A-Za-z_][A-Za-z0-9_.]*)\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*:'
        ).matcher(combined);

        while(loops.find()){
            String type = loops.group(1);
            String name = loops.group(2);
            if(type.equalsIgnoreCase(def.objectName) && names.add(name.toLowerCase())){
                params.add(def.objectName + ' ' + name);
            }
        }

        if(params.isEmpty()){
            params.add(def.objectName + ' record');
        }

        String methodName = 'trigger_' + def.triggerName;
        String synthetic =
            'public static void ' + methodName + '(' + String.join(params, ', ') + ')' + combined;

        List<MethodInfo> analyzed = MethodAnalyzer.analyze(synthetic);
        MethodInfo info = null;

        for(MethodInfo mi : analyzed){
            if(mi != null && mi.methodName == methodName){
                info = mi;
                break;
            }
        }

        if(info == null){
            info = new MethodInfo();
            info.methodName = methodName;
            info.returnType = 'void';
            info.methodBody = combined;

            // Even if parsing fails, record parameters are needed (for data generation)
            for(String declaration : params){
                List<String> parts = declaration.split(' ');
                ParameterInfo p = new ParameterInfo();
                p.type = parts[0];
                p.name = parts[1];
                info.parameters.add(p);
            }
        }

        // Context conditions like Trigger.isInsert / Trigger.isBefore cannot be controlled by data
        List<ConditionInfo> kept = new List<ConditionInfo>();
        for(ConditionInfo c : info.conditions){
            if(c != null && !isTriggerContextCondition(c)){
                kept.add(c);
            }
        }
        info.conditions = kept;

        return info;
    }

    private static Boolean isTriggerContextCondition(ConditionInfo c){

        if(c.isCompoundCondition == true && c.childConditions != null && !c.childConditions.isEmpty()){
            for(ConditionInfo child : c.childConditions){
                if(child != null && !isTriggerContextCondition(child)){
                    return false;
                }
            }
            return true;
        }

        if(String.isNotBlank(c.targetVariable) && c.targetVariable.equalsIgnoreCase('Trigger')){
            return true;
        }

        return String.isNotBlank(c.expression) &&
            Pattern.matches('(?is)\\s*!?\\s*Trigger\\s*\\.\\s*\\w+\\s*', c.expression);
    }

    /*
     * Bodies of the handler methods the trigger calls (Handler.onBeforeInsert(...),
     * handler.run()), and of methods called inside that class.
     */
    private static String collectHandlerBodies(String triggerBlock, Map<String, String> relatedClassBodies){

        if(relatedClassBodies == null || relatedClassBodies.isEmpty() || String.isBlank(triggerBlock)){
            return '';
        }

        List<String> parts = new List<String>();

        for(String className : relatedClassBodies.keySet()){

            String body = relatedClassBodies.get(className);
            if(String.isBlank(body)){
                continue;
            }

            List<MethodInfo> methods = MethodAnalyzer.analyze(body);
            Set<String> included = new Set<String>();
            String scope = triggerBlock;
            Boolean changed = true;
            Integer guard = 0;

            while(changed && guard < 10){
                changed = false;
                guard++;

                for(MethodInfo mi : methods){
                    if(mi == null || String.isBlank(mi.methodName) || String.isBlank(mi.methodBody)){
                        continue;
                    }
                    if(included.contains(mi.methodName.toLowerCase())){
                        continue;
                    }
                    if(Pattern.compile('(?i)\\b' + mi.methodName + '\\s*\\(').matcher(scope).find()){
                        included.add(mi.methodName.toLowerCase());
                        parts.add(mi.methodBody);
                        scope += '\n' + mi.methodBody;
                        changed = true;
                    }
                }
            }
        }

        return String.join(parts, '\n');
    }

    private static Boolean hasEvent(TriggerDefinition def, String dml){
        return def.events.contains('before ' + dml) || def.events.contains('after ' + dml);
    }

    /*
     * One test method: records of all scenarios (TestDataBuilder) + DML.
     *   insert   : records are created inside Test.startTest() (fires the insert trigger)
     *   update   : records are created first, then updated with another scenario's values
     *   delete   : records are created first, then deleted
     *   undelete : records are created + deleted, then undeleted
     */
    private static String buildTriggerDmlTest(
        String dml,
        TriggerDefinition def,
        MethodInfo methodInfo,
        List<ScenarioInfo> scenarios,
        Boolean callout,
        Boolean mayBlock
    ){

        String obj = def.objectName;
        CodeWriter writer = new CodeWriter();
        writer.blankLine();
        writer.indent();
        writer.addLine('@IsTest');
        writer.openBlock('static void test_' + dml + '(){');

        if(callout){
            writer.addLine('Test.setMock(HttpCalloutMock.class, new GeneratedHttpCalloutMock());');
        }

        if(dml == 'insert'){
            writer.addLine('Test.startTest();');
        }

        TestDataBuilder.resetRecordCache();

        List<GeneratedObjectTracker> trackers = new List<GeneratedObjectTracker>();
        List<List<String>> argumentLists = new List<List<String>>();
        List<String> recordVars = new List<String>();
        Set<String> seenVars = new Set<String>();

        Integer index = 1;
        for(ScenarioInfo scenario : scenarios){
            writer.addLine('// ===== Scenario ' + index + ' : ' + scenario.name + ' =====');
            GeneratedObjectTracker tracker = new GeneratedObjectTracker();
            List<String> args = TestDataBuilder.build(writer, methodInfo, tracker, scenario, index);
            trackers.add(tracker);
            argumentLists.add(args);

            for(Integer i = 0; i < args.size() && i < methodInfo.parameters.size(); i++){
                if(methodInfo.parameters[i].type == obj && seenVars.add(args[i])){
                    recordVars.add(args[i]);
                }
            }
            index++;
        }

        if(recordVars.isEmpty()){
            writer.addLine('// No ' + obj + ' record could be generated for this trigger.');
            if(dml == 'insert'){
                writer.addLine('Test.stopTest();');
            }
            writer.closeBlock();
            return writer.build() + '\n';
        }

        writer.addLine('List<' + obj + '> records = new List<' + obj + '>{ ' + String.join(recordVars, ', ') + ' };');

        if(dml == 'insert'){
            writer.addLine('Test.stopTest();');
            writer.blankLine();
            addSavedAssertion(writer, obj, mayBlock, 'records.size()');
        }
        else if(dml == 'update'){
            writer.blankLine();
            writer.addLine('Test.startTest();');

            /*
             * Give scenario i's record the values of scenario i+1, so conditions on
             * "did the field change" (old vs new) are covered too.
             */
            Set<String> updated = new Set<String>();
            Integer count = scenarios.size();

            for(Integer s = 0; s < count; s++){
                List<String> args = argumentLists[s];
                ScenarioInfo partner = scenarios[Math.mod(s + 1, count)];

                for(Integer i = 0; i < args.size() && i < methodInfo.parameters.size(); i++){
                    ParameterInfo param = methodInfo.parameters[i];
                    if(param.type != obj || !updated.add(args[i])){
                        continue;
                    }

                    Boolean changed = count > 1 &&
                        TestDataBuilder.applyScenarioUpdate(writer, methodInfo, param, args[i], trackers[s], partner);

                    if(!changed){
                        writer.addUpdate(args[i]);
                    }
                }
            }

            writer.addLine('Test.stopTest();');
            writer.blankLine();
            addSavedAssertion(writer, obj, mayBlock, 'savedRecords.size()');
        }
        else if(dml == 'delete'){
            writer.blankLine();
            writer.addLine('List<SObject> toDelete = withIds(records);');
            writer.addLine('Test.startTest();');
            writer.openBlock('for(Database.DeleteResult result : Database.delete(toDelete, false, AccessLevel.SYSTEM_MODE)){');
            writer.addLine('if(!result.isSuccess()){ dmlErrors.addAll(result.getErrors()); }');
            writer.closeBlock();
            writer.addLine('Test.stopTest();');
            writer.blankLine();
            if(mayBlock){
                writer.addLine('// Trigger addError thi delete rokay shake: count range check');
                writer.addLine('Assert.isTrue([SELECT COUNT() FROM ' + obj + ' WHERE Id IN :toDelete WITH SYSTEM_MODE] <= toDelete.size());');
            }
            else{
                writer.addLine('Assert.areEqual(0, [SELECT COUNT() FROM ' + obj + ' WHERE Id IN :toDelete WITH SYSTEM_MODE], \'Records should be deleted. Trigger errors: \' + dmlErrors);');
            }
        }
        else if(dml == 'undelete'){
            writer.blankLine();
            writer.addLine('List<SObject> deleted = withIds(records);');
            writer.openBlock('for(Database.DeleteResult result : Database.delete(deleted, false, AccessLevel.SYSTEM_MODE)){');
            writer.addLine('if(!result.isSuccess()){ dmlErrors.addAll(result.getErrors()); }');
            writer.closeBlock();
            writer.addLine('Test.startTest();');
            writer.openBlock('for(Database.UndeleteResult result : Database.undelete(deleted, false, AccessLevel.SYSTEM_MODE)){');
            writer.addLine('if(!result.isSuccess()){ dmlErrors.addAll(result.getErrors()); }');
            writer.closeBlock();
            writer.addLine('Test.stopTest();');
            writer.blankLine();
            if(mayBlock){
                writer.addLine('Assert.isTrue([SELECT COUNT() FROM ' + obj + ' WHERE Id IN :deleted WITH SYSTEM_MODE] <= deleted.size());');
            }
            else{
                writer.addLine('Assert.areEqual(deleted.size(), [SELECT COUNT() FROM ' + obj + ' WHERE Id IN :deleted WITH SYSTEM_MODE], \'Records should be restored. Trigger errors: \' + dmlErrors);');
            }
        }

        writer.closeBlock();
        return writer.build() + '\n';
    }

    /*
     * 200 records in one DML (checks that the trigger is bulk-safe).
     * The default scenario's record is cloned.
     */
    private static String buildTriggerBulkTest(
        TriggerDefinition def,
        MethodInfo methodInfo,
        List<ScenarioInfo> scenarios,
        Boolean callout,
        Boolean alsoUpdate
    ){

        String obj = def.objectName;
        CodeWriter writer = new CodeWriter();
        writer.blankLine();
        writer.indent();
        writer.addLine('@IsTest');
        writer.openBlock('static void test_bulk(){');

        if(callout){
            writer.addLine('Test.setMock(HttpCalloutMock.class, new GeneratedHttpCalloutMock());');
        }

        TestDataBuilder.resetRecordCache();
        List<String> args = TestDataBuilder.build(writer, methodInfo, new GeneratedObjectTracker(), scenarios[0], 1);

        String template = null;
        for(Integer i = 0; i < args.size() && i < methodInfo.parameters.size(); i++){
            if(methodInfo.parameters[i].type == obj){
                template = args[i];
                break;
            }
        }

        if(template == null){
            writer.addLine('// No ' + obj + ' record could be generated for bulk test.');
            writer.closeBlock();
            return writer.build() + '\n';
        }

        writer.addLine('List<' + obj + '> bulkRecords = new List<' + obj + '>();');
        writer.openBlock('for(Integer i = 0; i < 200; i++){');
        writer.addLine('bulkRecords.add(' + template + '.clone(false, true, false, false));');
        writer.closeBlock();

        writer.addLine('Test.startTest();');
        writer.openBlock('for(Database.SaveResult result : Database.insert(bulkRecords, false, AccessLevel.SYSTEM_MODE)){');
        writer.addLine('collect(result);');
        writer.closeBlock();

        if(alsoUpdate){
            writer.openBlock('for(Database.SaveResult result : Database.update(withIds(bulkRecords), false, AccessLevel.SYSTEM_MODE)){');
            writer.addLine('collect(result);');
            writer.closeBlock();
        }

        writer.addLine('Test.stopTest();');
        writer.blankLine();
        writer.addLine('List<SObject> bulkSaved = withIds(bulkRecords);');
        writer.addLine('Integer saved = [SELECT COUNT() FROM ' + obj + ' WHERE Id IN :bulkSaved WITH SYSTEM_MODE];');
        writer.addLine('Assert.isTrue(saved > 0 || !dmlErrors.isEmpty(), \'Bulk DML should save records or return trigger errors\');');

        writer.closeBlock();
        return writer.build() + '\n';
    }

    private static void addSavedAssertion(CodeWriter writer, String obj, Boolean mayBlock, String expected){
        writer.addLine('List<SObject> savedRecords = withIds(records);');
        writer.addLine('Integer saved = [SELECT COUNT() FROM ' + obj + ' WHERE Id IN :savedRecords WITH SYSTEM_MODE];');
        if(mayBlock){
            writer.addLine('// The trigger may addError/throw: saved or error, both are valid');
            writer.addLine('Assert.isTrue(saved > 0 || !dmlErrors.isEmpty(), \'Trigger should save records or return an error\');');
        }
        else{
            writer.addLine('Assert.areEqual(' + expected + ', saved, \'Unexpected trigger errors: \' + dmlErrors);');
        }
    }

    private static Integer triggerClosingBrace(String source, Integer open){
        Integer depth = 0;
        Boolean inString = false;
        for(Integer i = open; i < source.length(); i++){
            String ch = source.substring(i, i + 1);
            if(ch == '\'' && (i == 0 || source.substring(i - 1, i) != '\\')){
                inString = !inString;
            }
            if(inString){
                continue;
            }
            if(ch == '{'){
                depth++;
            }
            else if(ch == '}'){
                depth--;
                if(depth == 0){
                    return i;
                }
            }
        }
        return -1;
    }
}