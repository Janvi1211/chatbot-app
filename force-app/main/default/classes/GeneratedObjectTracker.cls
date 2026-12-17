public with sharing class GeneratedObjectTracker {

    private Set<String> generatedVariables =
        new Set<String>();

    private Map<String,Map<String,String>> currentValues =
        new Map<String,Map<String,String>>();

    private Map<String,String> parameterVariables =
        new Map<String,String>();

    public Boolean isGenerated(String variableName){
        return generatedVariables.contains(
            variableName
        );
    }

    public void markGenerated(String variableName){

        generatedVariables.add(
            variableName
        );
    }

    public void registerParameterVariable(
        String parameterName,
        String variableName
    ){

        if(
            String.isBlank(parameterName) ||
            String.isBlank(variableName)
        ){
            return;
        }

        parameterVariables.put(
            parameterName,
            variableName
        );
    }

    public void setCurrentValue(
        String variableName,
        String fieldName,
        String value
    ){

        if(
            !currentValues.containsKey(
                variableName
            )
        ){

            currentValues.put(
                variableName,
                new Map<String,String>()
            );
        }

        currentValues
            .get(variableName)
            .put(
                fieldName,
                value
            );
    }

    public Map<String,String> getCurrentValues(
        String variableName
    ){

        if(
            !currentValues.containsKey(
                variableName
            )
        ){

            currentValues.put(
                variableName,
                new Map<String,String>()
            );
        }

        return currentValues.get(
            variableName
        );
    }

    public void clear(){

        generatedVariables.clear();
        currentValues.clear();
        parameterVariables.clear();
    }
}