// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class SOQLAnalyzer {

    public static List<QueryInfo> analyze(
        String classBody
    ){

        List<QueryInfo> result =
            new List<QueryInfo>();

        if(String.isBlank(classBody)){
            return result;
        }

        result.addAll(
            StaticSOQLAnalyzer.analyze(
                classBody
            )
        );

        result.addAll(
            DynamicSOQLAnalyzer.analyze(
                classBody
            )
        );

        /*
         * Analyze dependencies
         */
        for(QueryInfo query : result){

            if(query == null){
                continue;
            }

            query.dependencies =
                QueryDependencyAnalyzer.analyze(query);

        }

        return result;
    }
}