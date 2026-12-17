// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class ConditionExpressionParser {

    private static final List<String> COMPARISON_OPERATORS =
        new List<String>{ '==', '!=', '>=', '<=', '>', '<' };

    public static void parse(
        ConditionInfo info
    ){

        if(info == null || String.isBlank(info.expression)){
            return;
        }

        /*
         * (a && b) -> a && b
         */
        String exp = stripOuterParentheses(info.expression.trim());

        /*
         * Precedence: || sauthi nichlu, pachhi &&.
         * Pehla && pehla check thatu hatu, etle "a || b && c" ane
         * "(a || b) && c" khota split thata hata.
         * Have split fakt top-level par thay chhe (bracket ane quote ni bahar).
         */
        List<String> orParts = splitTopLevel(exp, '||');

        if(orParts.size() > 1){
            buildCompound(info, '||', orParts);
            return;
        }

        List<String> andParts = splitTopLevel(exp, '&&');

        if(andParts.size() > 1){
            buildCompound(info, '&&', andParts);
            return;
        }

        if(parseComparison(info, exp)){
            return;
        }

        if(parseMethodCall(info, exp)){
            return;
        }

        // Boolean variable / field (flag, !flag, acc.IsActive)
        info.leftExpression = normalize(exp);
        info.isBooleanVariable = true;
    }

    // ============================================================
    // COMPOUND
    // ============================================================
    private static void buildCompound(
        ConditionInfo info,
        String logicalOperator,
        List<String> parts
    ){

        info.isCompoundCondition = true;
        info.logicalOperator = logicalOperator;

        for(String part : parts){

            ConditionInfo child = new ConditionInfo();
            child.expression = normalize(part);

            parse(child);

            info.childConditions.add(child);
        }
    }

    // ============================================================
    // COMPARISON  (==, !=, >=, <=, >, <)
    // ============================================================
    private static Boolean parseComparison(
        ConditionInfo info,
        String exp
    ){

        for(String symbol : COMPARISON_OPERATORS){

            Integer index = indexOfTopLevel(exp, symbol);

            if(index < 0){
                continue;
            }

            info.leftExpression =
                normalize(exp.substring(0, index));

            info.operator = symbol;

            info.rightExpression =
                normalize(exp.substring(index + symbol.length()));

            if(symbol == '==' || symbol == '!='){

                // null == x  ->  x == null
                if(info.leftExpression == 'null'){

                    info.leftExpression = info.rightExpression;
                    info.rightExpression = 'null';
                }

                /*
                 * FIX: pehla fakt != ma isNullCheck set thatu hatu.
                 * "x == null" normal comparison tarike treat thatu hatu
                 * (falseValue = 'DifferentValue' string, number field par invalid).
                 */
                info.isNullCheck =
                    info.rightExpression == 'null';
            }

            return true;
        }

        return false;
    }

    // ============================================================
    // METHOD CALL  (String.isBlank(x), !list.isEmpty())
    // ============================================================
    private static Boolean parseMethodCall(
        ConditionInfo info,
        String exp
    ){

        if(
            !exp.contains('(') ||
            !exp.contains(')') ||
            !exp.contains('.')
        ){
            return false;
        }

        String workingExpression = exp;
        Boolean negated = false;

        if(workingExpression.startsWith('!')){

            negated = true;

            workingExpression =
                workingExpression
                    .substring(1)
                    .trim();
        }

        Integer openBracket =
            workingExpression.indexOf('(');

        Integer closeBracket =
            workingExpression.lastIndexOf(')');

        if(
            openBracket < 0 ||
            closeBracket < openBracket
        ){
            return false;
        }

        String beforeBracket =
            workingExpression.substring(0, openBracket);

        String argumentString =
            workingExpression.substring(
                openBracket + 1,
                closeBracket
            );

        Integer lastDot =
            beforeBracket.lastIndexOf('.');

        if(lastDot <= 0){
            return false;
        }

        info.isNegatedMethod = negated;

        info.methodTarget =
            normalize(beforeBracket.substring(0, lastDot));

        info.methodName =
            normalize(beforeBracket.substring(lastDot + 1));

        info.isMethodCondition = true;

        if(!String.isBlank(argumentString)){

            for(String argument : argumentString.split(',')){

                info.methodArguments.add(
                    normalize(argument)
                );
            }
        }

        return true;
    }

    // ============================================================
    // HELPERS: bracket ane quote ni bahar na operator shodhva
    // ============================================================
    private static Integer indexOfTopLevel(
        String exp,
        String symbol
    ){

        Integer depth = 0;
        Boolean inQuote = false;

        for(Integer i = 0; i < exp.length(); i++){

            String ch = exp.substring(i, i + 1);

            if(inQuote){

                if(ch == '\\'){
                    i++;
                }
                else if(ch == '\''){
                    inQuote = false;
                }

                continue;
            }

            if(ch == '\''){
                inQuote = true;
                continue;
            }

            if(ch == '('){
                depth++;
                continue;
            }

            if(ch == ')'){
                depth--;
                continue;
            }

            if(
                depth == 0 &&
                i + symbol.length() <= exp.length() &&
                exp.substring(i, i + symbol.length()) == symbol
            ){
                return i;
            }
        }

        return -1;
    }

    private static List<String> splitTopLevel(
        String exp,
        String symbol
    ){

        List<String> parts = new List<String>();

        Integer depth = 0;
        Boolean inQuote = false;
        Integer start = 0;

        for(Integer i = 0; i < exp.length(); i++){

            String ch = exp.substring(i, i + 1);

            if(inQuote){

                if(ch == '\\'){
                    i++;
                }
                else if(ch == '\''){
                    inQuote = false;
                }

                continue;
            }

            if(ch == '\''){
                inQuote = true;
                continue;
            }

            if(ch == '('){
                depth++;
                continue;
            }

            if(ch == ')'){
                depth--;
                continue;
            }

            if(
                depth == 0 &&
                i + symbol.length() <= exp.length() &&
                exp.substring(i, i + symbol.length()) == symbol
            ){

                parts.add(exp.substring(start, i));

                i += symbol.length() - 1;
                start = i + 1;
            }
        }

        parts.add(exp.substring(start));

        return parts;
    }

    private static String stripOuterParentheses(
        String exp
    ){

        String value = exp.trim();

        while(
            value.length() >= 2 &&
            value.startsWith('(') &&
            value.endsWith(')') &&
            isWrappedByOuterParentheses(value)
        ){
            value =
                value
                    .substring(1, value.length() - 1)
                    .trim();
        }

        return value;
    }

    /*
     * "(a) && (b)" ma pehlo '(' ane chhello ')' ek bija na pair nathi,
     * etle bahar na bracket kadhva nahi.
     */
    private static Boolean isWrappedByOuterParentheses(
        String value
    ){

        Integer depth = 0;
        Boolean inQuote = false;

        for(Integer i = 0; i < value.length(); i++){

            String ch = value.substring(i, i + 1);

            if(inQuote){

                if(ch == '\\'){
                    i++;
                }
                else if(ch == '\''){
                    inQuote = false;
                }

                continue;
            }

            if(ch == '\''){
                inQuote = true;
            }
            else if(ch == '('){
                depth++;
            }
            else if(ch == ')'){

                depth--;

                if(depth == 0 && i < value.length() - 1){
                    return false;
                }
            }
        }

        return depth == 0;
    }

    private static String normalize(
        String value
    ){

        if(value == null){
            return null;
        }

        String result =
            value
                .replace(' . ', '.')
                .trim();

        // "! flag" -> "!flag"
        if(result.startsWith('!')){

            result =
                '!' +
                result.substring(1).trim();
        }

        return result;
    }
}