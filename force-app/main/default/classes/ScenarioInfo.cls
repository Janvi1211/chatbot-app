public class ScenarioInfo {
    public String name;
    public Map<String, String> parameterValues = new Map<String, String>();
    public Map<String, Map<String, String>> fieldValues = new Map<String, Map<String, String>>();
    public Boolean throwsException = false;
    public String exceptionType;
    public String exceptionMessage;
}