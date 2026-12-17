/**
 * Tests every event and every branch of AccountTrigger.
 * Pattern for each test: Arrange -> Act (inside startTest/stopTest) -> Assert.
 */
@IsTest
private class AccountTriggerTest {

    // ===================== BEFORE INSERT =====================

    @IsTest
    static void beforeInsert_normalizesNameAndSetsDefaults() {
        Account acc = TestDataFactory.newAccount('   Acme    Global   Corp  ');
        acc.Industry = 'Banking';

        Test.startTest();
        insert acc;
        Test.stopTest();

        Account saved = [SELECT Name, Rating, Type FROM Account WHERE Id = :acc.Id];
        Assert.areEqual('Acme Global Corp', saved.Name, 'Name should be trimmed and single-spaced');
        Assert.areEqual('Hot', saved.Rating, 'Banking should be Hot');
        Assert.areEqual('Prospect', saved.Type, 'Blank Type should default to Prospect');
    }

    @IsTest
    static void beforeInsert_ratingFromIndustryAndRevenue() {
        Account tech = TestDataFactory.newAccount('Tech Co');
        tech.Industry = 'Technology';

        Account mid = TestDataFactory.newAccount('Mid Co');
        mid.AnnualRevenue = 200000;

        Account small = TestDataFactory.newAccount('Small Co');

        Account preset = TestDataFactory.newAccount('Preset Co');
        preset.Rating = 'Cold';
        preset.Industry = 'Banking';

        Test.startTest();
        insert new List<Account>{ tech, mid, small, preset };
        Test.stopTest();

        Map<Id, Account> saved = new Map<Id, Account>([
            SELECT Rating FROM Account WHERE Id IN :new List<Id>{ tech.Id, mid.Id, small.Id, preset.Id }
        ]);
        Assert.areEqual('Warm', saved.get(tech.Id).Rating);
        Assert.areEqual('Warm', saved.get(mid.Id).Rating);
        Assert.areEqual('Cold', saved.get(small.Id).Rating);
        Assert.areEqual('Cold', saved.get(preset.Id).Rating, 'A rating the user chose must not be overwritten');
    }

    @IsTest
    static void beforeInsert_blocksNegativeValues() {
        Account badRevenue = TestDataFactory.newAccount('Bad Revenue');
        badRevenue.AnnualRevenue = -1;
        Account badEmployees = TestDataFactory.newAccount('Bad Employees');
        badEmployees.NumberOfEmployees = -5;

        Test.startTest();
        List<Database.SaveResult> results = Database.insert(new List<Account>{ badRevenue, badEmployees }, false);
        Test.stopTest();

        Assert.isFalse(results[0].isSuccess());
        Assert.isTrue(results[0].getErrors()[0].getMessage().contains('Annual Revenue cannot be negative'));
        Assert.isFalse(results[1].isSuccess());
        Assert.isTrue(results[1].getErrors()[0].getMessage().contains('Employees cannot be negative'));
    }

    @IsTest
    static void beforeInsert_flagsDuplicateNames() {
        TestDataFactory.insertAllowingDuplicates(new List<Account>{ TestDataFactory.newAccount('Dup Co') });

        Account second = TestDataFactory.newAccount('Dup Co');
        Test.startTest();
        TestDataFactory.insertAllowingDuplicates(new List<Account>{ second });
        Test.stopTest();

        Account saved = [SELECT Description FROM Account WHERE Id = :second.Id];
        Assert.isTrue(saved.Description.contains('Possible duplicate name'));
    }

    // ===================== AFTER INSERT =====================

    @IsTest
    static void afterInsert_createsPrimaryContact() {
        Account acc = TestDataFactory.newAccount('Contact Co');

        Test.startTest();
        insert acc;
        Test.stopTest();

        List<Contact> contacts = [SELECT LastName, MailingCity, Phone FROM Contact WHERE AccountId = :acc.Id];
        Assert.areEqual(1, contacts.size());
        Assert.areEqual('Contact Co Primary', contacts[0].LastName);
        Assert.areEqual('Ahmedabad', contacts[0].MailingCity);
        Assert.areEqual('9000000000', contacts[0].Phone);
    }

