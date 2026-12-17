// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class ScenarioBuilder {

    private static Map<String, Schema.SObjectType> globalDescribe;

    private static Map<String, Schema.SObjectType> getGlobalDescribe() {
        System.debug('ScenarioBuilder getGlobalDescribe');
        if (globalDescribe == null) {
            globalDescribe = Schema.getGlobalDescribe();
        }
        return globalDescribe;
    }

    // MAIN
    public static List<ScenarioInfo> build(MethodInfo methodInfo){
        System.debug('ScenarioBuilder build');
        List<ScenarioInfo> scenarios = new List<ScenarioInfo>();

        if(methodInfo == null){
            return scenarios;
        }

        ScenarioInfo base =
            new ScenarioInfo();

        base.name = 'Default';

        scenarios.add(base);
        addSwitchScenarios(methodInfo, scenarios);
        if(methodInfo.conditions == null){
            return scenarios;
        }

        List<ScenarioInfo> positives = new List<ScenarioInfo>();

        for(ConditionInfo condition : methodInfo.conditions){

            if(condition == null){
                continue;
            }

            ConditionValueResolver.resolve(condition);

            List<ScenarioInfo> newScenarios =
                new List<ScenarioInfo>();

            /*
             * Je scenarios ma original IF condition FALSE chhe.
             * Else-if / else branch scenarios aana par based banse.
             * (Pehla scenario.name.endsWith('_False') par depend hatu,
             *  je null-check ma kyarey match nahi thatu.)
             */
            List<ScenarioInfo> falseScenarios =
                new List<ScenarioInfo>();

            // --------------------------------------------------------
            // Compound: a && b && c  /  a || b || c
            // Pehla && ma 2^n scenarios banta hata. Have n+1:
            //   &&: badha true + ek-ek false (baki true)
            //   ||: ek-ek true (baki false) + badha false
            // Ane have base thi banay chhe (pehla sequence ma multiply thatu hatu).
            // --------------------------------------------------------
            if(condition.isCompoundCondition == true){

                buildCompoundScenarios(
                    base,
                    condition,
                    methodInfo,
                    newScenarios,
                    falseScenarios
                );
            }
            else{

                /*
                 * FIX: boolean variable (if(isActive)) ma objectName/targetField
                 * hoy j nahi, etle pehla guard thi skip thai jatu hatu.
                 */
                /*
                 * Method parameter par direct condition (amount > 100,
                 * status == 'Open'): objectName/targetField hoy j nahi,
                 * pan targetVariable parameter chhe.
                 */
                Boolean parameterLevel =
                    String.isBlank(condition.targetField) &&
                    isMethodParameter(methodInfo, condition.targetVariable);

                // Test.isRunningTest() jeva calls: koi parameter nahi, skip
                if(
                    condition.isMethodCondition &&
                    String.isBlank(condition.targetVariable)
                ){
                    continue;
                }

                if(
                    !condition.isMethodCondition &&
                    !condition.isBooleanVariable &&
                    !parameterLevel &&
                    (
                        String.isBlank(condition.objectName) ||
                        String.isBlank(condition.targetField)
                    )
                ){
                    continue;
                }

                if(parameterLevel){

                    populateConditionMetadata(
                        condition,
                        methodInfo
                    );

                    ConditionValueResolver.resolve(condition);
                }

                if(
                    String.isBlank(condition.fieldType) &&
                    String.isNotBlank(condition.objectName) &&
                    String.isNotBlank(condition.targetField)
                ){
                    condition.fieldType =
                        FieldMetadataResolver.getFieldType(
                            condition.objectName,
                            condition.targetField
                        );
                }

                ScenarioInfo baseScenario =
                    cloneScenario(base);

                if(condition.isMethodCondition){

                    newScenarios.addAll(
                        buildMethodScenario(
                            baseScenario,
                            condition
                        )
                    );

                    for(ScenarioInfo candidate : newScenarios){
                        if(candidate.name.endsWith('_False')){
                            falseScenarios.add(candidate);
                        }
                    }
                }
                else if(condition.isBooleanVariable){

                    newScenarios.addAll(
                        buildBooleanScenario(
                            baseScenario,
                            condition
                        )
                    );

                    // buildBooleanScenario order: [true, false]
                    if(newScenarios.size() >= 2){
                        falseScenarios.add(newScenarios[1]);
                    }
                }
                else if(condition.isNullCheck){

                    newScenarios.addAll(
                        buildNullScenario(
                            baseScenario,
                            condition
                        )
                    );

                    /*
                     * buildNullScenario order: [NotNull, Null]
                     *   x != null  -> false = Null    (index 1)
                     *   x == null  -> false = NotNull (index 0)
                     */
                    if(newScenarios.size() >= 2){
                        falseScenarios.add(
                            condition.operator == '=='
                                ? newScenarios[0]
                                : newScenarios[1]
                        );
                    }
                }
                else if(
                    condition.operator == '==' ||
                    condition.operator == '!=' ||
                    condition.operator == '>'  ||
                    condition.operator == '>=' ||
                    condition.operator == '<'  ||
                    condition.operator == '<='
                ){

                    newScenarios.addAll(
                        buildComparisonScenario(
                            baseScenario,
                            condition
                        )
                    );

                    // buildComparisonScenario order: [true, false]
                    if(newScenarios.size() >= 2){
                        falseScenarios.add(newScenarios[1]);
                    }
                }
            }

            scenarios.addAll(newScenarios);
            if(!newScenarios.isEmpty()){
                positives.add(newScenarios[0]);   // true / NotNull / all-AND-true side
            }
            if(
                condition.isElseIfChain ||
                condition.hasElseBlock
            ){

                scenarios.addAll(
                    buildElseBranchScenarios(
                        falseScenarios,
                        condition,
                        methodInfo
                    )
                );
            }
        }

        if(positives.size() > 1){
            ScenarioInfo combined = mergePositives(base, positives);
            if(combined != null){
                scenarios.add(combined);
            }
        }
        List<ScenarioInfo> validScenarios =  new List<ScenarioInfo>();
        for(ScenarioInfo scenario : removeDuplicateScenarios(scenarios)){

            if(!isInvalidScenario(scenario, methodInfo)){
                validScenarios.add(scenario);
            }
        }

        return validScenarios;
    }

    private static void addSwitchScenarios(MethodInfo methodInfo, List<ScenarioInfo> scenarios){

        if(
            methodInfo == null ||
            String.isBlank(methodInfo.methodBody) ||
            methodInfo.parameters == null
        ){
            return;
        }

        Matcher switchMatcher = Pattern.compile(
            '(?is)\\bswitch\\s+on\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*\\{'
        ).matcher(methodInfo.methodBody);

        while(switchMatcher.find()){

            String variable = switchMatcher.group(1);
            ParameterInfo target = null;

            for(ParameterInfo p : methodInfo.parameters){
                if(p != null && p.name == variable){
                    target = p;
                }
            }

            if(target == null){
                continue;
            }

            String rest = methodInfo.methodBody.substring(switchMatcher.end());
            Integer nextSwitch = rest.toLowerCase().indexOf('switch on');

            if(nextSwitch > 0){
                rest = rest.substring(0, nextSwitch);
            }

            Matcher whenMatcher = Pattern.compile('(?is)\\bwhen\\s+([^{]+?)\\s*\\{').matcher(rest);
            Integer count = 0;

            while(whenMatcher.find()){

                String label = whenMatcher.group(1).trim();
                String value = null;

                if(label.equalsIgnoreCase('else')){
                    if(!TypeQualifier.isEnum(target.type)){
                        value = '\'OtherValue\'';
                    }
                }
                else if(label.startsWith('\'')){
                    value = label.split(',')[0].trim();
                }
                else if(TypeQualifier.isEnum(target.type)){
                    value = target.type + '.' + label.split(',')[0].trim();
                }
                else if(Pattern.matches('[A-Za-z_][A-Za-z0-9_.]*\\s+[A-Za-z_][A-Za-z0-9_]*', label)){
                    // when Account acc
                    value = 'new ' + label.split('\\s+')[0] + '()';
                }

                if(value == null){
                    continue;
                }

                count++;

                ScenarioInfo s = new ScenarioInfo();
                s.name = 'Switch_' + variable + '_' + count;
                s.parameterValues.put(variable, value);
                scenarios.add(s);
            }
        }
    }

    private static ScenarioInfo mergePositives(ScenarioInfo base, List<ScenarioInfo> positives){

        ScenarioInfo combined = cloneScenario(base);
        Integer merged = 0;

        for(ScenarioInfo p : positives){

            if(p == null || p.throwsException == true || conflicts(combined, p)){
                continue;
            }

            combined.parameterValues.putAll(p.parameterValues);

            for(String variable : p.fieldValues.keySet()){

                if(!combined.fieldValues.containsKey(variable)){
                    combined.fieldValues.put(variable, new Map<String,String>());
                }

                combined.fieldValues.get(variable).putAll(p.fieldValues.get(variable));
            }

            merged++;
        }

        if(merged < 2){
            return null;
        }

        combined.name = 'Default_AllConditions_True';
        return combined;
    }

    private static Boolean conflicts(ScenarioInfo a, ScenarioInfo b){

        for(String key : b.parameterValues.keySet()){
            if(
                a.parameterValues.containsKey(key) &&
                a.parameterValues.get(key) != b.parameterValues.get(key)
            ){
                return true;
            }
        }

        for(String variable : b.fieldValues.keySet()){

            if(!a.fieldValues.containsKey(variable)){
                continue;
            }

            for(String field : b.fieldValues.get(variable).keySet()){
                if(
                    a.fieldValues.get(variable).containsKey(field) &&
                    a.fieldValues.get(variable).get(field) != b.fieldValues.get(variable).get(field)
                ){
                    return true;
                }
            }
        }

        return false;
    }

    // COMPOUND (&& / ||)
    private static void buildCompoundScenarios(
        ScenarioInfo source, ConditionInfo condition, MethodInfo methodInfo, List<ScenarioInfo> allScenarios, List<ScenarioInfo> falseScenarios
    ){
        System.debug('ScenarioBuilder buildCompoundScenarios');
        if(
            condition == null ||
            condition.childConditions == null ||
            condition.childConditions.isEmpty()
        ){
            return;
        }

        Boolean isOr =
            condition.logicalOperator == '||';

        Integer childCount =
            condition.childConditions.size();

        if(isOr){

            // Ek child true, baki false
            for(Integer i = 0; i < childCount; i++){

                allScenarios.add(
                    buildCompoundScenario(
                        source,
                        condition,
                        methodInfo,
                        false,
                        i
                    )
                );
            }

            // Badha false
            ScenarioInfo allFalse =
                buildCompoundScenario(
                    source,
                    condition,
                    methodInfo,
                    false,
                    -1
                );

            allScenarios.add(allFalse);
            falseScenarios.add(allFalse);

            return;
        }

        // && : badha true
        allScenarios.add(
            buildCompoundScenario(
                source,
                condition,
                methodInfo,
                true,
                -1
            )
        );

        // && : ek false, baki true
        for(Integer i = 0; i < childCount; i++){

            ScenarioInfo oneFalse =
                buildCompoundScenario(
                    source,
                    condition,
                    methodInfo,
                    true,
                    i
                );

            allScenarios.add(oneFalse);
            falseScenarios.add(oneFalse);
        }
    }

    /*
     * defaultValue: badha children ni value
     * oddIndex    : je child ni value ulti karvi (-1 = koi nahi)
     */
    private static ScenarioInfo buildCompoundScenario(
        ScenarioInfo source, ConditionInfo condition, MethodInfo methodInfo, Boolean defaultValue, Integer oddIndex
    ){
        System.debug('ScenarioBuilder buildCompoundScenario');
        ScenarioInfo scenario =
            cloneScenario(source);

        for(
            Integer j = 0;
            j < condition.childConditions.size();
            j++
        ){

            Boolean makeTrue =
                (j == oddIndex)
                ? !defaultValue
                : defaultValue;

            applyCondition(
                scenario,
                condition.childConditions[j],
                makeTrue,
                methodInfo
            );
        }

        return scenario;
    }

    /*
     * Ek condition ne true/false karva mate scenario ma values set kare chhe.
     * Boolean, null-check, comparison, method ane nested compound badha handle.
     */
    private static void applyCondition(
        ScenarioInfo scenario, ConditionInfo condition, Boolean makeTrue, MethodInfo methodInfo
    ){
        System.debug('ScenarioBuilder applyCondition');
        if(scenario == null || condition == null){
            return;
        }

        ConditionValueResolver.resolve(condition);

        // Nested compound: && true = badha true, && false = pehlo false
        //                  || true = pehlo true, || false = badha false
        if(
            condition.isCompoundCondition == true &&
            condition.childConditions != null
        ){

            Boolean isOr =
                condition.logicalOperator == '||';

            for(
                Integer i = 0;
                i < condition.childConditions.size();
                i++
            ){

                Boolean childValue =
                    isOr
                    ? (makeTrue && i == 0)
                    : (makeTrue || i != 0);

                applyCondition(
                    scenario,
                    condition.childConditions[i],
                    childValue,
                    methodInfo
                );
            }

            return;
        }

        populateConditionMetadata(
            condition,
            methodInfo
        );

        // fieldType have set chhe, etle values pharithi resolve (picklist/number/date mate)
        ConditionValueResolver.resolve(condition);

        if(condition.isBooleanVariable){

            // trueValue/falseValue vapray chhe, jethi !flag ma ulta thay
            addConditionValueWithLabel(
                scenario,
                condition,
                makeTrue ? condition.trueValue : condition.falseValue,
                makeTrue ? 'True' : 'False'
            );

            return;
        }

        if(condition.isNullCheck){

            /*
             * x == null : true -> null,    false -> notNull
             * x != null : true -> notNull, false -> null
             */
            Boolean isEquality =
                condition.operator == '==';

            Boolean useNull =
                (isEquality == makeTrue);

            addConditionValueWithLabel(
                scenario,
                condition,
                useNull
                    ? 'null'
                    : ConditionValueResolver.getNotNullValue(condition),
                useNull ? 'Null' : 'NotNull'
            );

            return;
        }

        addConditionValueWithLabel(
            scenario,
            condition,
            makeTrue
                ? condition.trueValue
                : condition.falseValue,
            makeTrue ? 'True' : 'False'
        );
    }

    // ELSE / ELSE IF
    private static List<ScenarioInfo> buildElseBranchScenarios(
        List<ScenarioInfo> falseSources, ConditionInfo condition, MethodInfo methodInfo
    ){
        System.debug('ScenarioBuilder buildElseBranchScenarios');
        List<ScenarioInfo> result =
            new List<ScenarioInfo>();

        if(
            condition == null ||
            falseSources == null ||
            falseSources.isEmpty() ||
            condition.elseIfConditions == null ||
            condition.elseIfConditions.isEmpty()
        ){
            // Plain if/else: false scenario j else branch chhe, extra jarur nathi.
            return result;
        }

        /*
         * Koi pan ek "outer IF false" scenario chale, etle pehlo j.
         * (Badha par loop karvathi scenarios vadhi jata hata.)
         */
        ScenarioInfo source = pickElseSource(falseSources, condition, methodInfo);

        if(source == null){
            return result;
        }

        result.addAll(
            buildElseIfChainScenarios(
                source,
                condition,
                methodInfo
            )
        );

        if(condition.hasElseBlock){

            ScenarioInfo finalElse =
                buildFinalElseScenario(
                    source,
                    condition,
                    methodInfo
                );

            if(finalElse != null){
                result.add(finalElse);
            }
        }

        return result;
    }

    /*
    * Outer-if false karva ni je option else-if ni true value sathe takrave nahi te pasand kare.
    * classifyAccount: (rev null) / (rev <= 1M) option rev > 1M sathe takrave, (industry != Technology) nahi.
    */
    private static ScenarioInfo pickElseSource(List<ScenarioInfo> falseSources, ConditionInfo condition, MethodInfo methodInfo){

        ScenarioInfo best = falseSources[0];
        Integer bestScore = 99999;

        for(ScenarioInfo candidate : falseSources){

            if(candidate == null){
                continue;
            }

            Integer score = 0;

            for(ConditionInfo elseIf : condition.elseIfConditions){

                ScenarioInfo preview = new ScenarioInfo();
                preview.name = 'Preview';

                applyCondition(preview, elseIf, true, methodInfo);

                if(conflicts(candidate, preview)){
                    score++;
                }
            }

            if(score < bestScore){
                bestScore = score;
                best = candidate;
            }
        }

        return best;
    }

    private static List<ScenarioInfo> buildElseIfChainScenarios(
        ScenarioInfo outerFalseScenario, ConditionInfo condition, MethodInfo methodInfo
    ){
        System.debug('ScenarioBuilder buildElseIfChainScenarios');
        List<ScenarioInfo> result =
            new List<ScenarioInfo>();

        if(
            condition == null ||
            condition.elseIfConditions == null
        ){
            return result;
        }

        List<ConditionInfo> elseIfConditions =
            condition.elseIfConditions;

        for(
            Integer i = 0;
            i < elseIfConditions.size();
            i++
        ){

            ScenarioInfo scenario =
                cloneScenario(outerFalseScenario);

            // Pehla na badha else-if FALSE
            for(
                Integer j = 0;
                j < i;
                j++
            ){

                applyCondition(
                    scenario,
                    elseIfConditions[j],
                    false,
                    methodInfo
                );
            }

            // Current else-if TRUE
            applyCondition(
                scenario,
                elseIfConditions[i],
                true,
                methodInfo
            );

            result.add(scenario);
        }

        return result;
    }

    private static ScenarioInfo buildFinalElseScenario(
        ScenarioInfo outerFalseScenario, ConditionInfo condition, MethodInfo methodInfo
    ){
        System.debug('ScenarioBuilder buildFinalElseScenario');
        ScenarioInfo scenario =
            cloneScenario(outerFalseScenario);

        List<ConditionInfo> conditions =
            condition.elseIfConditions;

        if(
            conditions == null ||
            conditions.isEmpty()
        ){
            return scenario;
        }

        for(ConditionInfo elseIfCondition : conditions){

            ConditionValueResolver.resolve(elseIfCondition);

            populateConditionMetadata(
                elseIfCondition,
                methodInfo
            );
        }

        /*
         * Badha else-if same field par hoy (x == 'A' / x == 'B') to
         * getElseValue() je badha thi alag value aape chhe.
         * Alag fields hoy to darek ne false karo.
         */
        if(shareSingleTarget(conditions)){

            ConditionInfo first = conditions[0];

            addFieldValue(
                scenario,
                first,
                ConditionValueResolver.getElseValue(conditions)
            );

            scenario.name +=
                '_' +
                first.targetField +
                '_Else';

            return scenario;
        }

        for(ConditionInfo elseIfCondition : conditions){

            applyCondition(
                scenario,
                elseIfCondition,
                false,
                methodInfo
            );
        }

        scenario.name += '_Else';

        return scenario;
    }

    private static Boolean shareSingleTarget(
        List<ConditionInfo> conditions
    ){
        System.debug('ScenarioBuilder shareSingleTarget');
        ConditionInfo first = conditions[0];

        if(
            first == null ||
            String.isBlank(first.targetVariable) ||
            String.isBlank(first.targetField)
        ){
            return false;
        }

        for(ConditionInfo current : conditions){

            if(
                current == null ||
                current.isCompoundCondition == true ||
                current.isBooleanVariable ||
                current.isNullCheck ||
                current.isMethodCondition ||
                current.targetVariable != first.targetVariable ||
                current.targetField != first.targetField
            ){
                return false;
            }
        }

        return true;
    }

    // METADATA
    private static Boolean isMethodParameter(
        MethodInfo methodInfo, String variableName
    ){      
        System.debug('ScenarioBuilder isMethodParameter');
        if(
            methodInfo == null ||
            methodInfo.parameters == null ||
            String.isBlank(variableName)
        ){
            return false;
        }

        for(ParameterInfo parameter : methodInfo.parameters){

            if(parameter.name == variableName){
                return true;
            }
        }

        return false;
    }

    private static void populateConditionMetadata(
        ConditionInfo condition, MethodInfo methodInfo
    ){
        System.debug('ScenarioBuilder populateConditionMetadata');
        if(
            condition == null ||
            methodInfo == null
        ){
            return;
        }

        /*
         * Parameter par direct condition: fieldType = parameter no type
         * (INTEGER, STRING, BOOLEAN...), jethi sachi value select thay.
         */
        if(
            String.isBlank(condition.targetField) &&
            String.isNotBlank(condition.targetVariable)
        ){

            if(methodInfo.parameters != null){

                for(ParameterInfo parameter : methodInfo.parameters){

                    if(
                        parameter.name == condition.targetVariable &&
                        String.isNotBlank(parameter.type)
                    ){
                        condition.fieldType =
                            parameter.type.toUpperCase();

                        break;
                    }
                }
            }

            return;
        }

        if(
            String.isBlank(condition.targetVariable) ||
            String.isBlank(condition.targetField)
        ){
            return;
        }

        /*
         * 1. Method parameter (Account acc -> acc.Name)
         */
        if(methodInfo.parameters != null){

            for(ParameterInfo parameter : methodInfo.parameters){

                if(parameter.name == condition.targetVariable){

                    condition.objectName =
                        parameter.type;

                    condition.fieldType =
                        FieldMetadataResolver.getFieldType(
                            parameter.type,
                            condition.targetField
                        );

                    return;
                }
            }
        }

        /*
         * 2. SOQL query variable (Account acc = [SELECT ...]; acc.Industry)
         */
        if(methodInfo.queries != null){

            for(QueryInfo query : methodInfo.queries){

                if(
                    query != null &&
                    query.variableName == condition.targetVariable
                ){

                    condition.objectName =
                        query.objectName;

                    condition.fieldType =
                        FieldMetadataResolver.getFieldType(
                            query.objectName,
                            condition.targetField
                        );

                    return;
                }
            }
        }
    }

    /*
     * targetField blank hoy (boolean parameter / method parameter) to
     * parameterValues ma, nahitar object field value tarike set kare chhe.
     */
    private static void addConditionValueWithLabel(
        ScenarioInfo scenario, ConditionInfo condition, String value, String label
    ){
        System.debug('ScenarioBuilder addConditionValueWithLabel');
        if(
            scenario == null ||
            condition == null ||
            String.isBlank(condition.targetVariable)
        ){
            return;
        }

        if(String.isBlank(condition.targetField)){

            scenario.parameterValues.put(
                condition.targetVariable,
                value
            );

            scenario.name +=
                '_' +
                condition.targetVariable +
                '_' +
                label;

            return;
        }

        addFieldValue(
            scenario,
            condition,
            value
        );

        scenario.name +=
            '_' +
            condition.targetField +
            '_' +
            label;
    }

    private static void addFieldValue(
        ScenarioInfo scenario, ConditionInfo condition, String value
    ){
        System.debug('ScenarioBuilder addFieldValue');
        /*
         * value == null: "default value rakho" (e.g. reference field no
         * not-null scenario). Pehla null put thatu hatu, je field ne null
         * kari deto hato.
         */
        if(
            scenario == null ||
            condition == null ||
            value == null ||
            String.isBlank(condition.targetVariable) ||
            String.isBlank(condition.targetField)
        ){
            return;
        }

        if(!scenario.fieldValues.containsKey(
            condition.targetVariable
        )){

            scenario.fieldValues.put(
                condition.targetVariable,
                new Map<String,String>()
            );
        }

        scenario.fieldValues
            .get(condition.targetVariable)
            .put(
                condition.targetField,
                value
            );
    }

    // SINGLE CONDITION BUILDERS
    private static List<ScenarioInfo> buildBooleanScenario(
        ScenarioInfo source, ConditionInfo condition
    ){
        System.debug('ScenarioBuilder buildBooleanScenario');
        List<ScenarioInfo> result =
            new List<ScenarioInfo>();

        if(
            source == null ||
            condition == null ||
            String.isBlank(condition.targetVariable)
        ){
            return result;
        }

        ScenarioInfo trueScenario =
            cloneScenario(source);

        addConditionValueWithLabel(
            trueScenario,
            condition,
            'true',
            'True'
        );

        result.add(trueScenario);

        ScenarioInfo falseScenario =
            cloneScenario(source);

        addConditionValueWithLabel(
            falseScenario,
            condition,
            'false',
            'False'
        );

        result.add(falseScenario);

        return result;
    }

    private static List<ScenarioInfo> buildNullScenario(
        ScenarioInfo source, ConditionInfo condition
    ){
        System.debug('ScenarioBuilder buildNullScenario');
        List<ScenarioInfo> result =
            new List<ScenarioInfo>();

        ScenarioInfo notNullScenario =
            cloneScenario(source);

        addConditionValueWithLabel(
            notNullScenario,
            condition,
            ConditionValueResolver.getNotNullValue(condition),
            'NotNull'
        );

        result.add(notNullScenario);

        ScenarioInfo nullScenario =
            cloneScenario(source);

        addConditionValueWithLabel(
            nullScenario,
            condition,
            'null',
            'Null'
        );

        result.add(nullScenario);

        return result;
    }

    private static List<ScenarioInfo> buildComparisonScenario(
        ScenarioInfo source, ConditionInfo condition
    ){
        System.debug('ScenarioBuilder buildComparisonScenario');
        List<ScenarioInfo> result =
            new List<ScenarioInfo>();

        ScenarioInfo trueScenario =
            cloneScenario(source);

        addConditionValueWithLabel(
            trueScenario,
            condition,
            condition.trueValue,
            'True'
        );

        result.add(trueScenario);

        ScenarioInfo falseScenario =
            cloneScenario(source);

        addConditionValueWithLabel(
            falseScenario,
            condition,
            condition.falseValue,
            'False'
        );

        result.add(falseScenario);

        return result;
    }

    private static List<ScenarioInfo> buildMethodScenario(
        ScenarioInfo source, ConditionInfo condition
    ){
        System.debug('ScenarioBuilder buildMethodScenario');
        List<ScenarioInfo> result =
            new List<ScenarioInfo>();

        /*
         * TRUE scenario
         */
        if(!isAuraHandledExceptionScenario(condition, true)){

            ScenarioInfo trueScenario =
                cloneScenario(source);

            if(String.isBlank(condition.targetField)){

                trueScenario.parameterValues.put(
                    condition.targetVariable,
                    condition.trueValue
                );
            }
            else{

                addFieldValue(
                    trueScenario,
                    condition,
                    condition.trueValue
                );
            }

            trueScenario.name +=
                '_' +
                condition.targetVariable +
                '_True';

            trueScenario.throwsException =
                condition.exceptionInTrueBody;

            trueScenario.exceptionType =
                condition.trueExceptionType;

            trueScenario.exceptionMessage =
                condition.trueExceptionMessage;

            result.add(trueScenario);
        }

        /*
         * FALSE scenario
         */
        if(!isAuraHandledExceptionScenario(condition, false)){

            ScenarioInfo falseScenario =
                cloneScenario(source);

            if(String.isBlank(condition.targetField)){

                falseScenario.parameterValues.put(
                    condition.targetVariable,
                    condition.falseValue
                );
            }
            else{

                addFieldValue(
                    falseScenario,
                    condition,
                    condition.falseValue
                );
            }

            falseScenario.name +=
                '_' +
                condition.targetVariable +
                '_False';

            falseScenario.throwsException =
                condition.exceptionInFalseBody;

            falseScenario.exceptionType =
                condition.falseExceptionType;

            falseScenario.exceptionMessage =
                condition.falseExceptionMessage;

            result.add(falseScenario);
        }

        return result;
    }

    // CLONE / DUPLICATES
    private static ScenarioInfo cloneScenario(
        ScenarioInfo source
    ){
        System.debug('ScenarioBuilder cloneScenario');
        ScenarioInfo clone =
            new ScenarioInfo();

        if(source == null){
            return clone;
        }

        clone.name =
            source.name;

        clone.parameterValues.putAll(
            source.parameterValues
        );

        for(String variable : source.fieldValues.keySet()){

            clone.fieldValues.put(
                variable,
                new Map<String,String>(
                    source.fieldValues.get(variable)
                )
            );
        }

        clone.throwsException =
            source.throwsException;

        clone.exceptionType =
            source.exceptionType;

        clone.exceptionMessage =
            source.exceptionMessage;

        return clone;
    }

    private static List<ScenarioInfo> removeDuplicateScenarios(
        List<ScenarioInfo> scenarios
    ){
        System.debug('ScenarioBuilder removeDuplicateScenarios');
        List<ScenarioInfo> result =
            new List<ScenarioInfo>();

        Set<String> uniqueKeys =
            new Set<String>();

        for(ScenarioInfo scenario : scenarios){

            if(scenario == null){
                continue;
            }

            /*
             * Exception flag/type pan key ma: same data thi alag outcome
             * (exception vs normal) na hoy, pan safe rahevu.
             */
            String key =
                buildParameterKey(scenario.parameterValues) +
                '|' +
                buildFieldKey(scenario.fieldValues) +
                '|' +
                String.valueOf(scenario.throwsException) +
                '|' +
                scenario.exceptionType;

            if(!uniqueKeys.contains(key)){

                uniqueKeys.add(key);

                result.add(scenario);
            }
        }

        return result;
    }

    private static String buildParameterKey(
        Map<String,String> values
    ){
        System.debug('ScenarioBuilder buildParameterKey');
        if(values == null || values.isEmpty()){
            return '';
        }

        List<String> keys =
            new List<String>();

        for(String key : values.keySet()){

            if(String.isBlank(key)){
                continue;
            }

            keys.add(key);
        }

        keys.sort();

        List<String> parts =
            new List<String>();

        for(String key : keys){

            parts.add(
                key +
                '=' +
                String.valueOf(values.get(key))
            );
        }

        return String.join(parts, '|');
    }

    private static String buildFieldKey(
        Map<String,Map<String,String>> values
    ){
        System.debug('ScenarioBuilder buildFieldKey');
        if(values == null || values.isEmpty()){
            return '';
        }

        List<String> variables =
            new List<String>();

        for(String variable : values.keySet()){

            if(String.isBlank(variable)){
                continue;
            }

            variables.add(variable);
        }

        variables.sort();

        List<String> parts =
            new List<String>();

        for(String variable : variables){

            parts.add(
                variable +
                '{' +
                buildParameterKey(values.get(variable)) +
                '}'
            );
        }

        return String.join(parts, '|');
    }

    // VALIDATION
    private static Boolean isInvalidScenario(
        ScenarioInfo scenario, MethodInfo methodInfo
    ){
        System.debug('ScenarioBuilder isInvalidScenario');
        if(
            scenario == null ||
            methodInfo == null ||
            methodInfo.parameters == null
        ){
            return false;
        }

        for(ParameterInfo parameter : methodInfo.parameters){

            if(String.isBlank(parameter.type)){
                continue;
            }

            String objectName;

            if(getGlobalDescribe().containsKey(parameter.type)){
                objectName = parameter.type;
            }
            else if(parameter.type == 'Id'){

                if(methodInfo.queries != null){

                    for(QueryInfo query : methodInfo.queries){

                        if(
                            query != null &&
                            query.whereParameters != null &&
                            query.whereParameters.contains(parameter.name)
                        ){
                            objectName = query.objectName;
                            break;
                        }
                    }
                }
            }
            else{
                continue;
            }

            if(
                String.isBlank(objectName) ||
                !getGlobalDescribe().containsKey(objectName)
            ){
                continue;
            }

            Map<String,String> values;

            if(scenario.fieldValues.containsKey(parameter.name)){

                values = scenario.fieldValues.get(parameter.name);
            }
            else if(methodInfo.queries != null){

                for(QueryInfo query : methodInfo.queries){

                    if(
                        query == null ||
                        query.objectName != objectName
                    ){
                        continue;
                    }

                    if(
                        query.whereParameters != null &&
                        query.whereParameters.contains(parameter.name) &&
                        scenario.fieldValues.containsKey(query.variableName)
                    ){
                        values = scenario.fieldValues.get(query.variableName);
                        break;
                    }
                }
            }

            if(values == null){
                continue;
            }

            Map<String,Schema.SObjectField> fieldMap =
                getGlobalDescribe()
                    .get(objectName)
                    .getDescribe()
                    .fields
                    .getMap();

            for(String fieldName : values.keySet()){

                if(!fieldMap.containsKey(fieldName)){
                    continue;
                }

                Schema.DescribeFieldResult field =
                    fieldMap.get(fieldName).getDescribe();

                if(
                    !field.isNillable() &&
                    (
                        values.get(fieldName) == null ||
                        values.get(fieldName) == '' ||
                        values.get(fieldName) == 'null'
                    )
                ){
                    return true;
                }
            }
        }

        return false;
    }

    private static Boolean isAuraHandledExceptionScenario(
        ConditionInfo condition, Boolean isTrue
    ){
        System.debug('ScenarioBuilder isAuraHandledExceptionScenario');
        if(condition == null){
            return false;
        }

        String exceptionType =
            isTrue
            ? condition.trueExceptionType
            : condition.falseExceptionType;

        return
            String.isNotBlank(exceptionType) &&
            exceptionType == 'AuraHandledException';
    }
}