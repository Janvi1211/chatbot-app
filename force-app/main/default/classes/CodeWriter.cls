public with sharing class CodeWriter {

    private List<String> lines = new List<String>();

    private Integer indentLevel = 0;

    private static final String INDENT = '\t';

    public void addLine(String line){

        String prefix = '';

        for(Integer i = 0; i < indentLevel; i++){
            prefix += INDENT;
        }

        lines.add(prefix + line);

    }

    public void blankLine(){
        lines.add('');
    }

    public void indent(){
        indentLevel++;
    }

    public void outdent(){

        if(indentLevel > 0){
            indentLevel--;
        }

    }

    public String build(){

        return String.join(lines, '\n');

    }

    public void openBlock(String line){

        addLine(line);

        indent();

    }

    public void closeBlock(){

        outdent();

        addLine('}');

    }

    public void addAssignment(

        String left,

        String right

    ){

        addLine(left + ' = ' + right + ';');

    }

    public void addInsert(String variableName){

        addLine('generatedInsert(' + variableName + ');');

    }

    public void addUpdate(String variableName){

        addLine('generatedUpdate(' + variableName + ');');

    }

    public void addDelete(String variableName){

        addLine('Database.delete(' + variableName + ', true, AccessLevel.SYSTEM_MODE);');

    }

    public void addDeclaration(

        String type,

        String variable,

        String value

    ){

        addLine(
            type + ' ' +
            variable +
            ' = ' +
            value +
            ';'
        );

    }

}