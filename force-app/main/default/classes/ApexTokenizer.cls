// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class ApexTokenizer {

    private static final Set<String> SYMBOLS = new Set<String>{
        '(', ')', '{', '}', '[', ']',
        ';', ',', '.', '+', '-', '*', '/', '=',
        '<', '>', '!', ':', '?', '%', '&', '|', '^'
    };
    private static final Set<String> DOUBLE_SYMBOLS = new Set<String>{
        '==', '!=', '<=', '>=', '&&', '||', '++', '--', '+=', '-=', '*=', '/=', '=>'
    };

    public static List<ApexTokenInfo> tokenize(String source){

        List<ApexTokenInfo> tokens = new List<ApexTokenInfo>();

        if(String.isBlank(source)){
            return tokens;
        }

        Integer length = source.length();
        Integer line = 1;
        Integer column = 1;
        String buffer = '';
        Integer i = 0;

        while(i < length){

            String ch = source.substring(i, i + 1);

            // New Line
            if(ch == '\n'){
                flush(tokens, buffer, line, column - buffer.length());
                buffer = '';
                line++;
                column = 1;
                i++;
                continue;
            }

            // White Space
            if(ch == ' ' || ch == '\t' || ch == '\r'){
                flush(tokens, buffer, line, column - buffer.length());
                buffer = '';
                column++;
                i++;
                continue;
            }

            // Comments (// ... and /* ... */) Pehla comments tokens ma aavta hata, etle comment ni andar no "if (" ke apostrophe code ne bagadi deto hato.
            if(ch == '/' && i + 1 < length){
                String next = source.substring(i + 1, i + 2);
                if(next == '/'){
                    flush(tokens, buffer, line, column - buffer.length());
                    buffer = '';
                    while(i < length && source.substring(i, i + 1) != '\n'){
                        i++;
                        column++;
                    }
                    continue;
                }

                if(next == '*'){
                    flush(tokens, buffer, line, column - buffer.length());
                    buffer = '';
                    i += 2;
                    column += 2;
                    while(i < length){
                        String c = source.substring(i, i + 1);
                        if(c == '*' && i + 1 < length && source.substring(i + 1, i + 2) == '/'){
                            i += 2;
                            column += 2;
                            break;
                        }
                        if(c == '\n'){
                            line++;
                            column = 1;
                        } else {
                            column++;
                        }
                        i++;
                    }
                    continue;
                }
            }

            // Text Literal
            if(ch == '\''){
                flush(tokens, buffer, line, column - buffer.length());
                buffer = '';

                Integer startColumn = column;
                String literal = '\'';

                i++;
                column++;

                Boolean escaped = false;

                while(i < length){
                    String c = source.substring(i, i + 1);
                    literal += c;

                    if(escaped){
                        escaped = false;
                        i++;
                        column++;
                        continue;
                    }

                    if(c == '\\'){
                        escaped = true;
                        i++;
                        column++;
                        continue;
                    }

                    if(c == '\''){
                        i++;
                        column++;
                        break;
                    }

                    if(c == '\n'){
                        line++;
                        column = 1;
                    }else{
                        column++;
                    }
                    i++;
                }

                ApexTokenInfo token = new ApexTokenInfo();
                token.value = literal;
                token.position = tokens.size();
                token.lineNumber = line;
                token.columnNumber = startColumn;
                token.category = ApexTokenInfo.ApexTokenCategory.TEXT;
                tokens.add(token);

                continue;
            }
            // Decimal number: 1.5 ek j token (pehla 1 . 5 em tutatu hatu)
            if(ch == '.' && buffer.length() > 0 && buffer.isNumeric() && i + 1 < length && source.substring(i + 1, i + 2).isNumeric()){
                buffer += ch;
                column++;
                i++;
                continue;
            }

            // Symbols
            String twoChar = '';

            if(i + 1 < length){
                twoChar = source.substring(i, i + 2);
            }

            if(DOUBLE_SYMBOLS.contains(twoChar)){

                flush(tokens, buffer, line, column - buffer.length());
                buffer = '';

                ApexTokenInfo token = new ApexTokenInfo();
                token.value = twoChar;
                token.position = tokens.size();
                token.lineNumber = line;
                token.columnNumber = column;
                token.category = ApexTokenInfo.ApexTokenCategory.SYMBOL;
                tokens.add(token);

                i += 2;
                column += 2;
                continue;
            }

            if(SYMBOLS.contains(ch)){

                flush(tokens, buffer, line, column - buffer.length());
                buffer = '';

                ApexTokenInfo token = new ApexTokenInfo();
                token.value = ch;
                token.position = tokens.size();
                token.lineNumber = line;
                token.columnNumber = column;
                token.category = ApexTokenInfo.ApexTokenCategory.SYMBOL;
                tokens.add(token);

                i++;
                column++;
                continue;
            }

            buffer += ch;
            column++;
            i++;
        }

        flush(tokens, buffer, line, column - buffer.length());

        return tokens;
    }

    private static void flush(List<ApexTokenInfo> tokens, String buffer, Integer line, Integer column){

        if(String.isBlank(buffer)){
            return;
        }

        ApexTokenInfo token = new ApexTokenInfo();
        token.value = buffer;
        token.position = tokens.size();
        token.lineNumber = line;
        token.columnNumber = column;
        token.category = detectCategory(buffer);
        tokens.add(token);
    }

    private static ApexTokenInfo.ApexTokenCategory detectCategory(String value){

        if(ApexKeywordProvider.isKeyword(value)){
            return ApexTokenInfo.ApexTokenCategory.KEYWORD;
        }

        if(isNumeric(value)){
            return ApexTokenInfo.ApexTokenCategory.NUMERIC;
        }

        return ApexTokenInfo.ApexTokenCategory.IDENTIFIER;
    }

    private static Boolean isNumeric(String value){

        if(String.isBlank(value)){
            return false;
        }

        for(Integer i = 0; i < value.length(); i++){
            String c = value.substring(i, i + 1);
            if('0123456789.'.indexOf(c) == -1){
                return false;
            }
        }
        return true;
    }
}