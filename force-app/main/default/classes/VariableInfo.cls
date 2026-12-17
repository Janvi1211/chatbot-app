public class VariableInfo {
    public String type;
    public String name;
    public String value;
    public String initializer;
    public Integer startIndex;
    public Integer endIndex;

    // Future use
    public Boolean isGeneric = false;
    public List<String> genericTypes = new List<String>();
    public Boolean isString = false;
    public Boolean isQuery = false;
    public List<String> sourceVariables = new List<String>();
}