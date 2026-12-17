public with sharing class ApexStringResolver {

    public static List<QuerySourceInfo> analyze(
        String classBody
    ){

        List<QuerySourceInfo> result =
            new List<QuerySourceInfo>();

        if(String.isBlank(classBody)){
            return result;
        }

        Pattern p = Pattern.compile(
            '(?s)String\\s+([a-zA-Z0-9_]+)\\s*=\\s*(.*?);'
        );

        Matcher m = p.matcher(classBody);

        while(m.find()){

            QuerySourceInfo src =
                new QuerySourceInfo();

            src.queryVariable =
                m.group(1);

            src.query =
                resolve(
                    m.group(2)
                );

            src.isDynamic =
                src.query.toUpperCase().contains(
                    'SELECT '
                );

            result.add(src);

        }

        return result;

    }

    public static String resolve(
        String expression
    ){

        if(String.isBlank(expression)){
            return expression;
        }

        String value = expression;

        value = value.replace('+', ' ');

        value = value.replace('\'', '');

        value = value.replace('\n', ' ');

        while(value.contains('  ')){
            value = value.replace('  ', ' ');
        }

        return value.trim();

    }

}