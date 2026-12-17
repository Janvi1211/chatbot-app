public with sharing class TypeQualifier {

    private static String outerName;
    private static Map<String, String> displayNames = new Map<String, String>();
    private static Map<String, String> kinds = new Map<String, String>();
    private static Map<String, String> bodies = new Map<String, String>();
    private static Map<String, List<String>> enumConstants = new Map<String, List<String>>();

    public static void configure(String className, String classBody){

        outerName = className;
        displayNames = new Map<String, String>();
        kinds = new Map<String, String>();
        bodies = new Map<String, String>();
        enumConstants = new Map<String, List<String>>();

        if(String.isBlank(classBody)){
            return;
        }

        // comment ma 'class' shabd hoy to false match na thay
        String source = classBody
            .replaceAll('(?s)/\\*.*?\\*/', '')
            .replaceAll('(?m)//.*$', '');

        Matcher m = Pattern.compile(
            '(?is)\\b(class|enum|interface)\\s+([A-Za-z_][A-Za-z0-9_]*)[^{;]*\\{'
        ).matcher(source);

        while(m.find()){

            String name = m.group(2);

            if(name.equalsIgnoreCase(className)){
                continue;
            }

            Integer open = m.end() - 1;
            Integer close = closingBrace(source, open);
            String key = name.toLowerCase();
            String body = source.substring(open + 1, close);

            displayNames.put(key, name);
            kinds.put(key, m.group(1).toLowerCase());
            bodies.put(key, body);

            if(m.group(1).equalsIgnoreCase('enum')){

                List<String> values = new List<String>();

                for(String v : body.split(',')){
                    if(String.isNotBlank(v.trim())){
                        values.add(v.trim());
                    }
                }

                enumConstants.put(key, values);
            }
        }
    }

    private static Integer closingBrace(String s, Integer open){

        Integer depth = 0;

        for(Integer i = open; i < s.length(); i++){

            String ch = s.substring(i, i + 1);

            if(ch == '{'){
                depth++;
            }
            else if(ch == '}'){
                depth--;

                if(depth == 0){
                    return i;
                }
            }
        }

        return s.length();
    }

    private static String shortKey(String type){

        if(String.isBlank(type)){
            return null;
        }

        String t = type.trim();

        if(outerName != null && t.toLowerCase().startsWith(outerName.toLowerCase() + '.')){
            t = t.substring(outerName.length() + 1);
        }

        return t.toLowerCase();
    }

    public static Boolean isInnerType(String type){
        String k = shortKey(type);
        return k != null && kinds.containsKey(k) && kinds.get(k) != 'interface';
    }

    public static Boolean isEnum(String type){
        String k = shortKey(type);
        return k != null && kinds.get(k) == 'enum';
    }

    public static String firstEnumValue(String type){

        String k = shortKey(type);

        if(k == null || !enumConstants.containsKey(k) || enumConstants.get(k).isEmpty()){
            return 'null';
        }

        return type + '.' + enumConstants.get(k)[0];
    }

    // List<AccountWrapper> -> List<Outer.AccountWrapper>
    public static String qualify(String type){

        if(String.isBlank(type) || outerName == null){
            return type;
        }

        String result = type;

        for(String real : displayNames.values()){
            result = result.replaceAll(
                '(?<![A-Za-z0-9_.])' + real + '(?![A-Za-z0-9_])',
                outerName + '.' + real
            );
        }

        return result;
    }

    public static List<ParameterInfo> constructorParams(String type){

        List<ParameterInfo> best = new List<ParameterInfo>();
        String k = shortKey(type);

        if(k == null || !bodies.containsKey(k)){
            return best;
        }

        Matcher m = Pattern.compile(
            '(?is)\\b' + displayNames.get(k) + '\\s*\\(([^)]*)\\)\\s*\\{'
        ).matcher(bodies.get(k));

        while(m.find()){

            List<ParameterInfo> current = parseParams(m.group(1), ',');

            if(current.size() > best.size()){
                best = current;
            }
        }

        return best;
    }

    // public Id accountId;  public Boolean includeDetails;
    public static List<ParameterInfo> publicFields(String type){

        List<ParameterInfo> result = new List<ParameterInfo>();
        String k = shortKey(type);

        if(k == null || !bodies.containsKey(k)){
            return result;
        }

        Matcher m = Pattern.compile(
            '(?is)\\bpublic\\s+([A-Za-z_][A-Za-z0-9_.<>, ]*?)\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*(?:;|=)'
        ).matcher(bodies.get(k));

        while(m.find()){

            ParameterInfo p = new ParameterInfo();
            p.type = m.group(1).trim();
            p.name = m.group(2).trim();
            result.add(p);
        }

        return result;
    }

    private static List<ParameterInfo> parseParams(String text, String separator){

        List<ParameterInfo> result = new List<ParameterInfo>();

        if(String.isBlank(text)){
            return result;
        }

        for(String part : text.split(separator)){

            String t = part.trim();
            Integer space = t.lastIndexOf(' ');

            if(space < 0){
                continue;
            }

            ParameterInfo p = new ParameterInfo();
            p.type = t.substring(0, space).trim();
            p.name = t.substring(space + 1).trim();
            result.add(p);
        }

        return result;
    }
}