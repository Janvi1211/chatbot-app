/**
 * Batch Apex: Stateful, AllowsCallouts, overloaded constructor, dynamic QueryLocator,
 * partial DML (SaveResult), try/catch, finish() ma AsyncApexJob query + email + queueable chain.
 */
public with sharing class Cue_ScenarioBatch implements Database.Batchable<SObject>, Database.Stateful, Database.AllowsCallouts {

    private String industryFilter;
    private Boolean dryRun;

    public Integer processedCount = 0;
    public Integer failedCount = 0;
    public List<String> errorMessages = new List<String>();
    public List<Id> failedIds = new List<Id>();

    public Cue_ScenarioBatch() {
        this(null, false);
    }

    public Cue_ScenarioBatch(String industryFilter, Boolean dryRun) {
        this.industryFilter = industryFilter;
        this.dryRun = dryRun == true;
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        String industry = industryFilter;
        String query = 'SELECT Id, Name, Industry, AnnualRevenue, Rating FROM Account';

        if (String.isNotBlank(industry)) {
            query += ' WHERE Industry = :industry';
        }

        query += ' ORDER BY Name';
        return Database.getQueryLocator(query);
    }

    public void execute(Database.BatchableContext bc, List<SObject> scope) {
        List<Account> accountsToUpdate = new List<Account>();

        for (SObject record : scope) {
            Account acc = (Account) record;
            String newRating = Cue_ScenarioDemoService.determineRating(acc.AnnualRevenue);

            if (acc.Rating != newRating) {
                acc.Rating = newRating;
                accountsToUpdate.add(acc);
            }

            processedCount++;
        }

        if (dryRun || accountsToUpdate.isEmpty()) {
            return;
        }

        try {
            Database.SaveResult[] results = Database.update(accountsToUpdate, false);

            for (Integer i = 0; i < results.size(); i++) {
                if (!results[i].isSuccess()) {
                    failedCount++;
                    failedIds.add(accountsToUpdate[i].Id);

                    for (Database.Error err : results[i].getErrors()) {
                        errorMessages.add(accountsToUpdate[i].Id + ': ' + err.getMessage());
                    }
                }
            }
        } catch (Exception e) {
            failedCount += accountsToUpdate.size();
            errorMessages.add('Batch execute failed: ' + e.getMessage());

            for (Account acc : accountsToUpdate) {
                failedIds.add(acc.Id);
            }
        }
    }

    public void finish(Database.BatchableContext bc) {
        AsyncApexJob job = [
            SELECT Id, Status, NumberOfErrors, JobItemsProcessed, TotalJobItems
            FROM AsyncApexJob
            WHERE Id = :bc.getJobId()
        ];

        String summary = 'Processed=' + processedCount + ', Failed=' + failedCount + ', Status=' + job.Status;

        if (failedCount > 0 || job.NumberOfErrors > 0) {
            sendSummaryEmail(summary);

            if (!failedIds.isEmpty() && !dryRun) {
                System.enqueueJob(new Cue_ScenarioQueueable(failedIds, 'RATING'));
            }
        } else {
            System.debug(summary);
        }
    }

    private void sendSummaryEmail(String summary) {
        try {
            Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
            mail.setToAddresses(new List<String>{ UserInfo.getUserEmail() });
            mail.setSubject('Cue Scenario Batch Summary');
            mail.setPlainTextBody(summary + '\n' + String.join(errorMessages, '\n'));
            Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ mail });
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Email failed: ' + e.getMessage());
        }
    }
}