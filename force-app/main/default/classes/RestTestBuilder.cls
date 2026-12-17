// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class RestTestBuilder {

    private static Map<String, String> verbs = new Map<String, String>();
    private static String basePath = '/services/apexrest';

    public static void configure(String classBody){

        verbs = new Map<String, String>();
        basePath = '/services/apexrest';

        if(String.isBlank(classBody)){
            return;
        }

        Matcher rm = Pattern.compile(
            '(?is)@RestResource\\s*\\(\\s*urlMapping\\s*=\\s*\'([^\']+)\''
        ).matcher(classBody);

        if(!rm.find()){
            return;
        }

        String mapping = rm.group(1);

        if(mapping.endsWith('/*')){
            mapping = mapping.substring(0, mapping.length() - 2);
        }

        if(!mapping.startsWith('/')){
            mapping = '/' + mapping;
        }

        basePath = '/services/apexrest' + mapping;

        Matcher mm = Pattern.compile(
            '(?is)@Http(Get|Post|Put|Patch|Delete)\\s+(?:global|public)\\s+static\\s+' +
            '[\\w<>,.\\s\\[\\]]+?\\s+(\\w+)\\s*\\('
        ).matcher(classBody);

        while(mm.find()){
            verbs.put(mm.group(2).toLowerCase(), mm.group(1).toUpperCase());
        }
    }

    public static Boolean isRest(String methodName){
        return String.isNotBlank(methodName) && verbs.containsKey(methodName.toLowerCase());
    }

    public static List<String> contextLines(MethodInfo method, List<String> arguments, Integer index){

        List<String> lines = new List<String>();
        String request = 'restRequest' + index;
        String uri = '\'' + basePath + '/test\'';
        List<String> entries = new List<String>();

        if(method.parameters != null && arguments != null){

            for(Integer i = 0; i < method.parameters.size() && i < arguments.size(); i++){

                ParameterInfo p = method.parameters[i];

                // POST/PUT body ma parameter name = JSON key
                entries.add('\'' + p.name + '\' => ' + arguments[i]);

                // Id parameter URL ma pan (substringAfterLast('/') vala method mate)
                if(p.type == 'Id'){
                    uri = '\'' + basePath + '/\' + ' + arguments[i];
                }
            }
        }

        lines.add('RestRequest ' + request + ' = new RestRequest();');
        lines.add(request + '.requestURI = ' + uri + ';');
        lines.add(request + '.httpMethod = \'' + verbs.get(method.methodName.toLowerCase()) + '\';');

        String body = '\'{}\'';

        if(!entries.isEmpty()){
            body = 'JSON.serialize(new Map<String, Object>{ ' + String.join(entries, ', ') + ' })';
        }

        lines.add(request + '.requestBody = Blob.valueOf(' + body + ');');

        // RestContext.request.params.get('x') vala query parameters
        if(String.isNotBlank(method.methodBody)){

            Matcher pm = Pattern.compile(
                '(?is)params\\s*\\.\\s*get\\s*\\(\\s*\'([^\']+)\''
            ).matcher(method.methodBody);

            Set<String> seen = new Set<String>();

            while(pm.find()){
                if(seen.add(pm.group(1))){
                    lines.add(request + '.params.put(\'' + pm.group(1) + '\', \'Test Value\');');
                }
            }
        }

        lines.add('RestContext.request = ' + request + ';');
        lines.add('RestContext.response = new RestResponse();');

        return lines;
    }
}