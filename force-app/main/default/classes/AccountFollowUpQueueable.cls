/**
 * Async job started from the trigger: creates a follow-up Task
 * for each high-value Account. Runs in its own transaction with fresh limits.
 */
public with sharing class AccountFollowUpQueueable implements Queueable {

    private final Set<Id> accountIds;

    public AccountFollowUpQueueable(Set<Id> accountIds) {
        this.accountIds = accountIds;
    }

    public void execute(QueueableContext context) {
        List<Task> tasks = new List<Task>();
        for (Account acc : AccountTriggerHelper.queryAccounts(
                accountIds, null, AccountTriggerHelper.HIGH_VALUE_REVENUE, 200)) {
            tasks.add(new Task(
                WhatId       = acc.Id,
                OwnerId      = acc.OwnerId,
                Subject      = ('Welcome call: ' + acc.Name).left(255),
                Priority     = 'High',
                Status       = 'Not Started',
                ActivityDate = Date.today().addDays(3)
            ));
        }
        if (!tasks.isEmpty()) {
            insert tasks;
        }
    }
}