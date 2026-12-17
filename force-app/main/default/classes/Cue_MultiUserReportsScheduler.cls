global class Cue_MultiUserReportsScheduler implements Schedulable{
    global void execute(SchedulableContext ctx){
        Database.executeBatch(new Cue_MultiUserReportsBatch(),200);
    }
}