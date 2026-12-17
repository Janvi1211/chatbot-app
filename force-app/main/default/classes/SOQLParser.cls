// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class SOQLParser {

    public static QueryInfo parse(String soql){
        QueryInfo info = new QueryInfo();

        info.soql = soql;
        if(String.isBlank(soql)){
            return info;
        }
        
        String outter = stripSubqueries(soql);

        List<String> words = outter.split('\\s+');

        Boolean readFields = false;

        Boolean readObject = false;

        for(Integer i = 0; i < words.size(); i++){

            String word = words[i];

            String upper = word.toUpperCase();

            if(upper == 'SELECT'){
                readFields = true;
                continue;
            }

            if(upper == 'FROM'){
                readFields = false;
                readObject = true;
                continue;
            }

            if(readFields){

                List<String> cols = word.split(',');

                for(String col : cols){

                    col = col.trim();

                    if(!String.isBlank(col)){
                        info.fields.add(col);
                    }

                }

                continue;
            }

            if(readObject){

                info.objectName = word.trim();
                readObject = false;

                continue;

            }

        }

        Pattern bindPattern =
            Pattern.compile(':([a-zA-Z0-9_]+)');

        Matcher m =
            bindPattern.matcher(soql);

        while(m.find()){

            info.whereParameters.add(
                m.group(1)
            );

        }
        parseWhereConditions(
            outter,
            info
        );

        return info;

    }

    private static String stripSubqueries(String soql){

        String result = soql;
        Pattern p = Pattern.compile('(?is)\\(\\s*SELECT\\b[^()]*\\)');

        for(Integer guard = 0; guard < 5; guard++){

            Matcher m = p.matcher(result);

            if(!m.find()){
                break;
            }

            result = m.replaceAll('');
        }

        return result;
    }

    private static void parseWhereConditions(
        String soql,
        QueryInfo info
    ){

        Pattern wherePattern = Pattern.compile(
            '(?is)\\bWHERE\\b(.*?)(\\bORDER\\s+BY\\b|\\bGROUP\\s+BY\\b|\\bLIMIT\\b|\\bOFFSET\\b|\\bHAVING\\b|' +
            '\\bWITH\\b|\\bFOR\\s+(?:UPDATE|VIEW|REFERENCE)\\b|\\bALL\\s+ROWS\\b|$)'
        );

        Matcher whereMatcher = wherePattern.matcher(soql);

        if(!whereMatcher.find()){
            return;
        }

        String whereClause = whereMatcher.group(1);

        List<String> conditions =
            splitConditions(whereClause);

        for(String condition : conditions){

            QueryConditionInfo queryCondition =
                parseCondition(condition);

            if(queryCondition != null){

                info.whereConditions.add(
                    queryCondition
                );

            }

        }

    }

    private static List<String> splitConditions(
        String whereClause
    ){

        List<String> result =
            new List<String>();

        if(String.isBlank(whereClause)){
            return result;
        }

        List<String> parts =
            whereClause.split(
                '(?i)\\s+AND\\s+|\\s+OR\\s+'
            );

        for(String part : parts){

            part = part.trim();

            if(!String.isBlank(part)){
                result.add(part);
            }

        }

        return result;

    }

    private static QueryConditionInfo parseCondition(
        String condition
    ){

        Pattern p = Pattern.compile(
            '(?i)^([a-zA-Z0-9_.]+)\\s*(=|!=|>=|<=|>|<|LIKE|IN)\\s*(.+)$'
        );

        Matcher m = p.matcher(condition);

        if(!m.find()){
            return null;
        }

        QueryConditionInfo qc = new QueryConditionInfo();
        qc.fieldApiName = m.group(1).trim();
        qc.operator = m.group(2).trim();
        qc.isInClause = qc.operator.equalsIgnoreCase('IN');
        qc.isLikeClause = qc.operator.equalsIgnoreCase('LIKE');
        String value = m.group(3).trim();

        if(value.startsWith(':')){
            qc.parameterName = value.substring(1);
        }else{

            if(
                value.startsWith('\'') &&
                value.endsWith('\'')
            ){

                value =
                    value.substring(
                        1,
                        value.length()-1
                    );

            }

            if(
                value.equalsIgnoreCase('null')
            ){
                qc.isNullLiteral = true;
            }else if(
                value.equalsIgnoreCase('true') ||
                value.equalsIgnoreCase('false')
            ){
                qc.isBooleanLiteral = true;
            }else if(
                value.equalsIgnoreCase('TODAY') ||
                value.startsWith('LAST_') ||
                value.startsWith('NEXT_') ||
                value.startsWith('THIS_')
            ){
                qc.isDateLiteral = true;
            }

            if(qc.isInClause){

                value = value.replace('(', '');
                value = value.replace(')', '');

                for(String item : value.split(',')){

                    item = item.trim();

                    if(item.startsWith('\'') &&
                    item.endsWith('\'')){

                        item =
                            item.substring(
                                1,
                                item.length()-1
                            );

                    }

                    qc.constantValues.add(item);

                }

            }else{

                qc.constantValue = value;

            }

        }

        return qc;

    }

}