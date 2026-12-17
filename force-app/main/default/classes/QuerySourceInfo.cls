public class QuerySourceInfo {
    // Final SOQL if it can be resolved
    public String query;
    // Object name if known
    public String objectName;
    // Dynamic query?
    public Boolean isDynamic = false;
    // Variable holding the query
    public String queryVariable;
    // Query string built from variables
    public List<String> parts = new List<String>();
}