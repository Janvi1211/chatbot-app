/**
 * ONE trigger per object, ALL events, ZERO logic.
 * Everything is delegated to AccountTriggerHandler so the logic is
 * testable, reusable and runs in a predictable order.
 */
trigger AccountTrigger on Account (
    before insert, before update, before delete,
    after insert, after update, after delete, after undelete
) {
    new AccountTriggerHandler().run();
}