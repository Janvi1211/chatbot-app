// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class LookupBuilder {

    public static void populateLookups(
        ObjectBuildInfo buildInfo,
        MethodInfo methodInfo
    ){

        if(
            buildInfo == null ||
            String.isBlank(buildInfo.objectName) ||
            buildInfo.assignments == null
        ){
            return;
        }

        for(
            AssignmentInfo assignment :
            buildInfo.assignments
        ){

            if(assignment == null){
                continue;
            }

            /*
             * ----------------------------------------------------
             * Resolve lookup metadata from Schema
             * ----------------------------------------------------
             *
             * Do not rely only on AssignmentInfo.referenceObjects.
             * This makes lookup generation robust even when an
             * AssignmentInfo was created by UsedFieldBuilder.
             */
            Schema.DescribeFieldResult fieldDescribe =
                getFieldDescribe(
                    buildInfo.objectName,
                    assignment.fieldApiName
                );

            if(fieldDescribe == null){
                continue;
            }

            /*
             * Only Reference fields
             */
            if(
                fieldDescribe.getType() !=
                Schema.DisplayType.Reference
            ){
                continue;
            }

            assignment.isLookup = true;

            /*
             * ----------------------------------------------------
             * Populate reference objects from Schema
             * ----------------------------------------------------
             */
            assignment.referenceObjects =
                getReferenceObjects(
                    fieldDescribe
                );

            if(
                assignment.referenceObjects == null ||
                assignment.referenceObjects.isEmpty()
            ){
                continue;
            }

            /*
             * ----------------------------------------------------
             * Only generate parent records for required
             * reference fields.
             *
             * Optional lookups can remain null.
             * ----------------------------------------------------
             */

            if(!fieldDescribe.isCreateable()){

                assignment.generateLookup = false;

                continue;
            }

            assignment.generateLookup = true;

            /*
             * ----------------------------------------------------
             * Resolve the best reference object
             * ----------------------------------------------------
             */
            String parentObject =
                getBestReferenceObject(
                    assignment
                );

            if(String.isBlank(parentObject)){
                continue;
            }

            /*
             * ----------------------------------------------------
             * Existing Salesforce setup objects
             * ----------------------------------------------------
             *
             * These should already exist in the org.
             *
             * Example:
             *
             * User.ProfileId -> Profile
             *
             * We do NOT create Profile.
             */
            if(
                isExistingSetupObject(
                    parentObject
                )
            ){

                assignment.lookupObject = null;

                assignment.lookupObjectName =
                    parentObject;

                assignment.useExistingRecord = true;

                continue;
            }

            /*
             * ----------------------------------------------------
             * User
             * ----------------------------------------------------
             *
             * User is handled separately by the test-data
             * generator.
             *
             * Prevent:
             *
             * SomeObject -> User -> User -> User
             */
            if(parentObject == 'User'){

                assignment.lookupObject = null;

                assignment.lookupObjectName =
                    parentObject;

                assignment.useExistingRecord = false;

                continue;
            }

            /*
             * ----------------------------------------------------
             * Self lookup
             * ----------------------------------------------------
             */
            if(
                parentObject ==
                buildInfo.objectName
            ){

                assignment.lookupObject = null;

                continue;
            }

            /*
             * ----------------------------------------------------
             * Normal lookup
             * ----------------------------------------------------
             *
             * Examples:
             *
             * GroupMember.GroupId
             *      -> Group
             *
             * PermissionSetAssignment.PermissionSetId
             *      -> PermissionSet
             *
             * CustomObject.Account__c
             *      -> Account
             */
            assignment.lookupObject =
                ObjectBuildInfoBuilder.build(
                    parentObject,
                    methodInfo
                );

            assignment.lookupObjectName =
                parentObject;

            assignment.useExistingRecord =
                false;
        }
    }


    /*
     * ============================================================
     * FIELD DESCRIBE
     * ============================================================
     */
    private static Schema.DescribeFieldResult getFieldDescribe(
        String objectName,
        String fieldApiName
    ){

        if(
            String.isBlank(objectName) ||
            String.isBlank(fieldApiName)
        ){
            return null;
        }

        Map<String, Schema.SObjectType> globalMap =
            Schema.getGlobalDescribe();

        if(!globalMap.containsKey(objectName)){
            return null;
        }

        Map<String, Schema.SObjectField> fieldMap =
            globalMap
                .get(objectName)
                .getDescribe()
                .fields
                .getMap();

        if(!fieldMap.containsKey(fieldApiName)){
            return null;
        }

        return fieldMap
            .get(fieldApiName)
            .getDescribe();
    }


    /*
     * ============================================================
     * REFERENCE OBJECTS
     * ============================================================
     */
    private static List<String> getReferenceObjects(
        Schema.DescribeFieldResult fieldDescribe
    ){

        List<String> referenceObjects =
            new List<String>();

        if(fieldDescribe == null){
            return referenceObjects;
        }

        if(
            fieldDescribe.getType() !=
            Schema.DisplayType.Reference
        ){
            return referenceObjects;
        }

        for(
            Schema.SObjectType referenceType :
            fieldDescribe.getReferenceTo()
        ){

            if(referenceType == null){
                continue;
            }

            Schema.DescribeSObjectResult referenceDescribe =
                referenceType.getDescribe();

            if(referenceDescribe == null){
                continue;
            }

            String referenceObjectName =
                referenceDescribe.getName();

            if(String.isBlank(referenceObjectName)){
                continue;
            }

            if(
                !referenceObjects.contains(
                    referenceObjectName
                )
            ){
                referenceObjects.add(
                    referenceObjectName
                );
            }
        }

        return referenceObjects;
    }


    /*
     * ============================================================
     * EXISTING SETUP OBJECTS
     * ============================================================
     *
     * Only objects which should be queried instead of generated
     * are placed here.
     *
     * IMPORTANT:
     *
     * Group         -> NOT here
     * PermissionSet -> NOT here
     *
     * Both can be generated as test data.
     */
    private static Boolean isExistingSetupObject(
        String objectName
    ){

        if(String.isBlank(objectName)){
            return false;
        }

        return
            objectName == 'Profile' ||
            objectName == 'UserRole';
    }


    /*
     * ============================================================
     * BEST REFERENCE OBJECT
     * ============================================================
     */
    private static String getBestReferenceObject(
        AssignmentInfo assignment
    ){

        if(
            assignment == null ||
            assignment.referenceObjects == null ||
            assignment.referenceObjects.isEmpty()
        ){
            return null;
        }

        /*
         * --------------------------------------------------------
         * If only one reference target exists, always use it.
         *
         * This is the most important case for:
         *
         * GroupId       -> Group
         * PermissionSetId -> PermissionSet
         * --------------------------------------------------------
         */
        if(
            assignment.referenceObjects.size() == 1
        ){
            return assignment.referenceObjects[0];
        }

        /*
         * --------------------------------------------------------
         * Prefer custom objects
         * --------------------------------------------------------
         */
        for(
            String objectName :
            assignment.referenceObjects
        ){

            if(
                objectName != null &&
                objectName.endsWith('__c')
            ){
                return objectName;
            }
        }

        /*
         * --------------------------------------------------------
         * Standard object preference
         * --------------------------------------------------------
         */
        List<String> preferredObjects =
            new List<String>{
                'Account',
                'Contact',
                'Opportunity',
                'Case'
            };

        for(
            String preferredObject :
            preferredObjects
        ){

            for(
                String referenceObject :
                assignment.referenceObjects
            ){

                if(
                    referenceObject ==
                    preferredObject
                ){
                    return referenceObject;
                }
            }
        }

        /*
         * --------------------------------------------------------
         * Default
         * --------------------------------------------------------
         */
        return assignment.referenceObjects[0];
    }
}