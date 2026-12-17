public with sharing class DMLAnalyzer {

    private static final Set<String> DML_OPERATIONS =
        new Set<String>{
            'insert',
            'update',
            'delete',
            'upsert',
            'undelete',
            'merge'
        };

    public static List<DMLInfo> analyze(
        MethodInfo methodInfo
    ){

        List<DMLInfo> result =
            new List<DMLInfo>();

        if(
            methodInfo == null ||
            String.isBlank(methodInfo.methodBody)
        ){
            return result;
        }

        Map<String,String> variableMap =
            new Map<String,String>();

        for( VariableInfo variable : methodInfo.variables){

            variableMap.put(
                variable.name,
                variable.type
            );

        }

        List<ApexTokenInfo> tokens =
            ApexTokenizer.tokenize(
                methodInfo.methodBody
            );

        for(
            Integer i = 0;
            i < tokens.size() - 1;
            i++
        ){

            ApexTokenInfo token = tokens[i];

            if(
                token.category !=
                ApexTokenInfo.ApexTokenCategory.KEYWORD
            ){
                continue;
            }

            if(
                !DML_OPERATIONS.contains(
                    token.value.toLowerCase()
                )
            ){
                continue;
            }

            ApexTokenInfo variableToken =
                tokens[i + 1];

            if(
                variableToken.category !=
                ApexTokenInfo.ApexTokenCategory.IDENTIFIER
            ){
                continue;
            }

            DMLInfo info =
                new DMLInfo();

            info.operation =
                token.value.toUpperCase();

            info.variableName =
                variableToken.value;

            info.objectName =
                variableMap.get(
                    variableToken.value
                );

            result.add(info);

        }
        result.addAll(
            analyzeDatabaseMethods(
                methodInfo,
                variableMap
            )
        );
        return result;

    }

    private static List<DMLInfo> analyzeDatabaseMethods(
        MethodInfo methodInfo,
        Map<String,String> variableMap
    ){

        List<DMLInfo> result =
            new List<DMLInfo>();

        Pattern p = Pattern.compile(
            'Database\\.(insert|update|delete|upsert|undelete|merge)\\s*\\((.*?)\\)'
        );

        Matcher m =
            p.matcher(
                methodInfo.methodBody
            );

        while(m.find()){

            String operation =
                m.group(1);

            String args =
                m.group(2);

            String variableName =
                args.split(',')[0].trim();

            DMLInfo info =
                new DMLInfo();

            info.operation =
                operation.toUpperCase();

            info.variableName =
                variableName;

            info.objectName =
                variableMap.get(
                    variableName
                );

            result.add(info);

        }

        return result;

    }

}