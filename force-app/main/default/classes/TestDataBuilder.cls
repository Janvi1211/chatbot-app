// Design rules (class/method size, complexity) intentionally suppressed: large code-generator class.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class TestDataBuilder {

    private static Map<String, Schema.SObjectType> globalDescribe;

    private static Map<String, Schema.SObjectType> getGlobalDescribe() {
        if (globalDescribe == null) {
            globalDescribe = Schema.getGlobalDescribe();
        }

        return globalDescribe;
    }

    /*
     * Index of the current scenario. generateObject() adds this index
     * as a suffix to object variables (account -> account1), so variable names do not clash
     * when one test method holds the data setup of all scenarios.
     */
    private static Integer currentScenarioIndex;

    // Class context (for inline helper methods and static final constants)
    private static List<MethodInfo> classMethods;
    private static String classSource;

    // Final parameter values of the current scenario (not unquoted, same as the scenario)
    private static Map<String, String> currentParamValues = new Map<String, String>();

    // parent object -> (field -> Apex value), from relationship conditions of child queries
    private static Map<String, Map<String, String>> relationshipValues =
        new Map<String, Map<String, String>>();

    private static Map<String, String> paramRecordVars = new Map<String, String>();
    private static Set<String> generatedObjectNames = new Set<String>();
    /*
     * Called once at the start of TestClassBuilder.build():
     * TestDataBuilder.setClassContext(methods, classBody);
     */
    public static void setClassContext(List<MethodInfo> methods, String classBody){
        classMethods = methods;
        classSource = classBody;
        defaultValueCounter = new Map<String, Integer>();
    }

    /*
     * Duplicate Rules (Contact / Lead / Account): if every record has the same 'Test' / 'test@example.com'
     * the insert fails with DUPLICATES_DETECTED (allowSave does not help with Block rules).
     * So default values (not from a scenario / query) are made unique per record:
     *   1st record: original, then 'Test 2', 'test2@example.com', '9999999992' ...
     */
    private static Map<String, Integer> defaultValueCounter = new Map<String, Integer>();
    private static final Set<String> DUPLICATE_MATCH_FIELDS = new Set<String>{
        'name', 'firstname', 'lastname', 'email', 'phone', 'mobilephone', 'company', 'website', 'title'
    };

    /*
     * The generator's sample values for '!= null' / '!=' conditions ('generated@example.com', 'GeneratedValue')
     * are not tied to any parameter, so they can be made unique too (no Duplicate Rule hit).
     */
    private static Boolean isFreePlaceholder(String value){
        return value == '\'generated@example.com\'' || value == '\'GeneratedValue\'';
    }

    private static String makeUniquePlaceholder(String objectName, String fieldName, String value){
        if(!isFreePlaceholder(value)){
            return value;
        }
        AssignmentInfo info = new AssignmentInfo();
        info.fieldApiName = fieldName;
        info.fieldType = value.contains('@') ? Schema.DisplayType.Email : Schema.DisplayType.String;
        return makeUniqueDefault(objectName, info, value);
    }

    private static String makeUniqueDefault(String objectName, AssignmentInfo field, String value){
        if(field == null || String.isBlank(field.fieldApiName) || String.isBlank(value)){
            return value;
        }
        if(!DUPLICATE_MATCH_FIELDS.contains(field.fieldApiName.toLowerCase())){
            return value;
        }
        // Plain literal values only: 'xxx' (no expressions / concatenation)
        if(value.length() < 2 || !value.startsWith('\'') || !value.endsWith('\'') || value.substring(1, value.length() - 1).contains('\'')){
            return value;
        }

        String key = objectName + '.' + field.fieldApiName.toLowerCase();
        Integer count = defaultValueCounter.containsKey(key) ? defaultValueCounter.get(key) + 1 : 1;
        defaultValueCounter.put(key, count);

        if(count == 1){
            return value;
        }

        String raw = value.substring(1, value.length() - 1);
        String suffix = String.valueOf(count);
        String unique;

        if(field.fieldType == Schema.DisplayType.Email && raw.contains('@')){
            unique = raw.substringBefore('@') + suffix + '@' + raw.substringAfter('@');
        }
        else if(field.fieldType == Schema.DisplayType.Phone){
            unique = raw.length() > suffix.length() ? raw.substring(0, raw.length() - suffix.length()) + suffix : raw + suffix;
        }
        else if(field.fieldType == Schema.DisplayType.Url){
            unique = raw + '/' + suffix;
        }
        else{
            unique = raw + ' ' + suffix;
        }

        return '\'' + unique + '\'';
    }
    private static Map<String, String> recordSignatureToVariable = new Map<String, String>();

    // ============================================================
    // PUBLIC ENTRY
    // ============================================================
    public static List<String> build(
        CodeWriter writer,
        MethodInfo methodInfo,
        GeneratedObjectTracker tracker,
        ScenarioInfo scenario,
        Integer scenarioIndex
    ){

        if(methodInfo == null){
            return new List<String>();
        }

        relationshipValues = new Map<String, Map<String, String>>();
        paramRecordVars = new Map<String,String>(); 
        generatedObjectNames = new Set<String>();
        List<QueryInfo> originalQueries = methodInfo.queries;

        try{
            // 1. bound to a picklist field: give the parameter a valid picklist value
            alignParameterValues(methodInfo, scenario);

            // 2. final parameter values (scenario or default)
            currentParamValues = effectiveParamValues(methodInfo, scenario);

            // 3. resolve this scenario's dynamic query and add it to the queries
            methodInfo.queries = withScenarioQueries(methodInfo, originalQueries);

            return buildInternal(writer, methodInfo, tracker, scenario, scenarioIndex);
        }
        finally{
            methodInfo.queries = originalQueries;
        }
    }

    private static List<String> buildInternal(
        CodeWriter writer,
        MethodInfo methodInfo,
        GeneratedObjectTracker tracker,
        ScenarioInfo scenario,
        Integer scenarioIndex
    ){

        currentScenarioIndex = scenarioIndex;

        List<String> arguments = new List<String>();

        if(methodInfo == null || methodInfo.parameters == null){
            return arguments;
        }

        for(ParameterInfo param : methodInfo.parameters){
            String special = buildSpecialArgument(writer, methodInfo, param, tracker, scenario, scenarioIndex);

            if(special != null){
                arguments.add(special);
                continue;
            }
            // ------------------------------------------------------------
            // Id parameter (find the object from the SOQL bind variable)
            // ------------------------------------------------------------
            if(param.type == 'Id'){

                String objectName =
                    getObjectForParameter(methodInfo, param.name);

                if(String.isNotBlank(objectName)){

                    ObjectBuildInfo buildInfo =
                        ObjectBuildInfoBuilder.build(objectName, methodInfo);

                    if(buildInfo != null){

                        buildInfo.parameterName = param.name;
                        buildInfo.variableName = param.name + 'Record';
                        String variableName =
                            generateObject(
                                writer,
                                methodInfo,
                                buildInfo,
                                tracker,
                                scenario
                            );

                        tracker.registerParameterVariable(param.name, variableName);
                        paramRecordVars.put(param.name, variableName);
                        arguments.add(variableName + '.Id');

                        continue;
                    }
                }
            }

            // ------------------------------------------------------------
            // SObject parameter
            // ------------------------------------------------------------
            if(getGlobalDescribe().containsKey(param.type)){

                ObjectBuildInfo buildInfo =
                    ObjectBuildInfoBuilder.build(param.type, methodInfo);

                if(buildInfo != null){

                    buildInfo.parameterName = param.name;
                    buildInfo.variableName = param.name;

                    String generated =
                        generateObject(
                            writer,
                            methodInfo,
                            buildInfo,
                            tracker,
                            scenario
                        );

                    arguments.add(
                        String.isNotBlank(generated)
                            ? generated
                            : param.name
                    );

                    continue;
                }
            }

            // ------------------------------------------------------------
            // List<> / Set<> / Map<> parameter
            // ------------------------------------------------------------
            String collectionArgument =
                buildCollectionArgument(
                    writer,
                    methodInfo,
                    param,
                    tracker,
                    scenario,
                    scenarioIndex
                );

            if(collectionArgument != null){
                arguments.add(collectionArgument);
                continue;
            }

            // ------------------------------------------------------------
            // Primitive parameter
            // ------------------------------------------------------------
            String value;

            // Only String parameters passed to JSON.deserialize get JSON
            if(param.type == 'String' && isDeserializedParam(methodInfo, param.name)){
                value = DefaultValueProvider.getJsonResponse();

                tracker.registerParameterVariable(
                    param.name,
                    param.name + scenarioIndex
                );
            } else if (scenario != null && scenario.parameterValues != null && scenario.parameterValues.containsKey(param.name)){
                value = scenario.parameterValues.get(param.name);
            } else {
                value = DefaultValueProvider.getValue(param.type);
                if(param.type == 'String' && Pattern.matches('(?i)s?object(name|type)?', param.name)){
                    value = 'Account';
                }
            }

            value = sanitizeValue(param.type, value);

            String variableName = param.name + scenarioIndex;

            writer.addLine(
                param.type +
                ' ' +
                variableName +
                ' = ' +
                formatValue(param.type, value) +
                ';'
            );

            writer.blankLine();

            arguments.add(variableName);
        }

        if(skipQueryRecords != true){
            generateQueryRecords(writer, methodInfo, tracker, scenario);
        }
        return arguments;
    }

    // ============================================================
    // PARAMETER VALUES / DYNAMIC QUERY SUPPORT
    // ============================================================

    /*
     * Final value of primitive parameters (from the scenario if present, otherwise the default).
     * DynamicQueryResolver gets the same values, so the query and the record use the same value.
     */
    private static Map<String, String> effectiveParamValues(MethodInfo m, ScenarioInfo scenario){

        Map<String, String> values = new Map<String, String>();

        if(m == null || m.parameters == null){
            return values;
        }

        for(ParameterInfo p : m.parameters){

            if(p == null || String.isBlank(p.name) || String.isBlank(p.type)){
                continue;
            }

            String type = p.type.toLowerCase();
            Boolean isText = type == 'string';

            if(
                !isText && type != 'integer' && type != 'long' &&
                type != 'double' && type != 'decimal' && type != 'boolean'
            ){
                continue;
            }

            String value =
                (
                    scenario != null &&
                    scenario.parameterValues != null &&
                    scenario.parameterValues.containsKey(p.name)
                )
                ? scenario.parameterValues.get(p.name)
                : DefaultValueProvider.getValue(p.type);

            if(value == null || value == 'null'){
                values.put(p.name, null);
            }
            else if(isText || Pattern.matches('(?i)-?\\d+(\\.\\d+)?|true|false', value.trim())){
                values.put(p.name, value);
            }
        }

        return values;
    }

    /*
     * If the method uses Database.query / queryWithBinds / getQueryLocator / countQuery,
     * build the final SOQL from this scenario's values and add it to the queries.
     */
    private static List<QueryInfo> withScenarioQueries(MethodInfo m, List<QueryInfo> original){

        if(
            m == null ||
            String.isBlank(m.methodBody) ||
            !Pattern.compile(
                '(?is)Database\\s*\\.\\s*(?:query|querywithbinds|getquerylocator|countquery)\\s*\\('
            ).matcher(m.methodBody).find()
        ){
            return original;
        }

        List<QueryInfo> resolved =
            DynamicQueryResolver.resolve(m, currentParamValues, classMethods, classSource);

        if(resolved.isEmpty()){
            return original;
        }

        List<QueryInfo> result = new List<QueryInfo>();

        if(original != null){
            for(QueryInfo q : original){
                if(q != null && q.isDynamic != true){
                    result.add(q);   // keep the static query, drop the old dynamic (default) one
                }
            }
        }

        result.addAll(resolved);

        return result;
    }

    /*
     * With WHERE Industry = :industry and Industry a picklist, 'Test Value' is not valid.
     * Give the parameter itself a valid picklist value, so the parameter and the record match.
     * For dynamic queries a sentinel value shows which parameter goes into which field.
     */
    private static void alignParameterValues(MethodInfo m, ScenarioInfo scenario){

        if(m == null || scenario == null || m.parameters == null){
            return;
        }

        Map<String, String> probe = effectiveParamValues(m, scenario);
        Map<String, String> sentinelToParam = new Map<String, String>();
        Set<String> stringParams = new Set<String>();

        for(ParameterInfo p : m.parameters){

            if(p != null && p.type != null && p.type.equalsIgnoreCase('String')){

                String sentinel = '__p_' + p.name + '__';
                probe.put(p.name, sentinel);
                sentinelToParam.put(sentinel, p.name);
                stringParams.add(p.name);
            }
        }

        List<QueryInfo> queries = new List<QueryInfo>();

        if(m.queries != null){
            queries.addAll(m.queries);
        }

        if(
            String.isNotBlank(m.methodBody) &&
            Pattern.compile(
                '(?is)Database\\s*\\.\\s*(?:query|querywithbinds|getquerylocator|countquery)\\s*\\('
            ).matcher(m.methodBody).find()
        ){
            queries.addAll(DynamicQueryResolver.resolve(m, probe, classMethods, classSource));
        }

        for(QueryInfo q : queries){

            if(q == null || q.whereConditions == null){
                continue;
            }

            for(QueryConditionInfo c : q.whereConditions){

                if(c == null || c.operator != '=' || c.isRelationshipField == true){
                    continue;
                }

                String param =
                    String.isNotBlank(c.parameterName)
                    ? c.parameterName
                    : sentinelToParam.get(c.constantValue);

                if(
                    String.isBlank(param) ||
                    !stringParams.contains(param) ||
                    scenario.parameterValues.containsKey(param)
                ){
                    continue;
                }

                String first =
                    QueryConditionValueBuilder.firstActivePicklist(q.objectName, c.fieldApiName);

                if(String.isNotBlank(first)){
                    scenario.parameterValues.put(
                        param,
                        '\'' + String.escapeSingleQuotes(first) + '\''
                    );
                }
            }
        }
    }

    // Value of a bind variable (:likeValue, :rowLimit), including dynamic-query local variables
    private static String resolveBoundValue(MethodInfo m, String name){
        return DynamicQueryResolver.evaluate(m, name, currentParamValues, classMethods, classSource);
    }

    // ============================================================
    // JSON PARAMETER
    // ============================================================
    private static Boolean isDeserializedParam(MethodInfo methodInfo, String paramName){

        if(
            methodInfo == null ||
            String.isBlank(methodInfo.methodBody) ||
            String.isBlank(paramName)
        ){
            return false;
        }

        String body =
            methodInfo.methodBody
                .replace(' ', '')
                .toLowerCase();

        String name = paramName.toLowerCase();

        return
            body.contains('deserialize(' + name) ||
            body.contains('deserializeuntyped(' + name);
    }

    // ============================================================
    // COLLECTION PARAMETER
    // ============================================================
    private static String buildCollectionArgument(
        CodeWriter writer,
        MethodInfo methodInfo,
        ParameterInfo param,
        GeneratedObjectTracker tracker,
        ScenarioInfo scenario,
        Integer scenarioIndex
    ){

        if(param == null || String.isBlank(param.type)){
            return null;
        }

        String type = param.type;
        String lower = type.toLowerCase();

        Boolean isMap = lower.startsWith('map<');
        Boolean isListOrSet =
            lower.startsWith('list<') ||
            lower.startsWith('set<');

        if(
            (!isMap && !isListOrSet) ||
            type.indexOf('<') < 0 ||
            type.lastIndexOf('>') < 0
        ){
            return null;
        }

        String variableName = param.name + scenarioIndex;

        if(isMap){

            String inside = type.substring(type.indexOf('<') + 1, type.lastIndexOf('>'));
            List<String> kv = inside.split(',');
            String entry = null;

            if(kv.size() == 2 && isPlainPrimitive(kv[0].trim()) && isPlainPrimitive(kv[1].trim())){

                String keyDefault = DefaultValueProvider.getValue(kv[0].trim());
                String valueDefault = DefaultValueProvider.getValue(kv[1].trim());

                if(
                    String.isNotBlank(keyDefault) && keyDefault != 'null' &&
                    String.isNotBlank(valueDefault) && valueDefault != 'null'
                ){
                    entry = formatValue(kv[0].trim(), keyDefault) + ' => ' + formatValue(kv[1].trim(), valueDefault);
                }
            }

            writer.addLine(
                type + ' ' + variableName + ' = new ' + type +
                (entry == null ? '()' : '{ ' + entry + ' }') + ';'
            );
            writer.blankLine();

            return variableName;
        }

        String elementType =
            type.substring(
                type.indexOf('<') + 1,
                type.lastIndexOf('>')
            ).trim();

        String element = null;

        if(elementType.contains('<')){
            // nested generic: empty collection
            element = null;
        }
        else if(getGlobalDescribe().containsKey(elementType)){

            ObjectBuildInfo info =
                ObjectBuildInfoBuilder.build(elementType, methodInfo);

            if(info != null){

                info.parameterName = param.name;
                info.variableName = param.name + 'Record' + scenarioIndex;

                element =
                    generateObject(
                        writer,
                        methodInfo,
                        info,
                        tracker,
                        scenario
                    );
            }
        }
        else if(elementType == 'Id'){

            String objectName = getObjectForParameter(methodInfo, param.name);

            if(String.isNotBlank(objectName)){

                ObjectBuildInfo info = ObjectBuildInfoBuilder.build(objectName, methodInfo);

                if(info != null){

                    info.parameterName = param.name;
                    info.variableName =
                        param.name + 'Record' + scenarioIndex;

                    String generated =
                        generateObject(
                            writer,
                            methodInfo,
                            info,
                            tracker,
                            scenario
                        );

                    if(String.isNotBlank(generated)){
                        element = generated + '.Id';
                        paramRecordVars.put(param.name, generated);
                    }
                }
            }
        } else{

            String defaultValue = DefaultValueProvider.getValue(elementType);

            if(
                String.isNotBlank(defaultValue) &&
                defaultValue != 'null'
            ){
                element = formatValue(elementType, defaultValue);
            }
        }

        if(String.isBlank(element)){

            writer.addLine(
                type + ' ' + variableName + ' = new ' + type + '();'
            );
        }
        else{

            writer.addLine(
                type + ' ' + variableName +
                ' = new ' + type + '{ ' + element + ' };'
            );
        }

        writer.blankLine();

        return variableName;
    }

    // ============================================================
    // VALUE FORMATTING
    // ============================================================
    private static String formatValue(String type, String value){

        if(value == null || value == 'null'){
            return 'null';
        }

        if(type == 'String'){

            // Already quoted ('Open'): do not quote/escape again
            if(
                value.length() >= 2 &&
                value.startsWith('\'') &&
                value.endsWith('\'')
            ){
                return value;
            }

            return '\'' +
                String.escapeSingleQuotes(value) +
                '\'';
        }

        return value;
    }

    private static String formatFieldValue(AssignmentInfo field, String value){

        if(
            value == null ||
            value == 'null'
        ){
            return 'null';
        }

        if(
            field == null ||
            field.fieldType == null
        ){
            return value;
        }

        if(
            field.fieldType == Schema.DisplayType.String ||
            field.fieldType == Schema.DisplayType.TextArea ||
            field.fieldType == Schema.DisplayType.Email ||
            field.fieldType == Schema.DisplayType.Phone ||
            field.fieldType == Schema.DisplayType.Url ||
            field.fieldType == Schema.DisplayType.Picklist
        ){

            // Already quoted: do not quote again
            if(
                !(
                    value.length() >= 2 &&
                    value.startsWith('\'') &&
                    value.endsWith('\'')
                )
            ){
                return
                    '\'' +
                    String.escapeSingleQuotes(value) +
                    '\'';
            }
        }

        return value;
    }

    // ============================================================
    // OBJECT GENERATION
    // ============================================================
    private static void applyScenarioSuffix(ObjectBuildInfo buildInfo){

        if(
            currentScenarioIndex == null ||
            buildInfo == null ||
            String.isBlank(buildInfo.variableName)
        ){
            return;
        }

        String suffix = String.valueOf(currentScenarioIndex);

        if(!buildInfo.variableName.endsWith(suffix)){
            buildInfo.variableName += suffix;
        }
    }

    private static String generateObject(
        CodeWriter writer,
        MethodInfo methodInfo,
        ObjectBuildInfo buildInfo,
        GeneratedObjectTracker tracker,
        ScenarioInfo scenario
    ){

        if(buildInfo == null){
            return null;
        }

        applyScenarioSuffix(buildInfo);

        /*
         * If the object was already generated in the same test,
         * update its fields as needed instead of creating a new one.
         */
        if(tracker.isGenerated(buildInfo.variableName)){

            updateExistingObject(
                writer,
                methodInfo,
                buildInfo,
                tracker,
                scenario
            );

            return buildInfo.variableName;
        }

        /*
         * Collect parent field values first from child-query relationship conditions
         * (Account.Name = :accountName).
         */
        collectRelationshipValues(methodInfo, buildInfo);

        /*
         * Generate parent lookup records first.
         */
        if(buildInfo.assignments != null){

            for(AssignmentInfo field : buildInfo.assignments){

                if(field == null){
                    continue;
                }

                // Profile / UserRole: existing record
                if(field.useExistingRecord == true && String.isNotBlank(field.lookupObjectName)){
                    String existing = existingLookupValue(writer, field.lookupObjectName);
                    if(existing != null){
                        field.apexValue = existing;
                    }
                    continue;
                }

                // User lookup (AssigneeId, UserOrGroupId, OwnerId ...): current user
                if(
                    field.lookupObject == null &&
                    field.lookupObjectName == 'User' &&
                    buildInfo.objectName != 'User' &&
                    (field.apexValue == null || field.apexValue == 'null')
                ){
                    field.apexValue = 'UserInfo.getUserId()';
                    continue;
                }

                if(
                    !field.generateLookup ||
                    field.lookupObject == null
                ){
                    continue;
                }

                String parentVariable =
                    generateObject(
                        writer,
                        methodInfo,
                        field.lookupObject,
                        tracker,
                        scenario
                    );

                if(String.isNotBlank(parentVariable)){

                    field.apexValue =
                        parentVariable + '.Id';
                }
            }
        }

        Map<String,String> scenarioFieldValues =
            getScenarioFieldValues(
                scenario,
                methodInfo,
                buildInfo
            );

        Map<String,String> queryFieldValues =
            getQueryFieldValues(
                methodInfo,
                buildInfo
            );

        // The parameter name is part of the key: scenarios of the SAME parameter reuse its record, but two
        // parameters of the same object (e.g. merge(masterId, duplicateId)) always get separate records.
        String signature = buildInfo.objectName + '|' + buildInfo.parameterName + '|' +
            buildSignature(buildInfo, scenarioFieldValues, queryFieldValues);

        if(
            buildInfo.parameterName != null &&
            recordSignatureToVariable.containsKey(signature) &&
            !isMutatedByMethod(methodInfo, buildInfo.parameterName)
        ){
            generatedObjectNames.add(buildInfo.objectName);
            return recordSignatureToVariable.get(signature);
        }
        /*
         * Declaration
         */
        writer.addDeclaration(
            buildInfo.objectName,
            buildInfo.variableName,
            'new ' + buildInfo.objectName + '()'
        );

        /*
         * Field assignments
         */
        if(buildInfo.assignments != null){

            for(AssignmentInfo field : buildInfo.assignments){

                if(field == null){
                    continue;
                }

                String value = field.apexValue;

                // Scenario values have the highest priority
                if(
                    scenarioFieldValues != null &&
                    scenarioFieldValues.containsKey(field.fieldApiName)
                ){
                    value = scenarioFieldValues.get(field.fieldApiName);
                }
                // Query condition value
                else if(
                    queryFieldValues != null &&
                    queryFieldValues.containsKey(field.fieldApiName)
                ){
                    value = queryFieldValues.get(field.fieldApiName);
                }

                if(value == null){
                    value = 'null';
                }

                /*
                 * Checkboxes get their default on insert. When neither the
                 * scenario nor a SOQL WHERE condition needs a value for the field,
                 * do not emit an assignment.
                 */
                Boolean hasExplicitValue =
                    (
                        scenarioFieldValues != null &&
                        scenarioFieldValues.containsKey(field.fieldApiName)
                    ) ||
                    (
                        queryFieldValues != null &&
                        queryFieldValues.containsKey(field.fieldApiName)
                    );

                if(
                    !hasExplicitValue &&
                    isBooleanField(buildInfo.objectName, field)
                ){
                    continue;
                }

                value = formatFieldValue(field, value);

                if(!hasExplicitValue){
                    value = makeUniqueDefault(buildInfo.objectName, field, value);
                }
                else if(isFreePlaceholder(value)){
                    value = makeUniquePlaceholder(buildInfo.objectName, field.fieldApiName, value);
                }

                writer.addAssignment(
                    buildInfo.variableName + '.' + field.fieldApiName,
                    value
                );

                tracker.setCurrentValue(
                    buildInfo.variableName,
                    field.fieldApiName,
                    value
                );
            }
        }

        if(queryFieldValues != null){

            for(String fieldName : queryFieldValues.keySet()){

                String extra = queryFieldValues.get(fieldName);

                if(
                    extra == null ||
                    findAssignment(buildInfo.assignments, fieldName) != null
                ){
                    continue;
                }

                extra = makeUniquePlaceholder(buildInfo.objectName, fieldName, extra);

                writer.addAssignment(buildInfo.variableName + '.' + fieldName, extra);

                tracker.setCurrentValue(buildInfo.variableName, fieldName, extra);
            }
        }
        /*
         * PermissionSetAssignment: PermissionSetId is nillable in the describe
         * (together with PermissionSetGroupId), but it is required for the insert.
         */
        Map<String, String> currentValues = tracker.getCurrentValues(buildInfo.variableName);

        if(
            buildInfo.objectName == 'PermissionSetAssignment' &&
            !hasRealValue(currentValues, 'PermissionSetId') &&
            !hasRealValue(currentValues, 'PermissionSetGroupId')
        ){
            ObjectBuildInfo permissionSetInfo = ObjectBuildInfoBuilder.build('PermissionSet', methodInfo);

            if(permissionSetInfo != null){
                String permissionSetVariable = generateObject(writer, methodInfo, permissionSetInfo, tracker, scenario);

                if(String.isNotBlank(permissionSetVariable)){
                    writer.addAssignment(buildInfo.variableName + '.PermissionSetId', permissionSetVariable + '.Id');
                    tracker.setCurrentValue(buildInfo.variableName, 'PermissionSetId', permissionSetVariable + '.Id');
                }
            }
        }
        /*
         * Insert
         */
        writer.addInsert(buildInfo.variableName);
        if(buildInfo.parameterName != null && !isMutatedByMethod(methodInfo, buildInfo.parameterName)){
            recordSignatureToVariable.put(signature, buildInfo.variableName);
        }

        if(expectsDeleted(methodInfo, buildInfo.objectName)){
            writer.addDelete(buildInfo.variableName);
        }

        if(buildInfo.parameterName != null){
            generatedObjectNames.add(buildInfo.objectName);
        }

        tracker.markGenerated(buildInfo.variableName);

        writer.blankLine();

        return buildInfo.variableName;
    }
    // Do not reuse when the method modifies the parameter record (acc.Name = ...)
    private static Boolean isMutatedByMethod(MethodInfo m, String paramName){

        if(m == null || String.isBlank(m.methodBody) || String.isBlank(paramName)){
            return false;
        }

        String body = m.methodBody.replace(' ', '');

        return Pattern.compile(
            '(?i)\\b' + paramName + '\\.[A-Za-z_][A-Za-z0-9_]*=(?!=)'
        ).matcher(body).find();
    }
    
    private static Boolean hasRealValue(Map<String, String> values, String fieldName){
        if(values == null){
            return false;
        }
        for(String key : values.keySet()){
            if(key != null && key.equalsIgnoreCase(fieldName)){
                String value = values.get(key);
                return value != null && value != 'null';
            }
        }
        return false;
    }

    // When true, no records are created for SOQL (batch: the data is in @testSetup)
    public static Boolean skipQueryRecords = false;
    // Profile / UserRole are queried only once per test method
    private static Map<String, String> existingLookupVariables = new Map<String, String>();

    // Call once at the start of each test method (not per scenario)
    public static void resetRecordCache(){
        recordSignatureToVariable = new Map<String, String>();
        existingLookupVariables = new Map<String, String>();
    }

    /*
     * Profile / UserRole: cannot be inserted, load them from the org.
     * Profile: System Administrator (by permission, not by name: works in any language).
     * UserRole: an empty record (Id = null) if none exists in a new org (2GP build).
     */
    private static String existingLookupValue(CodeWriter writer, String objectName){

        if(existingLookupVariables.containsKey(objectName)){
            // For Profile the variable itself is the Id
            return existingLookupVariables.get(objectName) + (objectName == 'Profile' ? '' : '.Id');
        }

        String variable = 'existing' + objectName;

        if(objectName == 'Profile'){
            // Permissions* fields do not exist on Profile in every org: load via PermissionSet (IsOwnedByProfile)
            writer.addLine('Id ' + variable + ' = UserInfo.getProfileId();');
            writer.addLine(
                'for(SObject profilePs : Database.query(\'SELECT ProfileId FROM PermissionSet WHERE IsOwnedByProfile = true AND PermissionsModifyAllData = true AND Profile.UserType = \\\'Standard\\\' ORDER BY CreatedDate LIMIT 1\', AccessLevel.SYSTEM_MODE)){ '
                + variable + ' = (Id) profilePs.get(\'ProfileId\'); }'
            );
            existingLookupVariables.put(objectName, variable);
            return variable;
        }
        else if(objectName == 'UserRole'){
            writer.addLine('List<UserRole> ' + variable + 'List = [SELECT Id FROM UserRole WITH SYSTEM_MODE LIMIT 1];');
            writer.addLine('UserRole ' + variable + ' = ' + variable + 'List.isEmpty() ? new UserRole() : ' + variable + 'List[0];');
        }
        else{
            return null;
        }

        existingLookupVariables.put(objectName, variable);
        return variable + '.Id';
    }
    private static String buildSignature(
        ObjectBuildInfo buildInfo,
        Map<String,String> scenarioValues,
        Map<String,String> queryValues
    ){
        List<String> parts = new List<String>();

        if(buildInfo.assignments != null){
            for(AssignmentInfo a : buildInfo.assignments){
                if(a == null){ continue; }

                String v = a.apexValue;

                if(scenarioValues != null && scenarioValues.containsKey(a.fieldApiName)){
                    v = scenarioValues.get(a.fieldApiName);
                }
                else if(queryValues != null && queryValues.containsKey(a.fieldApiName)){
                    v = queryValues.get(a.fieldApiName);
                }

                parts.add(a.fieldApiName + '=' + v);
            }
        }

        parts.sort();
        return String.join(parts, ',');
    }

    private static Boolean isBooleanField(String objectName, AssignmentInfo field){

        if(field == null){
            return false;
        }

        if(field.fieldType != null){
            return field.fieldType == Schema.DisplayType.Boolean;
        }

        if(
            String.isBlank(objectName) ||
            String.isBlank(field.fieldApiName)
        ){
            return false;
        }

        Schema.SObjectType objectType =
            getGlobalDescribe().get(objectName);

        if(objectType == null){
            return false;
        }

        Schema.SObjectField token =
            objectType
                .getDescribe()
                .fields
                .getMap()
                .get(field.fieldApiName);

        return
            token != null &&
            token.getDescribe().getType() == Schema.DisplayType.Boolean;
    }

    /*
     * For trigger update tests: gives the previously created record (variableName)
     * the field values of another scenario and calls generatedUpdate().
     */
    public static Boolean applyScenarioUpdate(
        CodeWriter writer,
        MethodInfo methodInfo,
        ParameterInfo param,
        String variableName,
        GeneratedObjectTracker tracker,
        ScenarioInfo scenario
    ){

        if(writer == null || methodInfo == null || param == null || String.isBlank(variableName) || tracker == null){
            return false;
        }

        ObjectBuildInfo buildInfo = ObjectBuildInfoBuilder.build(param.type, methodInfo);

        if(buildInfo == null){
            return false;
        }

        buildInfo.parameterName = param.name;
        buildInfo.variableName = variableName;

        return updateExistingObject(writer, methodInfo, buildInfo, tracker, scenario);
    }

    private static Boolean  updateExistingObject(
        CodeWriter writer,
        MethodInfo methodInfo,
        ObjectBuildInfo buildInfo,
        GeneratedObjectTracker tracker,
        ScenarioInfo scenario
    ){

        Map<String,String> scenarioFieldValues =
            getScenarioFieldValues(
                scenario,
                methodInfo,
                buildInfo
            );

        if(
            scenarioFieldValues == null ||
            scenarioFieldValues.isEmpty()
        ){
            return false;
        }

        Map<String,String> previousValues =
            tracker.getCurrentValues(
                buildInfo.variableName
            );

        Boolean changed = false;

        for(String fieldName : scenarioFieldValues.keySet()){

            String newValue =
                scenarioFieldValues.get(fieldName);

            String oldValue =
                previousValues.get(fieldName);

            if(newValue == oldValue){
                continue;
            }

            AssignmentInfo assignment =
                findAssignment(
                    buildInfo.assignments,
                    fieldName
                );

            String value = newValue;

            if(
                value == null ||
                value == 'null'
            ){
                value = 'null';
            }
            else if(assignment != null){

                value =
                    formatFieldValue(
                        assignment,
                        value
                    );
            }

            writer.addAssignment(
                buildInfo.variableName +
                '.' +
                fieldName,
                value
            );

            previousValues.put(
                fieldName,
                newValue
            );

            changed = true;
        }

        if(changed){
            writer.addUpdate(buildInfo.variableName);
            writer.blankLine();
        }

        return changed;
    }

    private static AssignmentInfo findAssignment(
        List<AssignmentInfo> assignments,
        String fieldApiName
    ){

        if(assignments == null){
            return null;
        }

        for(AssignmentInfo assignment : assignments){

            if(
                assignment != null &&
                assignment.fieldApiName == fieldApiName
            ){
                return assignment;
            }
        }

        return null;
    }

    private static Map<String,String> getScenarioFieldValues(
        ScenarioInfo scenario,
        MethodInfo methodInfo,
        ObjectBuildInfo buildInfo
    ){

        if(
            scenario == null ||
            methodInfo == null ||
            buildInfo == null ||
            scenario.fieldValues == null
        ){
            return null;
        }

        /*
         * Direct match (parameterName, e.g. accountId or acc)
         */
        if(
            buildInfo.parameterName != null &&
            scenario.fieldValues.containsKey(buildInfo.parameterName)
        ){
            return scenario.fieldValues.get(buildInfo.parameterName);
        }

        /*
         * Query variable match:
         *   Account acc = [SELECT ... WHERE Id = :accountId];
         *   scenario: fieldValues['acc']['Industry']
         */
        if(methodInfo.queries != null){

            for(QueryInfo query : methodInfo.queries){

                if(
                    query == null ||
                    query.variableName == null ||
                    query.whereParameters == null
                ){
                    continue;
                }

                if(
                    query.objectName == buildInfo.objectName &&
                    query.whereParameters.contains(buildInfo.parameterName)
                ){

                    if(scenario.fieldValues.containsKey(query.variableName)){

                        return scenario.fieldValues.get(query.variableName);
                    }
                }
            }
        }

        return null;
    }

    // Find the object name from a SOQL bind parameter (null-safe)
    private static String getObjectForParameter(MethodInfo methodInfo, String parameterName){

        if(methodInfo == null || String.isBlank(parameterName)){
            return null;
        }

        // 1. Bound in its own query (AccountId = :x  ->  Account)
        if(methodInfo.queries != null){

            for(QueryInfo q : methodInfo.queries){

                if(
                    q == null ||
                    q.whereParameters == null ||
                    !q.whereParameters.contains(parameterName)
                ){
                    continue;
                }

                String objectName = q.objectName;

                if(q.whereConditions != null){

                    for(QueryConditionInfo c : q.whereConditions){

                        if(
                            c != null &&
                            c.parameterName == parameterName &&
                            c.isRelationshipField != true
                        ){
                            objectName =
                                QueryConditionValueBuilder.referenceTarget(q.objectName, c.fieldApiName);
                            break;
                        }
                    }
                }

                return objectName;
            }
        }

        // 2. Passed to a helper method (updateAccountRevenue -> lockAccountForUpdate)
        String viaCall = objectViaCalls(methodInfo, parameterName, 0);

        if(viaCall != null){
            return viaCall;
        }

        // 3. By name (accountId / accountIds -> Account)
        String byName = objectFromName(parameterName);

        if(byName != null){
            return byName;
        }

        // 4. The method does DML on a single object
        return singleDmlObject(methodInfo);
    }

    private static String objectViaCalls(MethodInfo m, String paramName, Integer depth){

        if(
            m == null ||
            String.isBlank(m.methodBody) ||
            classMethods == null ||
            depth > 3
        ){
            return null;
        }

        Matcher mt = Pattern.compile('(?is)\\b([A-Za-z_]\\w*)\\s*\\(([^;]*?)\\)').matcher(m.methodBody);

        while(mt.find()){

            MethodInfo target = null;

            for(MethodInfo candidate : classMethods){
                if(
                    candidate != null &&
                    candidate != m &&
                    candidate.methodName != null &&
                    candidate.methodName.equalsIgnoreCase(mt.group(1))
                ){
                    target = candidate;
                    break;
                }
            }

            if(target == null || target.parameters == null){
                continue;
            }

            List<String> args = mt.group(2).split(',');

            for(Integer i = 0; i < args.size() && i < target.parameters.size(); i++){

                if(!args[i].trim().equalsIgnoreCase(paramName)){
                    continue;
                }

                String targetParam = target.parameters[i].name;
                String found = null;

                if(target.queries != null){
                    for(QueryInfo q : target.queries){
                        if(q != null && q.whereParameters != null && q.whereParameters.contains(targetParam)){
                            found = q.objectName;
                            break;
                        }
                    }
                }

                if(found == null){
                    found = objectViaCalls(target, targetParam, depth + 1);
                }

                if(found != null){
                    return found;
                }
            }
        }

        return null;
    }

    private static String objectFromName(String paramName){

        if(String.isBlank(paramName)){
            return null;
        }

        String stem = paramName.replaceAll('(?i)(ids|id)$', '');

        if(String.isBlank(stem)){
            return null;
        }

        String candidate = stem.substring(0, 1).toUpperCase() + stem.substring(1);

        return getGlobalDescribe().containsKey(candidate)
            ? getGlobalDescribe().get(candidate).getDescribe().getName()
            : null;
    }

    private static String singleDmlObject(MethodInfo m){

        Set<String> names = new Set<String>();

        if(m != null && m.dmlOperations != null){
            for(DMLInfo d : m.dmlOperations){
                if(
                    d != null &&
                    String.isNotBlank(d.objectName) &&
                    getGlobalDescribe().containsKey(d.objectName)
                ){
                    names.add(getGlobalDescribe().get(d.objectName).getDescribe().getName());
                }
            }
        }

        return names.size() == 1 ? new List<String>(names)[0] : null;
    }

    private static Boolean isPlainPrimitive(String type){
        return new Set<String>{ 'string', 'integer', 'long', 'decimal', 'double', 'boolean' }
            .contains(type.toLowerCase());
    }

    private static String buildSpecialArgument(
        CodeWriter writer,
        MethodInfo methodInfo,
        ParameterInfo param,
        GeneratedObjectTracker tracker,
        ScenarioInfo scenario,
        Integer index
    ){

        if(param == null || String.isBlank(param.type)){
            return null;
        }

        String type = param.type;
        String lower = type.toLowerCase();
        String variable = param.name + index;

        String scenarioValue =
            (scenario != null && scenario.parameterValues != null)
            ? scenario.parameterValues.get(param.name)
            : null;

        Boolean isCollection =
            lower.startsWith('list<') || lower.startsWith('set<') || lower.startsWith('map<');

        Boolean isSObject = lower == 'sobject' || getGlobalDescribe().containsKey(type);
        Boolean isInner = TypeQualifier.isInnerType(type);

        // x == null scenario: really pass null
        if(scenarioValue == 'null' && (isCollection || isSObject || isInner || lower == 'id')){
            writer.addLine(type + ' ' + variable + ' = null;');
            writer.blankLine();
            return variable;
        }

        if(lower == 'sobject'){

            String literal =
                (scenarioValue != null && scenarioValue.startsWith('new '))
                ? scenarioValue
                : 'new Account(Name = \'Test\')';

            writer.addLine('SObject ' + variable + ' = ' + literal + ';');
            writer.blankLine();
            return variable;
        }

        if(TypeQualifier.isEnum(type)){

            String literal =
                (scenarioValue != null && scenarioValue.startsWith(type + '.'))
                ? scenarioValue
                : TypeQualifier.firstEnumValue(type);

            writer.addLine(type + ' ' + variable + ' = ' + literal + ';');
            writer.blankLine();
            return variable;
        }

        if(isInner){
            return buildInnerInstance(writer, methodInfo, type, variable, tracker, scenario);
        }

        return null;
    }

    private static String buildInnerInstance(
        CodeWriter writer,
        MethodInfo methodInfo,
        String type,
        String variable,
        GeneratedObjectTracker tracker,
        ScenarioInfo scenario
    ){

        List<ParameterInfo> ctorParams = TypeQualifier.constructorParams(type);
        List<String> args = new List<String>();

        for(ParameterInfo cp : ctorParams){
            args.add(literalFor(cp.type));
        }

        writer.addLine(type + ' ' + variable + ' = new ' + type + '(' + String.join(args, ', ') + ');');

        // No constructor: fill the public fields
        if(ctorParams.isEmpty()){

            for(ParameterInfo field : TypeQualifier.publicFields(type)){

                String fieldType = field.type.trim();
                String value = null;

                if(fieldType.equalsIgnoreCase('Id')){

                    String objectName = objectFromName(field.name);

                    if(objectName != null){

                        ObjectBuildInfo info = ObjectBuildInfoBuilder.build(objectName, methodInfo);

                        if(info != null){

                            info.variableName = variable + field.name;

                            String generated = generateObject(writer, methodInfo, info, tracker, scenario);

                            if(String.isNotBlank(generated)){
                                value = generated + '.Id';
                            }
                        }
                    }
                }
                else if(isPlainPrimitive(fieldType)){

                    String d = DefaultValueProvider.getValue(fieldType);

                    if(String.isNotBlank(d) && d != 'null'){
                        value = formatValue(fieldType, d);
                    }
                }

                if(value != null){
                    writer.addAssignment(variable + '.' + field.name, value);
                }
            }
        }

        writer.blankLine();
        return variable;
    }

    private static String literalFor(String type){

        if(String.isBlank(type)){
            return 'null';
        }

        String t = type.trim();

        if(getGlobalDescribe().containsKey(t)){
            return 'new ' + t + '(' +
                (t.equalsIgnoreCase('Account') ? 'Name = \'Test\', AnnualRevenue = 1' : '') + ')';
        }

        if(isPlainPrimitive(t)){
            String d = DefaultValueProvider.getValue(t);
            return (String.isBlank(d) || d == 'null') ? 'null' : formatValue(t, d);
        }

        return 'null';
    }

    /*
    * Converts a bare identifier (today, duplicateId) or an invalid Id literal into a compile/runtime-safe value.
    */
    private static String sanitizeValue(String type, String value){

        if(value == null || String.isBlank(type)){
            return value;
        }

        String t = type.trim().toLowerCase();
        String v = value.trim();

        if(t == 'string'){
            return value;
        }

        Boolean bare =
            Pattern.matches('[A-Za-z_][A-Za-z0-9_]*', v) &&
            !new Set<String>{ 'true', 'false', 'null' }.contains(v.toLowerCase());

        if(bare){

            if(t == 'date'){ return 'Date.today()'; }
            if(t == 'datetime'){ return 'Datetime.now()'; }
            if(t == 'id'){ return 'UserInfo.getUserId()'; }
            if(t == 'boolean'){ return 'true'; }

            if(t == 'integer' || t == 'long' || t == 'decimal' || t == 'double'){
                return '1';
            }

            return 'null';
        }

        if(
            t == 'id' &&
            v.startsWith('\'') &&
            !Pattern.matches('\'[A-Za-z0-9]{15}([A-Za-z0-9]{3})?\'', v)
        ){
            return '\'001000000000001AAA\'';
        }

        return value;
    }

    /*
    * Records of objects not coming from a parameter (e.g. Opportunity: StageName = :stage, Amount >= :min,
    * AccountId IN :accountIds). Without them the for-loop body never runs.
    */
    private static void generateQueryRecords(
        CodeWriter writer,
        MethodInfo methodInfo,
        GeneratedObjectTracker tracker,
        ScenarioInfo scenario
    ){

        if(methodInfo == null || methodInfo.queries == null){
            return;
        }

        Set<String> done = new Set<String>();

        for(QueryInfo q : methodInfo.queries){

            if(
                q == null ||
                String.isBlank(q.objectName) ||
                !getGlobalDescribe().containsKey(q.objectName)
            ){
                continue;
            }

            Schema.DescribeSObjectResult describe =
                getGlobalDescribe().get(q.objectName).getDescribe();

            String real = describe.getName();

            if(
                !describe.isCreateable() ||
                generatedObjectNames.contains(real) ||
                done.contains(real)
            ){
                continue;
            }

            ObjectBuildInfo info = ObjectBuildInfoBuilder.build(real, methodInfo);

            if(info == null){
                continue;
            }

            info.parameterName = null;
            info.variableName =
                ObjectBuildInfoBuilder.makeSafeVariableName(
                    VariableNameBuilder.getVariableName(real) + 'Data'
                );

            generateObject(writer, methodInfo, info, tracker, scenario);

            done.add(real);
        }
    }

    // WHERE IsDeleted = true (ALL ROWS) -> delete after insert
    private static Boolean expectsDeleted(MethodInfo m, String objectName){

        if(m == null || m.queries == null){
            return false;
        }

        for(QueryInfo q : m.queries){

            if(q == null || q.whereConditions == null || q.objectName != objectName){
                continue;
            }

            for(QueryConditionInfo c : q.whereConditions){
                if(
                    c != null &&
                    String.isNotBlank(c.fieldApiName) &&
                    c.fieldApiName.equalsIgnoreCase('IsDeleted') &&
                    c.constantValue != null &&
                    c.constantValue.equalsIgnoreCase('true')
                ){
                    return true;
                }
            }
        }

        return false;
    }

    // ============================================================
    // QUERY CONDITION -> RECORD FIELD VALUES
    // ============================================================

    /*
     * If a Contact query has `Account.Name = :accountName`, the Account gets
     * Name = the scenario value of accountName. Called before the parent is generated.
     */
    private static void collectRelationshipValues(
        MethodInfo methodInfo,
        ObjectBuildInfo child
    ){

        if(methodInfo == null || methodInfo.queries == null || child == null){
            return;
        }

        for(QueryInfo query : methodInfo.queries){

            if(
                query == null ||
                query.whereConditions == null ||
                String.isBlank(query.objectName) ||
                !query.objectName.equalsIgnoreCase(child.objectName)
            ){
                continue;
            }

            for(QueryConditionInfo c : query.whereConditions){

                if(
                    c == null ||
                    String.isBlank(c.fieldApiName) ||
                    !c.fieldApiName.contains('.') ||
                    String.isBlank(c.parameterName)
                ){
                    continue;
                }

                List<String> parts = c.fieldApiName.split('\\.');

                if(parts.size() != 2){
                    continue;
                }

                Schema.DescribeFieldResult refField =
                    QueryConditionValueBuilder.referenceFieldFor(child.objectName, parts[0]);

                if(refField == null){
                    continue;
                }

                List<Schema.SObjectType> refs = refField.getReferenceTo();
                String parentName = refs[0].getDescribe().getName();

                String apiName = QueryConditionValueBuilder.apiName(parentName, parts[1]);

                if(apiName == null){
                    continue;
                }

                Map<String, String> existing = relationshipValues.get(parentName);

                String value =
                    QueryConditionValueBuilder.toFieldValue(
                        parentName,
                        QueryConditionValueBuilder.forParent(c, parts[1]),
                        resolveBoundValue(methodInfo, c.parameterName),
                        existing == null ? null : existing.get(apiName)
                    );

                if(value == null){
                    continue;
                }

                if(existing == null){
                    existing = new Map<String, String>();
                    relationshipValues.put(parentName, existing);
                }

                existing.put(apiName, value);
            }
        }
    }

    /*
     * Record field value from a WHERE condition (operator, bind value, field type).
     * Handles =, >, >=, <, <=, !=, LIKE, IN, null and date literals.
     */
    private static Map<String,String> getQueryFieldValues(
        MethodInfo methodInfo,
        ObjectBuildInfo buildInfo
    ){

        Map<String,String> values = new Map<String,String>();

        if(
            methodInfo == null ||
            methodInfo.queries == null ||
            buildInfo == null
        ){
            return values;
        }

        Set<String> equalityFields = new Set<String>();

        for(QueryInfo query : methodInfo.queries){

            if(
                query == null ||
                query.objectName != buildInfo.objectName ||
                query.whereConditions == null
            ){
                continue;
            }

            for(QueryConditionInfo condition : query.whereConditions){

                if(condition == null || condition.isRelationshipField == true){
                    continue;
                }

                String field =
                    QueryConditionValueBuilder.apiName(
                        buildInfo.objectName,
                        condition.fieldApiName
                    );

                if(String.isBlank(field)){
                    continue;
                }
                // AccountId IN :accountIds  ->  the record created for the parameter
                if(
                    String.isNotBlank(condition.parameterName) &&
                    paramRecordVars.containsKey(condition.parameterName) &&
                    !field.equalsIgnoreCase('Id') &&
                    QueryConditionValueBuilder.isReference(buildInfo.objectName, field)
                ){
                    values.put(field, paramRecordVars.get(condition.parameterName) + '.Id');
                    equalityFields.add(field);
                    continue;
                }

                Boolean isEquality =
                    condition.operator == '=' ||
                    condition.isInClause == true;

                // '=' has the highest priority (not overridden by OR / ranges)
                if(!isEquality && equalityFields.contains(field)){
                    continue;
                }

                String bound = null;

                if(String.isNotBlank(condition.parameterName)){
                    bound = resolveBoundValue(methodInfo, condition.parameterName);
                }

                String value =
                    QueryConditionValueBuilder.toFieldValue(
                        buildInfo.objectName,
                        condition,
                        bound,
                        values.get(field)
                    );

                if(value == null){
                    continue;
                }

                values.put(field, value);

                if(isEquality){
                    equalityFields.add(field);
                }
            }
        }

        // Parent values coming from child-query relationship conditions
        Map<String, String> fromChildren = relationshipValues.get(buildInfo.objectName);

        if(fromChildren != null){
            values.putAll(fromChildren);
        }

        return values;
    }
}