// Design rules (class/method size, complexity) intentionally suppressed: code-generator class.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class AssertionBuilder {

    private static Map<String, Schema.SObjectType> globalDescribe;

    private static Map<String, Schema.SObjectType> getGlobalDescribe() {

        if (globalDescribe == null) {
            globalDescribe = Schema.getGlobalDescribe();
        }

        return globalDescribe;
    }

    private static final Set<String> TRACKED_KINDS = new Set<String>{
        'INSERT', 'UPDATE', 'UPSERT', 'DELETE', 'UNDELETE', 'MERGE'
    };

    // Record count before the method call
    public static String buildPreCall(MethodInfo methodInfo, Integer index) {

        String code = '';

        for (String objectName : getTrackedOperations(methodInfo).keySet()) {
            code +=
                'Integer ' + countVariable('Before', objectName, index) +
                ' = [SELECT COUNT() FROM ' + objectName + ' WITH SYSTEM_MODE];\n';
        }

        return code.removeEnd('\n');
    }

    // Record count right after the call (so DML of other scenarios is not mixed in)
    public static String buildPostCall(MethodInfo methodInfo, Integer index) {

        String code = '';

        for (String objectName : getTrackedOperations(methodInfo).keySet()) {
            code +=
                'Integer ' + countVariable('After', objectName, index) +
                ' = [SELECT COUNT() FROM ' + objectName + ' WITH SYSTEM_MODE];\n';
        }

        return code.removeEnd('\n');
    }

    public static String build(MethodInfo methodInfo, String resultVariable) {
        return build(methodInfo, resultVariable, 0);
    }

    public static String build(
        MethodInfo methodInfo,
        String resultVariable,
        Integer index
    ) {

        if (methodInfo == null || String.isBlank(methodInfo.returnType)) {
            return '';
        }

        List<String> lines = new List<String>();

        if (methodInfo.returnType != 'void') {

            // A method that sometimes returns null would fail a not-null assert in a negative scenario
            if (canReturnNull(methodInfo)) {
                lines.add('// Method can return null in some branches, so value assertion is skipped.');
            }
            else {
                lines.add(
                    'Assert.isNotNull(' + resultVariable + ', \'Result should not be null\');'
                );

                // Every return is a literal: the result must be one of those values
                String literalAssert = buildLiteralReturnAssertion(methodInfo, resultVariable);
                if (String.isNotBlank(literalAssert)) {
                    lines.add(literalAssert);
                }
            }
        }

        String dml = buildDmlAssertions(methodInfo, index);

        if (String.isNotBlank(dml)) {
            lines.add(dml);
        }

        if (lines.isEmpty()) {
            return '// No return value or trackable DML: test verifies the method runs without exception.';
        }

        return String.join(lines, '\n');
    }

    private static String buildDmlAssertions(MethodInfo methodInfo, Integer index) {

        String code = '';
        Map<String, String> operations = getTrackedOperations(methodInfo);

        for (String objectName : operations.keySet()) {

            String kind = operations.get(objectName);
            String before = countVariable('Before', objectName, index);
            String after = countVariable('After', objectName, index);

            if (kind == 'INSERT' || kind == 'UPSERT' || kind == 'UNDELETE') {
                code += '\t\tAssert.isTrue(' + after + ' >= ' + before + ', \'' + objectName + ' count should not decrease\');\n';
            } else if (kind == 'DELETE' || kind == 'MERGE') {
                code += '\t\tAssert.isTrue(' + after + ' <= ' + before + ', \'' + objectName + ' count should not increase\');\n';
            } else {
                // UPDATE: the record count must not change
                code += '\t\tAssert.areEqual(' + before + ', ' + after + ', \'' + objectName + ' count should not change on update\');\n';
            }
        }

        return code.removeEnd('\n');
    }

    /*
     * Only objects with a single kind of DML are tracked.
     * Mixed DML (insert + update) has no predictable net effect, so it is skipped.
     * SELECT COUNT() fails on non-queryable objects, so they are skipped too.
     */
    private static Map<String, String> getTrackedOperations(MethodInfo methodInfo) {

        Map<String, String> result = new Map<String, String>();

        if (methodInfo == null || methodInfo.dmlOperations == null) {
            return result;
        }

        Map<String, Set<String>> kindsByObject = new Map<String, Set<String>>();

        for (DMLInfo dml : methodInfo.dmlOperations) {

            if (
                dml == null ||
                String.isBlank(dml.objectName) ||
                String.isBlank(dml.operation) ||
                !getGlobalDescribe().containsKey(dml.objectName)
            ) {
                continue;
            }

            Schema.DescribeSObjectResult describe =
                getGlobalDescribe().get(dml.objectName).getDescribe();

            if (!describe.isQueryable()) {
                continue;
            }

            // Handles both 'Database.insert' and 'insert'
            String kind = dml.operation.toUpperCase().replace('DATABASE.', '').trim();

            if (!TRACKED_KINDS.contains(kind)) {
                continue;
            }

            String name = describe.getName();

            if (!kindsByObject.containsKey(name)) {
                kindsByObject.put(name, new Set<String>());
            }

            kindsByObject.get(name).add(kind);
        }

        for (String objectName : kindsByObject.keySet()) {

            Set<String> kinds = kindsByObject.get(objectName);

            if (kinds.size() == 1) {
                result.put(objectName, new List<String>(kinds)[0]);
            }
        }

        return result;
    }

    private static String countVariable(String prefix, String objectName, Integer index) {
        return 'count' + prefix + objectName.replace('_', '') + index;
    }

    /*
     * Value assertion when EVERY return statement of the method returns a literal
     * (String / Integer / Boolean). The scenario may hit any branch, so the result is checked
     * against the whole set of possible literals - always true for a correct method.
     *   one value     -> Assert.areEqual('High', result1, ...)
     *   several values -> Assert.isTrue(new Set<String>{'High', 'Low'}.contains(result1), ...)
     */
    private static final Pattern RETURN_PATTERN = Pattern.compile('(?i)\\breturn\\s+([^;]+);');
    private static final Pattern STRING_LITERAL = Pattern.compile('^\'(?:[^\'\\\\]|\\\\.)*\'$');
    private static final Pattern INTEGER_LITERAL = Pattern.compile('^-?\\d{1,9}$');

    private static String buildLiteralReturnAssertion(MethodInfo methodInfo, String resultVariable) {

        if (String.isBlank(methodInfo.methodBody)) {
            return '';
        }

        String type = methodInfo.returnType.trim().toLowerCase();
        Pattern literal;

        if (type == 'string') {
            literal = STRING_LITERAL;
        } else if (type == 'integer') {
            literal = INTEGER_LITERAL;
        } else if (type == 'boolean') {
            literal = Pattern.compile('(?i)^(true|false)$');
        } else {
            return '';
        }

        List<String> values = new List<String>();
        Matcher m = RETURN_PATTERN.matcher(methodInfo.methodBody);

        while (m.find()) {
            String expression = m.group(1).trim();

            // One non-literal return (variable, call, concatenation...): the value is unknown
            if (!literal.matcher(expression).matches()) {
                return '';
            }

            if (type == 'boolean') {
                expression = expression.toLowerCase();
            }
            if (!values.contains(expression)) {
                values.add(expression);
            }
        }

        // No return found, or Boolean that can be both: nothing useful to check
        if (values.isEmpty() || (type == 'boolean' && values.size() > 1)) {
            return '';
        }

        if (values.size() == 1) {
            return 'Assert.areEqual(' + values[0] + ', ' + resultVariable + ', \'Unexpected result\');';
        }

        String setType = type == 'string' ? 'String' : 'Integer';
        return 'Assert.isTrue(new Set<' + setType + '>{ ' + String.join(values, ', ') + ' }.contains(' +
            resultVariable + '), \'Unexpected result: \' + ' + resultVariable + ');';
    }

    private static Boolean canReturnNull(MethodInfo methodInfo) {

        if (String.isBlank(methodInfo.methodBody)) {
            return false;
        }

        return methodInfo.methodBody
            .toLowerCase()
            .replace(' ', '')
            .contains('returnnull;');
    }
}