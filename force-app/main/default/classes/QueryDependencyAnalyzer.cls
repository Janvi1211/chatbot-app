public with sharing class QueryDependencyAnalyzer {

    public static List<QueryDependencyInfo> analyze(
        QueryInfo query
    ){
        List<QueryDependencyInfo> result =
            new List<QueryDependencyInfo>();

        if(
            query == null ||
            String.isBlank(query.soql)
        ){
            return result;
        }

        String soql = query.soql;

        /*
         * Find:
         *
         * Field IN :variable
         * Field = :variable
         * Field != :variable
         * etc.
         */
        Pattern pattern =
            Pattern.compile(
                '(?i)\\b' +
                '([A-Za-z_][A-Za-z0-9_]*)' +
                '\\s*' +
                '(IN|NOT\\s+IN|=|!=|<|>|<=|>=)' +
                '\\s*:\\s*' +
                '([A-Za-z_][A-Za-z0-9_]*)'
            );

        Matcher matcher =
            pattern.matcher(soql);

        while(matcher.find()){

            QueryDependencyInfo dependency =
                new QueryDependencyInfo();

            dependency.fieldName =
                matcher.group(1);

            dependency.operator =
                matcher.group(2);

            dependency.parameterName =
                matcher.group(3);

            result.add(dependency);
        }

        return result;
    }
}