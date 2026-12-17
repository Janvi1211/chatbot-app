// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class ConditionValueResolver {

    private static Map<String, Schema.SObjectType> globalDescribe;

    private static Map<String, Schema.SObjectType> getGlobalDescribe() {

        if (globalDescribe == null) {
            globalDescribe = Schema.getGlobalDescribe();
        }

        return globalDescribe;
    }

    // ============================================================
    // RESOLVE
    // ============================================================
    public static void resolve(ConditionInfo info){

        if(info == null){
            return;
        }

        if(info.isCompoundCondition == true){

            if(info.childConditions != null){

                for(ConditionInfo child : info.childConditions){
                    resolve(child);
                }
            }

            return;
        }

        if(info.isMethodCondition == true){
            resolveMethod(info);
            return;
        }

        if(info.isBooleanVariable == true){
            resolveBoolean(info);
            return;
        }

        if(info.isNullCheck == true){

            populateFieldInfo(info);

            /*
             * FIX: pehla "x != null" ma trueValue = 'null' hatu (ulatu).
             *   x == null : true = null,    false = notNull
             *   x != null : true = notNull, false = null
             */
            Boolean isEquality = info.operator == '==';
            String notNullValue = getNotNullValue(info);

            info.trueValue = isEquality ? 'null' : notNullValue;
            info.falseValue = isEquality ? notNullValue : 'null';

            return;
        }

        if(info.operator == '=='){

            populateFieldInfo(info);

            info.trueValue = info.rightExpression;
            info.falseValue = getDifferentValue(info);

            return;
        }

        if(info.operator == '!='){

            populateFieldInfo(info);

            info.trueValue = getDifferentValue(info);
            info.falseValue = info.rightExpression;

            return;
        }

        if(
            info.operator == '>' ||
            info.operator == '>=' ||
            info.operator == '<' ||
            info.operator == '<='
        ){

            populateFieldInfo(info);

            info.trueValue = getComparisonTrueValue(info);
            info.falseValue = getComparisonFalseValue(info);
        }
    }

    // ============================================================
    // METHOD CONDITION
    // ============================================================
    private static void resolveMethod(ConditionInfo info){

        info.trueValue = null;
        info.falseValue = null;

        String target =
            info.methodTarget == null
            ? ''
            : info.methodTarget.trim().toLowerCase();

        String name =
            info.methodName == null
            ? ''
            : info.methodName.trim().toLowerCase();

        if(
            target == 'string' &&
            info.methodArguments != null &&
            info.methodArguments.size() == 1
        ){

            String arg = info.methodArguments[0];

            if(arg != null && arg.contains('.')){

                List<String> parts = arg.split('\\.');

                if(parts.size() >= 2){
                    info.targetVariable = parts[0];
                    info.targetField = parts[1];
                }
            }
            else{
                info.targetVariable = arg;
            }

            // FIX: isEmpty / isNotEmpty pan, ane case-insensitive
            if(name == 'isblank' || name == 'isempty'){
                info.trueValue = '';
                info.falseValue = 'Test Value';
            }
            else if(name == 'isnotblank' || name == 'isnotempty'){
                info.trueValue = 'Test Value';
                info.falseValue = '';
            }
        }

        /*
         * FIX: !String.isBlank(x) ma isNegatedMethod set thatu hatu
         * pan koi vaparatu nahotu, etle true/false ulta hata.
         */
        if(info.isNegatedMethod == true){

            String swap = info.trueValue;
            info.trueValue = info.falseValue;
            info.falseValue = swap;
        }
    }

    // ============================================================
    // BOOLEAN CONDITION
    // ============================================================
    private static void resolveBoolean(ConditionInfo info){

        String expression =
            info.leftExpression == null
            ? ''
            : info.leftExpression.trim();

        Boolean negated = expression.startsWith('!');

        if(negated){
            expression = expression.substring(1).trim();
        }

        Boolean isSimple =
            Pattern.matches(
                '[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z_][A-Za-z0-9_]*)?',
                expression
            ) &&
            expression.toLowerCase() != 'true' &&
            expression.toLowerCase() != 'false';

        if(!isSimple){

            // isValid(x), true/false literal vagere: scenario nahi banave
            info.targetVariable = null;
            info.targetField = null;

        }
        else if(expression.contains('.')){

            /*
             * FIX: acc.IsActive pehla poru "acc.IsActive" targetVariable
             * banta hatu. Have variable ane field alag.
             */
            List<String> parts = expression.split('\\.');

            info.targetVariable = parts[0];
            info.targetField = parts[1];
        }
        else{

            info.targetVariable = expression;
            info.targetField = null;
        }

        // FIX: !flag ma true/false ulta
        info.trueValue = negated ? 'false' : 'true';
        info.falseValue = negated ? 'true' : 'false';
    }

    // ============================================================
    // NOT NULL VALUE
    // ============================================================
    public static String getNotNullValue(
        ConditionInfo condition
    ){

        if(condition == null){
            return 'null';
        }

        String fieldType =
            condition.fieldType != null
            ? condition.fieldType.toUpperCase()
            : '';

        if(
            fieldType == 'STRING' ||
            fieldType == 'TEXTAREA' ||
            fieldType == 'PHONE' ||
            fieldType == 'EMAIL' ||
            fieldType == 'URL'
        ){
            return 'Test Value';
        }

        if(fieldType == 'PICKLIST'){

            // FIX: restricted picklist ma 'Test Value' invalid, real value lo
            String picklistValue =
                getPicklistValue(condition, new Set<String>());

            return picklistValue != null
                ? picklistValue
                : 'Test Value';
        }

        if(
            fieldType == 'INTEGER' ||
            fieldType == 'LONG' ||
            fieldType == 'DOUBLE' ||
            fieldType == 'DECIMAL' ||
            fieldType == 'CURRENCY' ||
            fieldType == 'PERCENT'
        ){
            return '100';
        }

        if(fieldType == 'BOOLEAN'){
            return 'true';
        }

        if(fieldType == 'DATE'){
            return 'Date.today()';
        }

        if(fieldType == 'DATETIME'){
            return 'Datetime.now()';
        }

        if(fieldType == 'TIME'){
            return 'Time.newInstance(10, 0, 0, 0)';
        }

        if(
            fieldType == 'REFERENCE' ||
            fieldType == 'ID'
        ){

            /*
             * FIX: pehla 'testId' return thatu hatu, je generated code ma
             * undefined variable hatu (compile error).
             *  - User lookup: logged-in user
             *  - baki: null return = "default value rakho" (parent record
             *    LookupBuilder pehla thi banave chhe). ScenarioBuilder null
             *    value ne skip kare chhe.
             */
            if(isUserReference(condition)){
                return 'UserInfo.getUserId()';
            }

            return null;
        }

        return 'Test Value';
    }

    // ============================================================
    // ELSE VALUE
    // ============================================================
    public static String getElseValue(
        List<ConditionInfo> conditions
    ){

        if(
            conditions == null ||
            conditions.isEmpty() ||
            conditions[0] == null
        ){
            return 'Test Value';
        }

        ConditionInfo first = conditions[0];

        Set<String> excluded =
            new Set<String>();

        for(ConditionInfo condition : conditions){

            if(
                condition != null &&
                condition.operator == '==' &&
                !String.isBlank(condition.rightExpression)
            ){
                excluded.add(
                    unquote(condition.rightExpression)
                );
            }
        }

        String picklistValue =
            getPicklistValue(first, excluded);

        if(picklistValue != null){
            return picklistValue;
        }

        String notNull = getNotNullValue(first);

        return notNull != null
            ? notNull
            : 'Test Value';
    }

    // ============================================================
    // COMPARISON VALUES
    // ============================================================
    private static String getComparisonTrueValue(
        ConditionInfo info
    ){

        if(info.operator == '=='){
            return info.rightExpression;
        }

        if(info.operator == '!='){
            return getDifferentValue(info);
        }

        if(info.operator == '>'){
            return shift(info.rightExpression, 1);
        }

        if(info.operator == '>='){
            return info.rightExpression;
        }

        if(info.operator == '<'){
            return shift(info.rightExpression, -1);
        }

        if(info.operator == '<='){
            return info.rightExpression;
        }

        return info.rightExpression;
    }

    private static String getComparisonFalseValue(
        ConditionInfo info
    ){

        if(info.operator == '=='){
            return getDifferentValue(info);
        }

        if(info.operator == '!='){
            return info.rightExpression;
        }

        if(info.operator == '>'){
            return info.rightExpression;
        }

        if(info.operator == '>='){
            return shift(info.rightExpression, -1);
        }

        if(info.operator == '<'){
            return info.rightExpression;
        }

        if(info.operator == '<='){
            return shift(info.rightExpression, 1);
        }

        return 'null';
    }

    /*
     * FIX: pehla hamesha 'DifferentValue' (string) aapatu hatu, je number /
     * boolean / date field par invalid hatu. Have right-side literal na type
     * mujab alag value:
     *   'Hot'     -> picklist ni biji value athva 'DifferentValue'
     *   5         -> 6
     *   true      -> false
     *   Date.x()  -> Date.x().addDays(1)
     */
    private static String getDifferentValue(
        ConditionInfo info
    ){

        String right =
            info.rightExpression == null
            ? ''
            : info.rightExpression.trim();

        String compactRight = compact(right);
        String lower = compactRight.toLowerCase();

        if(lower == 'null'){
            return getNotNullValue(info);
        }

        if(lower == 'true'){
            return 'false';
        }

        if(lower == 'false'){
            return 'true';
        }

        if(isQuoted(right)){

            String different =
                getPicklistValue(
                    info,
                    new Set<String>{ unquote(right) }
                );

            return different != null
                ? different
                : '\'DifferentValue\'';
        }

        if(
            isNumeric(compactRight) ||
            isDateExpression(compactRight)
        ){
            return shift(right, 1);
        }

        return '\'DifferentValue\'';
    }

    /*
     * Number ma amount umero/ghatado. Date/Datetime ma addDays(amount).
     * (Pehla Date.today() ma increment same value aapto hato, etle
     * true ane false scenario same banta hata.)
     */
    private static String shift(
        String value,
        Integer amount
    ){

        String compactValue = compact(value);

        if(isDateExpression(compactValue)){
            return compactValue + '.addDays(' + amount + ')';
        }

        if(isNumeric(compactValue)){

            // Decimal vaparyu: Integer.valueOf('5.5') exception aapto hato
            return String.valueOf(
                Decimal.valueOf(compactValue) + amount
            );
        }

        return value;
    }

    // ============================================================
    // FIELD INFO
    // ============================================================
    private static void populateFieldInfo(
        ConditionInfo info
    ){

        if(String.isBlank(info.leftExpression)){
            return;
        }

        List<String> parts =
            info.leftExpression.split('\\.');

        if(parts.size() == 2){

            info.targetVariable = parts[0];
            info.targetField = parts[1];

            return;
        }

        /*
         * FIX: method parameter par direct comparison (amount > 100,
         * status == 'Open') ma targetVariable set j nahotu thatu, etle
         * te conditions skip thati hati.
         */
        if(
            parts.size() == 1 &&
            Pattern.matches(
                '[A-Za-z_][A-Za-z0-9_]*',
                info.leftExpression.trim()
            )
        ){
            info.targetVariable = info.leftExpression.trim();
            info.targetField = null;
        }
    }

    // ============================================================
    // DESCRIBE HELPERS
    // ============================================================
    private static Schema.DescribeFieldResult getFieldDescribe(
        ConditionInfo condition
    ){

        if(
            condition == null ||
            String.isBlank(condition.objectName) ||
            String.isBlank(condition.targetField)
        ){
            return null;
        }

        Schema.SObjectType objectType =
            getGlobalDescribe().get(condition.objectName);

        if(objectType == null){
            return null;
        }

        Schema.SObjectField token =
            objectType
                .getDescribe()
                .fields
                .getMap()
                .get(condition.targetField);

        return token == null
            ? null
            : token.getDescribe();
    }

    private static String getPicklistValue(
        ConditionInfo condition,
        Set<String> excluded
    ){

        Schema.DescribeFieldResult field =
            getFieldDescribe(condition);

        if(
            field == null ||
            field.getType() != Schema.DisplayType.Picklist
        ){
            return null;
        }

        for(Schema.PicklistEntry entry : field.getPicklistValues()){

            if(
                entry.isActive() &&
                !excluded.contains(entry.getValue())
            ){
                return
                    '\'' +
                    String.escapeSingleQuotes(entry.getValue()) +
                    '\'';
            }
        }

        return null;
    }

    private static Boolean isUserReference(
        ConditionInfo condition
    ){

        Schema.DescribeFieldResult field =
            getFieldDescribe(condition);

        if(field == null){
            return false;
        }

        List<Schema.SObjectType> references =
            field.getReferenceTo();

        return
            references != null &&
            references.size() == 1 &&
            references[0] == Schema.User.SObjectType;
    }

    // ============================================================
    // STRING HELPERS
    // ============================================================
    private static String compact(String value){

        return value == null
            ? ''
            : value.replace(' ', '');
    }

    private static Boolean isQuoted(String value){

        return
            value != null &&
            value.trim().length() >= 2 &&
            value.trim().startsWith('\'') &&
            value.trim().endsWith('\'');
    }

    private static String unquote(String value){

        if(isQuoted(value)){

            String trimmed = value.trim();

            return trimmed.substring(1, trimmed.length() - 1);
        }

        return value == null
            ? null
            : value.trim();
    }

    private static Boolean isNumeric(String compactValue){

        return Pattern.matches(
            '-?\\d+(\\.\\d+)?',
            compactValue
        );
    }

    private static Boolean isDateExpression(String compactValue){

        String lower = compactValue.toLowerCase();

        return
            lower.startsWith('date.') ||
            lower.startsWith('datetime.') ||
            lower.startsWith('system.today()') ||
            lower.startsWith('system.now()');
    }
}