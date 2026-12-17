public with sharing class StaticSOQLAnalyzer {

    public static List<QueryInfo> analyze(
        String classBody
    ){

        List<QueryInfo> queries =
            new List<QueryInfo>();

        if(String.isBlank(classBody)){
            return queries;
        }

        Pattern pattern =
            Pattern.compile(
                '(?is)\\[\\s*SELECT\\s+.*?\\]'
            );

        Matcher matcher =
            pattern.matcher(classBody);

        while(matcher.find()){

            String block =
                matcher.group(0);

            if(String.isBlank(block)){
                continue;
            }
            /*
             * Remove [ and ]
             */
            String soql =
                block.trim();

            if(soql.startsWith('[')){
                soql =
                    soql.substring(1);
            }

            if(soql.endsWith(']')){
                soql =
                    soql.substring(
                        0,
                        soql.length() - 1
                    );
            }

            soql = soql.trim();

            /*
             * Parse SOQL
             */
            QueryInfo info =
                SOQLParser.parse(soql);

            if(info == null){
                info = new QueryInfo();
            }

            /*
             * Extract actual Salesforce object
             *
             * SELECT ...
             * FROM User
             *
             * => User
             */
            String objectName =
                extractObjectFromSOQL(soql);

            if(String.isBlank(objectName)){
                continue;
            }

            info.objectName =
                objectName;

            /*
             * Try to identify assignment variable.
             *
             * Example:
             *
             * List<Account> accounts = [
             *
             * => accounts
             *
             * For:
             *
             * Database.getQueryLocator([
             *
             * there is no assignment variable.
             */
            info.variableName =
                findQueryVariable(
                    classBody,
                    matcher.start()
                );

            info.isDynamic =
                false;

            queries.add(info);
        }

        return queries;
    }


    /*
     * =========================================================
     * Extract:
     *
     * FROM User
     *
     * FROM PermissionSetAssignment
     *
     * FROM GroupMember
     * =========================================================
     */
    private static String extractObjectFromSOQL(
        String soql
    ){

        if(String.isBlank(soql)){
            return null;
        }

        Pattern fromPattern =
            Pattern.compile(
                '(?i)\\bFROM\\s+' +
                '([A-Za-z_][A-Za-z0-9_]*)'
            );

        Matcher matcher =
            fromPattern.matcher(soql);

        if(matcher.find()){
            return matcher.group(1).trim();
        }

        return null;
    }


    /*
     * =========================================================
     * Find variable assigned to static query.
     *
     * Example:
     *
     * List<PermissionSetAssignment> assignments = [
     *
     * => assignments
     *
     * List<GroupMember> memberships = [
     *
     * => memberships
     *
     * If query belongs to getQueryLocator():
     *
     * Database.getQueryLocator([
     *
     * => startQuery
     * =========================================================
     */
    private static String findQueryVariable(
        String classBody,
        Integer queryStart
    ){

        if(
            String.isBlank(classBody) ||
            queryStart == null ||
            queryStart <= 0
        ){
            return null;
        }

        String beforeQuery =
            classBody.substring(
                0,
                queryStart
            );

        /*
         * Check getQueryLocator
         */
        String normalized =
            beforeQuery.toLowerCase();

        Integer locatorIndex =
            normalized.lastIndexOf(
                'database.getquerylocator('
            );

        /*
         * If getQueryLocator is immediately before
         * the query, this is a start() query.
         */
        if(locatorIndex >= 0){

            String afterLocator =
                beforeQuery.substring(
                    locatorIndex
                );

            if(
                afterLocator.endsWith('(') ||
                afterLocator.trim().endsWith('(')
            ){
                return 'startQuery';
            }
        }

        /*
         * Normal assignment:
         *
         * List<Account> accounts =
         *
         * We look backwards from the query.
         */
        Pattern variablePattern =
            Pattern.compile(
                '(?is)' +
                '(?:[A-Za-z_][A-Za-z0-9_<>\\[\\], ]*)' +
                '\\s+' +
                '([A-Za-z_][A-Za-z0-9_]*)' +
                '\\s*=\\s*$'
            );

        Matcher variableMatcher =
            variablePattern.matcher(
                beforeQuery
            );

        String variableName = null;

        while(variableMatcher.find()){
            variableName =
                variableMatcher.group(1);
        }

        return variableName;
    }
}