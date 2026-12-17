/**
 * Helper: the business logic, bulk-safe (no SOQL/DML inside loops).
 *
 * "without sharing" on purpose: trigger checks (open opportunities,
 * duplicates) must see ALL records, not only the ones the user can see.
 *
 * Patterns shown here:
 *  - static SOQL with bind variables, IN, LIMIT, aggregate (COUNT / GROUP BY)
 *  - dynamic SOQL with Database.queryWithBinds (optional WHERE conditions)
 *  - if / else if / else, ternary, switch on String
 *  - for-each, index for loop, while loop, continue
 *  - try / catch / custom exception, DmlException, Savepoint + rollback
 *  - Database.insert(list, false) partial success + SaveResult handling
 *  - addError on record and on field
 *  - Schema describe (CRUD check), Limits check, Queueable (async)
 */
public without sharing class AccountTriggerHelper {

    public static final Decimal HIGH_VALUE_REVENUE = 1000000;
    public static final Decimal MID_VALUE_REVENUE  = 100000;

    // Lets tests force the catch block in syncContactCity
    @TestVisible private static Boolean simulateDmlError = false;

    // =====================================================================
    // BEFORE INSERT / BEFORE UPDATE
    // =====================================================================

    /** WHILE loop: trim and collapse repeated spaces: "  Acme   Corp " -> "Acme Corp" */
    public static void normalizeName(Account acc) {
        if (String.isBlank(acc.Name)) {
            return;
        }
        String cleaned = acc.Name.trim();
        while (cleaned.contains('  ')) {
            cleaned = cleaned.replace('  ', ' ');
        }
        acc.Name = cleaned;
    }

    /** Ternary + switch on String + if / else if / else */
    public static void applyDefaults(Account acc) {
        acc.Type = String.isBlank(acc.Type) ? 'Prospect' : acc.Type;

        if (String.isNotBlank(acc.Rating)) {
            return; // the user chose a rating: keep it
        }

        switch on acc.Industry {
            when 'Banking', 'Finance' {
                acc.Rating = 'Hot';
            }
            when 'Technology' {
                acc.Rating = 'Warm';
            }
            when else {
                if (acc.AnnualRevenue != null && acc.AnnualRevenue >= HIGH_VALUE_REVENUE) {
                    acc.Rating = 'Hot';
                } else if (acc.AnnualRevenue != null && acc.AnnualRevenue >= MID_VALUE_REVENUE) {
                    acc.Rating = 'Warm';
                } else {
                    acc.Rating = 'Cold';
                }
            }
        }
    }

    /** try / catch with a custom exception, turned into a user-facing error */
    public static void validate(Account acc) {
        try {
            if (acc.AnnualRevenue != null && acc.AnnualRevenue < 0) {
                throw new AccountTriggerException('Annual Revenue cannot be negative.');
            }
            if (acc.NumberOfEmployees != null && acc.NumberOfEmployees < 0) {
                throw new AccountTriggerException('Employees cannot be negative.');
            }
        } catch (AccountTriggerException e) {
            acc.addError(e.getMessage()); // blocks the save, shows the message
        }
    }

    /** Static SOQL with IN + bind: flag names that already exist (or repeat in this batch) */
    public static void flagDuplicateNames(List<Account> accounts) {
        Set<String> names = new Set<String>();
        for (Account acc : accounts) {
            if (String.isNotBlank(acc.Name)) {
                names.add(acc.Name);
            }
        }
        if (names.isEmpty()) {
            return;
        }

        Set<String> existingNames = new Set<String>();
        for (Account existing : [SELECT Name FROM Account WHERE Name IN :names LIMIT 10000]) {
            existingNames.add(existing.Name.toLowerCase());
        }

        Set<String> seenInBatch = new Set<String>();
        for (Account acc : accounts) {
            if (String.isBlank(acc.Name)) {
                continue;
            }
            String key = acc.Name.toLowerCase();
            if (existingNames.contains(key) || seenInBatch.contains(key)) {
                acc.Description = appendLine(acc.Description, 'Possible duplicate name.');
            }
            seenInBatch.add(key);
        }
    }

    /** Old vs new comparison */
    public static void trackPhoneChange(Account acc, Account oldAcc) {
        if (acc.Phone != oldAcc.Phone) {
            String fromPhone = String.isBlank(oldAcc.Phone) ? 'blank' : oldAcc.Phone;
            acc.Description = appendLine(acc.Description,
                'Phone changed from ' + fromPhone + ' on ' + Date.today().format() + '.');
        }
    }

    /** Field-level addError */
    public static void blockCustomerDowngrade(Account acc, Account oldAcc) {
        if (oldAcc.Type == 'Customer - Direct' && acc.Type == 'Prospect') {
            acc.Type.addError('A direct customer cannot be changed back to Prospect.');
        }
    }

    // =====================================================================
    // BEFORE DELETE
    // =====================================================================

    /** Aggregate SOQL (COUNT + GROUP BY) + Map */
    public static void preventDeleteWithOpenOpps(List<Account> accounts) {
        Set<Id> accountIds = new Map<Id, Account>(accounts).keySet();
        Map<Id, Integer> openOppCount = new Map<Id, Integer>();

        for (AggregateResult ar : [
            SELECT AccountId accId, COUNT(Id) total
            FROM Opportunity
            WHERE AccountId IN :accountIds AND IsClosed = false
            GROUP BY AccountId
        ]) {
            openOppCount.put((Id) ar.get('accId'), (Integer) ar.get('total'));
        }

        for (Account acc : accounts) {
            Integer total = openOppCount.get(acc.Id);
            if (total != null && total > 0) {
                acc.addError('Cannot delete: this account has ' + total + ' open '
                    + (total == 1 ? 'opportunity' : 'opportunities') + '.');
            }
        }
    }

    // =====================================================================
    // AFTER INSERT
    // =====================================================================

    /** Index for loop + CRUD check + partial-success DML */
    public static void createPrimaryContacts(List<Account> accounts) {
        if (!Schema.sObjectType.Contact.isCreateable()) {
            return;
        }

        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < accounts.size(); i++) {
            Account acc = accounts[i];
            // Partners manage their own contacts: skip them
            if (acc.Type == 'Technology Partner' || acc.Type == 'Channel Partner / Reseller') {
                continue;
            }
            contacts.add(new Contact(
                AccountId   = acc.Id,
                LastName    = (acc.Name + ' Primary').left(80),
                Phone       = acc.Phone,
                MailingCity = acc.BillingCity
            ));
        }
        if (contacts.isEmpty()) {
            return;
        }

        // allOrNone = false: one bad Contact does not block the other Accounts
        Database.SaveResult[] results = Database.insert(contacts, false);
        logFailures('Primary Contact', results);
    }

    /** Async work (Queueable) for high-value accounts, with a Limits check */
    public static void enqueueFollowUps(List<Account> accounts) {
        Set<Id> highValueIds = new Set<Id>();
        for (Account acc : accounts) {
            if (acc.AnnualRevenue != null && acc.AnnualRevenue >= HIGH_VALUE_REVENUE) {
                highValueIds.add(acc.Id);
            }
        }
        if (highValueIds.isEmpty()) {
            return;
        }
        if (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) {
            System.debug(LoggingLevel.WARN, 'Queueable limit reached; follow-up tasks skipped.');
            return;
        }
        System.enqueueJob(new AccountFollowUpQueueable(highValueIds));
    }

    // =====================================================================
    // AFTER UPDATE
    // =====================================================================

    /** Dynamic SOQL + Savepoint + try / catch / rollback */
    public static void syncContactCity(Set<Id> accountIds, Map<Id, Account> accountsById) {
        List<String> fields = new List<String>{ 'Id', 'AccountId', 'MailingCity' };
        String soql = 'SELECT ' + String.join(fields, ', ')
                    + ' FROM Contact WHERE AccountId IN :accountIds';
        Map<String, Object> binds = new Map<String, Object>{ 'accountIds' => accountIds };
        List<Contact> contacts = Database.queryWithBinds(soql, binds, AccessLevel.SYSTEM_MODE);

        List<Contact> toUpdate = new List<Contact>();
        for (Contact c : contacts) {
            String newCity = accountsById.get(c.AccountId).BillingCity;
            if (c.MailingCity != newCity) {
                c.MailingCity = newCity;
                toUpdate.add(c);
            }
        }
        if (toUpdate.isEmpty()) {
            return;
        }

        Savepoint sp = Database.setSavepoint();
        try {
            if (Test.isRunningTest() && simulateDmlError) {
                throw new DmlException('Simulated failure');
            }
            update toUpdate;
        } catch (DmlException e) {
            Database.rollback(sp);
            String reason = e.getNumDml() > 0 ? e.getDmlMessage(0) : e.getMessage();
            for (Id accId : accountIds) {
                accountsById.get(accId).addError('Could not update contact cities: ' + reason);
            }
        }
    }

    // =====================================================================
    // AFTER DELETE
    // =====================================================================

    public static void logDeletedAccounts(List<Account> deletedAccounts) {
        List<Task> tasks = new List<Task>();
        for (Account acc : deletedAccounts) {
            tasks.add(new Task(
                OwnerId      = acc.OwnerId,
                Subject      = ('Account deleted: ' + acc.Name).left(255),
                Status       = 'Completed',
                Priority     = 'Normal',
                ActivityDate = Date.today()
            ));
        }
        logFailures('Delete log Task', Database.insert(tasks, false));
    }

    // =====================================================================
    // AFTER UNDELETE
    // =====================================================================

    /** Trigger.new is read-only in after events: update copies, map failures back by Id */
    public static void markRestored(List<Account> restored, Map<Id, Account> restoredById) {
        List<Account> updates = new List<Account>();
        for (Account acc : restored) {
            updates.add(new Account(
                Id = acc.Id,
                Description = appendLine(acc.Description, 'Restored on ' + Date.today().format() + '.')
            ));
        }
        try {
            update updates;
        } catch (DmlException e) {
            for (Integer i = 0; i < e.getNumDml(); i++) {
                restoredById.get(e.getDmlId(i)).addError('Restore note failed: ' + e.getDmlMessage(i));
            }
        }
    }

    // =====================================================================
    // REUSABLE DYNAMIC QUERY (optional filters)
    // =====================================================================

    /**
     * Builds the WHERE clause only from the filters you pass.
     * Values go in as binds (no string concatenation of user input = no SOQL injection).
     */
    public static List<Account> queryAccounts(Set<Id> accountIds, String industry, Decimal minRevenue, Integer maxRows) {
        List<String> conditions = new List<String>();
        Map<String, Object> binds = new Map<String, Object>();

        if (accountIds != null && !accountIds.isEmpty()) {
            conditions.add('Id IN :accountIds');
            binds.put('accountIds', accountIds);
        }
        if (String.isNotBlank(industry)) {
            conditions.add('Industry = :industry');
            binds.put('industry', industry);
        }
        if (minRevenue != null) {
            conditions.add('AnnualRevenue >= :minRevenue');
            binds.put('minRevenue', minRevenue);
        }

        Integer rowLimit = (maxRows == null || maxRows <= 0) ? 200 : Math.min(maxRows, 2000);

        String soql = 'SELECT Id, Name, OwnerId, Industry, AnnualRevenue FROM Account';
        if (!conditions.isEmpty()) {
            soql += ' WHERE ' + String.join(conditions, ' AND ');
        }
        soql += ' ORDER BY AnnualRevenue DESC NULLS LAST LIMIT ' + rowLimit;

        return Database.queryWithBinds(soql, binds, AccessLevel.SYSTEM_MODE);
    }

    // =====================================================================
    // SMALL UTILITIES
    // =====================================================================

    @TestVisible
    private static String appendLine(String existing, String line) {
        String result = String.isBlank(existing) ? line : existing + '\n' + line;
        return result.left(32000); // Description max length
    }

    private static void logFailures(String label, Database.SaveResult[] results) {
        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                continue;
            }
            for (Database.Error err : results[i].getErrors()) {
                System.debug(LoggingLevel.ERROR, label + ' #' + i + ' failed: '
                    + err.getStatusCode() + ' - ' + err.getMessage());
            }
        }
    }
}