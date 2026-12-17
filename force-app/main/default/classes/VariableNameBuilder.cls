public with sharing class VariableNameBuilder {

    public static String getVariableName(String objectName){

        if(String.isBlank(objectName)){
            return 'obj';
        }

        String name = objectName;

        if(name.endsWith('__c')){
            name = name.substring(0, name.length() - 3);
        }

        List<String> words = name.split('_');

        if(words.isEmpty()){
            return 'obj';
        }

        String variable = words[0].toLowerCase();

        for(Integer i = 1; i < words.size(); i++){

            if(words[i].length() > 0){

                variable +=
                    words[i].substring(0,1).toUpperCase() +
                    words[i].substring(1);

            }

        }

        return variable;

    }

}