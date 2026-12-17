public class QueryConditionInfo {
    public String fieldApiName;
    public String parameterName;    
    public String constantValue;
    public String operator;
    public Boolean isInClause = false;
    public Boolean isLikeClause = false;
    public Boolean isNullLiteral = false;
    public Boolean isBooleanLiteral = false;
    public Boolean isDateLiteral = false;
    public List<String> constantValues = new List<String>();
    public Boolean isBindVariable{
        get{
            return !String.isBlank(parameterName);
        }
        private set;
    }
    public Boolean isConstantCondition{
        get{
            return !String.isBlank(constantValue);
        }
        private set;
    }
    public Boolean isRelationshipField{
        get{
            return fieldApiName != null &&
                   fieldApiName.contains('.');
        }
        set;
    }
    public String relationshipName{
        get{
            if(!isRelationshipField){
                return null;
            }
            return fieldApiName.substringBefore('.');
        }
        private set;
    }
    public String leafField{
        get{
            if(!isRelationshipField){
                return fieldApiName;
            }
            return fieldApiName.substringAfter('.');
        }
        private set;
    }
}