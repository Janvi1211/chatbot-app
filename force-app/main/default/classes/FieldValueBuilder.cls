public with sharing class FieldValueBuilder {

    public static String getValue(Schema.DescribeFieldResult field){

        switch on field.getType(){
            when STRING { return getStringValue(field); }
            when TEXTAREA { return getStringValue(field); }
            when BOOLEAN { return 'true'; }
            when INTEGER { return '1'; }
            when LONG { return '1'; }
            when DOUBLE { return '1'; }
            when CURRENCY { return '1'; }
            when PERCENT { return '1'; }
            when DATE { return 'Date.today()'; }
            when DATETIME { return 'System.now()'; }
            when TIME { return 'Time.newInstance(12,0,0,0)'; }
            when EMAIL { return '\'testuser' + String.valueOf(DateTime.now().getTime()) + '@example.com\''; }
            when PHONE { return '\'9999999999\''; }
            when URL { return '\'https://example.com\''; }
            when ID { return 'null'; }
            when ENCRYPTEDSTRING { return '\'Test123\''; }
            when BASE64 { return 'Blob.valueOf(\'Test\')'; }
            when ANYTYPE { return 'null'; }
            when COMBOBOX { return getPicklistValue(field); }
            when PICKLIST { return getPicklistValue(field); }
            when MULTIPICKLIST { return getPicklistValue(field); }
            when REFERENCE { return 'null'; }
            when else {  return 'null'; }
        }

    }

    private static String getStringValue(
        Schema.DescribeFieldResult field
    ){

        String value = field.getName() == 'Username' ? 'testuser' + String.valueOf(DateTime.now().getTime()) + '@example.com' : 'Test';

        Integer len = field.getLength();

        if(len > 0 && len < value.length()){
            value = value.substring(0, len);
        }

        return '\'' + value + '\'';

    }

    private static String getPicklistValue(Schema.DescribeFieldResult field){
        for(Schema.PicklistEntry value : field.getPicklistValues()){
            if(value.isActive()){
                return '\'' +
                    String.escapeSingleQuotes(
                        value.getValue()
                    ) +
                    '\'';
            }
        }
        return 'null';
    }
}