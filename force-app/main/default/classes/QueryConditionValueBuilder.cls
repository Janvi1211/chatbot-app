// Design rules (class/method size, complexity) intentionally suppressed: large code-generator class.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class QueryConditionValueBuilder {

    private static Map<String, Schema.SObjectType> globalDescribe;

    private static Map<String, Schema.SObjectType> describeMap(){
        if(globalDescribe == null){
            globalDescribe = Schema.getGlobalDescribe();
        }
        return globalDescribe;
    }

    private static Schema.DescribeFieldResult findField(String objectName, String fieldName){

        if(String.isBlank(objectName) || String.isBlank(fieldName)){
            return null;
        }

        Schema.SObjectType objectType = describeMap().get(objectName);

        if(objectType == null){
            return null;
        }

        Schema.SObjectField token = objectType.getDescribe().fields.getMap().get(fieldName);

        return token == null ? null : token.getDescribe();
    }

    // Correct assignment key (Industry) even when written in lower case in the SOQL
    public static String apiName(String objectName, String fieldName){
        Schema.DescribeFieldResult d = findField(objectName, fieldName);
        return d == null ? null : d.getName();
    }

    public static String firstActivePicklist(String objectName, String fieldName){

        Schema.DescribeFieldResult d = findField(objectName, fieldName);

        if(d == null || d.getType() != Schema.DisplayType.Picklist){
            return null;
        }

        List<String> values = activeValues(d);

        return values.isEmpty() ? null : values[0];
    }

    /*
     * bound   : value of the bind variable (unquoted). null if the parameter is null/unknown.
     * existing: Apex value already chosen for the same field (for range / != merging)
     * return  : Apex-ready value, null = do not override the field
     */
    public static String toFieldValue(
        String objectName,
        QueryConditionInfo c,
        String bound,
        String existing
    ){

        if(c == null || c.isRelationshipField == true){
            return null;
        }

        Schema.DescribeFieldResult d = findField(objectName, c.fieldApiName);

        // Skip non-createable fields such as Id, IsClosed, IsDeleted
        if(d == null || !d.isCreateable()){
            return null;
        }

        Schema.DisplayType type = d.getType();
        String op = String.isBlank(c.operator) ? '=' : c.operator.toUpperCase();

        // field = null / field != null
        if(c.isNullLiteral == true){

            if(op == '='){
                return d.isNillable() ? 'null' : null;
            }

            return existing != null ? existing : sample(d, type);
        }

        String operand;

        if(String.isNotBlank(c.parameterName)){
            operand = bound;
        }
        else if(c.isInClause == true){
            operand = (c.constantValues == null || c.constantValues.isEmpty())
                ? null
                : c.constantValues[0];
        }
        else{
            operand = c.constantValue;
        }

        if(operand == null){
            return null;
        }

        if(type == Schema.DisplayType.Boolean){

            if(!operand.equalsIgnoreCase('true') && !operand.equalsIgnoreCase('false')){
                return null;
            }

            Boolean flag = operand.equalsIgnoreCase('true');
            return String.valueOf(op == '!=' ? !flag : flag);
        }

        if(isNumeric(type)){
            return numericValue(type, op, operand, existing);
        }

        if(type == Schema.DisplayType.Date || type == Schema.DisplayType.DateTime){
            return dateValue(type, op, operand);
        }

        if(isTextual(type)){
            return textValue(d, type, op, operand, existing);
        }

        return null;
    }

    // Converts text to Decimal; null if it is not a number (or null)
    private static Decimal toDecimalOrNull(String text){
        if(String.isBlank(text)){
            return null;
        }
        try{
            return Decimal.valueOf(text.trim());
        }
        catch(Exception e){
            return null;
        }
    }

    private static String numericValue(
        Schema.DisplayType type,
        String op,
        String operand,
        String existing
    ){

        Decimal boundary = toDecimalOrNull(operand);

        if(boundary == null){
            return null;
        }

        // Amount >= 100 AND Amount <= 200: keep the first value only if it satisfies both
        Decimal existingValue = toDecimalOrNull(existing);

        if(existingValue != null && satisfies(existingValue, op, boundary)){
            return existing;
        }

        Decimal value = boundary;

        if(op == '>' || op == '!='){
            value = boundary + 1;
        }
        else if(op == '<'){
            value = boundary - 1;
        }

        if(type == Schema.DisplayType.Integer || type == Schema.DisplayType.Long){
            value = value.setScale(0, RoundingMode.CEILING);
        }

        return String.valueOf(value);
    }

    private static Boolean satisfies(Decimal v, String op, Decimal b){

        if(op == '>'){ return v > b; }
        if(op == '>='){ return v >= b; }
        if(op == '<'){ return v < b; }
        if(op == '<='){ return v <= b; }
        if(op == '!='){ return v != b; }

        return v == b;
    }

    // DATE / DATETIME
    private static String dateValue(Schema.DisplayType type, String op, String operand){

        Boolean isDateTime = type == Schema.DisplayType.DateTime;
        String v = operand.trim();
        String expression;

        Matcher m = Pattern.compile(
            '^(\\d{4})-(\\d{2})-(\\d{2})(?:[T ](\\d{2}):(\\d{2}):(\\d{2}))?.*$'
        ).matcher(v);

        if(m.matches()){

            Integer y = Integer.valueOf(m.group(1));
            Integer mo = Integer.valueOf(m.group(2));
            Integer d = Integer.valueOf(m.group(3));

            if(isDateTime){

                Integer h = m.group(4) == null ? 0 : Integer.valueOf(m.group(4));
                Integer mi = m.group(5) == null ? 0 : Integer.valueOf(m.group(5));
                Integer s = m.group(6) == null ? 0 : Integer.valueOf(m.group(6));

                expression =
                    'Datetime.newInstanceGmt(' + y + ', ' + mo + ', ' + d + ', ' + h + ', ' + mi + ', ' + s + ')';
            }
            else{
                expression = 'Date.newInstance(' + y + ', ' + mo + ', ' + d + ')';
            }
        }
        else{

            // TODAY / LAST_N_DAYS:30 / NEXT_MONTH / THIS_YEAR ...
            String upper = v.toUpperCase();
            Integer amount;

            if(upper == 'TODAY' || upper.startsWith('THIS_')){
                amount = 0;
            }
            else if(upper == 'YESTERDAY' || upper.startsWith('LAST_')){
                amount = -1;
            }
            else if(upper == 'TOMORROW' || upper.startsWith('NEXT_')){
                amount = 1;
            }
            else{
                return null;
            }

            String unit = 'addDays';

            if(upper.contains('MONTH')){
                unit = 'addMonths';
            }
            else if(upper.contains('YEAR')){
                unit = 'addYears';
            }
            else if(upper.contains('QUARTER')){
                unit = 'addMonths';
                amount = amount * 3;
            }
            else if(upper.contains('WEEK')){
                amount = amount * 7;
            }

            expression = isDateTime ? 'Datetime.now()' : 'Date.today()';

            if(amount != 0){
                expression += '.' + unit + '(' + amount + ')';
            }
        }

        Integer shift = (op == '>' || op == '!=') ? 1 : (op == '<' ? -1 : 0);

        if(shift != 0){
            expression += '.addDays(' + shift + ')';
        }

        return expression;
    }

    // Number of LIKE values generated in this transaction (keeps generated records unique)
    private static Integer likeValueCount = 0;

    // TEXT / PICKLIST / EMAIL
    private static String textValue(
        Schema.DescribeFieldResult d,
        Schema.DisplayType type,
        String op,
        String operand,
        String existing
    ){

        String value = operand;

        List<String> active =
            type == Schema.DisplayType.Picklist
            ? activeValues(d)
            : new List<String>();

        if(op == 'LIKE'){
            // '%' also matches nothing: 'Test%' -> 'Test', '%corp' -> 'corp'.
            // Each further LIKE value gets a number ('Test', 'Test2', 'Test3', ...): it still matches
            // the pattern but records are no longer identical, so Duplicate Rules do not block the inserts.
            likeValueCount++;
            String wildcard = likeValueCount == 1 ? '' : String.valueOf(likeValueCount);
            value = value.replace('%', wildcard).replace('_', 'a');

            // Pattern was only wildcards ('%'): use a readable value
            if(String.isBlank(value)){
                value = 'Test' + wildcard;
            }
        }
        else if(op == '!='){

            if(existing != null && !unquote(existing).equalsIgnoreCase(operand)){
                return existing;
            }

            value = 'GeneratedValue';

            for(String candidate : active){
                if(!candidate.equalsIgnoreCase(operand)){
                    value = candidate;
                    break;
                }
            }

            if(value.equalsIgnoreCase(operand)){
                value = 'OtherValue';
            }
        }
        else if(!active.isEmpty()){

            Boolean found = false;

            for(String candidate : active){
                if(candidate.equalsIgnoreCase(value)){
                    value = candidate;
                    found = true;
                    break;
                }
            }

            if(!found && d.isRestrictedPicklist()){
                value = active[0];
            }
        }

        if(type == Schema.DisplayType.Email && !value.contains('@')){
            value += '@example.com';
        }

        Integer maxLength = d.getLength();

        if(maxLength > 0 && value.length() > maxLength){
            value = value.left(maxLength);
        }

        return quote(value);
    }

    // sample value for != null
    private static String sample(Schema.DescribeFieldResult d, Schema.DisplayType type){

        if(type == Schema.DisplayType.Boolean){ return 'true'; }
        if(isNumeric(type)){ return '1'; }
        if(type == Schema.DisplayType.Date){ return 'Date.today()'; }
        if(type == Schema.DisplayType.DateTime){ return 'Datetime.now()'; }

        if(isTextual(type)){

            List<String> active =
                type == Schema.DisplayType.Picklist
                ? activeValues(d)
                : new List<String>();

            String value = !active.isEmpty()
                ? active[0]
                : (type == Schema.DisplayType.Email ? 'generated@example.com' : 'GeneratedValue');

            Integer maxLength = d.getLength();

            if(maxLength > 0 && value.length() > maxLength){
                value = value.left(maxLength);
            }

            return quote(value);
        }

        return null;
    }

    private static List<String> activeValues(Schema.DescribeFieldResult d){

        List<String> values = new List<String>();

        for(Schema.PicklistEntry entry : d.getPicklistValues()){
            if(entry.isActive()){
                values.add(entry.getValue());
            }
        }

        return values;
    }

    private static Boolean isNumeric(Schema.DisplayType type){
        return
            type == Schema.DisplayType.Integer ||
            type == Schema.DisplayType.Long ||
            type == Schema.DisplayType.Double ||
            type == Schema.DisplayType.Currency ||
            type == Schema.DisplayType.Percent;
    }

    private static Boolean isTextual(Schema.DisplayType type){
        return
            type == Schema.DisplayType.String ||
            type == Schema.DisplayType.TextArea ||
            type == Schema.DisplayType.Email ||
            type == Schema.DisplayType.Phone ||
            type == Schema.DisplayType.Url ||
            type == Schema.DisplayType.Picklist ||
            type == Schema.DisplayType.Combobox;
    }

    private static String quote(String v){
        return '\'' + String.escapeSingleQuotes(v) + '\'';
    }

    private static String unquote(String v){

        if(v != null && v.length() >= 2 && v.startsWith('\'') && v.endsWith('\'')){
            return v.substring(1, v.length() - 1);
        }

        return v;
    }

    // Contact + 'Account' -> describe of Contact.AccountId (single-target references only)
    public static Schema.DescribeFieldResult referenceFieldFor(String objectName, String relationshipName){

        Schema.SObjectType objectType = describeMap().get(objectName);

        if(objectType == null || String.isBlank(relationshipName)){
            return null;
        }

        for(Schema.SObjectField token : objectType.getDescribe().fields.getMap().values()){

            Schema.DescribeFieldResult d = token.getDescribe();

            if(
                d.getType() == Schema.DisplayType.Reference &&
                d.getRelationshipName() != null &&
                d.getRelationshipName().equalsIgnoreCase(relationshipName)
            ){
                List<Schema.SObjectType> refs = d.getReferenceTo();

                if(refs != null && refs.size() == 1){
                    return d;
                }
            }
        }

        return null;
    }

    // Converts 'Account.Name = :x' into the parent's 'Name = :x' condition
    public static QueryConditionInfo forParent(QueryConditionInfo source, String parentField){

        QueryConditionInfo copy = new QueryConditionInfo();

        copy.fieldApiName = parentField;
        copy.operator = source.operator;
        copy.parameterName = source.parameterName;
        copy.constantValue = source.constantValue;
        copy.constantValues = source.constantValues;
        copy.isInClause = source.isInClause;
        copy.isLikeClause = source.isLikeClause;
        copy.isNullLiteral = source.isNullLiteral;
        copy.isBooleanLiteral = source.isBooleanLiteral;
        copy.isDateLiteral = source.isDateLiteral;
        copy.isRelationshipField = false;

        return copy;
    }
    // AccountId = :x  ->  'Account' (for the Id field, the object itself)
    public static String referenceTarget(String objectName, String fieldName){

        if(String.isBlank(fieldName) || fieldName.equalsIgnoreCase('Id')){
            return objectName;
        }

        Schema.DescribeFieldResult d = findField(objectName, fieldName);

        if(d == null || d.getType() != Schema.DisplayType.Reference){
            return objectName;
        }

        List<Schema.SObjectType> refs = d.getReferenceTo();

        return (refs != null && refs.size() == 1)
            ? refs[0].getDescribe().getName()
            : objectName;
    }

    public static Boolean isReference(String objectName, String fieldName){
        Schema.DescribeFieldResult d = findField(objectName, fieldName);
        return d != null && d.getType() == Schema.DisplayType.Reference;
    }
}