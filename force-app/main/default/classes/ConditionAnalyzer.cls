// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class ConditionAnalyzer {

    public static List<ConditionInfo> analyze(MethodInfo methodInfo) {

        List<ConditionInfo> result = new List<ConditionInfo>();

        if (methodInfo == null || String.isBlank(methodInfo.methodBody)) {
            return result;
        }

        List<ApexTokenInfo> tokens = ApexTokenizer.tokenize(methodInfo.methodBody);
        TokenNavigator nav = new TokenNavigator(tokens);

        String previous = null;

        while (!nav.isEnd()) {

            ApexTokenInfo token = nav.current();

            /*
             * "else if" ni "if" alag condition tarike nathi levani.
             * Te pehla if ni chain (elseIfConditions) ma j aave chhe.
             */
            if (
                token.category == ApexTokenInfo.ApexTokenCategory.KEYWORD &&
                token.value == 'if' &&
                previous != 'else'
            ) {

                /*
                 * Lookahead navigator vapariye chhiye, jethi main nav
                 * body ni andar jai ne nested if ne skip na kare.
                 */
                TokenNavigator look = new TokenNavigator(tokens);
                look.setPosition(nav.getPosition() + 1);

                ConditionInfo info = new ConditionInfo();
                info.conditionType = 'if';
                info.expression = readParenthesized(look);
                info.trueBody = readBlockOrStatement(look);

                ConditionExpressionParser.parse(info);
                ConditionValueResolver.resolve(info);
                resolveFieldMetadata(info, methodInfo);

                ExceptionInfo trueInfo = detectException(info.trueBody);
                info.exceptionInTrueBody = trueInfo.found;
                info.trueExceptionType = trueInfo.type;
                info.trueExceptionMessage = trueInfo.message;

                /*
                 * Else chain: "else" HAMESHA true body ni turant pachhi j
                 * hovo joiye. (Pehla koi pan pachhal no else pakdi leto hato.)
                 */
                while (
                    !look.isEnd() &&
                    look.current().value == 'else'
                ) {

                    look.skip();

                    if (!look.isEnd() && look.current().value == 'if') {

                        look.skip();

                        ConditionInfo elseIfInfo = new ConditionInfo();
                        elseIfInfo.conditionType = 'else if';
                        elseIfInfo.expression = readParenthesized(look);
                        elseIfInfo.trueBody = readBlockOrStatement(look);

                        ConditionExpressionParser.parse(elseIfInfo);
                        ConditionValueResolver.resolve(elseIfInfo);
                        resolveFieldMetadata(elseIfInfo, methodInfo);

                        ExceptionInfo elseIfException =
                            detectException(elseIfInfo.trueBody);

                        elseIfInfo.exceptionInTrueBody = elseIfException.found;
                        elseIfInfo.trueExceptionType = elseIfException.type;
                        elseIfInfo.trueExceptionMessage = elseIfException.message;

                        info.isElseIfChain = true;
                        info.elseIfConditions.add(elseIfInfo);

                        continue;
                    }

                    info.hasElseBlock = true;
                    info.falseBody = readBlockOrStatement(look);

                    ExceptionInfo falseInfo = detectException(info.falseBody);
                    info.exceptionInFalseBody = falseInfo.found;
                    info.falseExceptionType = falseInfo.type;
                    info.falseExceptionMessage = falseInfo.message;

                    break;
                }

                result.add(info);
            }

            previous = token.value;
            nav.skip();
        }

        return result;
    }

    /*
     * Current token '(' hovo joiye. Andar no expression return kare chhe
     * ane navigator ')' pachhi mukse.
     */
    private static String readParenthesized(TokenNavigator nav) {

        if (nav.isEnd() || nav.current().value != '(') {
            return null;
        }

        nav.skip();

        Integer depth = 1;
        List<String> parts = new List<String>();

        while (!nav.isEnd()) {

            String value = nav.current().value;

            if (value == '(') {
                depth++;
            } else if (value == ')') {
                depth--;

                if (depth == 0) {
                    nav.skip();
                    break;
                }
            }

            parts.add(value);
            nav.skip();
        }

        return String.join(parts, ' ');
    }

    /*
     * { ... } block athva braces vagar no single statement (if(x) return;)
     * bane support kare chhe.
     */
    private static String readBlockOrStatement(TokenNavigator nav) {

        if (nav.isEnd()) {
            return null;
        }

        List<String> parts = new List<String>();

        if (nav.current().value == '{') {

            nav.skip();

            Integer depth = 1;

            while (!nav.isEnd()) {

                String value = nav.current().value;

                if (value == '{') {
                    depth++;
                } else if (value == '}') {
                    depth--;

                    if (depth == 0) {
                        nav.skip();
                        break;
                    }
                }

                parts.add(value);
                nav.skip();
            }

            return String.join(parts, ' ');
        }

        Integer parenDepth = 0;

        while (!nav.isEnd()) {

            String value = nav.current().value;

            parts.add(value);

            if (value == '(') {
                parenDepth++;
            } else if (value == ')') {
                parenDepth--;
            }

            nav.skip();

            if (value == ';' && parenDepth <= 0) {
                break;
            }
        }

        return String.join(parts, ' ');
    }

    private static void resolveFieldMetadata(
        ConditionInfo info,
        MethodInfo methodInfo
    ) {
        if (info == null || methodInfo == null) {
            return;
        }

        if (info.isCompoundCondition == true) {
            for (ConditionInfo child : info.childConditions) {
                resolveFieldMetadata(child, methodInfo);
            }

            return;
        }

        if (
            String.isBlank(info.targetVariable) ||
            String.isBlank(info.targetField)
        ) {
            return;
        }

        for (ParameterInfo parameter : methodInfo.parameters) {
            if (parameter.name == info.targetVariable) {
                info.objectName = parameter.type;
                info.fieldType = FieldMetadataResolver.getFieldType(
                    parameter.type,
                    info.targetField
                );
                return;
            }
        }

        if (methodInfo.queries != null) {
            for (QueryInfo query : methodInfo.queries) {
                if (
                    query != null &&
                    query.variableName == info.targetVariable
                ) {
                    info.objectName = query.objectName;
                    info.fieldType = FieldMetadataResolver.getFieldType(
                        query.objectName,
                        info.targetField
                    );
                    return;
                }
            }
        }
    }

    /*
     * Fixes:
     *  - message ma pehla quotes ('...') sathe aavtu hatu, have unquote thay chhe
     *  - type dotted hoy (Outer.MyException) to puru read thay chhe
     *  - "throw ex;" (rethrow) ma type khoto nathi set thato
     *  - message fakt tyare j levay jyare te complete literal hoy
     */
    private static ExceptionInfo detectException(String body) {

        ExceptionInfo info = new ExceptionInfo();

        if (String.isBlank(body)) {
            return info;
        }

        TokenNavigator nav = new TokenNavigator(ApexTokenizer.tokenize(body));

        while (!nav.isEnd()) {

            if (nav.current().value == 'throw') {

                info.found = true;
                nav.skip();

                if (nav.isEnd() || nav.current().value != 'new') {
                    break;
                }

                nav.skip();

                String typeName = '';

                while (
                    !nav.isEnd() &&
                    nav.current().value != '(' &&
                    nav.current().value != ';'
                ) {
                    typeName += nav.current().value;
                    nav.skip();
                }

                if (String.isNotBlank(typeName)) {
                    info.type = typeName;
                }

                if (!nav.isEnd() && nav.current().value == '(') {

                    nav.skip();

                    if (
                        !nav.isEnd() &&
                        nav.current().category == ApexTokenInfo.ApexTokenCategory.TEXT
                    ) {
                        String literal = nav.current().value;
                        nav.skip();

                        if (
                            !nav.isEnd() &&
                            (
                                nav.current().value == ')' ||
                                nav.current().value == '+'
                            )
                        ) {
                            info.message = unquote(literal);
                        }
                    }
                }

                break;
            }

            nav.skip();
        }

        return info;
    }

    private static String unquote(String literal) {

        if (
            literal != null &&
            literal.length() >= 2 &&
            literal.startsWith('\'') &&
            literal.endsWith('\'')
        ) {
            return literal.substring(1, literal.length() - 1);
        }

        return literal;
    }
}