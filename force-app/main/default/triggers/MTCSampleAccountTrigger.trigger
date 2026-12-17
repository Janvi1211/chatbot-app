trigger MTCSampleAccountTrigger on Account (before insert, before update, before delete, after undelete) {
    if (Trigger.isBefore && (Trigger.isInsert || Trigger.isUpdate)) {
        for (Account acc : Trigger.new) {
            if (acc.Industry == 'Banking') {
                acc.Rating = 'Hot';
            }
        }
    }
}