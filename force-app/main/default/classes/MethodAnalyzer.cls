// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class MethodAnalyzer {

    
    public static List<MethodInfo> analyze(String classBody){
        System.debug('MethodAnalyzer analyze');
        List<MethodInfo> methods = new List<MethodInfo>();

        if(String.isBlank(classBody)){
            return methods;
        }

        List<ApexTokenInfo> tokens = ApexTokenizer.tokenize(classBody);

        TokenNavigator nav = new TokenNavigator(tokens);

        while(!nav.isEnd()){

            MethodInfo method = tryReadMethod(nav);
            if(method != null){

                methods.add(method);

                continue;
            }

            nav.skip();
        }

        return methods;
    }

    private static MethodInfo tryReadMethod(TokenNavigator nav){
        System.debug('MethodAnalyzer tryReadMethod');
        Integer mark = nav.mark();

        MethodInfo info = new MethodInfo();

        /*
        * Read Annotations
        */
        while(isAnnotation(nav.current())){

            info.annotations.add(nav.current().value);
            nav.skip();
            if(nav.current() != null && nav.current().value == '('){
                Integer depth = 0;
                while(!nav.isEnd()){
                    if(nav.current().value == '('){ depth++; }
                    else if(nav.current().value == ')'){
                        depth--;
                        if(depth == 0){ nav.skip(); break; }
                    }
                    nav.skip();
                }
            }
        }

        /*
        * Read Modifiers
        */
        while(
            nav.current() != null &&
            isModifier(nav.current().value)
        ){

            info.modifiers.add(
                nav.current().value
            );

            nav.skip();
        }

        /*
        * Return Type
        */
        String returnType =
            TypeReader.readType(nav);
        if(String.isBlank(returnType)){

            nav.reset(mark);

            return null;
        }

        info.returnType = returnType;

        /*
        * Method Name
        */
        if(
            nav.current() == null ||
            nav.current().category !=
            ApexTokenInfo.ApexTokenCategory.IDENTIFIER
        ){

            nav.reset(mark);

            return null;
        }

        info.methodName =
            nav.current().value;

        nav.skip();

        /*
        * Opening Parenthesis
        */
        if(
            nav.current() == null ||
            nav.current().value != '('
        ){

            nav.reset(mark);

            return null;
        }

        /*
        * Read Parameters
        */
        info.parameters =
            readParameters(nav);

        /*
        * Opening Brace
        */
        if(
            nav.current() == null ||
            nav.current().value != '{'
        ){
            nav.reset(mark);
            return null;
        }

        info.methodBody = readMethodBody(nav, info );
        info.hasCallout = containsCallout(info.methodBody);
        info.usesJsonDeserialize = containsJsonDeserialize(info.methodBody);
        info.variables = VariableAnalyzer.analyze(info.methodBody);
        info.queries = SOQLAnalyzer.analyze(info.methodBody);
        info.fieldUsages = FieldUsageAnalyzer.analyze(info);
        info.dmlOperations = DMLAnalyzer.analyze(info);
        info.conditions = ConditionAnalyzer.analyze(info);
        return info;
    }

    private static Boolean containsCallout(String body){
        System.debug('MethodAnalyzer containsCallout');
        if(String.isBlank(body)){
            return false;
        }

        String normalized =
            body.toLowerCase();

        return
            normalized.contains('http.send(') ||
            normalized.contains('http.send (') ||
            normalized.contains('.send(') ||
            normalized.contains('.send (');
    }

    private static Boolean containsJsonDeserialize(String body){
        System.debug('MethodAnalyzer containsJsonDeserialize');
        if(String.isBlank(body)){
            return false;
        }

        String normalized =
            body.toLowerCase();

        return
            normalized.contains('json.deserialize(') ||
            normalized.contains('json.deserializeuntyped(');
    }

    private static Boolean isModifier(String value){
        System.debug('MethodAnalyzer isModifier');
        return new Set<String>{'public', 'private', 'protected', 'global', 'static', 'virtual', 'override', 'abstract', 'final', 'webservice', 'testMethod'}.contains(value);
    }

    private static Boolean isAnnotation(ApexTokenInfo token){
        System.debug('MethodAnalyzer isAnnotation');
        if(token == null){
            return false;
        }

        return token.value.startsWith('@');
    }

    private static List<ParameterInfo> readParameters(TokenNavigator nav){
        System.debug('MethodAnalyzer readParameters');
        List<ParameterInfo> parameters = new List<ParameterInfo>();

        if(nav.current() == null || nav.current().value != '('){
            return parameters;
        }

        nav.skip();

        while(nav.current() != null && nav.current().value != ')'){
            String type = TypeReader.readType(nav);

            if(String.isBlank(type)){
                break;
            }

            if(nav.current() == null || nav.current().category != ApexTokenInfo.ApexTokenCategory.IDENTIFIER){
                break;
            }

            ParameterInfo parameter = new ParameterInfo();
            parameter.type = type;
            parameter.name = nav.current().value;
            parameters.add(parameter);

            nav.skip();

            if(nav.current() != null && nav.current().value == ','){
                nav.skip();
            }
        }

        if(nav.current() != null && nav.current().value == ')'){
            nav.skip();
        }

        return parameters;
    }

    private static String readMethodBody(TokenNavigator nav, MethodInfo info){
        System.debug('MethodAnalyzer readMethodBody');
        if(nav.current() == null || nav.current().value != '{'){
            return null;
        }

        Integer depth = 0;
        String body = '';

        info.startIndex = nav.position();

        while(!nav.isEnd()){

            ApexTokenInfo token = nav.current();
            body += token.value;
            if(
                token.category == ApexTokenInfo.ApexTokenCategory.IDENTIFIER || token.category == ApexTokenInfo.ApexTokenCategory.KEYWORD ||
                token.category == ApexTokenInfo.ApexTokenCategory.NUMERIC || token.category == ApexTokenInfo.ApexTokenCategory.TEXT
            ){
                body += ' ';
            }

            if(token.value == '{'){
                depth++;
            } else if(token.value == '}'){
                depth--;
                if(depth == 0){
                    info.endIndex = nav.position();
                    nav.skip();
                    break;
                }
            }
            nav.skip();
        }
        return body;
    }
}