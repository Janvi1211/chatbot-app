public with sharing class ObjectBuildInfo {
    public String objectName;
    public String variableName;
    public String parameterName;
    public List<AssignmentInfo> assignments = new List<AssignmentInfo>();    
    public Boolean useGeneratedVariable = false;
    public String generatedVariableName;
}