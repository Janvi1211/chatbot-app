public with sharing class FieldMetadataResolver {

    public static String getFieldType(
        String objectName,
        String fieldName
    ){
        if(
            String.isBlank(objectName) ||
            String.isBlank(fieldName)
        ){
            return null;
        }

        Schema.SObjectType objType =
            Schema.getGlobalDescribe().get(objectName);

        if(objType == null){
            return null;
        }

        Map<String,Schema.SObjectField> fieldMap =
            objType.getDescribe().fields.getMap();

        if(!fieldMap.containsKey(fieldName)){
            return null;
        }

        return String.valueOf(
            fieldMap.get(fieldName)
                    .getDescribe()
                    .getType()
        );
    }

}