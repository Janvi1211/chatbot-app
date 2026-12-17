public with sharing class UsedFieldBuilder {

    public static void populate(
        ObjectBuildInfo buildInfo,
        MethodInfo methodInfo
    ){

        if(
            buildInfo == null ||
            methodInfo == null
        ){
            return;
        }

        if(
            methodInfo.fieldUsages == null ||
            methodInfo.fieldUsages.isEmpty()
        ){
            return;
        }

        for(
            FieldUsageInfo usage :
            methodInfo.fieldUsages
        ){

            if(usage == null){
                continue;
            }

            if(
                usage.objectName !=
                buildInfo.objectName
            ){
                continue;
            }

            if(
                usage.fields == null ||
                usage.fields.isEmpty()
            ){
                continue;
            }

            for(
                String fieldApi :
                usage.fields
            ){

                addField(
                    buildInfo,
                    fieldApi
                );
            }
        }
    }


    private static void addField(
        ObjectBuildInfo buildInfo,
        String fieldApi
    ){

        if(String.isBlank(fieldApi)){
            return;
        }

        /*
         * Already generated
         */
        for(
            AssignmentInfo assignment :
            buildInfo.assignments
        ){

            if(
                assignment.fieldApiName ==
                fieldApi
            ){
                return;
            }
        }

        Schema.SObjectType sObjectType =
            Schema.getGlobalDescribe().get(
                buildInfo.objectName
            );

        if(sObjectType == null){
            return;
        }

        Schema.SObjectField field =
            sObjectType
                .getDescribe()
                .fields
                .getMap()
                .get(fieldApi);

        if(field == null){
            return;
        }

        Schema.DescribeFieldResult fieldDescribe =
            field.getDescribe();

        /*
         * IMPORTANT
         *
         * Do not generate read-only fields.
         *
         * Example:
         * User.Name
         * User.UserPreferencesHideLegacyRetirementModal
         * etc.
         */
        if(!fieldDescribe.isCreateable()){
            return;
        }

        /*
         * Formula / calculated fields
         */
        if(fieldDescribe.isCalculated()){
            return;
        }

        /*
         * Auto Number
         */
        if(fieldDescribe.isAutoNumber()){
            return;
        }

        /*
         * Id cannot be assigned
         */
        if(fieldApi == 'Id'){
            return;
        }

        AssignmentInfo assignment =
            new AssignmentInfo();

        assignment.fieldApiName =
            fieldApi;

        assignment.fieldType =
            fieldDescribe.getType();

        assignment.apexValue =
            DefaultValueProvider.getValue(
                assignment.fieldType
            );

        /*
         * Lookup
         */
        if(
            fieldDescribe.getType() ==
            Schema.DisplayType.Reference
        ){

            assignment.isLookup = true;

            assignment.generateLookup =
                !fieldDescribe.isNillable();

            for(
                Schema.SObjectType ref :
                fieldDescribe.getReferenceTo()
            ){

                assignment.referenceObjects.add(
                    ref.getDescribe().getName()
                );
            }
        }

        buildInfo.assignments.add(
            assignment
        );
    }
}