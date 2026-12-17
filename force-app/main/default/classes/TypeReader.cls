// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class TypeReader {

    public static String readType(TokenNavigator nav){

        if(nav.current() == null){
            return null;
        }

        if(nav.current().category != ApexTokenInfo.ApexTokenCategory.IDENTIFIER && nav.current().category != ApexTokenInfo.ApexTokenCategory.KEYWORD){
            return null;
        }

        String result = nav.current().value;
        nav.skip();

        // Qualified Type, Support Database.QueryLocator, Database.BatchableContext, System.Http
        while(nav.current() != null && nav.current().value == '.'){
            result += '.';
            nav.skip();
            if(nav.current() == null || (nav.current().category != ApexTokenInfo.ApexTokenCategory.IDENTIFIER && nav.current().category != ApexTokenInfo.ApexTokenCategory.KEYWORD)){
                break;
            }
            result += nav.current().value;
            nav.skip();
        }

        // Generic Support, List<Account>, Map<String,List<Account>>, Map<String,Map<String,String>>
        if(nav.current() != null && nav.current().value == '<'){

            Integer depth = 0;
            while(nav.current() != null){
                String value = nav.current().value;

                // Opening generic
                if(value == '<'){
                    result += value;
                    depth++;
                    nav.skip();
                    continue;
                }

                // Closing generic brackets
                if(value == '>' || value == '>>' || value == '>>>' ){
                    result += value;
                    Integer closingCount = value.length();
                    depth -= closingCount;
                    nav.skip();
                    if(depth <= 0){
                        break;
                    }
                    continue;
                }
                result += value;
                nav.skip();
            }
        }

        // Array Support, Account[], String[], List<Account>[]
        while(nav.current() != null && nav.current().value == '['){
            result += '[';
            nav.skip();

            if(nav.current() != null && nav.current().value == ']'){
                result += ']';
                nav.skip();
            }else{
                break;
            }
        }
        return result;
    }
}