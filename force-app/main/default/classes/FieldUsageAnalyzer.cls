public with sharing class FieldUsageAnalyzer {

    public static List<FieldUsageInfo> analyze(
        MethodInfo methodInfo
    ){

        List<FieldUsageInfo> result =
            new List<FieldUsageInfo>();

        if(
            methodInfo == null ||
            String.isBlank(methodInfo.methodBody)
        ){
            return result;
        }
        
        Map<String,FieldUsageInfo> usageMap =
            new Map<String,FieldUsageInfo>();

        for(VariableInfo variable : methodInfo.variables){

            FieldUsageInfo info =
                new FieldUsageInfo();

            info.variableName = variable.name;
            info.objectName = variable.type;

            usageMap.put(
                variable.name,
                info
            );

        }
        for(ParameterInfo parameter : methodInfo.parameters){

            if(
                !Schema.getGlobalDescribe().containsKey(
                    parameter.type
                )
            ){
                continue;
            }

            FieldUsageInfo info =
                new FieldUsageInfo();

            info.variableName =
                parameter.name;

            info.objectName =
                parameter.type;

            usageMap.put(
                parameter.name,
                info
            );

        }

        List<ApexTokenInfo> tokens =
            ApexTokenizer.tokenize(
                methodInfo.methodBody
            );

        TokenNavigator nav =
            new TokenNavigator(tokens);

        while(!nav.isEnd()){

            ApexTokenInfo token = nav.current();

            if(
                token.category ==
                ApexTokenInfo.ApexTokenCategory.IDENTIFIER &&
                usageMap.containsKey(token.value)
            ){

                readFieldPath(
                    nav,
                    usageMap.get(token.value)
                );

                continue;

            }

            nav.skip();

        }

        result.addAll(
            usageMap.values()
        );

        return result;

    }

    private static void readFieldPath(

        TokenNavigator nav,

        FieldUsageInfo info

    ){

        nav.skip();

        if(
            nav.current() == null ||
            nav.current().value != '.'
        ){
            return;
        }

        String path = '';

        while(!nav.isEnd()){

            if(nav.current().value != '.'){
                break;
            }

            nav.skip();

            if(
                nav.current() == null ||
                nav.current().category !=
                ApexTokenInfo.ApexTokenCategory.IDENTIFIER
            ){
                break;
            }

            if(path != ''){
                path += '.';
            }

            path += nav.current().value;

            info.fields.add(path);

            nav.skip();

        }

    }

}