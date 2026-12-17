// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class BatchDependencyAnalyzer {

    /*
     * Main entry point
     */
    public static List<BatchDependencyInfo> analyze(
        MethodInfo executeMethod
    ){
        List<BatchDependencyInfo> result =
            new List<BatchDependencyInfo>();

        if(executeMethod == null){
            return result;
        }

        /*
         * ---------------------------------------------------------
         * Step 1
         * Resolve variables inside execute()
         * ---------------------------------------------------------
         */
        Map<String, VariableInfo> variables =
            buildVariableMap(
                executeMethod.variables
            );

        /*
         * ---------------------------------------------------------
         * Step 2
         * Resolve execute scope source
         *
         * Example:
         *
         * List<User> users =
         *     (List<User>)scope;
         *
         * scope -> User
         * ---------------------------------------------------------
         */
        Map<String, String> variableObjects =
            resolveVariableObjects(
                executeMethod
            );

        /*
         * ---------------------------------------------------------
         * Step 3
         * Analyze every execute query
         * ---------------------------------------------------------
         */
        if(
            executeMethod.queries == null ||
            executeMethod.queries.isEmpty()
        ){
            return result;
        }

        for(QueryInfo query :
            executeMethod.queries
        ){

            if(query == null){
                continue;
            }

            if(String.isBlank(query.objectName)){
                continue;
            }

            /*
             * If SOQL dependencies were not populated yet,
             * calculate them here.
             */
            List<QueryDependencyInfo> dependencies =
                query.dependencies;

            if(
                dependencies == null ||
                dependencies.isEmpty()
            ){

                dependencies =
                    QueryDependencyAnalyzer.analyze(
                        query
                    );
            }

            /*
             * -----------------------------------------------------
             * Process each:
             *
             * Field IN :variable
             * -----------------------------------------------------
             */
            for(
                QueryDependencyInfo dependency :
                dependencies
            ){
                if(dependency == null){
                    continue;
                }

                if(
                    String.isBlank(
                        dependency.parameterName
                    )
                ){
                    continue;
                }

                String sourceObject =
                    resolveSourceObject(
                        dependency.parameterName,
                        variables,
                        variableObjects
                    );

                if(
                    String.isBlank(sourceObject)
                ){
                    continue;
                }

                /*
                 * -------------------------------------------------
                 * Find reference field dynamically from Schema
                 *
                 * Example:
                 *
                 * query.objectName =
                 * PermissionSetAssignment
                 *
                 * sourceObject =
                 * User
                 *
                 * Schema finds:
                 *
                 * AssigneeId -> User
                 * -------------------------------------------------
                 */
                String referenceField =
                    findReferenceField(
                        query.objectName,
                        dependency.fieldName,
                        sourceObject
                    );
                if(
                    String.isBlank(referenceField)
                ){
                    continue;
                }

                BatchDependencyInfo info =
                    new BatchDependencyInfo();

                info.sourceVariable =
                    dependency.parameterName;

                info.sourceObject =
                    sourceObject;

                info.collectionVariable =
                    dependency.parameterName;

                info.targetObject =
                    query.objectName;

                info.targetField =
                    referenceField;

                info.sourceField =
                    'Id';

                info.operator =
                    dependency.operator;

                info.parameterName =
                    dependency.parameterName;

                result.add(info);
            }
        }
        return result;
    }


    /*
     * =============================================================
     * BUILD VARIABLE MAP
     * =============================================================
     */
    private static Map<String, VariableInfo> buildVariableMap(
        List<VariableInfo> variables
    ){

        Map<String, VariableInfo> result =
            new Map<String, VariableInfo>();

        if(variables == null){
            return result;
        }

        for(VariableInfo variable :
            variables
        ){

            if(variable == null){
                continue;
            }

            if(String.isBlank(variable.name)){
                continue;
            }

            result.put(
                variable.name,
                variable
            );
        }

        return result;
    }


    /*
     * =============================================================
     * RESOLVE VARIABLE OBJECT
     * =============================================================
     *
     * Example:
     *
     * List<User> users = (List<User>)scope;
     *
     * users -> User
     *
     * Set<Id> userIds =
     *     new Map<Id,User>(users).keySet();
     *
     * userIds -> User
     */
    private static Map<String, String> resolveVariableObjects(
        MethodInfo methodInfo
    ){

        Map<String, String> result =
            new Map<String, String>();

        if(
            methodInfo == null ||
            methodInfo.variables == null
        ){
            return result;
        }

        /*
         * First pass:
         *
         * Generic type directly tells us object.
         *
         * List<User> users
         * Set<Account> accounts
         */
        for(
            VariableInfo variable :
            methodInfo.variables
        ){

            if(variable == null){
                continue;
            }

            String objectName =
                getObjectFromVariable(
                    variable
                );

            if(
                String.isNotBlank(objectName)
            ){

                result.put(
                    variable.name,
                    objectName
                );
            }
        }

        /*
         * Second pass:
         *
         * Resolve through sourceVariables.
         *
         * userIds -> users -> User
         */
        Boolean changed = true;

        Integer safety = 0;

        while(
            changed &&
            safety < 20
        ){

            changed = false;
            safety++;

            for(
                VariableInfo variable :
                methodInfo.variables
            ){

                if(variable == null){
                    continue;
                }

                if(
                    String.isBlank(variable.name)
                ){
                    continue;
                }

                if(
                    result.containsKey(
                        variable.name
                    )
                ){
                    continue;
                }

                if(
                    variable.sourceVariables == null ||
                    variable.sourceVariables.isEmpty()
                ){
                    continue;
                }

                for(
                    String sourceVariable :
                    variable.sourceVariables
                ){

                    if(
                        result.containsKey(
                            sourceVariable
                        )
                    ){

                        result.put(
                            variable.name,
                            result.get(
                                sourceVariable
                            )
                        );

                        changed = true;

                    }
                }
            }
        }

        return result;
    }


    /*
     * =============================================================
     * GET OBJECT FROM VARIABLE
     * =============================================================
     */
    private static String getObjectFromVariable(
        VariableInfo variable
    ){

        if(variable == null){
            return null;
        }

        /*
         * Example:
         *
         * List<User>
         * Set<Account>
         * Map<Id,User>
         */
        if(
            variable.genericTypes != null &&
            !variable.genericTypes.isEmpty()
        ){

            String type =
                variable.type;

            if(
                type != null &&
                type.startsWith('Map<')
            ){

                /*
                 * Map<Id,User>
                 *
                 * second generic type = User
                 */
                if(
                    variable.genericTypes.size() >= 2
                ){

                    String candidate =
                        variable.genericTypes[1];

                    if(
                        isSObjectType(candidate)
                    ){
                        return candidate;
                    }
                }
            }

            /*
             * List<User>
             * Set<User>
             */
            for(
                String genericType :
                variable.genericTypes
            ){

                if(
                    isSObjectType(
                        genericType
                    )
                ){

                    return genericType;
                }
            }
        }

        /*
         * Direct SObject:
         *
         * User u
         * Account a
         */
        if(
            isSObjectType(
                variable.type
            )
        ){

            return variable.type;
        }

        return null;
    }


    /*
     * =============================================================
     * RESOLVE SOURCE OBJECT
     * =============================================================
     *
     * parameter:
     *
     * userIds
     *
     * userIds -> users -> User
     */
    private static String resolveSourceObject(
        String parameterName,
        Map<String, VariableInfo> variables,
        Map<String, String> variableObjects
    ){

        if(String.isBlank(parameterName)){
            return null;
        }

        /*
         * Direct resolution
         */
        if(
            variableObjects.containsKey(
                parameterName
            )
        ){

            return variableObjects.get(
                parameterName
            );
        }

        /*
         * Recursive fallback
         */
        return resolveVariableRecursively(
            parameterName,
            variables,
            variableObjects,
            new Set<String>()
        );
    }


    private static String resolveVariableRecursively(
        String variableName,
        Map<String, VariableInfo> variables,
        Map<String, String> variableObjects,
        Set<String> visited
    ){

        if(String.isBlank(variableName)){
            return null;
        }

        if(visited.contains(variableName)){
            return null;
        }

        visited.add(variableName);

        if(
            variableObjects.containsKey(
                variableName
            )
        ){

            return variableObjects.get(
                variableName
            );
        }

        VariableInfo variable =
            variables.get(
                variableName
            );

        if(variable == null){
            return null;
        }

        if(
            variable.sourceVariables == null
        ){
            return null;
        }

        for(
            String source :
            variable.sourceVariables
        ){

            String objectName =
                resolveVariableRecursively(
                    source,
                    variables,
                    variableObjects,
                    visited
                );

            if(
                String.isNotBlank(objectName)
            ){

                return objectName;
            }
        }

        return null;
    }


    /*
     * =============================================================
     * FIND REFERENCE FIELD
     * =============================================================
     *
     * We DO NOT hard-code:
     *
     * PermissionSetAssignment.AssigneeId
     * GroupMember.UserOrGroupId
     *
     * Instead Schema tells us.
     */
    private static String findReferenceField(
        String targetObject,
        String queryField,
        String sourceObject
    ){

        if(
            String.isBlank(targetObject) ||
            String.isBlank(sourceObject)
        ){
            return null;
        }

        Schema.SObjectType targetType =
            Schema.getGlobalDescribe().get(
                targetObject
            );

        if(targetType == null){
            return null;
        }

        Map<String, Schema.SObjectField> fields =
            targetType
                .getDescribe()
                .fields
                .getMap();

        /*
         * First preference:
         *
         * The actual SOQL field.
         */
        if(
            String.isNotBlank(queryField) &&
            fields.containsKey(queryField)
        ){

            Schema.DescribeFieldResult field =
                fields
                    .get(queryField)
                    .getDescribe();

            if(
                field.getType() ==
                Schema.DisplayType.Reference
            ){

                for(
                    Schema.SObjectType reference :
                    field.getReferenceTo()
                ){

                    if(
                        reference
                            .getDescribe()
                            .getName()
                            == sourceObject
                    ){

                        return queryField;
                    }
                }
            }
        }

        /*
         * Fallback:
         *
         * Search every reference field.
         */
        for(
            String fieldName :
            fields.keySet()
        ){

            Schema.DescribeFieldResult field =
                fields
                    .get(fieldName)
                    .getDescribe();

            if(
                field.getType() !=
                Schema.DisplayType.Reference
            ){
                continue;
            }

            for(
                Schema.SObjectType reference :
                field.getReferenceTo()
            ){

                if(
                    reference
                        .getDescribe()
                        .getName()
                        == sourceObject
                ){

                    return fieldName;
                }
            }
        }

        return null;
    }


    /*
     * =============================================================
     * IS SOBJECT TYPE
     * =============================================================
     */
    private static Boolean isSObjectType(
        String typeName
    ){

        if(String.isBlank(typeName)){
            return false;
        }

        /*
         * Remove [] if present.
         */
        typeName =
            typeName.replace(
                '[]',
                ''
            );

        Map<String, Schema.SObjectType> globalMap =
            Schema.getGlobalDescribe();

        return globalMap.containsKey(
            typeName
        );
    }
}