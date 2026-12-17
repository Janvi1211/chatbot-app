public with sharing class MethodInfo {

    public String methodName;
    public String returnType;
    public List<ParameterInfo> parameters = new List<ParameterInfo>();
    public String methodBody;
    public List<QueryInfo> queries = new List<QueryInfo>();
    public Integer startIndex;
    public Integer endIndex;
    public List<String> modifiers = new List<String>();
    public List<String> annotations = new List<String>();
    public List<VariableInfo> variables = new List<VariableInfo>();
    public List<FieldUsageInfo> fieldUsages = new List<FieldUsageInfo>();
    public List<DMLInfo> dmlOperations =  new List<DMLInfo>();
    public List<ConditionInfo> conditions = new List<ConditionInfo>();

    // Special method behavior
    public Boolean hasCallout = false;
    public Boolean usesJsonDeserialize = false;
    public Boolean usesJsonSerialize = false;
}