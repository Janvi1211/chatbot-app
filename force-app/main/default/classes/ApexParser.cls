public with sharing class ApexParser {
    public static List<MethodInfo> parseMethods(String classBody) {
        System.debug('ApexParser parseMethods');
        List<MethodInfo> methods = MethodAnalyzer.analyze(classBody);
        return methods;
    }
}