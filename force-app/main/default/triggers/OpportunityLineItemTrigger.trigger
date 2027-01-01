trigger OpportunityLineItemTrigger on OpportunityLineItem(
    before insert,
    before update,
    after insert,
    after update,
    after delete
) {
    OpportunityLineItemTriggerHandler.run(Trigger.operationType, Trigger.new, Trigger.old);
}
