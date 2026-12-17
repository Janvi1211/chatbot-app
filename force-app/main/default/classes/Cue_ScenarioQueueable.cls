/**
 * Queueable Apex: AllowsCallouts, overloaded constructor, switch on mode, try/catch,
 * chaining (Test.isRunningTest guard), Finalizer (inner class).
 */
public with sharing class Cue_ScenarioQueueable implements Queueable, Database.AllowsCallouts {

    private List<Id> accountIds;
    private String mode;
    private Integer attempt;

    public Cue_ScenarioQueueable(List<Id> accountIds, String mode) {
        this(accountIds, mode, 1);
    }

    public Cue_ScenarioQueueable(List<Id> accountIds, String mode, Integer attempt) {
        this.accountIds = accountIds;
        this.mode = mode;
        this.attempt = attempt == null ? 1 : attempt;
    }

    public void execute(QueueableContext context) {
        //System.attachFinalizer(new QueueableFinalizer(accountIds));

        if (accountIds == null || accountIds.isEmpty()) {
            return;
        }

        try {
            switch on mode {
                when 'RATING' {
                    updateRatings();
                }
                when 'SYNC' {
                    syncToExternal();
                }
                when 'CLEANUP' {
                    cleanup();
                }
                when else {
                    throw new Cue_ScenarioException('Unsupported mode: ' + mode);
                }
            }
        } catch (Cue_ScenarioException e) {
            System.debug(LoggingLevel.WARN, 'Queueable validation: ' + e.getMessage());
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Queueable failed: ' + e.getMessage());
        }
    }

    private void updateRatings() {
        List<Account> accounts = [SELECT Id, AnnualRevenue, Rating FROM Account WHERE Id IN :accountIds];
        List<Account> toUpdate = new List<Account>();

        for (Account acc : accounts) {
            String newRating = Cue_ScenarioDemoService.determineRating(acc.AnnualRevenue);

            if (acc.Rating != newRating) {
                acc.Rating = newRating;
                toUpdate.add(acc);
            }
        }

        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    private void syncToExternal() {
        List<Account> accounts = [SELECT Id, Name FROM Account WHERE Id IN :accountIds LIMIT 50];
        List<Id> failed = new List<Id>();

        for (Account acc : accounts) {
            try {
                String response = Cue_ScenarioDemoService.callExternalApi('/accounts', 'POST', JSON.serialize(acc));

                if (response == null) {
                    failed.add(acc.Id);
                }
            } catch (Cue_ScenarioException e) {
                failed.add(acc.Id);
            }
        }

        // Test context ma queueable chaining allowed nathi
        if (!failed.isEmpty() && attempt < 3 && !Test.isRunningTest()) {
            System.enqueueJob(new Cue_ScenarioQueueable(failed, mode, attempt + 1));
        }
    }

    private void cleanup() {
        List<Task> tasks = [
            SELECT Id FROM Task
            WHERE WhatId IN :accountIds AND IsClosed = false AND Subject LIKE 'Cue Scenario%'
        ];

        if (!tasks.isEmpty()) {
            delete tasks;
        }
    }

    public class QueueableFinalizer implements Finalizer {
        private List<Id> processedIds;

        public QueueableFinalizer(List<Id> processedIds) {
            this.processedIds = processedIds;
        }

        public void execute(FinalizerContext context) {
            if (context.getResult() == ParentJobResult.SUCCESS) {
                System.debug('Queueable completed for ' + (processedIds == null ? 0 : processedIds.size()) + ' accounts');
            } else {
                System.debug(LoggingLevel.ERROR, 'Queueable failed: ' + String.valueOf(context.getException()));
            }
        }
    }
}