public with sharing class ApexKeywordProvider {

    private static final Set<String> KEYWORDS =
        new Set<String>{
        'void',
        'public',
        'private',
        'protected',
        'global',

        'class',
        'interface',
        'enum',
        'trigger',

        'static',
        'virtual',
        'override',
        'abstract',
        'final',
        'webservice',
        'testmethod',

        'extends',
        'implements',

        'if',
        'else',
        'switch',
        'when',

        'for',
        'while',
        'do',

        'try',
        'catch',
        'finally',

        'throw',
        'return',

        'new',

        'insert',
        'update',
        'delete',
        'undelete',
        'upsert',
        'merge',

        'database',

        'this',
        'super',

        'null',
        'true',
        'false',

        'instanceof'
    };
    public static Boolean isKeyword(String word){
        if(String.isBlank(word)){
            return false;
        }
        return KEYWORDS.contains(normalize(word));
    }

    private static String normalize(String value){
        if(String.isBlank(value)){
            return '';
        }
        return value.trim().toLowerCase();
    }
}