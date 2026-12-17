// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class VariableAnalyzer {

    public static List<VariableInfo> analyze(String methodBody){
        if(String.isBlank(methodBody)){
            return new List<VariableInfo>();
        }
        return analyze(ApexTokenizer.tokenize(methodBody));
    }


    public static List<VariableInfo> analyze(List<ApexTokenInfo> tokens){

        List<VariableInfo> variables = new List<VariableInfo>();

        if(tokens == null || tokens.isEmpty()){
            return variables;
        }

        Integer index = 0;
        while(index < tokens.size()){
            VariableInfo info = tryReadVariable(tokens, index);

            if(info == null){
                applyAppend(tokens, variables, index);
                index++;
                continue;
            }

            variables.add(info);
            index = info.endIndex + 1;
        }
        return variables;
    }


    /* VARIABLE READER
     * Supports:
     * User u = ...
     * List<User> users = ...
     * Set<Id> userIds = ...
     * Map<Id,User> usersById = ...
     * Database.QueryLocator locator = ...
     * List<Account> accounts = ...
     */
    private static VariableInfo tryReadVariable(List<ApexTokenInfo> tokens, Integer start){

        if(tokens == null || start >= tokens.size()){
            return null;
        }

        Integer index = start;
        ApexTokenInfo firstToken = tokens[index];

        if(firstToken == null || firstToken.category != ApexTokenInfo.ApexTokenCategory.IDENTIFIER){
            return null;
        }

        /* Read complete type. */
        String type = readType(tokens, index);

        if(String.isBlank(type)){
            return null;
        }

        /* Find where type ends. */
        index = findTypeEnd(tokens, start );

        if(index >= tokens.size()){
            return null;
        }

        /* Next token must be variable name. */
        ApexTokenInfo nameToken = tokens[index];

        if(nameToken == null || nameToken.category != ApexTokenInfo.ApexTokenCategory.IDENTIFIER){
            return null;
        }

        String variableName = nameToken.value;
        index++;

        /* Next token must be = */
        if(index >= tokens.size() || tokens[index].value != '='){
            return null;
        }

        index++;

        Integer valueStart = index;
        List<String> valueTokens = new List<String>();
        Integer endIndex = index;
        while(index < tokens.size()){
            if(tokens[index].value == ';'){
                break;
            }
            valueTokens.add(tokens[index].value);
            index++;
        }

        String value = String.join(valueTokens, ' ');

        VariableInfo info = new VariableInfo();
        info.type = type;
        info.name = variableName;
        info.startIndex = start;
        info.endIndex = index;
        info.value = value;
        info.initializer = value;
        info.isString = getBaseType(type) == 'String';

        /* Generic type information */
        populateGenericInfo(info, type);

        /* Resolve String values */
        if(info.isString){
            String resolved = ApexStringResolver.resolve(value);
            info.value = resolved;
            info.initializer = resolved;
            info.isQuery = resolved.toUpperCase().contains('SELECT ');
        }

        /* Find source variables. */
        populateSourceVariables(info);
        return info;
    }


    /* TYPE READER */
    private static String readType(List<ApexTokenInfo> tokens, Integer start){

        if(tokens == null || start >= tokens.size()){
            return null;
        }

        Integer index = start;

        List<String> typeTokens = new List<String>();

        /* First type token */
        if(tokens[index].category != ApexTokenInfo.ApexTokenCategory.IDENTIFIER){
            return null;
        }

        typeTokens.add(tokens[index].value);
        index++;

        /* Qualified type: Database.QueryLocator */
        while(index + 1 < tokens.size() && tokens[index].value == '.' && tokens[index + 1].category == ApexTokenInfo.ApexTokenCategory.IDENTIFIER){
            typeTokens.add('.');
            typeTokens.add(tokens[index + 1].value);
            index += 2;
        }

        /* Generic type:
         * List<User>
         * Set<Id>
         * Map<Id,User>
         */
        if(index < tokens.size() && tokens[index].value == '<'){
            Integer depth = 0;
            while(index < tokens.size()){
                String token = tokens[index].value;
                typeTokens.add(token);
                if(token == '<'){
                    depth++;
                }else if(token == '>'){
                    depth--;
                    if(depth == 0){
                        index++;
                        break;
                    }
                }
                index++;
            }
        }

        return String.join(typeTokens, '');
    }

    /* Returns index of variable-name token. */
    private static Integer findTypeEnd(List<ApexTokenInfo> tokens, Integer start){

        Integer index = start + 1;

        /* Qualified type */
        while(index + 1 < tokens.size() && tokens[index].value == '.' && tokens[index + 1].category == ApexTokenInfo.ApexTokenCategory.IDENTIFIER){
            index += 2;
        }

        /* Generic type */
        if(index < tokens.size() && tokens[index].value == '<'){
            Integer depth = 0;
            while(index < tokens.size()){
                String token = tokens[index].value;
                if(token == '<'){
                    depth++;
                }else if(token == '>'){
                    depth--;
                    if(depth == 0){
                        index++;
                        break;
                    }
                }
                index++;
            }
        }
        return index;
    }

    /* GENERIC INFORMATION */
    private static void populateGenericInfo(VariableInfo info, String type){

        if(info == null || String.isBlank(type)){
            return;
        }

        Integer start = type.indexOf('<');
        Integer endIndex = type.lastIndexOf('>');

        if(start < 0 || endIndex <= start){
            return;
        }

        info.isGeneric = true;
        String genericPart = type.substring(start + 1, endIndex);
        List<String> values = genericPart.split(',');
        for(String value : values){
            if(String.isBlank(value)){
                continue;
            }
            info.genericTypes.add(
                value.trim()
            );
        }
    }

    /* SOURCE VARIABLE DETECTION
     Examples:
     List<User> users = (List<User>)scope;
     sourceVariables = [scope]
     Set<Id> userIds =
     new Map<Id,User>(users).keySet();
     sourceVariables = [users]
     */
    private static void populateSourceVariables(VariableInfo info){

        if(info == null || String.isBlank(info.value)){
            return;
        }

        String value = info.value;

        /* Cast:
          (List<User>)scope
          (Set<Id>)userIds */
        Pattern castPattern = Pattern.compile('(?i)\\([A-Za-z_][A-Za-z0-9_<>.,\\[\\]]*\\)\\s*' + '([A-Za-z_][A-Za-z0-9_]*)');
        Matcher castMatcher = castPattern.matcher(value);
        while(castMatcher.find()){
            addSourceVariable(info, castMatcher.group(1));
        }

        /* Constructor collection: new Map<Id,User>(users) new List<Account>(accounts) */
        Pattern constructorPattern = Pattern.compile('(?i)new\\s+' + '[A-Za-z_][A-Za-z0-9_]*' + '\\s*' + '(?:<[^;()]*>)?' + '\\s*\\(\\s*' + '([A-Za-z_][A-Za-z0-9_]*)' );
        Matcher constructorMatcher = constructorPattern.matcher(value);
        while(constructorMatcher.find()){
            addSourceVariable(info, constructorMatcher.group(1));
        }

        /* keySet/valueSet: usersById.keySet() map.values() */
        Pattern collectionMethodPattern = Pattern.compile( '(?i)\\b' + '([A-Za-z_][A-Za-z0-9_]*)' + '\\s*\\.\\s*' + '(keySet|values|valueSet)\\s*\\(' );
        Matcher collectionMatcher = collectionMethodPattern.matcher(value);
        while(collectionMatcher.find()){
            addSourceVariable(info, collectionMatcher.group(1));
        }

        /* Simple assignment: List<Account> a = accounts; Set<Id> ids = userIds; */
        Pattern simplePattern = Pattern.compile( '^\\s*' + '([A-Za-z_][A-Za-z0-9_]*)' + '\\s*$' );
        Matcher simpleMatcher = simplePattern.matcher(value);

        if(simpleMatcher.matches()){
            addSourceVariable( info, simpleMatcher.group(1) );
        }
    }


    private static void addSourceVariable(VariableInfo info, String variableName){

        if(info == null || String.isBlank(variableName)){
            return;
        }

        if(variableName == 'new' || variableName == 'true' || variableName == 'false' || variableName == 'null'){
            return;
        }

        if(!info.sourceVariables.contains(variableName)){
            info.sourceVariables.add(variableName);
        }
    }

    private static String getBaseType(String type){
        if(String.isBlank(type)){
            return null;
        }

        Integer genericIndex = type.indexOf('<');

        if(genericIndex > 0){
            return type.substring(0, genericIndex);
        }
        return type;
    }


    /* += SUPPORT */
    private static void applyAppend(List<ApexTokenInfo> tokens, List<VariableInfo> variables, Integer start){
        if(start + 2 >= tokens.size()){
            return;
        }

        ApexTokenInfo nameToken = tokens[start];
        ApexTokenInfo opToken = tokens[start + 1];
        if(nameToken.category != ApexTokenInfo.ApexTokenCategory.IDENTIFIER || opToken.value != '+='){
            return;
        }

        VariableInfo target;
        for(Integer i = variables.size() - 1; i >= 0; i--){
            if(variables[i].name == nameToken.value){
                target = variables[i];
                break;
            }
        }

        if(target == null){
            return;
        }

        Integer i = start + 2;
        List<String> valueTokens = new List<String>();
        while(i < tokens.size()){
            if(tokens[i].value == ';'){
                break;
            }
            valueTokens.add(
                tokens[i].value
            );
            i++;
        }

        String appendValue = ApexStringResolver.resolve(String.join(valueTokens, ' '));
        target.value = target.value + ' ' + appendValue;
        target.initializer = target.value;
        target.isQuery = target.value.toUpperCase().contains('SELECT ');

        // Also track source variable from +=
        populateSourceVariables(target);
    }
}