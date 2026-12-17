/**
 * Handler: decides WHAT runs for each trigger event.
 * The actual work lives in AccountTriggerHelper.
 *
 * Patterns shown here:
 *  - switch on Trigger.operationType (all 7 events)
 *  - static bypass flag (skip the trigger during data loads / tests)
 *  - static recursion guard (Set<Id>) for after update
 *  - Trigger.new / old / newMap / oldMap, old vs new comparison
 *  - for-each loop, continue, if / else if
 */
public with sharing class AccountTriggerHandler {

    // Static = shared for the whole transaction
    @TestVisible private static Boolean bypassed = false;
    @TestVisible private static Set<Id> processedInAfterUpdate = new Set<Id>();

    private final List<Account> newList;
    private final List<Account> oldList;
    private final Map<Id, Account> newMap;
    private final Map<Id, Account> oldMap;

    public AccountTriggerHandler() {
        newList = (List<Account>) Trigger.new;
        oldList = (List<Account>) Trigger.old;
        newMap  = (Map<Id, Account>) Trigger.newMap;
        oldMap  = (Map<Id, Account>) Trigger.oldMap;
    }

    // ---------- Bypass (e.g. AccountTriggerHandler.bypass(); insert data; clearBypass();) ----------
    public static void bypass()      { bypassed = true; }
    public static void clearBypass() { bypassed = false; }

    public void run() {
        // Guard clauses: do nothing when bypassed or when not called from a trigger
        if (bypassed || !Trigger.isExecuting) {
            return;
        }

        switch on Trigger.operationType {
            when BEFORE_INSERT  { beforeInsert(); }
            when BEFORE_UPDATE  { beforeUpdate(); }
            when BEFORE_DELETE  { beforeDelete(); }
            when AFTER_INSERT   { afterInsert(); }
            when AFTER_UPDATE   { afterUpdate(); }
            when AFTER_DELETE   { afterDelete(); }
            when AFTER_UNDELETE { afterUndelete(); }
        }

        System.debug(LoggingLevel.FINE, 'AccountTrigger ' + Trigger.operationType
            + ' | SOQL used: ' + Limits.getQueries() + '/' + Limits.getLimitQueries()
            + ' | DML used: ' + Limits.getDmlStatements() + '/' + Limits.getLimitDmlStatements());
    }

    // ===================== BEFORE =====================
    // Before triggers: change fields on Trigger.new directly, NO DML needed.

    private void beforeInsert() {
        for (Account acc : newList) {
            AccountTriggerHelper.normalizeName(acc);
            AccountTriggerHelper.applyDefaults(acc);
            AccountTriggerHelper.validate(acc);
        }
        AccountTriggerHelper.flagDuplicateNames(newList); // one bulk SOQL, outside the loop
    }

    private void beforeUpdate() {
        for (Account acc : newList) {
            Account oldAcc = oldMap.get(acc.Id);
            AccountTriggerHelper.normalizeName(acc);
            AccountTriggerHelper.validate(acc);
            AccountTriggerHelper.trackPhoneChange(acc, oldAcc);
            AccountTriggerHelper.blockCustomerDowngrade(acc, oldAcc);
        }
    }

    private void beforeDelete() {
        AccountTriggerHelper.preventDeleteWithOpenOpps(oldList);
    }

    // ===================== AFTER =====================
    // After triggers: records have Ids; Trigger.new is read-only, so change OTHER records with DML.

    private void afterInsert() {
        AccountTriggerHelper.createPrimaryContacts(newList);
        AccountTriggerHelper.enqueueFollowUps(newList);
    }

    private void afterUpdate() {
        Set<Id> cityChangedIds = new Set<Id>();
        List<Account> becameHighValue = new List<Account>();

        for (Account acc : newList) {
            // Recursion guard: process each record only once per transaction
            if (processedInAfterUpdate.contains(acc.Id)) {
                continue;
            }
            processedInAfterUpdate.add(acc.Id);

            Account oldAcc = oldMap.get(acc.Id);

            if (acc.BillingCity != oldAcc.BillingCity) {
                cityChangedIds.add(acc.Id);
            }

            Boolean wasHigh = oldAcc.AnnualRevenue != null && oldAcc.AnnualRevenue >= AccountTriggerHelper.HIGH_VALUE_REVENUE;
            Boolean isHigh  = acc.AnnualRevenue != null && acc.AnnualRevenue >= AccountTriggerHelper.HIGH_VALUE_REVENUE;
            if (!wasHigh && isHigh) {
                becameHighValue.add(acc);
            }
        }

        if (!cityChangedIds.isEmpty()) {
            AccountTriggerHelper.syncContactCity(cityChangedIds, newMap);
        }
        if (!becameHighValue.isEmpty()) {
            AccountTriggerHelper.enqueueFollowUps(becameHighValue);
        }
    }

    private void afterDelete() {
        AccountTriggerHelper.logDeletedAccounts(oldList);
    }

    private void afterUndelete() {
        AccountTriggerHelper.markRestored(newList, newMap);
    }
}