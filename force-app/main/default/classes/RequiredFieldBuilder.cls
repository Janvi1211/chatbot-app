// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class RequiredFieldBuilder {

    public static List<AssignmentInfo> getAssignments(
        String objectName
    ){
        system.debug('objectName-->' + objectName );
        List<AssignmentInfo> assignments = new List<AssignmentInfo>();

        if(String.isBlank(objectName)){
            return assignments;
        }

        Map<String, Schema.SObjectType> globalMap = Schema.getGlobalDescribe();

        if(!globalMap.containsKey(objectName)){
            return assignments;
        }

        Schema.DescribeSObjectResult objDescribe = globalMap.get(objectName).getDescribe();

        Map<String, Schema.SObjectField> fieldMap = objDescribe.fields.getMap();

        for(String fieldName : fieldMap.keySet()){

            Schema.DescribeFieldResult field = fieldMap.get(fieldName).getDescribe();

            /* READ ONLY */
            if(!field.isCreateable()){ continue; }
            /* CALCULATED / FORMULA */
            if(field.isCalculated()){ continue; }
            /* AUTO NUMBER */
            if(field.isAutoNumber()){ continue; }
            /* ID */
            if(field.getName() == 'Id') {continue; }
            /* SYSTEM CONTROLLED FIELDS */
            if(field.getName() == 'OwnerId' || field.getName() == 'RecordTypeId' || field.getName() == 'CurrencyIsoCode'){
                continue;
            }
            /* NAME FIELD Some objects require Name even though describe may treat it differently. */
            if(field.isNameField()){
                AssignmentInfo nameInfo = createAssignment(field);
                if(nameInfo != null){
                    assignments.add(nameInfo);
                }
                continue;
            }

            /* ONLY REQUIRED FIELDS */            
            /* Skip optional fields with Salesforce defaults. */
            if (field.isDefaultedOnCreate()){ continue; }
            /* Only required fields from this point onward. */
            if (field.isNillable()){ continue; }

            AssignmentInfo info = createAssignment(field);
            if (info != null) {
                assignments.add(info);
            }

            system.debug('field-->' + field.getName());
            system.debug('assignments-->'+ assignments);
            system.debug('--------------------------------------');

        }
        return assignments;
    }


    /* CREATE ASSIGNMENT */
    private static AssignmentInfo createAssignment(Schema.DescribeFieldResult field){

        if(field == null){
            return null;
        }

        AssignmentInfo info = new AssignmentInfo();
        info.fieldApiName = field.getName();
        info.fieldType = field.getType();

        /* LOOKUP / REFERENCE */
        if(field.getType() == Schema.DisplayType.Reference){
            info.isLookup = true;

            /* Only required lookup needs automatic parent generation/query. */
            info.generateLookup = !field.isNillable() && field.isCreateable();
            for( Schema.SObjectType ref : field.getReferenceTo()){

                if(ref == null){
                    continue;
                }

                String referenceName = ref.getDescribe().getName();
                if(String.isNotBlank(referenceName)){
                    info.referenceObjects.add(
                        referenceName
                    );
                }
            }

            /* Lookup value will be assigned later by LookupBuilder / TestDataBuilder. */
            info.apexValue = 'null';
            return info;
        }

        /* NORMAL FIELD */
        info.apexValue = FieldValueBuilder.getValue(field);
        return info;
    }
}