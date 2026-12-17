public class AssignmentInfo{
    public String fieldApiName;
    public String apexValue;
    public Schema.DisplayType fieldType;
    public Boolean isLookup = false;
    public List<String> referenceObjects = new List<String>();
    public ObjectBuildInfo lookupObject;
    public Boolean generateLookup = false;
    public String lookupObjectName;
    public Boolean useExistingRecord = false;    
    public Boolean useGeneratedVariable = false;
    public String generatedVariableName;
}