    @IsTest
    static void afterInsert_skipsPartners() {
        Account partner = TestDataFactory.newAccount('Partner Co');
        partner.Type = 'Technology Partner';

        Test.startTest();
        insert partner;
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Contact WHERE AccountId = :partner.Id]);
    }

    @IsTest
    static void afterInsert_highValueQueuesFollowUpTask() {
        Account big = TestDataFactory.newAccount('Big Co');
        big.AnnualRevenue = 5000000;

        Test.startTest();
        insert big;
        Test.stopTest(); // queueable runs here

        List<Task> tasks = [SELECT Subject, Priority FROM Task WHERE WhatId = :big.Id];
        Assert.areEqual(1, tasks.size());
        Assert.areEqual('Welcome call: Big Co', tasks[0].Subject);
        Assert.areEqual('High', tasks[0].Priority);
        Assert.areEqual('Hot', [SELECT Rating FROM Account WHERE Id = :big.Id].Rating);
    }

    // ===================== BEFORE UPDATE =====================

    @IsTest
    static void beforeUpdate_tracksPhoneChange() {
        Account acc = TestDataFactory.newAccount('Phone Co');
        insert acc;

        Test.startTest();
        acc.Phone = '9111111111';
        update acc;
        Test.stopTest();

        String description = [SELECT Description FROM Account WHERE Id = :acc.Id].Description;
        Assert.isTrue(description.contains('Phone changed from 9000000000'));
    }

    @IsTest
    static void beforeUpdate_phoneChangeFromBlank() {
        Account acc = TestDataFactory.newAccount('No Phone Co');
        acc.Phone = null;
        insert acc;

        Test.startTest();
        acc.Phone = '9222222222';
        update acc;
        Test.stopTest();

        Assert.isTrue([SELECT Description FROM Account WHERE Id = :acc.Id].Description.contains('from blank'));
    }

    @IsTest
    static void beforeUpdate_blocksCustomerToProspect() {
        Account acc = TestDataFactory.newAccount('Customer Co');
        acc.Type = 'Customer - Direct';
        insert acc;

        Test.startTest();
        acc.Type = 'Prospect';
        Database.SaveResult result = Database.update(acc, false);
        Test.stopTest();

        Assert.isFalse(result.isSuccess());
        Assert.isTrue(result.getErrors()[0].getMessage().contains('cannot be changed back to Prospect'));
    }

    // ===================== AFTER UPDATE =====================

    @IsTest
    static void afterUpdate_syncsContactCity() {
        Account acc = TestDataFactory.newAccount('City Co');
        insert acc;

        Test.startTest();
        acc.BillingCity = 'Surat';
        update acc;
        Test.stopTest();

        Assert.areEqual('Surat', [SELECT MailingCity FROM Contact WHERE AccountId = :acc.Id].MailingCity);
        Assert.isTrue(AccountTriggerHandler.processedInAfterUpdate.contains(acc.Id), 'Recursion guard should record the Id');
    }

    @IsTest
    static void afterUpdate_recursionGuardSkipsSecondUpdate() {
        Account acc = TestDataFactory.newAccount('Guard Co');
        insert acc;

        Test.startTest();
        acc.BillingCity = 'Surat';
        update acc;
        acc.BillingCity = 'Rajkot';
        update acc; // same transaction: guard skips the after-update logic
        Test.stopTest();

        Assert.areEqual('Surat', [SELECT MailingCity FROM Contact WHERE AccountId = :acc.Id].MailingCity);
    }

    @IsTest
    static void afterUpdate_rollsBackAndShowsErrorWhenContactUpdateFails() {
        Account acc = TestDataFactory.newAccount('Fail Co');
        insert acc;
        AccountTriggerHelper.simulateDmlError = true;

        Test.startTest();
        acc.BillingCity = 'Vadodara';
        Database.SaveResult result = Database.update(acc, false);
        Test.stopTest();

        Assert.isFalse(result.isSuccess());
        Assert.isTrue(result.getErrors()[0].getMessage().contains('Could not update contact cities'));
        Assert.areEqual('Ahmedabad', [SELECT BillingCity FROM Account WHERE Id = :acc.Id].BillingCity);
    }

    @IsTest
    static void afterUpdate_becomingHighValueQueuesTask() {
        Account acc = TestDataFactory.newAccount('Growing Co');
        acc.AnnualRevenue = 50000;
        insert acc;

        Test.startTest();
        acc.AnnualRevenue = 2000000;
        update acc;
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM Task WHERE WhatId = :acc.Id AND Subject LIKE 'Welcome call:%']);
    }

    // ===================== BEFORE DELETE =====================

    @IsTest
    static void beforeDelete_blockedWhenOpenOpportunityExists() {
        Account acc = TestDataFactory.newAccount('Deal Co');
        insert acc;
        insert TestDataFactory.newOpenOpportunity(acc.Id);

        Test.startTest();
        Database.DeleteResult result = Database.delete(acc, false);
        Test.stopTest();

        Assert.isFalse(result.isSuccess());
        Assert.isTrue(result.getErrors()[0].getMessage().contains('1 open opportunity'));
    }

    @IsTest
    static void beforeDelete_pluralMessageForManyOpportunities() {
        Account acc = TestDataFactory.newAccount('Many Deals Co');
        insert acc;
        insert new List<Opportunity>{
            TestDataFactory.newOpenOpportunity(acc.Id),
            TestDataFactory.newOpenOpportunity(acc.Id)
        };

        Test.startTest();
        Database.DeleteResult result = Database.delete(acc, false);
        Test.stopTest();

        Assert.isTrue(result.getErrors()[0].getMessage().contains('2 open opportunities'));
    }

    // ===================== AFTER DELETE / AFTER UNDELETE =====================

    @IsTest
    static void afterDelete_logsTask() {
        Account acc = TestDataFactory.newAccount('Gone Co');
        insert acc;

        Test.startTest();
        delete acc;
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM Task WHERE Subject = 'Account deleted: Gone Co']);
    }

    @IsTest
    static void afterUndelete_marksRestored() {
        Account acc = TestDataFactory.newAccount('Back Co');
        insert acc;
        delete acc;

        Test.startTest();
        undelete acc;
        Test.stopTest();

        Assert.isTrue([SELECT Description FROM Account WHERE Id = :acc.Id].Description.contains('Restored on'));
    }

    // ===================== BULK / LIMITS =====================

    @IsTest
    static void bulk_200RecordsStayWithinLimits() {
        List<Account> accounts = TestDataFactory.newAccounts(200, 'Bulk');

        Test.startTest();
        insert accounts;
        for (Account acc : accounts) {
            acc.BillingCity = 'Surat';
        }
        update accounts;
        Integer queriesUsed = Limits.getQueries();
        Test.stopTest();

        Assert.areEqual(200, [SELECT COUNT() FROM Contact WHERE Account.Name LIKE 'Bulk %']);
        Assert.areEqual(200, [SELECT COUNT() FROM Contact WHERE Account.Name LIKE 'Bulk %' AND MailingCity = 'Surat']);
        Assert.isTrue(queriesUsed < 10, 'Trigger must be bulkified; queries used: ' + queriesUsed);
    }

    // ===================== BYPASS / GUARDS =====================

    @IsTest
    static void bypass_skipsAllLogic() {
        Account acc = TestDataFactory.newAccount('  Bypass   Co ');

        Test.startTest();
        AccountTriggerHandler.bypass();
        insert acc;
        AccountTriggerHandler.clearBypass();
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Contact WHERE AccountId = :acc.Id]);
        Assert.isNull([SELECT Rating FROM Account WHERE Id = :acc.Id].Rating);
    }

    @IsTest
    static void handler_doesNothingOutsideTrigger() {
        Test.startTest();
        new AccountTriggerHandler().run(); // Trigger.isExecuting is false here
        Test.stopTest();
        Assert.areEqual(0, [SELECT COUNT() FROM Account]);
    }

    // ===================== HELPER UNIT TESTS =====================

    @IsTest
    static void queryAccounts_dynamicFilters() {
        Account a1 = TestDataFactory.newAccount('Tech Big');
        a1.Industry = 'Technology';
        a1.AnnualRevenue = 900000;
        Account a2 = TestDataFactory.newAccount('Tech Small');
        a2.Industry = 'Technology';
        a2.AnnualRevenue = 10000;
        Account a3 = TestDataFactory.newAccount('Retail Big');
        a3.Industry = 'Retail';
        a3.AnnualRevenue = 900000;
        insert new List<Account>{ a1, a2, a3 };

        Test.startTest();
        List<Account> filtered = AccountTriggerHelper.queryAccounts(null, 'Technology', 50000, 10);
        List<Account> byIds = AccountTriggerHelper.queryAccounts(new Set<Id>{ a2.Id, a3.Id }, null, null, null);
        List<Account> all = AccountTriggerHelper.queryAccounts(null, null, null, 0);
        Test.stopTest();

        Assert.areEqual(1, filtered.size());
        Assert.areEqual(a1.Id, filtered[0].Id);
        Assert.areEqual(2, byIds.size());
        Assert.areEqual(3, all.size());
    }

    @IsTest
    static void normalizeName_ignoresBlank() {
        Account acc = new Account(Name = null);
        AccountTriggerHelper.normalizeName(acc);
        Assert.isNull(acc.Name);
    }

    @IsTest
    static void appendLine_addsNewLine() {
        Assert.areEqual('a', AccountTriggerHelper.appendLine(null, 'a'));
        Assert.areEqual('a\nb', AccountTriggerHelper.appendLine('a', 'b'));
    }
}