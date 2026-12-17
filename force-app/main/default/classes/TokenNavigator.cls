public with sharing class TokenNavigator {

    private List<ApexTokenInfo> tokens;

    private Integer index = 0;

    public TokenNavigator(List<ApexTokenInfo> tokens){
        this.tokens = tokens == null ? new List<ApexTokenInfo>() : tokens;
    }

    public Boolean hasNext(){
        return index < tokens.size();
    }

    public ApexTokenInfo current(){
        if(index < 0 || index >= tokens.size()){
            return null;
        }
        return tokens[index];
    }

    public ApexTokenInfo next(){
        index++;
        return current();
    }

    public ApexTokenInfo previous(){
        index--;
        return current();
    }

    public ApexTokenInfo peek(){
        return peek(1);
    }

    public ApexTokenInfo peek(Integer offset){
        Integer pos = index + offset;
        if(pos < 0 || pos >= tokens.size()){
            return null;
        }
        return tokens[pos];
    }

    public void move(Integer newIndex){
        if(newIndex < 0){
            index = 0;
            return;
        }
        if(newIndex >= tokens.size()){
            index = tokens.size();
            return;
        }
        index = newIndex;
    }

    public Integer position(){
        return index;
    }
    public Integer getPosition(){
        return index;
    }

    public void setPosition(Integer position){
        index = position;
    }

    public Integer size(){
        return tokens.size();
    }

    public Boolean isEnd(){
        return index >= tokens.size();
    }

    public Boolean match(String value){
        ApexTokenInfo token = current();
        return token != null && token.value == value;
    }

    public Integer mark(){
        return index;
    }

    public void reset(Integer mark){
        move(mark);
    }

    public void skip(){
        index++;
    }

}