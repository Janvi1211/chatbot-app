public with sharing class ApexClassForTestingPurpose {

    @AuraEnabled
    public static List<Account> getAccounts(String searchKey) {
        try {
            String query = 'SELECT Id, Name, Phone, Industry ' +
                           'FROM Account';

            if (String.isNotBlank(searchKey)) {
                query += ' WHERE Name LIKE \'%' +
                         String.escapeSingleQuotes(searchKey) +
                         '%\'';
            }

            query += ' ORDER BY Name LIMIT 50';

            return Database.query(query);

        } catch (Exception ex) {
            throw new AuraHandledException(ex.getMessage());
        }
    }

    @AuraEnabled
    public static Account createAccount(String accountName, String phone) {

        if (String.isBlank(accountName)) {
            throw new AuraHandledException('Account Name is required.');
        }

        Account acc = new Account();
        acc.Name = accountName;
        acc.Phone = phone;

        insert acc;

        return acc;
    }

    @AuraEnabled
    public static Account updateAccount(Id accountId, String phone) {

        Account acc = [
            SELECT Id, Name, Phone
            FROM Account
            WHERE Id = :accountId
            LIMIT 1
        ];

        acc.Phone = phone;

        update acc;

        return acc;
    }

    @AuraEnabled
    public static Boolean deleteAccount(Id accountId) {

        Account acc = [
            SELECT Id, phone
            FROM Account
            WHERE Id = :accountId
            LIMIT 1
        ];

        if(acc.phone != null){
            delete acc;
        }

        return true;
    }

    public static Map<Id, Account> getAccountMap(Set<Id> accountIds) {

        return new Map<Id, Account>([
            SELECT Id, Name
            FROM Account
            WHERE Id IN :accountIds
        ]);
    }

    public static Integer calculateScore(Account acc) {

        Integer score = 0;

        if (acc == null) {
            return score;
        }
        if (String.isNotBlank(acc.Name)) {
            score += 20;
        }

        if (String.isNotBlank(acc.Phone)) {
            score += 10;
        }

        if (acc.Industry == 'Healthcare') {
            score += 50;
        } else if (acc.Industry == 'Banking') {
            score += 30;
        } else {
            score += 5;
        }

        return score;
    }
    
    public static Boolean processAccount(Id accountId,Boolean isActive){
    
        Account acc = [SELECT Id,Name,Phone, Industry FROM Account WHERE Id = :accountId LIMIT 1 ];
    
        if(acc.Name != null && isActive){    
            if(acc.Phone != null){    
                acc.Description = 'Phone Available';    
            }else{    
                acc.Description = 'Phone Missing';    
            }    
        }else{    
            if(acc.Industry == 'Healthcare'){    
                acc.Rating = 'Hot';    
            }else if(acc.Industry == 'Banking'){    
                acc.Rating = 'Warm';    
            }else{    
                acc.Rating = 'Cold';    
            }    
        }
        update acc;
    
        return true; 
    
    }
    public static void sample(
        String name
    ){
    
        if(
            String.isBlank(name)
        ){
    
        }
    
    }
}