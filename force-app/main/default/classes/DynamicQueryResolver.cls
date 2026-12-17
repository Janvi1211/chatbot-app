// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class DynamicQueryResolver {

    private class Ctx {
        public Map<String, String> values = new Map<String, String>();     // lower name -> value (null = null)
        public Map<String, String> constants = new Map<String, String>();  // static final constants
        public Map<String, MethodInfo> methods = new Map<String, MethodInfo>();
        public String body;
        public Integer depth = 0;
    }

    private static final Pattern EXEC = Pattern.compile(
        '(?is)Database\\s*\\.\\s*(?:query|queryWithBinds|getQueryLocator|countQuery)\\s*\\('
    );

    public static String evaluate(
        MethodInfo method,
        String expression,
        Map<String, String> scenarioValues,
        List<MethodInfo> allMethods,
        String classBody
    ){
        if(method == null || String.isBlank(method.methodBody) || String.isBlank(expression)){
            return null;
        }

        try{
            Ctx ctx = buildCtx(method.methodBody, scenarioValues, allMethods, classBody);
            return evalExpr(expression, ctx, ctx.body.length());
        }
        catch(Exception e){
            return null;
        }
    }
    // PUBLIC API
    /*
     * scenarioValues: je parameter values test ma pass thavani (TestDataBuilder j values aape).
     * allMethods    : same class na methods (helper method inline karva mate)
     * classBody     : static final constants (DEFAULT_LIMIT vagere) mate, null chalse
     */
    public static List<QueryInfo> resolve(
        MethodInfo method,
        Map<String, String> scenarioValues,
        List<MethodInfo> allMethods,
        String classBody
    ){
        List<QueryInfo> result = new List<QueryInfo>();

        if(method == null || String.isBlank(method.methodBody)){
            return result;
        }

        Ctx ctx = buildCtx(method.methodBody, scenarioValues, allMethods, classBody);

        Matcher m = EXEC.matcher(ctx.body);

        while(m.find()){

            String args = readBalanced(ctx.body, m.end() - 1);
            List<String> argList = split(args, ',');

            if(argList.isEmpty()){
                continue;
            }

            String soql;

            try{
                soql = evalExpr(argList[0], ctx, m.start());
                soql = inlineBinds(soql, ctx, m.start());
            }
            catch(Exception e){
                System.debug(LoggingLevel.WARN, 'DynamicQueryResolver: ' + e.getMessage());
                continue;
            }

            if(String.isBlank(soql) || !soql.trim().toLowerCase().startsWith('select')){
                continue;
            }

            try{
                QueryInfo info = SOQLParser.parse(soql);
                info.soql = soql;
                info.isDynamic = true;
                result.add(info);
            }
            catch(Exception e){
                System.debug(LoggingLevel.WARN, 'SOQLParser failed: ' + soql);
            }
        }

        return result;
    }

    private static Ctx buildCtx(
        String body,
        Map<String, String> scenarioValues,
        List<MethodInfo> allMethods,
        String classBody
    ){
        Ctx ctx = new Ctx();
        ctx.body = clean(body);

        if(allMethods != null){
            for(MethodInfo mi : allMethods){
                if(mi != null && String.isNotBlank(mi.methodName)){
                    ctx.methods.put(mi.methodName.toLowerCase(), mi);
                }
            }
        }

        if(scenarioValues != null){
            for(String key : scenarioValues.keySet()){
                ctx.values.put(key.toLowerCase(), unquote(scenarioValues.get(key)));
            }
        }

        if(String.isNotBlank(classBody)){

            Matcher cm = Pattern.compile(
                '(?i)static\\s+final\\s+[\\w<>, ]+?\\s+(\\w+)\\s*=\\s*' +
                '(?:\'((?:[^\'\\\\]|\\\\.)*)\'|(-?\\d+(?:\\.\\d+)?|true|false))\\s*;'
            ).matcher(classBody);

            while(cm.find()){
                String val = cm.group(2) != null ? cm.group(2) : cm.group(3);
                ctx.constants.put(cm.group(1).toLowerCase(), val);
            }
        }

        return ctx;
    }

    // EXPRESSION EVALUATOR
    private static String evalExpr(String expr, Ctx ctx, Integer pos){

        String e = squash(expr);

        if(String.isBlank(e)){
            return '';
        }

        while(wrapped(e)){
            e = e.substring(1, e.length() - 1);
        }

        // ternary: cond ? a : b
        for(Integer q : topPositions(e, '?')){

            String nextCh = q + 1 < e.length() ? e.substring(q + 1, q + 2) : '';
            String prevCh = q > 0 ? e.substring(q - 1, q) : '';

            if(nextCh == '.' || nextCh == '?' || prevCh == '?'){
                continue;
            }

            String rest = e.substring(q + 1);
            List<Integer> colons = topPositions(rest, ':');

            if(colons.isEmpty()){
                break;
            }

            String condPart = e.substring(0, q);
            String truePart = rest.substring(0, colons[0]);
            String falsePart = rest.substring(colons[0] + 1);

            return evalBool(condPart, ctx, pos)
                ? evalExpr(truePart, ctx, pos)
                : evalExpr(falsePart, ctx, pos);
        }

        // concatenation
        List<String> terms = split(e, '+');

        if(terms.size() > 1){

            String joined = '';

            for(String term : terms){
                String part = evalExpr(term, ctx, pos);
                joined += (part == null ? '' : part);
            }

            return joined;
        }

        // literals
        if(e.startsWith('\'') && e.endsWith('\'') && e.length() >= 2){
            return e.substring(1, e.length() - 1).replace('\\\'', '\'').replace('\\\\', '\\');
        }

        if(e.equalsIgnoreCase('null')){
            return null;
        }

        if(e.equalsIgnoreCase('true') || e.equalsIgnoreCase('false') || isNum(e)){
            return e;
        }

        // String.escapeSingleQuotes(x) / String.valueOf(x) / x.trim()
        Matcher wm = Pattern.compile(
            '(?i)^string\\.(?:escapesinglequotes|valueof)\\((.*)\\)$'
        ).matcher(e);

        if(wm.matches()){
            return evalExpr(wm.group(1), ctx, pos);
        }

        Matcher tm = Pattern.compile('(?i)^(.+)\\.(?:trim|toLowerCase|toUpperCase)\\(\\)$').matcher(e);

        if(tm.matches()){
            return evalExpr(tm.group(1), ctx, pos);
        }

        // helper method inline: buildOpportunityQuery(a, b, c)
        Matcher mc = Pattern.compile('^([A-Za-z_]\\w*)\\((.*)\\)$').matcher(e);

        if(mc.matches() && ctx.methods.containsKey(mc.group(1).toLowerCase()) && ctx.depth < 5){
            return inlineMethod(mc.group(1), mc.group(2), ctx, pos);
        }

        // identifier (this.x also)
        String name = e.startsWith('this.') ? e.substring(5) : e;

        if(Pattern.matches('[A-Za-z_]\\w*', name)){

            String lower = name.toLowerCase();

            if(ctx.values.containsKey(lower)){
                return ctx.values.get(lower);
            }

            if(ctx.constants.containsKey(lower)){
                return ctx.constants.get(lower);
            }

            return assemble(name, ctx, pos);
        }

        return '';
    }

    /*
     * Local variable: badha  `name = expr;` ane `name += expr;` statement (pos pehla na),
     * jeni enclosing if/else condition scenario values thi true hoy te j apply thay.
     */
    private static String assemble(String name, Ctx ctx, Integer pos){

        String result = null;

        Matcher m = Pattern.compile('(?i)(?:^|[^\\w.])' + name + '\\s*(\\+?=)(?!=)').matcher(ctx.body);

        while(m.find()){

            if(m.start() >= pos){
                break;
            }

            Integer exprStart = m.end();
            Integer exprEnd = endOfStatement(ctx.body, exprStart);

            if(!guardsPass(ctx, m.start())){
                continue;
            }

            String expr = ctx.body.substring(exprStart, exprEnd);
            String value = evalExpr(expr, ctx, m.start());

            if(m.group(1) == '+='){
                result = (result == null ? '' : result) + (value == null ? '' : value);
            }
            else{
                result = value;
            }
        }

        return result;
    }

    private static String inlineMethod(String methodName, String argText, Ctx ctx, Integer pos){

        MethodInfo callee = ctx.methods.get(methodName.toLowerCase());

        if(callee == null || String.isBlank(callee.methodBody)){
            return null;
        }

        List<String> argExprs = String.isBlank(argText) ? new List<String>() : split(argText, ',');

        Ctx sub = new Ctx();
        sub.depth = ctx.depth + 1;
        sub.methods = ctx.methods;
        sub.constants = ctx.constants;
        sub.body = clean(callee.methodBody);

        if(callee.parameters != null){
            for(Integer i = 0; i < callee.parameters.size(); i++){
                String argValue = i < argExprs.size() ? evalExpr(argExprs[i], ctx, pos) : null;
                sub.values.put(callee.parameters[i].name.toLowerCase(), argValue);
            }
        }

        Matcher rm = Pattern.compile('(?is)\\breturn\\s+(.*?)\\s*;').matcher(sub.body);
        String lastReturn = null;

        while(rm.find()){
            lastReturn = rm.group(1);
        }

        return lastReturn == null ? null : evalExpr(lastReturn, sub, sub.body.length());
    }

    // BOOLEAN EVALUATOR (guards ane ternary condition)
    private static Boolean evalBool(String cond, Ctx ctx, Integer pos){

        String c = squash(cond);

        if(String.isBlank(c)){
            return true;
        }

        while(wrapped(c)){
            c = c.substring(1, c.length() - 1);
        }

        List<String> ors = split(c, '||');

        if(ors.size() > 1){
            for(String part : ors){
                if(evalBool(part, ctx, pos)){
                    return true;
                }
            }
            return false;
        }

        List<String> ands = split(c, '&&');

        if(ands.size() > 1){
            for(String part : ands){
                if(!evalBool(part, ctx, pos)){
                    return false;
                }
            }
            return true;
        }

        if(c.startsWith('!') && !c.startsWith('!=')){
            return !evalBool(c.substring(1), ctx, pos);
        }

        Matcher bm = Pattern.compile(
            '(?i)^string\\.(isblank|isnotblank|isempty|isnotempty)\\((.*)\\)$'
        ).matcher(c);

        if(bm.matches()){

            String v = evalExpr(bm.group(2), ctx, pos);
            Boolean blank = (v == null || v.trim() == '');
            String fn = bm.group(1).toLowerCase();

            return (fn == 'isblank' || fn == 'isempty') ? blank : !blank;
        }

        Matcher cm = Pattern.compile('^(.+?)(==|!=|>=|<=|>|<)(.+)$').matcher(c);

        if(cm.matches()){
            return compareVals(
                evalExpr(cm.group(1), ctx, pos),
                cm.group(2),
                evalExpr(cm.group(3), ctx, pos)
            );
        }

        if(Pattern.matches('(?i)[A-Za-z_][\\w.]*|true|false', c)){
            String v = evalExpr(c, ctx, pos);
            return v != null && v.equalsIgnoreCase('true');
        }

        return true; // samjay nahi tevi condition: branch include
    }

    private static Boolean compareVals(String l, String op, String r){

        Boolean bothNum = l != null && r != null && isNum(l) && isNum(r);

        if(op == '==' || op == '!='){

            Boolean same;

            if(l == null || r == null){
                same = (l == null && r == null);
            }
            else if(bothNum){
                same = Decimal.valueOf(l) == Decimal.valueOf(r);
            }
            else{
                same = l.equalsIgnoreCase(r);
            }

            return op == '==' ? same : !same;
        }

        if(!bothNum){
            return false;
        }

        Decimal a = Decimal.valueOf(l);
        Decimal b = Decimal.valueOf(r);

        if(op == '>'){ return a > b; }
        if(op == '>='){ return a >= b; }
        if(op == '<'){ return a < b; }
        return a <= b;
    }

    /*
     * pos par enclosing badha if / else if / else frames ni conditions true che ke nahi.
     * Braces vala ane brace vagar na (if(x) q += '...';) banne handle.
     */
    private static Boolean guardsPass(Ctx ctx, Integer pos){

        String b = ctx.body;
        List<String> frameConds = new List<String>();
        List<Integer> frameDepths = new List<Integer>();
        List<String> direct = new List<String>();
        Map<Integer, String> covered = new Map<Integer, String>();

        String pending = null;
        Boolean afterElse = false;
        Boolean inQ = false;
        Integer depth = 0;
        Integer i = 0;

        while(i < pos && i < b.length()){

            String ch = b.substring(i, i + 1);

            if(inQ){
                if(ch == '\\'){ i++; }
                else if(ch == '\''){ inQ = false; }
                i++;
                continue;
            }

            if(ch == '\''){ inQ = true; i++; continue; }

            if(ch == '{'){
                depth++;
                if(pending != null){
                    frameConds.add(pending);
                    frameDepths.add(depth);
                    pending = null;
                }
                i++;
                continue;
            }

            if(ch == '}'){
                if(!frameDepths.isEmpty() && frameDepths[frameDepths.size() - 1] == depth){
                    frameDepths.remove(frameDepths.size() - 1);
                    frameConds.remove(frameConds.size() - 1);
                }
                depth--;
                i++;
                continue;
            }

            if(Pattern.matches('[A-Za-z_]', ch) && (i == 0 || !Pattern.matches('[A-Za-z0-9_]', b.substring(i - 1, i)))){

                Integer wordEnd = i;

                while(wordEnd < b.length() && Pattern.matches('[A-Za-z0-9_]', b.substring(wordEnd, wordEnd + 1))){
                    wordEnd++;
                }

                String word = b.substring(i, wordEnd).toLowerCase();

                if(word == 'else'){

                    afterElse = true;
                    Integer afterElseIdx = skipWs(b, wordEnd);

                    if(afterElseIdx < b.length() && b.substring(afterElseIdx, afterElseIdx + 1) == '{'){
                        pending = '!(' + nz(covered.get(depth)) + ')';
                        afterElse = false;
                    }

                    i = wordEnd;
                    continue;
                }

                if(word == 'if'){

                    Integer open = skipWs(b, wordEnd);

                    if(open < b.length() && b.substring(open, open + 1) == '('){

                        String cond = readBalanced(b, open);
                        Integer after = skipWs(b, open + cond.length() + 2);
                        String frame;

                        if(afterElse){
                            String prev = nz(covered.get(depth));
                            frame = '!(' + prev + ')&&(' + cond + ')';
                            covered.put(depth, '(' + prev + ')||(' + cond + ')');
                        }
                        else{
                            frame = cond;
                            covered.put(depth, cond);
                        }

                        afterElse = false;

                        if(after < b.length() && b.substring(after, after + 1) == '{'){
                            pending = frame;
                        }
                        else if(pos > after && pos <= endOfStatement(b, after)){
                            direct.add(frame);
                        }

                        i = after;
                        continue;
                    }
                }

                i = wordEnd;
                continue;
            }

            i++;
        }

        for(String frameCond : frameConds){
            if(!evalBool(frameCond, ctx, pos)){ return false; }
        }

        for(String directCond : direct){
            if(!evalBool(directCond, ctx, pos)){ return false; }
        }

        return true;
    }

    // :bind -> inline literal (SOQLParser ne literal WHERE male)
    private static String inlineBinds(String soql, Ctx ctx, Integer pos){

        if(soql == null){
            return null;
        }

        Matcher bm = Pattern.compile(':([A-Za-z_][A-Za-z0-9_]*)').matcher(soql);
        String result = '';
        Integer last = 0;

        while(bm.find()){

            String before = soql.substring(0, bm.start()).trim().toLowerCase();
            String value = evalExpr(bm.group(1), ctx, pos);
            String literal = toSoqlLiteral(value);

            if(before.endsWith(' in') || before == 'in'){
                literal = '(' + literal + ')';
            }

            result += soql.substring(last, bm.start()) + literal;
            last = bm.end();
        }

        return result + soql.substring(last);
    }

    private static String toSoqlLiteral(String v){

        if(v == null){
            return 'null';
        }

        if(isNum(v) || v.equalsIgnoreCase('true') || v.equalsIgnoreCase('false')){
            return v;
        }

        if(Pattern.matches('\\d{4}-\\d{2}-\\d{2}(T[0-9:.]+(Z|[+-][0-9:]+)?)?', v)){
            return v;
        }

        return '\'' + String.escapeSingleQuotes(v) + '\'';
    }

    // STRING HELPERS (quote + bracket aware)
    private static List<Integer> topPositions(String s, String sep){

        List<Integer> result = new List<Integer>();
        Integer depth = 0;
        Boolean inQ = false;

        for(Integer i = 0; i < s.length(); i++){

            String ch = s.substring(i, i + 1);

            if(inQ){
                if(ch == '\\'){ i++; }
                else if(ch == '\''){ inQ = false; }
                continue;
            }

            if(ch == '\''){ inQ = true; continue; }

            if(ch == '(' || ch == '[' || ch == '{'){ depth++; }
            else if(ch == ')' || ch == ']' || ch == '}'){ depth--; }
            else if(
                depth == 0 &&
                i + sep.length() <= s.length() &&
                s.substring(i, i + sep.length()) == sep
            ){
                result.add(i);
                i += sep.length() - 1;
            }
        }

        return result;
    }

    private static List<String> split(String s, String sep){

        List<String> parts = new List<String>();

        if(s == null){
            return parts;
        }

        Integer start = 0;

        for(Integer p : topPositions(s, sep)){
            parts.add(s.substring(start, p));
            start = p + sep.length();
        }

        parts.add(s.substring(start));

        return parts;
    }

    private static String readBalanced(String s, Integer openIdx){

        Integer depth = 0;
        Boolean inQ = false;

        for(Integer i = openIdx; i < s.length(); i++){

            String ch = s.substring(i, i + 1);

            if(inQ){
                if(ch == '\\'){ i++; }
                else if(ch == '\''){ inQ = false; }
                continue;
            }

            if(ch == '\''){ inQ = true; continue; }

            if(ch == '('){ depth++; }
            else if(ch == ')'){
                depth--;
                if(depth == 0){
                    return s.substring(openIdx + 1, i);
                }
            }
        }

        return s.substring(openIdx + 1);
    }

    private static Boolean wrapped(String s){

        if(s == null || s.length() < 2 || !s.startsWith('(') || !s.endsWith(')')){
            return false;
        }

        return readBalanced(s, 0).length() == s.length() - 2;
    }

    private static Integer endOfStatement(String s, Integer froms){

        Integer depth = 0;
        Boolean inQ = false;

        for(Integer i = froms; i < s.length(); i++){

            String ch = s.substring(i, i + 1);

            if(inQ){
                if(ch == '\\'){ i++; }
                else if(ch == '\''){ inQ = false; }
                continue;
            }

            if(ch == '\''){ inQ = true; continue; }

            if(ch == '(' || ch == '[' || ch == '{'){ depth++; }
            else if(ch == ')' || ch == ']' || ch == '}'){ depth--; }
            else if(ch == ';' && depth <= 0){ return i; }
        }

        return s.length();
    }

    private static Integer skipWs(String s, Integer froms){

        Integer i = froms;

        while(i < s.length() && s.substring(i, i + 1).isWhitespace()){
            i++;
        }

        return i;
    }

    // whitespace (quote ni bahar) kadhi nakhe
    private static String squash(String s){

        if(s == null){
            return null;
        }

        String result = '';
        Boolean inQ = false;

        for(Integer i = 0; i < s.length(); i++){

            String ch = s.substring(i, i + 1);

            if(inQ){
                result += ch;
                if(ch == '\\' && i + 1 < s.length()){ i++; result += s.substring(i, i + 1); }
                else if(ch == '\''){ inQ = false; }
                continue;
            }

            if(ch == '\''){ inQ = true; result += ch; continue; }
            if(ch.isWhitespace()){ continue; }

            result += ch;
        }

        return result;
    }

    // comments kadhine "Database . query" jevu compact kare
    private static String clean(String body){

        String result = '';
        Boolean inQ = false;
        Integer i = 0;

        while(body != null && i < body.length()){

            String ch = body.substring(i, i + 1);
            String two = i + 1 < body.length() ? body.substring(i, i + 2) : '';

            if(inQ){
                result += ch;
                if(ch == '\\' && i + 1 < body.length()){ i++; result += body.substring(i, i + 1); }
                else if(ch == '\''){ inQ = false; }
                i++;
                continue;
            }

            if(ch == '\''){ inQ = true; result += ch; i++; continue; }

            if(two == '//'){
                while(i < body.length() && body.substring(i, i + 1) != '\n'){ i++; }
                continue;
            }

            if(two == '/*'){
                Integer endIdx = body.indexOf('*/', i + 2);
                i = endIdx < 0 ? body.length() : endIdx + 2;
                continue;
            }

            result += ch;
            i++;
        }

        return DynamicSOQLAnalyzer.compactDots(result);
    }

    private static String unquote(String v){

        if(v == null || v == 'null'){
            return null;
        }

        if(v.length() >= 2 && v.startsWith('\'') && v.endsWith('\'')){
            return v.substring(1, v.length() - 1);
        }

        return v;
    }

    private static Boolean isNum(String s){
        return s != null && Pattern.matches('-?\\d+(\\.\\d+)?', s);
    }

    private static String nz(String s){
        return s == null ? 'true' : s;
    }
}