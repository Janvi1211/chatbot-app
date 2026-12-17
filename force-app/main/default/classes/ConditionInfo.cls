// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class ConditionInfo {
    // Original condition
    public String expression;
    // if / else if
    public String conditionType;
    // Method body indices
    public Integer conditionStart;
    public Integer conditionEnd;
    // { ... }
    public String trueBody;
    // else { ... }
    public String falseBody;
    // Variables used
    public Set<String> variables = new Set<String>();
    //
    public String objectName;
    public String targetVariable;
    public String targetField;
    public Boolean isBooleanVariable= false;
    public Boolean isNullCheck= false;
    public String fieldType;
    //
    public String leftExpression;
    public String operator;
    public String rightExpression;
    public Boolean isMethodCall = false;
    // Compound condition support
    public Boolean isCompoundCondition = false;
    public String logicalOperator;
    public List<ConditionInfo> childConditions = new List<ConditionInfo>();
    //
    public String trueValue;
    public String falseValue;
    // Method call information
    public String methodName;
    public String methodTarget;
    public List<String> methodArguments = new List<String>();
    public Boolean isMethodCondition = false;
    public Boolean isNegatedMethod = false;
    // True if this condition starts an if / else if chain
    public Boolean isElseIfChain = false;
    // All else if conditions
    public List<ConditionInfo> elseIfConditions = new List<ConditionInfo>();
    // True if final else block exists
    public Boolean hasElseBlock = false;
    // Body of final else
    public String elseBody;
    public Boolean exceptionInTrueBody = false;
    public String trueExceptionType;
    public String trueExceptionMessage;
    public Boolean exceptionInFalseBody = false;
    public String falseExceptionType;
    public String falseExceptionMessage;
}