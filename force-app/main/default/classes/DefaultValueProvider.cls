public with sharing class DefaultValueProvider {

    public static String getValue(String type){

        type = type.trim();

        switch on type{

            when 'String'{
                return 'Test';
            }

            when 'Integer'{
                return '1';
            }

            when 'Long'{
                return '1';
            }

            when 'Decimal'{
                return '1';
            }

            when 'Double'{
                return '1';
            }

            when 'Boolean'{
                return 'true';
            }

            when 'Date'{
                return 'Date.today()';
            }

            when 'Datetime'{
                return 'System.now()';
            }

            when 'Time'{
                return 'Time.newInstance(12,0,0,0)';
            }

            when 'Id'{
                return 'UserInfo.getUserId()';
            }

            when else{

                if(type.startsWith('List<')){
                    return 'new ' + type + '()';
                }

                if(type.startsWith('Set<')){
                    return 'new ' + type + '()';
                }

                if(type.startsWith('Map<')){
                    return 'new ' + type + '()';
                }

                return 'new ' + type + '()';
            }
        }
    }


    public static String getValue(
        Schema.DisplayType type
    ){

        switch on type{

            when String{
                return 'Test';
            }

            when Phone{
                return '9999999999';
            }

            when Email{
                return 'test@example.com';
            }

            when Url{
                return 'https://example.com';
            }

            when Integer{
                return '1';
            }

            when Double{
                return '1';
            }

            when Currency{
                return '1';
            }

            when Percent{
                return '1';
            }

            when Boolean{
                return 'true';
            }

            when Date{
                return 'Date.today()';
            }

            when DateTime{
                return 'System.now()';
            }

            when Time{
                return 'Time.newInstance(12,0,0,0)';
            }

            when Reference{
                return 'null';
            }

            when Id{
                return 'UserInfo.getUserId()';
            }

            /*
             * IMPORTANT:
             * Picklist value cannot safely be "Test".
             * Actual picklist value should be resolved from
             * Schema.DescribeFieldResult in TestDataBuilder.
             */
            when Picklist{
                return 'null';
            }

            when MultiPicklist{
                return 'null';
            }

            when TextArea{
                return 'Test';
            }

            when EncryptedString{
                return 'Test';
            }

            when Base64{
                return
                    'EncodingUtil.base64Encode(' +
                    'Blob.valueOf(\'Test\'))';
            }

            when else{
                return 'null';
            }
        }
    }


    /*
     * Generic valid JSON response.
     *
     * This is intentionally shaped so that common
     * JSON.deserializeUntyped() code can reach
     * output -> content -> type -> text.
     */
    public static String getJsonResponse(){

        return
            '\'{' +
                '\"output\":[' +
                    '{' +
                        '\"content\":[' +
                            '{' +
                                '\"type\":\"output_text\",' +
                                '\"text\":\"Test response\"' +
                            '}' +
                        ']' +
                    '}' +
                ']' +
            '}\'';
    }

}