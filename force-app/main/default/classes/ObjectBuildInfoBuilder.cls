// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class ObjectBuildInfoBuilder {

    /*
     * Debug logging default OFF. Pehla darek build() par badha fields mate
     * lambi string concatenation + System.debug thatu hatu, je CPU time
     * khatu hatu (build() darek scenario/parameter mate vaar vaar call thay chhe).
     * Debug joiye to true karo.
     */
    private static final Boolean DEBUG_ENABLED = false;

    private static Map<String, Schema.SObjectType> globalDescribe;

    private static Map<String, Schema.SObjectType> getGlobalDescribe() {

        if (globalDescribe == null) {
            globalDescribe = Schema.getGlobalDescribe();
        }

        return globalDescribe;
    }

    public static ObjectBuildInfo build(
        String objectName,
        MethodInfo methodInfo
    ){

        ObjectBuildInfo info =
            new ObjectBuildInfo();

        info.objectName =
            objectName;

        // group, order, case jeva reserved words: groupRecord, orderRecord...
        info.variableName =
            makeSafeVariableName(
                VariableNameBuilder.getVariableName(
                    objectName
                )
            );

        // Required Fields
        info.assignments =
            RequiredFieldBuilder.getAssignments(
                objectName
            );

        // getAssignments null aape to aagal na loops NPE aape
        if(info.assignments == null){

            info.assignments =
                new List<AssignmentInfo>();
        }

        /*
         * Je fields create vakhate automatic default value le chhe
         * (isDefaultedOnCreate, e.g. User.UserPreferences*), te required
         * list mathi kadhi nakho. Method je field vapare chhe te niche
         * UsedFieldBuilder pachhi add kari de chhe.
         */
        removeDefaultedFields(info);

        // Used Fields
        UsedFieldBuilder.populate(
            info,
            methodInfo
        );

        // Lookup Objects
        LookupBuilder.populateLookups(info, methodInfo);

        applyRelationshipConditions(info, methodInfo);

        // PermissionSet / Group: unique Name, ane query na LIKE/= literal thi Label/Name
        if(
            String.isNotBlank(objectName) &&
            (
                objectName.equalsIgnoreCase('PermissionSet') ||
                objectName.equalsIgnoreCase('Group')
            )
        ){
            applySetupObjectValues(info, methodInfo);
        }

        // User: valid Username (email format), Email, Alias, locale vagere
        if(
            String.isNotBlank(objectName) &&
            objectName.equalsIgnoreCase('User')
        ){
            applyUserValues(info);
        }

        if(DEBUG_ENABLED){
            logLookupResult(info);
        }

        return info;
    }

    // ============================================================
    // RESERVED VARIABLE NAMES
    // ============================================================

    /*
     * Apex / SOQL reserved words variable naam tarike chalta nathi
     * (e.g. Group group = ... -> "Identifier name is reserved: group").
     * Comparison lowercase par thay chhe, kemke Set<String> case-sensitive chhe.
     */
    private static final Set<String> RESERVED_WORDS = new Set<String>{
        'group', 'order', 'case', 'limit', 'offset', 'select', 'from',
        'where', 'having', 'by', 'like', 'in', 'asc', 'desc', 'first',
        'last', 'end', 'at', 'above', 'below', 'using', 'scope',
        'inner', 'outer', 'new', 'class', 'interface', 'enum', 'trigger',
        'this', 'super', 'null', 'true', 'false', 'return', 'insert',
        'update', 'delete', 'undelete', 'upsert', 'merge', 'switch',
        'when', 'while', 'for', 'do', 'if', 'else', 'try', 'catch',
        'finally', 'throw', 'break', 'continue', 'static', 'final',
        'public', 'private', 'protected', 'global', 'virtual', 'abstract',
        'override', 'void', 'with', 'without', 'sharing', 'extends',
        'implements', 'instanceof', 'transient', 'webservice', 'package',
        'import', 'after', 'before'
    };

    public static String makeSafeVariableName(
        String variableName
    ){

        if(String.isBlank(variableName)){
            return variableName;
        }

        if(RESERVED_WORDS.contains(variableName.toLowerCase())){
            return variableName + 'Record';
        }

        return variableName;
    }

    // ============================================================
    // DEFAULTED FIELDS
    // ============================================================
    private static void removeDefaultedFields(
        ObjectBuildInfo info
    ){

        if(
            info == null ||
            info.assignments == null ||
            info.assignments.isEmpty() ||
            String.isBlank(info.objectName)
        ){
            return;
        }

        Schema.SObjectType objectType =
            getGlobalDescribe().get(info.objectName);

        if(objectType == null){
            return;
        }

        Map<String, Schema.SObjectField> fieldMap =
            objectType.getDescribe().fields.getMap();

        List<AssignmentInfo> kept =
            new List<AssignmentInfo>();

        for(AssignmentInfo assignment : info.assignments){

            if(
                assignment == null ||
                String.isBlank(assignment.fieldApiName)
            ){
                continue;
            }

            if(shouldSkipField(assignment.fieldApiName, fieldMap)){
                continue;
            }

            kept.add(assignment);
        }

        info.assignments = kept;
    }

    private static Boolean shouldSkipField(
        String fieldName,
        Map<String, Schema.SObjectField> fieldMap
    ){

        /*
         * UserPreferences*: badha default vala chhe, ane kyarek Apex ma
         * compile j nathi thata (e.g. UserPreferencesHideLegacyRetirementModal).
         */
        if(fieldName.startsWithIgnoreCase('UserPreferences')){
            return true;
        }

        Schema.SObjectField token = fieldMap.get(fieldName);

        if(token == null){
            return false;
        }

        Schema.DescribeFieldResult describe = token.getDescribe();

        /*
         * Checkbox (Boolean) hamesha insert vakhate default (false athva
         * field no default) thi save thay chhe, etle required gani ne
         * test class ma assign karvani jarur nathi. (Describe flag ma
         * isDefaultedOnCreate=false hoy to pan.)
         */
        if(describe.getType() == Schema.DisplayType.Boolean){
            return true;
        }

        return
            !describe.isCreateable() ||
            describe.isDefaultedOnCreate();
    }

    // ============================================================
    // USER VALUES
    // ============================================================

    /*
     * Badha values quote thi shuru ane quote par puru thay chhe, jethi
     * TestDataBuilder.formatFieldValue / TestClassBuilder.buildSetupObject
     * ne pharithi quote karvu na pade.
     *
     * Username world-wide unique ane email format ma joiye, etle random.
     */
    private static void applyUserValues(
        ObjectBuildInfo info
    ){

        if(info == null || info.assignments == null){
            return;
        }

        Schema.SObjectType userType =
            getGlobalDescribe().get('User');

        if(userType == null){
            return;
        }

        Map<String, Schema.SObjectField> fieldMap =
            userType.getDescribe().fields.getMap();

        String random =
            'String.valueOf(Crypto.getRandomLong()).replace(\'-\', \'\')';

        setUserValue(
            info, fieldMap, 'Username',
            '\'testuser\' + ' + random + ' + \'@example.com\'',
            true
        );

        setUserValue(
            info, fieldMap, 'Email',
            '\'testuser\' + ' + random + ' + \'@example.com\'',
            true
        );

        // Alias max 8 characters: a + 6 digits + x
        setUserValue(
            info, fieldMap, 'Alias',
            '\'a\' + ' + random + '.left(6) + \'x\'',
            true
        );

        setUserValue(info, fieldMap, 'TimeZoneSidKey', '\'America/Los_Angeles\'', true);
        setUserValue(info, fieldMap, 'LocaleSidKey', '\'en_US\'', true);
        setUserValue(info, fieldMap, 'EmailEncodingKey', '\'UTF-8\'', true);
        setUserValue(info, fieldMap, 'LanguageLocaleKey', '\'en_US\'', true);

        // CommunityNickname org ma unique joiye: 'Test' be var aave to DUPLICATE_COMMUNITY_NICKNAME
        setUserValue(
            info, fieldMap, 'CommunityNickname',
            '\'nick\' + ' + random + '.left(12)',
            true
        );
        // LastName required chhe, pan existing value ne override nahi
        setUserValue(info, fieldMap, 'LastName', '\'Test\'', false);
    }

    private static void setUserValue(
        ObjectBuildInfo info,
        Map<String, Schema.SObjectField> fieldMap,
        String fieldName,
        String apexValue,
        Boolean overrideExisting
    ){

        AssignmentInfo target;

        for(AssignmentInfo assignment : info.assignments){

            if(
                assignment != null &&
                assignment.fieldApiName != null &&
                assignment.fieldApiName.equalsIgnoreCase(fieldName)
            ){
                target = assignment;
                break;
            }
        }

        if(target != null){

            if(overrideExisting){
                target.apexValue = apexValue;
            }

            return;
        }

        Schema.SObjectField token = fieldMap.get(fieldName);

        if(token == null){
            return;
        }

        Schema.DescribeFieldResult describe = token.getDescribe();

        target = new AssignmentInfo();
        target.fieldApiName = describe.getName();
        target.fieldType = describe.getType();
        target.apexValue = apexValue;
        target.isLookup = false;
        target.generateLookup = false;
        target.useExistingRecord = false;

        info.assignments.add(target);
    }

    // ============================================================
    // PERMISSION SET / GROUP (batch setup parents)
    // ============================================================
    private static void applySetupObjectValues(
        ObjectBuildInfo info,
        MethodInfo methodInfo
    ){

        Schema.SObjectType objectType =
            getGlobalDescribe().get(info.objectName);

        if(objectType == null){
            return;
        }

        Map<String, Schema.SObjectField> fieldMap =
            objectType.getDescribe().fields.getMap();

        if(info.objectName.equalsIgnoreCase('PermissionSet')){

            // PermissionSet.Name org ma unique ane API-name format ma joiye
            setUserValue(
                info, fieldMap, 'Name',
                '\'TestPermSet\' + String.valueOf(Crypto.getRandomLong()).replace(\'-\', \'\') + \'X\'',
                true
            );

            setUserValue(info, fieldMap, 'Label', '\'Test Permission Set\'', false);
        }
        else{

            setUserValue(info, fieldMap, 'Name', '\'Test Group\'', false);
        }

        applyQueryLiteralValues(info, methodInfo, fieldMap);
    }

    /*
     * Method ni SOQL ma relationship condition hoy to (e.g.
     * PermissionSet.Label LIKE 'Rise IEP %', Group.Name LIKE 'PG - %',
     * Group.Type = 'Regular') te parent record e te condition match karvi joiye.
     *
     *   LIKE 'Rise IEP %'  ->  'Rise IEP Test'
     *   = 'Regular'        ->  'Regular'
     *
     * methodBody ma token pachhi space hoy chhe ("PermissionSet .Label LIKE '...'"),
     * etle regex ma \\s* vaparyu chhe.
     */
    private static void applyQueryLiteralValues(
        ObjectBuildInfo info,
        MethodInfo methodInfo,
        Map<String, Schema.SObjectField> fieldMap
    ){

        if(
            methodInfo == null ||
            String.isBlank(methodInfo.methodBody)
        ){
            return;
        }

        Pattern conditionPattern =
            Pattern.compile(
                '(?i)\\b' + info.objectName +
                '\\s*\\.\\s*([A-Za-z_][A-Za-z0-9_]*)\\s*(LIKE|=)\\s*\'([^\'\\\\]*)\''
            );

        Matcher matcher =
            conditionPattern.matcher(methodInfo.methodBody);

        while(matcher.find()){

            String fieldName = matcher.group(1);
            String operator = matcher.group(2);
            String literal = matcher.group(3);

            Schema.SObjectField token = fieldMap.get(fieldName);

            if(token == null){
                continue;
            }

            Schema.DisplayType fieldType =
                token.getDescribe().getType();

            if(
                fieldType != Schema.DisplayType.String &&
                fieldType != Schema.DisplayType.Picklist &&
                fieldType != Schema.DisplayType.TextArea
            ){
                continue;
            }

            String value =
                operator.equalsIgnoreCase('LIKE')
                ? literal.replace('%', 'Test')
                : literal;

            setUserValue(
                info,
                fieldMap,
                fieldName,
                '\'' + String.escapeSingleQuotes(value) + '\'',
                true
            );
        }
    }

    private static void logLookupResult(
        ObjectBuildInfo info
    ){

        System.debug(
            '========== LOOKUP RESULT FOR ' +
            info.objectName +
            ' =========='
        );

        for(AssignmentInfo a : info.assignments){

            if(a == null){
                continue;
            }

            System.debug(
                'FIELD=' + a.fieldApiName +
                ' | TYPE=' + a.fieldType +
                ' | isLookup=' + a.isLookup +
                ' | generateLookup=' + a.generateLookup +
                ' | refs=' + a.referenceObjects +
                ' | lookupObject=' +
                (
                    a.lookupObject == null
                    ? 'NULL'
                    : a.lookupObject.objectName
                ) +
                ' | lookupObjectName=' + a.lookupObjectName +
                ' | useExisting=' + a.useExistingRecord +
                ' | apexValue=' + a.apexValue
            );
        }
    }



    /*
    * Contact query ma `Account.Name = 'X'` hoy to Contact.AccountId ne parent Account
    * sathe jodvo ane Account ma te value mukvi. AccountId required na hoy to pan
    * assignment banave che.
    */
    private static Integer relationshipDepth = 0;
    private static void applyRelationshipConditions(
        ObjectBuildInfo info,
        MethodInfo methodInfo
    ){

        if(
            info == null ||
            methodInfo == null ||
            methodInfo.queries == null ||
            info.assignments == null ||
            relationshipDepth >= 3
        ){
            return;
        }

        for(QueryInfo query : methodInfo.queries){

            if(
                query == null ||
                query.whereConditions == null ||
                String.isBlank(query.objectName) ||
                !query.objectName.equalsIgnoreCase(info.objectName)
            ){
                continue;
            }

            for(QueryConditionInfo c : query.whereConditions){

                if(
                    c == null ||
                    String.isBlank(c.fieldApiName) ||
                    !c.fieldApiName.contains('.')
                ){
                    continue;
                }

                List<String> parts = c.fieldApiName.split('\\.');

                if(parts.size() != 2){
                    continue;
                }

                Schema.DescribeFieldResult refField =
                    QueryConditionValueBuilder.referenceFieldFor(info.objectName, parts[0]);

                if(refField == null || !refField.isCreateable()){
                    continue;
                }

                List<Schema.SObjectType> refs = refField.getReferenceTo();
                Schema.DescribeSObjectResult parentDescribe = refs[0].getDescribe();
                String parentName = parentDescribe.getName();

                if(
                    !parentDescribe.isCreateable() ||
                    parentName == 'Profile' ||
                    parentName == 'UserRole'
                ){
                    continue;
                }

                // assignment shodho athva banavo
                AssignmentInfo assignment = null;

                for(AssignmentInfo a : info.assignments){

                    if(
                        a != null &&
                        a.fieldApiName != null &&
                        a.fieldApiName.equalsIgnoreCase(refField.getName())
                    ){
                        assignment = a;
                        break;
                    }
                }

                if(assignment == null){

                    assignment = new AssignmentInfo();
                    assignment.fieldApiName = refField.getName();
                    assignment.fieldType = refField.getType();

                    info.assignments.add(assignment);
                }

                if(assignment.lookupObject == null){

                    relationshipDepth++;

                    try{
                        assignment.lookupObject = build(parentName, methodInfo);
                    }
                    finally{
                        relationshipDepth--;
                    }
                }

                if(assignment.lookupObject == null){
                    continue;
                }

                assignment.isLookup = true;
                assignment.generateLookup = true;
                assignment.useExistingRecord = false;
                assignment.lookupObjectName = parentName;

                // Constant value hoy to parent ma abhi j mukho (bind value TestDataBuilder ma)
                if(String.isNotBlank(c.parameterName)){
                    continue;
                }

                QueryConditionInfo parentCondition = QueryConditionValueBuilder.forParent(c, parts[1]);

                String value =
                    QueryConditionValueBuilder.toFieldValue(parentName, parentCondition, null, null);

                String apiName =
                    QueryConditionValueBuilder.apiName(parentName, parts[1]);

                if(value == null || apiName == null){
                    continue;
                }

                Map<String, Schema.SObjectField> parentFields =
                    getGlobalDescribe().get(parentName).getDescribe().fields.getMap();

                setUserValue(assignment.lookupObject, parentFields, apiName, value, true);
            }
        }
    }
}