public class QueryInfo{
    public String objectName;
    public String variableName;
    public String soql;
    public List<String> fields = new List<String>();
    public List<String> whereParameters = new List<String>();
    public List<QueryConditionInfo> whereConditions = new List<QueryConditionInfo>();
    public Boolean isDynamic = false;
    public List<QueryDependencyInfo> dependencies = new List<QueryDependencyInfo>();
}