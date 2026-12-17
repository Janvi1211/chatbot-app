// Design rules (class/method size, complexity) intentionally suppressed: code-generator class.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class DynamicSOQLAnalyzer {

    public static List<QueryInfo> analyze(String classBody){

        List<QueryInfo> queries = new List<QueryInfo>();

        if(String.isBlank(classBody)){
            return queries;
        }

        List<ApexTokenInfo> tokens = ApexTokenizer.tokenize(classBody);
        List<VariableInfo> variables = VariableAnalyzer.analyze(tokens);
        Map<String, VariableInfo> variableMap = new Map<String, VariableInfo>();

        for(VariableInfo v : variables){
            variableMap.put(v.name, v);
        }

        Pattern p = Pattern.compile('Database\\.(query|getQueryLocator|countQuery)\\s*\\((.*?)\\)');
        Matcher m = p.matcher(classBody);
        while(m.find()){
            String variableName = m.group(2).trim();
            if(!variableMap.containsKey(variableName)){
                continue;
            }
            VariableInfo variable = variableMap.get(variableName);
            if(!variable.isQuery){
                continue;
            }

            QueryInfo info = SOQLParser.parse(variable.value);
            info.soql = variable.value;
            info.isDynamic = true;
            queries.add(info);
        }

        return queries;
    }


    // MODELS
    public class ConstructorDef {
        public List<ParameterInfo> parameters = new List<ParameterInfo>();
 
        // lower-case field name -> constructor parameter name
        public Map<String, String> fieldToParam = new Map<String, String>();
    }
 
    public class FieldDef {
        public String name;
        public String type;
        public Boolean accessible = false;
    }
 
    public class ClassShape {
        public List<ConstructorDef> constructors = new List<ConstructorDef>();
        public List<FieldDef> fields = new List<FieldDef>();
    }
 
    private class StateBundle {
        public MethodInfo unionState;
        public List<MethodInfo> methodStates = new List<MethodInfo>();
        public List<String> fieldNames = new List<String>();
    }
 
    private class TestSpec {
        public String testName;
        public String mode;
        public ConstructorDef ctor;
        public MethodInfo dataState;
        public List<String> fieldNames = new List<String>();
        public List<ScenarioInfo> scenarios = new List<ScenarioInfo>();
        public MethodInfo startMethod;
        public MethodInfo executeMethod;
        public Boolean needsMock = false;
        public Boolean usesJobId = false;
        public String defaultCtorCall;
    }
 
    // PUBLIC API
    public static String build(
        String className,
        String classBody,
        List<MethodInfo> methods
    ){
 
        String code = '';
 
        if(String.isBlank(className) || methods == null){
            return code;
        }
 
        // TestClassBuilder already calls this; called again here (duplicates are not added)
        addDynamicQueries(methods);
 
        ClassShape shape = analyzeClass(className, classBody);
        ConstructorDef ctor = primaryConstructor(shape);
 
        MethodInfo startMethod = findMethod(methods, 'start');
        MethodInfo executeMethod = findMethod(methods, 'execute');
        MethodInfo finishMethod = findMethod(methods, 'finish');
 
        String defaultCtorCall = constructorCall(className, simplestConstructor(shape));
 
        code += buildConstructorTest(className, shape);
 
        if(startMethod != null){
 
            code += buildLifecycleTest(
                className, 'START', shape, ctor,
                startMethod, executeMethod, finishMethod, defaultCtorCall
            );
        }
 
        if(startMethod != null && executeMethod != null){
 
            code += buildLifecycleTest(
                className, 'EXECUTE', shape, ctor,
                startMethod, executeMethod, finishMethod, defaultCtorCall
            );
        }
 
        if(finishMethod != null){
 
            code += buildLifecycleTest(
                className, 'FINISH', shape, ctor,
                startMethod, executeMethod, finishMethod, defaultCtorCall
            );
        }
 
        code += buildContextMock();
 
        return code;
    }
 
    /*
     * For the end-to-end Database.executeBatch(...) test: a valid constructor call instead of "new X()"
     * (e.g. new X((String) null, false)).
     */
    public static String defaultConstructorCall(
        String className,
        String classBody
    ){
        ClassShape shape = analyzeClass(className, classBody);
        return constructorCall(className, simplestConstructor(shape));
    }
 
    // DYNAMIC QUERIES (existing DynamicSOQLAnalyzer reuse)
    /*
     * Analyses the dynamic query of start()/execute()/finish() (query = 'SELECT ... FROM Account';
     * Database.getQueryLocator(query)) with DynamicSOQLAnalyzer and adds it to
     * methodInfo.queries. Test data / dependency / count assertions then work
     * automatically, just like for a static query. Duplicates (same SOQL) are not added.
     */
    public static void addDynamicQueries(List<MethodInfo> methods){
 
        if(methods == null){
            return;
        }
 
        for(MethodInfo method : methods){
 
            if(method == null || String.isBlank(method.methodName)){
                continue;
            }
 
            String lowerName = method.methodName.toLowerCase();
 
            if(
                lowerName != 'start' &&
                lowerName != 'execute' &&
                lowerName != 'finish'
            ){
                continue;
            }
 
            List<QueryInfo> found = analyzeDynamicQueries(method);
 
            if(found.isEmpty()){
                continue;
            }
 
            if(method.queries == null){
                method.queries = new List<QueryInfo>();
            }
 
            for(QueryInfo query : found){
 
                if(!containsQuery(method.queries, query)){
                    method.queries.add(query);
                }
            }
        }
    }
 
    /*
     * Objects of a dynamic query. First the DynamicSOQLAnalyzer result; if it finds nothing
     * (query built in a direct expression), fall back to a 'FROM <Object>' regex.
     */
    public static Set<String> getDynamicQueryObjects(MethodInfo method){
 
        Set<String> result = new Set<String>();
 
        if(method == null){
            return result;
        }
 
        Map<String, Schema.SObjectType> describeMap = Schema.getGlobalDescribe();
 
        List<QueryInfo> dynamicQueries = new List<QueryInfo>();
 
        if(method.queries != null){
 
            for(QueryInfo query : method.queries){
 
                if(query != null && query.isDynamic == true){
                    dynamicQueries.add(query);
                }
            }
        }
 
        if(dynamicQueries.isEmpty()){
            dynamicQueries = analyzeDynamicQueries(method);
        }
 
        for(QueryInfo query : dynamicQueries){
 
            String objectName = query.objectName;
 
            if(
                String.isNotBlank(objectName) &&
                describeMap.containsKey(objectName)
            ){
                result.add(
                    describeMap.get(objectName).getDescribe().getName()
                );
            }
        }
 
        if(!result.isEmpty() || String.isBlank(method.methodBody)){
            return result;
        }
 
        // Fallback: the analyzer found no query (e.g. Database.query('SELECT ... FROM Account'))
        Matcher matcher =
            Pattern.compile('(?i)\\bFROM\\s+([A-Za-z_][A-Za-z0-9_]*)')
                .matcher(method.methodBody);
 
        while(matcher.find()){
 
            String objectName = matcher.group(1);
 
            if(describeMap.containsKey(objectName)){
 
                result.add(
                    describeMap.get(objectName).getDescribe().getName()
                );
            }
        }
 
        return result;
    }
 
    private static List<QueryInfo> analyzeDynamicQueries(MethodInfo method){

        List<QueryInfo> result = new List<QueryInfo>();

        if(method == null || String.isBlank(method.methodBody)){
            return result;
        }

        try{
            result.addAll(
                DynamicQueryResolver.resolve(method, new Map<String, String>(), null, null)
            );

            if(!result.isEmpty()){
                return result;
            }

            List<QueryInfo> analyzed = DynamicSOQLAnalyzer.analyze(compactDots(method.methodBody));

            if(analyzed != null){
                for(QueryInfo query : analyzed){
                    if(query != null && String.isNotBlank(query.objectName)){
                        result.add(query);
                    }
                }
            }
        }
        catch(Exception e){
            System.debug(LoggingLevel.WARN, 'Dynamic query analysis failed: ' + e.getMessage());
        }

        return result;
    }
 
    private static Boolean containsQuery(
        List<QueryInfo> queries,
        QueryInfo candidate
    ){
 
        for(QueryInfo existing : queries){
 
            if(existing == null){
                continue;
            }
 
            if(
                String.isNotBlank(candidate.soql) &&
                existing.soql == candidate.soql
            ){
                return true;
            }
 
            if(
                existing.isDynamic == true &&
                String.isNotBlank(existing.objectName) &&
                existing.objectName.equalsIgnoreCase(candidate.objectName)
            ){
                return true;
            }
        }
 
        return false;
    }
 
    /*
     * methodBody has spaces after identifiers ("Database .getQueryLocator (query )"),
     * so DynamicSOQLAnalyzer's 'Database\\.getQueryLocator' regex does not match.
     * Removes spaces around '.' (not inside string literals).
     */
    public static String compactDots(String body){
 
        if(String.isBlank(body)){
            return body;
        }
 
        List<String> parts = new List<String>();
 
        Boolean inQuote = false;
        Integer length = body.length();
 
        for(Integer i = 0; i < length; i++){
 
            String ch = body.substring(i, i + 1);
 
            if(inQuote){
 
                parts.add(ch);
 
                if(ch == '\\' && i + 1 < length){
 
                    i++;
                    parts.add(body.substring(i, i + 1));
                }
                else if(ch == '\''){
                    inQuote = false;
                }
 
                continue;
            }
 
            if(ch == '\''){
 
                inQuote = true;
                parts.add(ch);
                continue;
            }
 
            if(ch == ' '){
 
                Integer next = i + 1;
 
                while(next < length && body.substring(next, next + 1) == ' '){
                    next++;
                }
 
                if(next < length && body.substring(next, next + 1) == '.'){
                    continue;
                }
 
                if(!parts.isEmpty() && parts[parts.size() - 1] == '.'){
                    continue;
                }
            }
 
            parts.add(ch);
        }
 
        return String.join(parts, '');
    }
 
    // CLASS SHAPE (constructors + fields)
    private static ClassShape analyzeClass(
        String className,
        String classBody
    ){
 
        ClassShape shape = new ClassShape();
 
        if(String.isBlank(className) || String.isBlank(classBody)){
            return shape;
        }
 
        List<ApexTokenInfo> tokens = ApexTokenizer.tokenize(classBody);
        Integer size = tokens.size();
 
        // ---- class body start ----
        Integer open = -1;
 
        for(Integer t = 0; t + 1 < size; t++){
 
            if(
                tokens[t].value.equalsIgnoreCase('class') &&
                tokens[t + 1].value.equalsIgnoreCase(className)
            ){
 
                for(Integer j = t + 2; j < size; j++){
 
                    if(tokens[j].value == '{'){
                        open = j;
                        break;
                    }
                }
 
                break;
            }
        }
 
        if(open < 0){
            return shape;
        }
 
        List<ConstructorDef> constructorDefs = new List<ConstructorDef>();
        List<Integer> bodyStarts = new List<Integer>();
        List<Integer> bodyEnds = new List<Integer>();
 
        // ---- members (depth 1) ----
        Integer i = open + 1;
 
        while(i < size){
 
            if(tokens[i].value == '}'){
                break;
            }
 
            Set<String> mods = new Set<String>();
 
            while(
                i < size &&
                (
                    tokens[i].value.startsWith('@') ||
                    isModifier(tokens[i].value)
                )
            ){
 
                if(tokens[i].value.startsWith('@')){
 
                    i++;
 
                    if(i < size && tokens[i].value == '('){
                        i = skipBalanced(tokens, i, '(', ')');
                    }
 
                    continue;
                }
 
                mods.add(tokens[i].value.toLowerCase());
                i++;
            }
 
            if(i >= size || tokens[i].value == '}'){
                break;
            }
 
            String current = tokens[i].value;
 
            // static { ... } / instance initializer block
            if(current == '{'){
                i = skipBalanced(tokens, i, '{', '}');
                continue;
            }
 
            // inner class / enum / interface
            String currentLower = current.toLowerCase();
 
            if(
                currentLower == 'class' ||
                currentLower == 'enum' ||
                currentLower == 'interface'
            ){
 
                while(i < size && tokens[i].value != '{'){
                    i++;
                }
 
                i = skipBalanced(tokens, i, '{', '}');
                continue;
            }
 
            // constructor
            if(
                current.equalsIgnoreCase(className) &&
                i + 1 < size &&
                tokens[i + 1].value == '('
            ){
 
                ConstructorDef ctor = new ConstructorDef();
 
                Integer paramsEnd = skipBalanced(tokens, i + 1, '(', ')');
 
                ctor.parameters = readParameters(tokens, i + 2, paramsEnd - 1);
 
                shape.constructors.add(ctor);
 
                if(paramsEnd < size && tokens[paramsEnd].value == '{'){
 
                    Integer bodyEnd = skipBalanced(tokens, paramsEnd, '{', '}');
 
                    constructorDefs.add(ctor);
                    bodyStarts.add(paramsEnd + 1);
                    bodyEnds.add(bodyEnd - 1);
 
                    i = bodyEnd;
                }
                else{
                    i = paramsEnd;
                }
 
                continue;
            }
 
            // method / field / property
            Integer typeEnd = readTypeEnd(tokens, i);
 
            if(
                typeEnd < 0 ||
                typeEnd >= size ||
                !isWord(tokens[typeEnd].value)
            ){
                i++;
                continue;
            }
 
            String memberName = tokens[typeEnd].value;
            Integer afterName = typeEnd + 1;
 
            String nextValue =
                afterName < size
                ? tokens[afterName].value
                : '';
 
            if(nextValue == '('){
 
                Integer methodParamsEnd = skipBalanced(tokens, afterName, '(', ')');
 
                if(
                    methodParamsEnd < size &&
                    tokens[methodParamsEnd].value == '{'
                ){
                    i = skipBalanced(tokens, methodParamsEnd, '{', '}');
                }
                else{
                    i = methodParamsEnd;
                }
 
                continue;
            }
 
            if(
                nextValue == '=' ||
                nextValue == ';' ||
                nextValue == ',' ||
                nextValue == '{'
            ){
 
                FieldDef field = new FieldDef();
                field.name = memberName;
                field.type = joinTokens(tokens, i, typeEnd);
 
                field.accessible =
                    (mods.contains('public') || mods.contains('global')) &&
                    !mods.contains('final') &&
                    !mods.contains('static');
 
                shape.fields.add(field);
 
                if(nextValue == '{'){
                    i = skipBalanced(tokens, afterName, '{', '}');
                }
                else{
                    i = skipStatement(tokens, afterName);
                }
 
                continue;
            }
 
            i++;
        }
 
        // ---- constructor body: this.field = param ----
        Set<String> fieldNames = new Set<String>();
 
        for(FieldDef field : shape.fields){
            fieldNames.add(field.name.toLowerCase());
        }
 
        for(Integer c = 0; c < constructorDefs.size(); c++){
 
            ConstructorDef ctor = constructorDefs[c];
 
            Map<String, String> paramNames = new Map<String, String>();
 
            for(ParameterInfo parameter : ctor.parameters){
                paramNames.put(parameter.name.toLowerCase(), parameter.name);
            }
 
            Integer bodyEnd = bodyEnds[c];
            Integer k = bodyStarts[c];
 
            while(k < bodyEnd){
 
                Integer p = k;
 
                if(
                    tokens[p].value.equalsIgnoreCase('this') &&
                    p + 2 < bodyEnd &&
                    tokens[p + 1].value == '.'
                ){
                    p += 2;
                }
 
                if(
                    p + 1 < bodyEnd &&
                    isWord(tokens[p].value) &&
                    tokens[p + 1].value == '=' &&
                    fieldNames.contains(tokens[p].value.toLowerCase())
                ){
 
                    String fieldName = tokens[p].value.toLowerCase();
 
                    Integer statementEnd = skipStatement(tokens, p + 2);
 
                    for(Integer q = p + 2; q < statementEnd && q < bodyEnd; q++){
 
                        String candidate = tokens[q].value.toLowerCase();
 
                        if(paramNames.containsKey(candidate)){
                            ctor.fieldToParam.put(fieldName, paramNames.get(candidate));
                            break;
                        }
                    }
 
                    k = statementEnd;
                    continue;
                }
 
                k++;
            }
        }
 
        return shape;
    }
 
    private static List<ParameterInfo> readParameters(
        List<ApexTokenInfo> tokens,
        Integer fromIndex,
        Integer toIndex
    ){
 
        List<ParameterInfo> result = new List<ParameterInfo>();
 
        Integer angle = 0;
        Integer segmentStart = fromIndex;
 
        for(Integer i = fromIndex; i < toIndex; i++){
 
            String value = tokens[i].value;
 
            if(value == '<'){
                angle++;
            }
            else if(value == '>'){
                angle--;
            }
 
            if(value == ',' && angle == 0){
 
                addParameter(result, tokens, segmentStart, i);
                segmentStart = i + 1;
            }
        }
 
        addParameter(result, tokens, segmentStart, toIndex);
 
        return result;
    }
 
    private static void addParameter(
        List<ParameterInfo> result,
        List<ApexTokenInfo> tokens,
        Integer segmentStart,
        Integer segmentEnd
    ){
 
        if(segmentEnd - segmentStart < 2){
            return;
        }
 
        String name = tokens[segmentEnd - 1].value;
 
        if(!isWord(name)){
            return;
        }
 
        String typeName = '';
 
        for(Integer i = segmentStart; i < segmentEnd - 1; i++){
 
            if(tokens[i].value.equalsIgnoreCase('final')){
                continue;
            }
 
            typeName += tokens[i].value;
        }
 
        if(String.isBlank(typeName)){
            return;
        }
 
        ParameterInfo parameter = new ParameterInfo();
        parameter.type = typeName;
        parameter.name = name;
 
        result.add(parameter);
    }
 
    // TOKEN HELPERS
    private static Boolean isWord(String value){
 
        return
            String.isNotBlank(value) &&
            Pattern.matches('[A-Za-z_][A-Za-z0-9_]*', value);
    }
 
    private static Boolean isModifier(String value){
 
        return new Set<String>{
            'public', 'private', 'protected', 'global',
            'static', 'virtual', 'override', 'abstract',
            'final', 'webservice', 'transient', 'testmethod'
        }.contains(value.toLowerCase());
    }
 
    private static String joinTokens(
        List<ApexTokenInfo> tokens,
        Integer fromIndex,
        Integer toIndex
    ){
 
        String result = '';
 
        for(Integer i = fromIndex; i < toIndex && i < tokens.size(); i++){
            result += tokens[i].value;
        }
 
        return result;
    }
 
    /*
     * Index after a type (Map<String,List<Id>>, Database.QueryLocator, String[]),
     * or -1 if there is no type.
     */
    private static Integer readTypeEnd(
        List<ApexTokenInfo> tokens,
        Integer startIndex
    ){
 
        Integer size = tokens.size();
        Integer i = startIndex;
 
        if(i >= size || !isWord(tokens[i].value)){
            return -1;
        }
 
        i++;
 
        while(
            i + 1 < size &&
            tokens[i].value == '.' &&
            isWord(tokens[i + 1].value)
        ){
            i += 2;
        }
 
        if(i < size && tokens[i].value == '<'){
 
            Integer depth = 0;
 
            while(i < size){
 
                String value = tokens[i].value;
 
                if(value == '<'){
                    depth++;
                }
                else if(value == '>'){
 
                    depth--;
 
                    if(depth == 0){
                        i++;
                        break;
                    }
                }
                else if(!isWord(value) && value != ',' && value != '.'){
                    return -1;
                }
 
                i++;
            }
        }
 
        while(
            i + 1 < size &&
            tokens[i].value == '[' &&
            tokens[i + 1].value == ']'
        ){
            i += 2;
        }
 
        return i;
    }
 
    private static Integer skipBalanced(
        List<ApexTokenInfo> tokens,
        Integer openIndex,
        String openValue,
        String closeValue
    ){
 
        Integer depth = 0;
 
        for(Integer i = openIndex; i < tokens.size(); i++){
 
            String value = tokens[i].value;
 
            if(value == openValue){
                depth++;
            }
            else if(value == closeValue){
 
                depth--;
 
                if(depth == 0){
                    return i + 1;
                }
            }
        }
 
        return tokens.size();
    }
 
    private static Integer skipStatement(
        List<ApexTokenInfo> tokens,
        Integer startIndex
    ){
 
        Integer depth = 0;
 
        for(Integer i = startIndex; i < tokens.size(); i++){
 
            String value = tokens[i].value;
 
            if(value == '(' || value == '{' || value == '['){
                depth++;
            }
            else if(value == ')' || value == '}' || value == ']'){
                depth--;
            }
            else if(value == ';' && depth <= 0){
                return i + 1;
            }
        }
 
        return tokens.size();
    }
 
    // CONSTRUCTOR HELPERS
    private static ConstructorDef primaryConstructor(ClassShape shape){
 
        ConstructorDef best = null;
 
        for(ConstructorDef ctor : shape.constructors){
 
            if(
                best == null ||
                ctor.parameters.size() > best.parameters.size()
            ){
                best = ctor;
            }
        }
 
        return best == null ? new ConstructorDef() : best;
    }
 
    private static ConstructorDef simplestConstructor(ClassShape shape){
 
        ConstructorDef best = null;
 
        for(ConstructorDef ctor : shape.constructors){
 
            if(
                best == null ||
                ctor.parameters.size() < best.parameters.size()
            ){
                best = ctor;
            }
        }
 
        return best == null ? new ConstructorDef() : best;
    }
 
    private static String constructorCall(
        String className,
        ConstructorDef ctor
    ){
 
        List<String> arguments = new List<String>();
 
        for(ParameterInfo parameter : ctor.parameters){
            arguments.add(defaultLiteral(parameter.type));
        }
 
        return 'new ' + className + '(' + String.join(arguments, ', ') + ')';
    }
 
    /*
     * null with a cast: avoids the "ambiguous" error with overloaded constructors.
     */
    private static String defaultLiteral(String typeName){
 
        String normalized =
            typeName == null
            ? ''
            : typeName.replace(' ', '');
 
        String lower = normalized.toLowerCase();
 
        if(lower == 'boolean'){
            return 'false';
        }
 
        if(
            lower == 'integer' ||
            lower == 'long' ||
            lower == 'double' ||
            lower == 'decimal'
        ){
            return '0';
        }
 
        if(
            lower.startsWith('list<') ||
            lower.startsWith('set<') ||
            lower.startsWith('map<')
        ){
            return 'new ' + normalized + '()';
        }
 
        return '(' + normalized + ') null';
    }
 
    private static Boolean isDrivableType(String typeName){
 
        if(String.isBlank(typeName)){
            return false;
        }
 
        String lower = typeName.replace(' ', '').toLowerCase();
 
        Set<String> primitives = new Set<String>{
            'string', 'integer', 'long', 'double', 'decimal',
            'boolean', 'date', 'datetime', 'time', 'id'
        };
 
        if(primitives.contains(lower)){
            return true;
        }
 
        if(
            (lower.startsWith('list<') || lower.startsWith('set<')) &&
            lower.endsWith('>')
        ){
 
            String elementType =
                lower.substring(
                    lower.indexOf('<') + 1,
                    lower.lastIndexOf('>')
                );
 
            return primitives.contains(elementType);
        }
 
        return false;
    }
 
    // STATE (constructor params + fields) <-> CONDITIONS 
    /*
     * Simple alias assignments: String industry = industryFilter;
     * (lower-case local -> lower-case source)
     */
    private static Map<String, String> readAliases(String body){
 
        Map<String, String> aliases = new Map<String, String>();
 
        if(String.isBlank(body)){
            return aliases;
        }
 
        Matcher matcher =
            Pattern.compile(
                '(?i)\\b([A-Za-z_][A-Za-z0-9_]*)\\s*=\\s*(?:this\\s*\\.\\s*)?([A-Za-z_][A-Za-z0-9_]*)\\s*;'
            ).matcher(body);
 
        while(matcher.find()){
 
            String target = matcher.group(1).toLowerCase();
            String source = matcher.group(2).toLowerCase();
 
            if(
                target == source ||
                source == 'null' ||
                source == 'true' ||
                source == 'false'
            ){
                continue;
            }
 
            aliases.put(target, source);
        }
 
        return aliases;
    }
 
    private static String resolveStateName(
        String rawName,
        Map<String, String> aliases,
        Map<String, String> ctorParamNames,
        ConstructorDef ctor,
        Map<String, FieldDef> accessibleFields
    ){
 
        String current = rawName.toLowerCase();
        Integer guard = 0;
 
        while(aliases.containsKey(current) && guard < 10){
            current = aliases.get(current);
            guard++;
        }
 
        if(ctorParamNames.containsKey(current)){
            return ctorParamNames.get(current);
        }
 
        if(ctor.fieldToParam.containsKey(current)){
            return ctor.fieldToParam.get(current);
        }
 
        if(accessibleFields.containsKey(current)){
            return accessibleFields.get(current).name;
        }
 
        return null;
    }
 
    private static String remapExpression(
        String expression,
        Map<String, String> aliases,
        Map<String, String> ctorParamNames,
        ConstructorDef ctor,
        Map<String, FieldDef> accessibleFields
    ){
 
        if(String.isBlank(expression)){
            return expression;
        }
 
        String working = expression.trim();
        String prefix = '';
 
        if(working.startsWith('!')){
            prefix = '!';
            working = working.substring(1).trim();
        }
 
        if(working.toLowerCase().startsWith('this.')){
            working = working.substring(5);
        }
 
        Integer dot = working.indexOf('.');
 
        String head = dot >= 0 ? working.substring(0, dot) : working;
        String tail = dot >= 0 ? working.substring(dot) : '';
 
        if(!isWord(head)){
            return expression;
        }
 
        String resolved =
            resolveStateName(head, aliases, ctorParamNames, ctor, accessibleFields);
 
        if(resolved == null){
            return expression;
        }
 
        return prefix + resolved + tail;
    }
 
    private static void remapCondition(
        ConditionInfo condition,
        Map<String, String> aliases,
        Map<String, String> ctorParamNames,
        ConstructorDef ctor,
        Map<String, FieldDef> accessibleFields,
        Set<String> referencedFields
    ){
 
        if(condition == null){
            return;
        }
 
        if(condition.childConditions != null){
 
            for(ConditionInfo child : condition.childConditions){
                remapCondition(child, aliases, ctorParamNames, ctor, accessibleFields, referencedFields);
            }
        }
 
        if(condition.elseIfConditions != null){
 
            for(ConditionInfo elseIf : condition.elseIfConditions){
                remapCondition(elseIf, aliases, ctorParamNames, ctor, accessibleFields, referencedFields);
            }
        }
 
        condition.leftExpression =
            remapExpression(condition.leftExpression, aliases, ctorParamNames, ctor, accessibleFields);
 
        condition.methodTarget =
            remapExpression(condition.methodTarget, aliases, ctorParamNames, ctor, accessibleFields);
 
        if(condition.methodArguments != null){
 
            for(Integer i = 0; i < condition.methodArguments.size(); i++){
 
                condition.methodArguments[i] =
                    remapExpression(
                        condition.methodArguments[i],
                        aliases, ctorParamNames, ctor, accessibleFields
                    );
            }
        }
 
        // targetVariable is resolved again from the expressions
        ConditionValueResolver.resolve(condition);
 
        if(
            condition.isCompoundCondition != true &&
            String.isNotBlank(condition.targetVariable) &&
            accessibleFields.containsKey(condition.targetVariable.toLowerCase())
        ){
            referencedFields.add(condition.targetVariable.toLowerCase());
        }
    }
 
    /*
     * lifecycles: [start] / [start, execute] / [finish]
     * Builds one MethodInfo per lifecycle method (parameters = constructor params +
     * public fields used in conditions, conditions = remapped).
     */
    private static StateBundle buildState(
        ClassShape shape,
        ConstructorDef ctor,
        List<MethodInfo> lifecycles
    ){
 
        StateBundle bundle = new StateBundle();
 
        Map<String, String> ctorParamNames = new Map<String, String>();
 
        for(ParameterInfo parameter : ctor.parameters){
            ctorParamNames.put(parameter.name.toLowerCase(), parameter.name);
        }
 
        Map<String, FieldDef> accessibleFields = new Map<String, FieldDef>();
 
        for(FieldDef field : shape.fields){
 
            String lowerName = field.name.toLowerCase();
 
            if(
                field.accessible &&
                isDrivableType(field.type) &&
                !ctor.fieldToParam.containsKey(lowerName) &&
                !ctorParamNames.containsKey(lowerName)
            ){
                accessibleFields.put(lowerName, field);
            }
        }
 
        Set<String> referencedFields = new Set<String>();
        List<List<ConditionInfo>> conditionLists = new List<List<ConditionInfo>>();
 
        for(MethodInfo lifecycle : lifecycles){
 
            Map<String, String> aliases = readAliases(lifecycle.methodBody);
 
            List<ConditionInfo> conditions = ConditionAnalyzer.analyze(lifecycle);
 
            if(conditions == null){
                conditions = new List<ConditionInfo>();
            }
 
            for(ConditionInfo condition : conditions){
 
                remapCondition(
                    condition, aliases, ctorParamNames, ctor,
                    accessibleFields, referencedFields
                );
            }
 
            conditionLists.add(conditions);
        }
 
        List<ParameterInfo> parameters = new List<ParameterInfo>();
        parameters.addAll(ctor.parameters);
 
        for(FieldDef field : shape.fields){
 
            if(referencedFields.contains(field.name.toLowerCase())){
 
                ParameterInfo parameter = new ParameterInfo();
                parameter.name = field.name;
                parameter.type = field.type;
 
                parameters.add(parameter);
                bundle.fieldNames.add(field.name);
            }
        }
 
        MethodInfo lastLifecycle = lifecycles[lifecycles.size() - 1];
 
        bundle.unionState = createState(lastLifecycle, parameters, new List<ConditionInfo>());
        List<QueryInfo> allQueries = new List<QueryInfo>();

        for(MethodInfo lifecycle : lifecycles){
            if(lifecycle.queries != null){
                allQueries.addAll(lifecycle.queries);
            }
        }

        bundle.unionState.queries = allQueries;
 
        for(Integer i = 0; i < lifecycles.size(); i++){
 
            bundle.methodStates.add(
                createState(lifecycles[i], parameters, conditionLists[i])
            );
        }
 
        return bundle;
    }
 
    private static MethodInfo createState(
        MethodInfo source,
        List<ParameterInfo> parameters,
        List<ConditionInfo> conditions
    ){
 
        MethodInfo state = new MethodInfo();
 
        state.methodName = source.methodName;
        state.returnType = source.returnType;
        state.methodBody = source.methodBody;
        state.queries = source.queries;
        state.variables = source.variables;
        state.dmlOperations = source.dmlOperations;
        state.hasCallout = source.hasCallout;
        state.usesJsonDeserialize = source.usesJsonDeserialize;
        state.parameters = parameters;
        state.conditions = conditions;
 
        return state;
    }
 
    // SCENARIOS
    private static List<ScenarioInfo> crossScenarios(
        List<ScenarioInfo> firstList,
        List<ScenarioInfo> secondList
    ){
 
        List<ScenarioInfo> result = new List<ScenarioInfo>();
        Set<String> keys = new Set<String>();
 
        for(ScenarioInfo a : firstList){
 
            for(ScenarioInfo b : secondList){
 
                ScenarioInfo merged = mergeScenarios(a, b);
                String key = scenarioKey(merged);
 
                if(keys.contains(key)){
                    continue;
                }
 
                keys.add(key);
                result.add(merged);
 
                if(result.size() >= 30){
                    return result;
                }
            }
        }
 
        return result;
    }
 
    private static ScenarioInfo mergeScenarios(
        ScenarioInfo a,
        ScenarioInfo b
    ){
 
        ScenarioInfo merged = new ScenarioInfo();
 
        merged.name = a.name;
 
        String suffix = b.name;
 
        if(suffix != null && suffix.startsWith('Default')){
            suffix = suffix.substring(7);
        }
 
        if(String.isNotBlank(suffix)){
            merged.name = a.name + suffix;
        }
 
        merged.parameterValues.putAll(a.parameterValues);
        merged.parameterValues.putAll(b.parameterValues);
 
        for(String variable : a.fieldValues.keySet()){
 
            merged.fieldValues.put(
                variable,
                new Map<String, String>(a.fieldValues.get(variable))
            );
        }
 
        for(String variable : b.fieldValues.keySet()){
 
            if(!merged.fieldValues.containsKey(variable)){
                merged.fieldValues.put(variable, new Map<String, String>());
            }
 
            merged.fieldValues.get(variable).putAll(b.fieldValues.get(variable));
        }
 
        merged.throwsException = a.throwsException || b.throwsException;
 
        merged.exceptionType =
            b.throwsException ? b.exceptionType : a.exceptionType;
 
        merged.exceptionMessage =
            b.throwsException ? b.exceptionMessage : a.exceptionMessage;
 
        return merged;
    }
 
    private static String scenarioKey(ScenarioInfo scenario){
 
        List<String> parts = new List<String>();
 
        List<String> parameterKeys = new List<String>(scenario.parameterValues.keySet());
        parameterKeys.sort();
 
        for(String key : parameterKeys){
            parts.add(key + '=' + scenario.parameterValues.get(key));
        }
 
        List<String> variableKeys = new List<String>(scenario.fieldValues.keySet());
        variableKeys.sort();
 
        for(String variable : variableKeys){
 
            List<String> fieldKeys =
                new List<String>(scenario.fieldValues.get(variable).keySet());
 
            fieldKeys.sort();
 
            for(String fieldKey : fieldKeys){
 
                parts.add(
                    variable + '.' + fieldKey + '=' +
                    scenario.fieldValues.get(variable).get(fieldKey)
                );
            }
        }
 
        parts.add(String.valueOf(scenario.throwsException));
 
        return String.join(parts, '|');
    }
 
    // TEST CODE
    private static String buildConstructorTest(
        String className,
        ClassShape shape
    ){
 
        CodeWriter writer = new CodeWriter();
        writer.blankLine();
        writer.INDENT();
 
        writer.addLine('@IsTest');
        writer.openBlock('static void test_constructors(){');
 
        List<ConstructorDef> constructors = shape.constructors;
 
        if(constructors.isEmpty()){
            constructors = new List<ConstructorDef>{ new ConstructorDef() };
        }
 
        Integer index = 1;
 
        for(ConstructorDef ctor : constructors){
 
            String variableName = 'generatedInstance' + index;
 
            writer.addLine(
                className + ' ' + variableName + ' = ' +
                constructorCall(className, ctor) + ';'
            );
 
            writer.addLine(
                'Assert.isNotNull(' + variableName +
                ', \'Constructor ' + index + ' should create an instance\');'
            );
 
            index++;
        }
 
        writer.closeBlock();
 
        return writer.build();
    }
 
    private static String buildLifecycleTest(
        String className,
        String mode,
        ClassShape shape,
        ConstructorDef ctor,
        MethodInfo startMethod,
        MethodInfo executeMethod,
        MethodInfo finishMethod,
        String defaultCtorCall
    ){
 
        TestSpec spec = new TestSpec();
 
        spec.mode = mode;
        spec.ctor = ctor;
        spec.startMethod = startMethod;
        spec.executeMethod = executeMethod;
        spec.defaultCtorCall = defaultCtorCall;
 
        List<MethodInfo> lifecycles = new List<MethodInfo>();
 
        if(mode == 'START'){ 
            spec.testName = 'test_start';
            lifecycles.add(startMethod);
        } else if(mode == 'EXECUTE'){
            spec.testName = 'test_execute';
            lifecycles.add(startMethod);
            lifecycles.add(executeMethod);
        } else if(mode == 'QUEUEABLE'){
            spec.testName = 'test_queueable_execute';
            lifecycles.add(executeMethod);
        } else{ 
            spec.testName = 'test_finish';
            lifecycles.add(finishMethod);
        }
 
        StateBundle bundle = buildState(shape, ctor, lifecycles);
 
        spec.dataState = bundle.unionState;
        spec.fieldNames = bundle.fieldNames;
 
        if(mode == 'EXECUTE'){
 
            spec.scenarios = crossScenarios(
                ScenarioBuilder.build(bundle.methodStates[0]),
                ScenarioBuilder.build(bundle.methodStates[1])
            );
        }
        else{
 
            spec.scenarios = ScenarioBuilder.build(bundle.methodStates[0]);
        }
 
        if(spec.scenarios.size() > 40){
 
            List<ScenarioInfo> trimmed = new List<ScenarioInfo>();
 
            for(Integer i = 0; i < 40; i++){
                trimmed.add(spec.scenarios[i]);
            }
 
            spec.scenarios = trimmed;
        }
 
        for(MethodInfo lifecycle : lifecycles){
 
            if(lifecycle.hasCallout == true){
                spec.needsMock = true;
            }
        }
 
        if(mode == 'FINISH'){
 
            spec.usesJobId =
                finishMethod.methodBody != null &&
                finishMethod.methodBody.toLowerCase().replace(' ', '').contains('getjobid');
        }
 
        return generateTest(className, spec);
    }
 
    private static String generateTest(
        String className,
        TestSpec spec
    ){
 
        CodeWriter writer = new CodeWriter();
        writer.blankLine();
        writer.INDENT();
 
        writer.addLine('@IsTest');
        writer.openBlock('static void ' + spec.testName + '(){');
 
        TestDataBuilder.resetRecordCache();
        TestDataBuilder.skipQueryRecords = spec.mode == 'START' || spec.mode == 'EXECUTE' || spec.mode == 'FINISH';
        // ---- phase 1: test data (constructor args + state) ----
        List<List<String>> argumentLists = new List<List<String>>();
 
        Integer index = 1;
 
        for(ScenarioInfo scenario : spec.scenarios){
            TestDataBuilder.resetRecordCache();
            writer.addLine('// ===== Scenario ' + index + ' : ' + scenario.name + ' =====');
 
            argumentLists.add(
                TestDataBuilder.build(
                    writer,
                    spec.dataState,
                    new GeneratedObjectTracker(),
                    scenario,
                    index
                )
            );
 
            index++;
        }
 
        TestDataBuilder.skipQueryRecords = false;
        if(spec.needsMock){
            writer.addLine('Test.setMock(HttpCalloutMock.class, new GeneratedHttpCalloutMock());');
        }
 
        Boolean jobFirst = spec.mode == 'FINISH' && spec.usesJobId;
 
        if(jobFirst){
 
            // finish() uses bc.getJobId(): a real AsyncApexJob Id is needed
            writer.addLine('Test.startTest();');
            writer.addLine('Id generatedJobId = Database.executeBatch(' + spec.defaultCtorCall + ', 200);');
            writer.addLine('Test.stopTest();');
        }
        else{
            writer.addLine('Test.startTest();');
        }
 
        // ---- phase 2: calls ----
        Integer ctorCount = spec.ctor.parameters.size();
 
        index = 1;
 
        for(ScenarioInfo scenario : spec.scenarios){
            TestDataBuilder.resetRecordCache();
            List<String> arguments = argumentLists[index - 1];
 
            String batchVariable = 'generatedBatch' + index;
            String contextVariable = 'generatedContext' + index;
 
            List<String> ctorArguments = new List<String>();
 
            for(Integer c = 0; c < ctorCount; c++){
                ctorArguments.add(arguments[c]);
            }
 
            writer.addLine('// Scenario ' + index + ' : ' + scenario.name);
 
            writer.addLine(
                className + ' ' + batchVariable + ' = new ' + className +
                '(' + String.join(ctorArguments, ', ') + ');'
            );
 
            for(Integer f = 0; f < spec.fieldNames.size(); f++){
 
                writer.addLine(
                    batchVariable + '.' + spec.fieldNames[f] + ' = ' +
                    arguments[ctorCount + f] + ';'
                );
            }
 
            if(spec.mode == 'QUEUEABLE'){
                writer.addLine('QueueableContext ' + contextVariable + ' = new GeneratedQueueableContext();');
            }
            else{
                writer.addLine(
                    'Database.BatchableContext ' + contextVariable +
                    ' = new GeneratedBatchableContext(' + (jobFirst ? 'generatedJobId' : 'null') + ');'
                );
            }
 
            declareResults(writer, spec, index);
 
            if(scenario.throwsException){
 
                String flag = 'exceptionThrown' + index;
 
                writer.addLine('Boolean ' + flag + ' = false;');
                writer.openBlock('try{');
                emitCalls(writer, spec, index, batchVariable, contextVariable);
                writer.closeBlock();
                writer.openBlock('catch(Exception generatedException' + index + '){');
                writer.addLine(flag + ' = true;');
                writer.closeBlock();
            }
            else{
                emitCalls(writer, spec, index, batchVariable, contextVariable);
            }
 
            writer.blankLine();
 
            index++;
        }
 
        if(!jobFirst){
            writer.addLine('Test.stopTest();');
            writer.blankLine();
        }
 
        // ---- phase 3: assertions ----
        index = 1;
 
        for(ScenarioInfo scenario : spec.scenarios){
            TestDataBuilder.resetRecordCache();
            writer.addLine('// Assertions : Scenario ' + index);
 
            if(scenario.throwsException){
 
                writer.addLine(
                    'Assert.isTrue(exceptionThrown' + index + ', \'Exception expected\');'
                );
            }
            else if(spec.mode == 'START'){
 
                writer.addLine(
                    'Assert.isNotNull(generatedResult' + index +
                    ', \'start() should return a result\');'
                );
            }
            else{
 
                writer.addLine(
                    'Assert.isNotNull(generatedBatch' + index +
                    ', \'Batch instance should exist\');'
                );
            }
 
            writer.blankLine();
 
            index++;
        }
 
        writer.closeBlock();
 
        return writer.build();
    }
 
    private static Boolean isLocatorStart(TestSpec spec){
 
        return
            spec.startMethod != null &&
            spec.startMethod.returnType != null &&
            spec.startMethod.returnType.toLowerCase().contains('querylocator');
    }
 
    private static String scopeType(TestSpec spec){
 
        if(
            spec.executeMethod != null &&
            spec.executeMethod.parameters != null &&
            spec.executeMethod.parameters.size() >= 2
        ){
            return spec.executeMethod.parameters[1].type;
        }
 
        return 'List<SObject>';
    }
 
    private static String scopeElementType(TestSpec spec){
 
        String typeName = scopeType(spec);
 
        if(typeName.indexOf('<') >= 0 && typeName.lastIndexOf('>') > typeName.indexOf('<')){
 
            return typeName.substring(
                typeName.indexOf('<') + 1,
                typeName.lastIndexOf('>')
            );
        }
 
        return 'SObject';
    }
 
    /*
     * Variables to declare outside the try (a scope inside the try is not visible to the assertions).
     */
    private static void declareResults(
        CodeWriter writer,
        TestSpec spec,
        Integer index
    ){
 
        if(spec.mode == 'START'){
 
            writer.addLine(spec.startMethod.returnType + ' generatedResult' + index + ';');
        }
        else if(spec.mode == 'EXECUTE'){
 
            writer.addLine(
                scopeType(spec) + ' generatedScope' + index +
                ' = new ' + scopeType(spec) + '();'
            );
        }
    }
 
    private static void emitCalls(
        CodeWriter writer,
        TestSpec spec,
        Integer index,
        String batchVariable,
        String contextVariable
    ){
        if(spec.mode == 'QUEUEABLE'){
            writer.addLine(batchVariable + '.execute(' + contextVariable + ');');
            return;
        }
 
        if(spec.mode == 'START'){ 
            writer.addLine(
                'generatedResult' + index + ' = ' + batchVariable +
                '.start(' + contextVariable + ');'
            );
            return;
        }
 
        if(spec.mode == 'FINISH'){ 
            writer.addLine(batchVariable + '.finish(' + contextVariable + ');');
             return;
        }
 
        // EXECUTE: passes the records of start()'s query to execute() as its scope
        String scopeVariable = 'generatedScope' + index;
        String elementType = scopeElementType(spec);
 
        if(isLocatorStart(spec)){
 
            String locatorVariable = 'generatedLocator' + index;
            String iteratorVariable = 'generatedIterator' + index;
 
            writer.addLine(
                'Database.QueryLocator ' + locatorVariable + ' = ' +
                batchVariable + '.start(' + contextVariable + ');'
            );
 
            writer.addLine(
                'Database.QueryLocatorIterator ' + iteratorVariable + ' = ' +
                locatorVariable + '.iterator();'
            );
 
            writer.openBlock(
                'while(' + iteratorVariable + '.hasNext() && ' +
                scopeVariable + '.size() < 200){'
            );
 
            writer.addLine(
                scopeVariable + '.add((' + elementType + ') ' + iteratorVariable + '.next());'
            );
 
            writer.closeBlock();
        }
        else{
 
            String iterableVariable = 'generatedIterable' + index;
 
            writer.addLine(
                spec.startMethod.returnType + ' ' + iterableVariable + ' = ' +
                batchVariable + '.start(' + contextVariable + ');'
            );
 
            writer.openBlock('for(Object generatedItem' + index + ' : ' + iterableVariable + '){');
 
            writer.openBlock('if(' + scopeVariable + '.size() >= 200){');
            writer.addLine('break;');
            writer.closeBlock();
 
            writer.addLine(
                scopeVariable + '.add((' + elementType + ') generatedItem' + index + ');'
            );
 
            writer.closeBlock();
        }
 
        writer.addLine(
            batchVariable + '.execute(' + contextVariable + ', ' + scopeVariable + ');'
        );
    }
 
    public static String buildQueueable(String className, String classBody, List<MethodInfo> methods){

        if(String.isBlank(className) || methods == null){
            return '';
        }

        addDynamicQueries(methods);

        ClassShape shape = analyzeClass(className, classBody);
        ConstructorDef ctor = primaryConstructor(shape);
        MethodInfo executeMethod = findMethod(methods, 'execute');

        String code = buildConstructorTest(className, shape);

        if(executeMethod != null){
            code += buildLifecycleTest(
                className, 'QUEUEABLE', shape, ctor,
                null, executeMethod, null,
                constructorCall(className, simplestConstructor(shape))
            );
        }

        code += '\n';
        code += '\tprivate class GeneratedQueueableContext implements QueueableContext {\n';
        code += '\t\tpublic Id getJobId(){\n';
        code += '\t\t\treturn null;\n';
        code += '\t\t}\n';
        code += '\t}\n';

        return code;
    }

    private static String buildContextMock(){
 
        String code = '';
 
        code += '\n';
        code += '\tprivate class GeneratedBatchableContext implements Database.BatchableContext {\n';
        code += '\t\tprivate Id jobId;\n';
        code += '\n';
        code += '\t\tpublic GeneratedBatchableContext(Id jobId){\n';
        code += '\t\t\tthis.jobId = jobId;\n';
        code += '\t\t}\n';
        code += '\n';
        code += '\t\tpublic Id getJobId(){\n';
        code += '\t\t\treturn jobId;\n';
        code += '\t\t}\n';
        code += '\n';
        code += '\t\tpublic Id getChildJobId(){\n';
        code += '\t\t\treturn null;\n';
        code += '\t\t}\n';
        code += '\t}\n';
 
        return code;
    }
 
    private static MethodInfo findMethod(
        List<MethodInfo> methods,
        String methodName
    ){
 
        if(methods == null){
            return null;
        }
 
        for(MethodInfo methodInfo : methods){
 
            if(
                methodInfo != null &&
                methodInfo.methodName != null &&
                methodInfo.methodName.equalsIgnoreCase(methodName)
            ){
                return methodInfo;
            }
        }
 
        return null;
    }
}