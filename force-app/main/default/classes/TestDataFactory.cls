/** Builds test records in one place so every test uses the same valid data. */
@IsTest
public class TestDataFactory {

    public static Account newAccount(String name) {
        return new Account(
            Name        = name,
            BillingCity = 'Ahmedabad',
            Phone       = '9000000000'
        );
    }

    public static List<Account> newAccounts(Integer count, String prefix) {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < count; i++) {
            accounts.add(newAccount(prefix + ' ' + i));
        }
        return accounts;
    }

    public static Opportunity newOpenOpportunity(Id accountId) {
        return new Opportunity(
            Name      = 'Open Deal',
            AccountId = accountId,
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30)
        );
    }

    /** Inserts even if the org's duplicate rules would warn about it. */
    public static void insertAllowingDuplicates(List<SObject> records) {
        Database.DMLOptions dml = new Database.DMLOptions();
        dml.DuplicateRuleHeader.allowSave = true;
        dml.DuplicateRuleHeader.runAsCurrentUser = true;
        Database.insert(records, dml);
    }
}