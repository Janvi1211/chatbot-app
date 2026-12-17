/*
 * Cue_ScenarioDemoService 
 * Test class generator ni testing mate banavelo "badha scenarios" vado class.
 *  1.  Dynamic SOQL (query string)       8.  DML (insert/update/upsert/delete/undelete/merge)
 *  2.  Static SOQL (where, subquery,     9.  Savepoint / rollback / partial DML
 *      aggregate, for-loop, FOR UPDATE)  10. Child class call (static + instance)
 *  3.  SOSL (static + dynamic)           11. Inner class / enum / Comparable / property
 *  4.  try / catch / finally             12. Callout (HttpCalloutMock jaruri)
 *  5.  if / else if / else               13. @future, Queueable, Batch enqueue
 *  6.  for / while / do-while / switch   14. @AuraEnabled, @InvocableMethod, @TestVisible
 *  7.  Method parameters (all types)     15. static block, Test.isRunningTest()
 */
public with sharing class Cue_ScenarioDemoService {

    // 0. CONSTANTS / STATIC BLOCK / ENUM / INNER CLASSES
    private static final String ENDPOINT_BASE = 'https://api.example.com';
    private static final Integer DEFAULT_LIMIT = 50;
    private static final Set<String> VALID_STAGES;
    private static final Map<String, Integer> PRIORITY_SCORES = new Map<String, Integer>{
        'High' => 3,
        'Medium' => 2,
        'Low' => 1
    };

    public static Integer finallyCounter = 0;

    static {
        VALID_STAGES = new Set<String>{
            'Prospecting', 'Qualification', 'Needs Analysis', 'Closed Won', 'Closed Lost'
        };
    }

    public enum Tier { BRONZE, SILVER, GOLD }

    public class AccountWrapper implements Comparable {
        public Id accountId;
        public String name;
        public Decimal revenue;
        public String category;
        public String displayName {
            get { return String.isBlank(name) ? 'N/A' : name; }
            set;
        }

        public AccountWrapper(Account acc) {
            this.accountId = acc.Id;
            this.name = acc.Name;
            this.revenue = 0;

            if (acc.AnnualRevenue != null) {
                this.revenue = acc.AnnualRevenue;
            }

            this.category = classifyAccount(acc);
        }

        public Boolean isLarge() {
            return revenue >= 1000000;
        }

        public Integer compareTo(Object other) {
            AccountWrapper otherWrapper = (AccountWrapper) other;

            if (revenue == otherWrapper.revenue) {
                return 0;
            }
            return revenue > otherWrapper.revenue ? -1 : 1;
        }
    }

    public class ClassifyRequest {
        @InvocableVariable(label='Account Id' required=true)
        public Id accountId;

        @InvocableVariable(label='Include Details')
        public Boolean includeDetails;
    }

    private without sharing class SystemModeQuery {
        public Integer countAccounts(String industry) {
            return [SELECT COUNT() FROM Account WHERE Industry = :industry];
        }
    }

    // 1. DYNAMIC SOQL (QUERY STRING)
    public static List<Account> searchAccountsDynamic(String industry, String namePrefix, Integer maxRows) {
        String query = 'SELECT Id, Name, Industry, AnnualRevenue FROM Account WHERE Name != null';
        // Dynamic SOQL bind variable method scope ma hovo joiye (if-block ni andar nahi)
        String likeValue = String.isBlank(namePrefix) ? null : namePrefix + '%';

        if (String.isNotBlank(industry)) {
            query += ' AND Industry = :industry';
        }

        if (String.isNotBlank(namePrefix)) {
            query += ' AND Name LIKE :likeValue';
        }

        Integer rowLimit = (maxRows == null || maxRows <= 0) ? DEFAULT_LIMIT : maxRows;
        query += ' ORDER BY Name ASC LIMIT ' + rowLimit;

        return Database.query(query);
    }

    public static List<Contact> searchContactsWithBinds(String lastName, Boolean onlyWithEmail) {
        String query = 'SELECT Id, FirstName, LastName, Email FROM Contact WHERE LastName = :lastName';

        if (onlyWithEmail == true) {
            query += ' AND Email != null';
        }

        Map<String, Object> binds = new Map<String, Object>{ 'lastName' => lastName };
        return Database.queryWithBinds(query, binds, AccessLevel.USER_MODE);
    }

    public static String buildOpportunityQuery(String stageName, Decimal minAmount, Date closeBefore) {
        String query = 'SELECT Id, Name, StageName, Amount, CloseDate FROM Opportunity WHERE Id != null';

        if (String.isNotBlank(stageName)) {
            query += ' AND StageName = \'' + String.escapeSingleQuotes(stageName) + '\'';
        }

        if (minAmount != null) {
            query += ' AND Amount >= ' + minAmount;
        }

        if (closeBefore != null) {
            query += ' AND CloseDate <= ' + String.valueOf(closeBefore);
        }

        query += ' ORDER BY CloseDate ASC LIMIT 200';
        return query;
    }

    public static List<Opportunity> getOpportunitiesDynamic(String stageName, Decimal minAmount, Date closeBefore) {
        try {
            return Database.query(buildOpportunityQuery(stageName, minAmount, closeBefore));
        } catch (QueryException e) {
            throw new Cue_ScenarioException('Opportunity query failed: ' + e.getMessage());
        }
    }

    public static Integer countRecords(String objectName) {
        Set<String> allowedObjects = new Set<String>{ 'Account', 'Contact', 'Opportunity' };

        if (!allowedObjects.contains(objectName)) {
            throw new Cue_ScenarioException('Object not supported: ' + objectName);
        }

        return Database.countQuery('SELECT COUNT() FROM ' + String.escapeSingleQuotes(objectName));
    }

    public static List<String> getCreateableFieldNames(String objectName) {
        List<String> fieldNames = new List<String>();
        Schema.SObjectType objectType = Schema.getGlobalDescribe().get(objectName);

        if (objectType == null) {
            throw new Cue_ScenarioException('Unknown object: ' + objectName);
        }

        for (Schema.SObjectField field : objectType.getDescribe().fields.getMap().values()) {
            Schema.DescribeFieldResult describe = field.getDescribe();

            if (describe.isCreateable() && !describe.isDefaultedOnCreate()) {
                fieldNames.add(describe.getName());
            }
        }

        fieldNames.sort();
        return fieldNames;
    }

    // 2. STATIC SOQL
    public static List<Account> getAccountsWithContacts(String industry) {
        return [
            SELECT Id, Name, (SELECT Id, LastName, Email FROM Contacts)
            FROM Account
            WHERE Industry = :industry
            ORDER BY Name
            LIMIT 100
        ];
    }

    public static List<Contact> getContactsByAccountName(String accountName) {
        return [
            SELECT Id, LastName, Email, Account.Name, Account.Industry
            FROM Contact
            WHERE Account.Name = :accountName
            LIMIT 100
        ];
    }

    public static Map<String, Decimal> getRevenueByIndustry() {
        Map<String, Decimal> result = new Map<String, Decimal>();

        for (AggregateResult ar : [
            SELECT Industry ind, SUM(AnnualRevenue) total
            FROM Account
            WHERE Industry != null
            GROUP BY Industry
        ]) {
            result.put((String) ar.get('ind'), (Decimal) ar.get('total'));
        }

        return result;
    }

    public static Map<String, Integer> getOpportunityCountByStage(Integer minCount) {
        Map<String, Integer> result = new Map<String, Integer>();
        Integer threshold = minCount == null ? 0 : minCount;

        for (AggregateResult ar : [
            SELECT StageName stage, COUNT(Id) cnt
            FROM Opportunity
            GROUP BY StageName
        ]) {
            Integer total = (Integer) ar.get('cnt');

            if (total >= threshold) {
                result.put((String) ar.get('stage'), total);
            }
        }

        return result;
    }

    public static List<Opportunity> getOpportunitiesByStageAndAmount(
        String stageName,
        Decimal minAmount,
        Set<Id> accountIds
    ) {
        return [
            SELECT Id, Name, StageName, Amount, AccountId
            FROM Opportunity
            WHERE StageName = :stageName
            AND Amount >= :minAmount
            AND AccountId IN :accountIds
            ORDER BY Amount DESC
            LIMIT 200
        ];
    }

    public static Account getAccountById(Id accountId) {
        if (accountId == null) {
            return null;
        }

        List<Account> accounts = [
            SELECT Id, Name, Industry, AnnualRevenue, Rating
            FROM Account
            WHERE Id = :accountId
            LIMIT 1
        ];

        return accounts.isEmpty() ? null : accounts[0];
    }

    public static Integer countOpenCases(Id accountId) {
        Integer openCases = 0;

        for (Case c : [SELECT Id, Status FROM Case WHERE AccountId = :accountId AND IsClosed = false]) {
            openCases++;
        }

        return openCases;
    }

    public static Account lockAccountForUpdate(Id accountId) {
        if (accountId == null) {
            return null;
        }

        List<Account> accounts = [
            SELECT Id, Name, AnnualRevenue, Rating
            FROM Account
            WHERE Id = :accountId
            FOR UPDATE
        ];

        return accounts.isEmpty() ? null : accounts[0];
    }

    public static List<Account> getAccountsSecure(String industry, Boolean userMode) {
        if (userMode == true) {
            return [
                SELECT Id, Name, Industry
                FROM Account
                WHERE Industry = :industry
                WITH USER_MODE
                ORDER BY Name
                LIMIT 100
            ];
        }

        return [
            SELECT Id, Name, Industry
            FROM Account
            WHERE Industry = :industry
            WITH USER_MODE
            ORDER BY Name
            LIMIT 100
        ];
    }

    public static Integer countAccountsInSystemMode(String industry) {
        if (String.isBlank(industry)) {
            return 0;
        }
        return new SystemModeQuery().countAccounts(industry);
    }

    // 3. SOSL
    public static List<List<SObject>> searchAcrossObjects(String searchTerm) {
        if (String.isBlank(searchTerm) || searchTerm.length() < 2) {
            throw new Cue_ScenarioException('Search term must be at least 2 characters');
        }

        return [
            FIND :searchTerm IN ALL FIELDS
            RETURNING
                Account(Id, Name WHERE Industry != null),
                Contact(Id, LastName, Email),
                Opportunity(Id, Name WHERE StageName = 'Closed Won')
        ];
    }

    public static List<Contact> searchContactsDynamic(String term) {
        if (String.isBlank(term) || term.length() < 2) {
            throw new Cue_ScenarioException('Search term must be at least 2 characters');
        }

        String sosl = 'FIND \'' + String.escapeSingleQuotes(term)
            + '*\' IN NAME FIELDS RETURNING Contact(Id, FirstName, LastName, Email)';

        List<List<SObject>> searchResults = Search.query(sosl);
        List<Contact> contacts = new List<Contact>();

        if (!searchResults.isEmpty()) {
            contacts = (List<Contact>) searchResults[0];
        }

        return contacts;
    }

    // 4. TRY / CATCH / FINALLY
    // industry null hoy to NullPointerException -> generic catch(Exception)
    public static String createAccountSafely(String name, String industry) {
        String outcome;

        try {
            if (String.isBlank(name)) {
                throw new Cue_ScenarioException('Account name is required');
            }

            String normalizedIndustry = industry.trim();
            Account acc = new Account(Name = name, Industry = normalizedIndustry);
            insert acc;
            outcome = 'CREATED:' + acc.Id;
        } catch (Cue_ScenarioException e) {
            outcome = 'VALIDATION:' + e.getMessage();
        } catch (DmlException e) {
            outcome = 'DML:' + e.getDmlMessage(0);
        } catch (Exception e) {
            outcome = 'ERROR:' + e.getMessage();
        }

        return outcome;
    }

    public static Account getSingleAccountByName(String name) {
        try {
            Account acc = [SELECT Id, Name FROM Account WHERE Name = :name LIMIT 1];
            return acc;
        } catch (QueryException e) {
            return null;
        }
    }

    public static Decimal safeDivide(Decimal numerator, Decimal denominator) {
        try {
            return numerator / denominator;
        } catch (MathException e) {
            return 0;
        } catch (NullPointerException e) {
            return null;
        }
    }

    public static Map<String, Object> parseJsonSafely(String jsonBody) {
        if (String.isBlank(jsonBody)) {
            return new Map<String, Object>();
        }

        try {
            Object parsed = JSON.deserializeUntyped(jsonBody);

            if (parsed instanceof Map<String, Object>) {
                return (Map<String, Object>) parsed;
            }

            return new Map<String, Object>{ 'value' => parsed };
        } catch (JSONException e) {
            throw new Cue_ScenarioException('Invalid JSON: ' + e.getMessage());
        }
    }

    public static String executeWithFinally(Boolean shouldFail, String message) {
        String result;

        try {
            if (shouldFail == true) {
                throw new Cue_ScenarioException(String.isBlank(message) ? 'Failed' : message);
            }
            result = 'OK';
        } catch (Cue_ScenarioException e) {
            result = 'ERROR: ' + e.getMessage();
        } finally {
            finallyCounter++;
        }

        return result;
    }

    @AuraEnabled(cacheable=true)
    public static List<Account> getAccountsForLwc(String industry, Integer maxRows) {
        try {
            if (String.isBlank(industry)) {
                throw new Cue_ScenarioException('Industry is required');
            }

            Integer rowLimit = (maxRows == null || maxRows < 1) ? DEFAULT_LIMIT : maxRows;

            return [
                SELECT Id, Name, Industry, AnnualRevenue
                FROM Account
                WHERE Industry = :industry
                WITH USER_MODE
                ORDER BY Name
                LIMIT :rowLimit
            ];
        } catch (Exception e) {
            AuraHandledException auraException = new AuraHandledException(e.getMessage());
            auraException.setMessage(e.getMessage());
            throw auraException;
        }
    }

    // 5. IF / ELSE IF / ELSE, TERNARY, SAFE NAVIGATION
    public static String classifyAccount(Account acc) {
        if (acc == null) {
            return 'NONE';
        }

        if (acc.AnnualRevenue != null && acc.AnnualRevenue > 1000000 && acc.Industry == 'Technology') {
            return 'ENTERPRISE_TECH';
        } else if (acc.AnnualRevenue != null && acc.AnnualRevenue > 1000000) {
            return 'ENTERPRISE';
        } else if ((acc.NumberOfEmployees != null && acc.NumberOfEmployees > 500) || acc.Type == 'Customer') {
            return 'MID_MARKET';
        } else {
            return 'SMB';
        }
    }

    public static String determineRating(Decimal annualRevenue) {
        if (annualRevenue == null) {
            return 'Cold';
        }

        if (annualRevenue >= 10000000) {
            return 'Hot';
        } else if (annualRevenue >= 1000000) {
            return 'Warm';
        }

        return 'Cold';
    }

    public static String getAccountLabel(Account acc) {
        String name = acc?.Name ?? 'No Name';
        String industry = (acc != null && acc.Industry != null) ? acc.Industry : 'Unknown';
        return name + ' - ' + industry;
    }

    public static Boolean isValidStage(String stage) {
        if (String.isBlank(stage)) {
            return false;
        }
        return VALID_STAGES.contains(stage);
    }

    // 6. SWITCH, LOOPS, RECURSION
    public static Integer getPriorityScore(String priority) {
        Integer score;

        switch on priority {
            when 'High' {
                score = 3;
            }
            when 'Medium', 'Normal' {
                score = 2;
            }
            when 'Low' {
                score = 1;
            }
            when else {
                score = 0;
            }
        }

        return score;
    }

    public static Integer comparePriority(String priorityA, String priorityB) {
        Integer firstScore = PRIORITY_SCORES.containsKey(priorityA) ? PRIORITY_SCORES.get(priorityA) : 0;
        Integer secondScore = PRIORITY_SCORES.containsKey(priorityB) ? PRIORITY_SCORES.get(priorityB) : 0;
        return firstScore - secondScore;
    }

    public static String describeRecord(SObject record) {
        String description;

        switch on record {
            when Account acc {
                description = 'Account:' + acc.Name;
            }
            when Contact con {
                description = 'Contact:' + con.LastName;
            }
            when Opportunity opp {
                description = 'Opportunity:' + opp.Name;
            }
            when else {
                description = 'Other';
            }
        }

        return description;
    }

    public static Decimal getTierRate(Tier tier) {
        Decimal rate;

        switch on tier {
            when GOLD {
                rate = 0.20;
            }
            when SILVER {
                rate = 0.10;
            }
            when BRONZE {
                rate = 0.05;
            }
            when else {
                rate = 0;
            }
        }

        return rate;
    }

    public static Decimal sumOpportunityAmounts(List<Opportunity> opportunities, Decimal cap) {
        Decimal total = 0;

        if (opportunities == null) {
            return total;
        }

        for (Opportunity opp : opportunities) {
            if (opp == null || opp.Amount == null) {
                continue;
            }

            total += opp.Amount;

            if (cap != null && total >= cap) {
                total = cap;
                break;
            }
        }

        return total;
    }

    public static Map<Id, List<Contact>> groupContactsByAccount(List<Contact> contacts) {
        Map<Id, List<Contact>> grouped = new Map<Id, List<Contact>>();

        if (contacts == null) {
            return grouped;
        }

        for (Contact c : contacts) {
            if (c.AccountId == null) {
                continue;
            }

            if (!grouped.containsKey(c.AccountId)) {
                grouped.put(c.AccountId, new List<Contact>());
            }

            grouped.get(c.AccountId).add(c);
        }

        return grouped;
    }

    public static Integer calculateRetryDelay(Integer maxRetries) {
        if (maxRetries == null || maxRetries < 1) {
            return 0;
        }

        Integer attempt = 0;
        Integer delay = 1;

        while (attempt < maxRetries) {
            delay = delay * 2;
            attempt++;

            if (delay > 60) {
                break;
            }
        }

        return delay;
    }

    public static String buildSequence(Integer n) {
        if (n == null || n <= 0) {
            return '';
        }

        List<String> parts = new List<String>();

        for (Integer i = 1; i <= n; i++) {
            if (Math.mod(i, 2) == 0) {
                continue;
            }
            parts.add(String.valueOf(i));
        }

        Integer counter = 0;

        do {
            counter++;
        } while (counter < parts.size());

        return String.join(parts, ',') + '|' + counter;
    }

    public static Long factorial(Integer n) {
        if (n == null || n < 0) {
            throw new Cue_ScenarioException('n must be zero or positive');
        }

        if (n > 20) {
            throw new Cue_ScenarioException('n is too large');
        }

        if (n <= 1) {
            return 1;
        }

        return n * factorial(n - 1);
    }

    // 7. METHOD PARAMETERS (VARIOUS TYPES)
    public static String buildSummary(String text, Integer count, Boolean upperCase) {
        String safeText = String.isBlank(text) ? 'N/A' : text.trim();
        Integer safeCount = count == null ? 0 : count;
        String summary = safeText + ' (' + safeCount + ')';
        return upperCase == true ? summary.toUpperCase() : summary;
    }

    public static Boolean isOverdue(Date dueDate) {
        if (dueDate == null) {
            return false;
        }
        return dueDate < Date.today();
    }

    public static Integer calculateAge(Date birthDate) {
        if (birthDate == null) {
            throw new Cue_ScenarioException('Birth date is required');
        }

        Date today = Date.today();

        if (birthDate > today) {
            throw new Cue_ScenarioException('Birth date cannot be in the future');
        }

        Integer age = today.year() - birthDate.year();

        if (today.month() < birthDate.month()
            || (today.month() == birthDate.month() && today.day() < birthDate.day())) {
            age--;
        }

        return age;
    }

    public static String formatDatetime(Datetime value) {
        if (value == null) {
            return 'N/A';
        }
        return value.format('yyyy-MM-dd HH:mm:ss');
    }

    public static List<String> getAccountNames(List<Account> accounts) {
        List<String> names = new List<String>();

        if (accounts == null) {
            return names;
        }

        for (Account acc : accounts) {
            if (acc != null && String.isNotBlank(acc.Name)) {
                names.add(acc.Name);
            }
        }

        return names;
    }

    public static List<Id> collectUniqueIds(Set<Id> ids, Boolean sorted) {
        List<Id> result = new List<Id>();

        if (ids == null) {
            return result;
        }

        result.addAll(ids);

        if (sorted == true) {
            result.sort();
        }

        return result;
    }

    public static Map<String, Integer> mergeCountMaps(Map<String, Integer> mapA, Map<String, Integer> mapB) {
        Map<String, Integer> merged = new Map<String, Integer>();

        if (mapA != null) {
            merged.putAll(mapA);
        }

        if (mapB != null) {
            for (String key : mapB.keySet()) {
                Integer existing = merged.containsKey(key) ? merged.get(key) : 0;
                merged.put(key, existing + mapB.get(key));
            }
        }

        return merged;
    }

    public static List<AccountWrapper> buildWrappers(List<Account> accounts, Boolean sortByRevenue) {
        List<AccountWrapper> wrappers = new List<AccountWrapper>();

        if (accounts == null) {
            return wrappers;
        }

        for (Account acc : accounts) {
            if (acc != null) {
                wrappers.add(new AccountWrapper(acc));
            }
        }

        if (sortByRevenue == true) {
            wrappers.sort();
        }

        return wrappers;
    }

    public static String describeWrapper(AccountWrapper wrapper) {
        if (wrapper == null) {
            return 'No wrapper';
        }
        return wrapper.displayName + ' [' + wrapper.category + ']' + (wrapper.isLarge() ? ' LARGE' : '');
    }

    public static List<String> maskEmails(List<String> emails) {
        List<String> masked = new List<String>();

        if (emails == null) {
            return masked;
        }

        for (String email : emails) {
            masked.add(maskEmail(email));
        }

        return masked;
    }

    @TestVisible
    private static String maskEmail(String email) {
        if (String.isBlank(email) || !email.contains('@')) {
            return email;
        }

        List<String> parts = email.split('@');
        String localPart = parts[0];

        if (localPart.length() <= 2) {
            return '**@' + parts[1];
        }

        return localPart.substring(0, 1) + '***' + localPart.substring(localPart.length() - 1) + '@' + parts[1];
    }

    // 8. DML
    public static Account updateAccountRevenue(Id accountId, Decimal newRevenue) {
        if (accountId == null) {
            throw new Cue_ScenarioException('Account Id is required');
        }

        if (newRevenue == null || newRevenue < 0) {
            throw new Cue_ScenarioException('Revenue must be zero or positive');
        }

        Account acc = lockAccountForUpdate(accountId);

        if (acc == null) {
            throw new Cue_ScenarioException('Account not found: ' + accountId);
        }

        acc.AnnualRevenue = newRevenue;
        acc.Rating = determineRating(newRevenue);
        update acc;

        return acc;
    }

    public static String upsertAccount(Account acc) {
        if (acc == null || String.isBlank(acc.Name)) {
            throw new Cue_ScenarioException('Account name is required');
        }

        Database.UpsertResult result = Database.upsert(acc, false);

        if (!result.isSuccess()) {
            return 'FAILED';
        }

        return result.isCreated() ? 'CREATED' : 'UPDATED';
    }

    public static Integer deleteAccountsByIndustry(String industry) {
        if (String.isBlank(industry)) {
            return 0;
        }

        List<Account> accounts = [SELECT Id FROM Account WHERE Industry = :industry LIMIT 200];

        if (accounts.isEmpty()) {
            return 0;
        }

        Integer deleted = 0;
        Database.DeleteResult[] results = Database.delete(accounts, false);

        for (Database.DeleteResult result : results) {
            if (result.isSuccess()) {
                deleted++;
            }
        }

        return deleted;
    }

    public static Integer restoreAccounts(Set<Id> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) {
            return 0;
        }

        List<Account> deletedAccounts = [
            SELECT Id FROM Account WHERE Id IN :accountIds AND IsDeleted = true ALL ROWS
        ];

        if (deletedAccounts.isEmpty()) {
            return 0;
        }

        Integer restored = 0;
        Database.UndeleteResult[] results = Database.undelete(deletedAccounts, false);

        for (Database.UndeleteResult result : results) {
            if (result.isSuccess()) {
                restored++;
            }
        }

        return restored;
    }

    public static Boolean mergeAccounts(Id masterId, Id duplicateId) {
        if (masterId == null || duplicateId == null || masterId == duplicateId) {
            return false;
        }

        Set<Id> ids = new Set<Id>{ masterId, duplicateId };
        Map<Id, Account> accountMap = new Map<Id, Account>([SELECT Id FROM Account WHERE Id IN :ids]);

        if (accountMap.size() < 2) {
            return false;
        }

        Account masterAccount = accountMap.get(masterId);
        Account duplicateAccount = accountMap.get(duplicateId);

        try {
            merge masterAccount duplicateAccount;
            return true;
        } catch (DmlException e) {
            return false;
        }
    }

    public static Map<String, Integer> closeOpportunities(List<Id> opportunityIds, Boolean won) {
        Map<String, Integer> summary = new Map<String, Integer>{ 'success' => 0, 'failed' => 0 };

        if (opportunityIds == null || opportunityIds.isEmpty()) {
            return summary;
        }

        List<Opportunity> opportunities = [
            SELECT Id, StageName, CloseDate FROM Opportunity WHERE Id IN :opportunityIds AND IsClosed = false
        ];

        for (Opportunity opp : opportunities) {
            opp.StageName = (won == true) ? 'Closed Won' : 'Closed Lost';
            opp.CloseDate = Date.today();
        }

        Database.SaveResult[] results = Database.update(opportunities, false);

        for (Database.SaveResult saveResult : results) {
            if (saveResult.isSuccess()) {
                summary.put('success', summary.get('success') + 1);
            } else {
                summary.put('failed', summary.get('failed') + 1);
            }
        }

        return summary;
    }

    // 9. PARTIAL DML / SAVEPOINT
    public static List<String> insertContactsPartial(List<Contact> contacts) {
        List<String> errors = new List<String>();

        if (contacts == null || contacts.isEmpty()) {
            return errors;
        }

        Database.SaveResult[] results = Database.insert(contacts, false);

        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                for (Database.Error err : results[i].getErrors()) {
                    errors.add('Row ' + i + ': ' + err.getMessage());
                }
            }
        }

        return errors;
    }

    // lastName blank hoy to second insert fail -> catch -> rollback
    public static Boolean createAccountWithContact(String accountName, String lastName) {
        Savepoint sp = Database.setSavepoint();

        try {
            Account acc = new Account(Name = accountName);
            insert acc;

            Contact con = new Contact(LastName = lastName, AccountId = acc.Id);
            insert con;

            return true;
        } catch (DmlException e) {
            Database.rollback(sp);
            return false;
        }
    }

    // 10. CHILD CLASS CALLS
    public static Decimal calculateOpportunityDiscount(Id opportunityId, String tier) {
        List<Opportunity> opportunities = [
            SELECT Id, Amount FROM Opportunity WHERE Id = :opportunityId LIMIT 1
        ];

        if (opportunities.isEmpty()) {
            return null;
        }

        return Cue_ScenarioHelper.calculateDiscount(opportunities[0].Amount, tier);
    }

    public static Contact normalizeContact(Contact con) {
        if (con == null) {
            return null;
        }

        con.LastName = Cue_ScenarioHelper.normalizeName(con.LastName);

        if (!Cue_ScenarioHelper.isValidEmail(con.Email)) {
            con.Email = null;
        }

        return con;
    }

    public static List<String> formatAccountsWithChildService(List<Account> accounts, Boolean verbose) {
        Cue_ScenarioChildService child = new Cue_ScenarioChildService(verbose);
        return child.formatAccounts(accounts);
    }

    public static Decimal totalAfterDiscount(List<Opportunity> opportunities, String tier) {
        Cue_ScenarioChildService child = new Cue_ScenarioChildService();
        return child.computeTotal(opportunities, tier);
    }

    // 11. CALLOUT
    @TestVisible
    private static String getEndpointBase() {
        if (Test.isRunningTest()) {
            return 'https://mock.example.com';
        }
        return ENDPOINT_BASE;
    }

    public static String callExternalApi(String path, String method, String body) {
        if (String.isBlank(path)) {
            throw new Cue_ScenarioException('Path is required');
        }

        HttpRequest req = new HttpRequest();
        req.setEndpoint(getEndpointBase() + path);
        req.setMethod(String.isBlank(method) ? 'GET' : method.toUpperCase());
        req.setHeader('Content-Type', 'application/json');
        req.setTimeout(20000);

        if (String.isNotBlank(body) && (req.getMethod() == 'POST' || req.getMethod() == 'PUT')) {
            req.setBody(body);
        }

        HttpResponse res;

        try {
            res = new Http().send(req);
        } catch (CalloutException e) {
            throw new Cue_ScenarioException('Callout failed: ' + e.getMessage());
        }

        Integer status = res.getStatusCode();

        if (status == 200 || status == 201) {
            return res.getBody();
        } else if (status == 404) {
            return null;
        } else if (status >= 500) {
            throw new Cue_ScenarioException('Server error: ' + status);
        }

        throw new Cue_ScenarioException('Unexpected status: ' + status);
    }

    // 12. FUTURE / QUEUEABLE / BATCH ENTRY POINTS
    @future
    public static void updateAccountRatingFuture(Set<Id> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) {
            return;
        }

        List<Account> accounts = [SELECT Id, AnnualRevenue, Rating FROM Account WHERE Id IN :accountIds];

        for (Account acc : accounts) {
            acc.Rating = determineRating(acc.AnnualRevenue);
        }

        try {
            update accounts;
        } catch (DmlException e) {
            System.debug(LoggingLevel.ERROR, 'Rating update failed: ' + e.getMessage());
        }
    }

    @future(callout=true)
    public static void syncAccountsFuture(List<Id> accountIds, String path) {
        if (accountIds == null || accountIds.isEmpty()) {
            return;
        }

        List<Account> accounts = [SELECT Id, Name FROM Account WHERE Id IN :accountIds];

        try {
            callExternalApi(path, 'POST', JSON.serialize(accounts));
        } catch (Cue_ScenarioException e) {
            System.debug(LoggingLevel.ERROR, 'Sync failed: ' + e.getMessage());
        }
    }

    public static Id enqueueAccountProcessing(List<Id> accountIds, String mode) {
        if (accountIds == null || accountIds.isEmpty()) {
            return null;
        }

        String effectiveMode = String.isBlank(mode) ? 'RATING' : mode.toUpperCase();
        return System.enqueueJob(new Cue_ScenarioQueueable(accountIds, effectiveMode));
    }

    public static Id startRatingBatch(String industry, Boolean dryRun, Integer batchSize) {
        Integer size = (batchSize == null || batchSize < 1 || batchSize > 2000) ? 200 : batchSize;
        return Database.executeBatch(new Cue_ScenarioBatch(industry, dryRun), size);
    }

    // 13. INVOCABLE METHOD
    @InvocableMethod(label='Cue Classify Accounts' description='Classifies accounts by revenue and size')
    public static List<String> classifyAccountsInvocable(List<ClassifyRequest> requests) {
        List<String> results = new List<String>();

        if (requests == null || requests.isEmpty()) {
            return results;
        }

        Set<Id> ids = new Set<Id>();

        for (ClassifyRequest request : requests) {
            if (request != null && request.accountId != null) {
                ids.add(request.accountId);
            }
        }

        Map<Id, Account> accountMap = new Map<Id, Account>([
            SELECT Id, Name, AnnualRevenue, NumberOfEmployees, Industry, Type
            FROM Account
            WHERE Id IN :ids
        ]);

        for (ClassifyRequest request : requests) {
            Account acc = (request == null) ? null : accountMap.get(request.accountId);
            String category = classifyAccount(acc);

            if (request != null && request.includeDetails == true && acc != null) {
                results.add(category + ':' + acc.Name);
            } else {
                results.add(category);
            }
        }

        return results;
    }
}