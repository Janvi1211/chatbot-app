public class ApexTokenInfo {
    public String value;
    public Integer position;
    public Integer lineNumber;
    public Integer columnNumber;
    public ApexTokenCategory category;
    public enum ApexTokenCategory{ KEYWORD, IDENTIFIER, TEXT, NUMERIC, SYMBOL, COMMENT}
}