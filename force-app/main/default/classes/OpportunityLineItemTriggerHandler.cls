/**
 * Routes OpportunityLineItem trigger events to QuotePricingService.
 *
 * Recursion: the roll-up only updates Opportunity, and no trigger on
 * Opportunity touches line items, so the roll-up cannot re-enter this
 * trigger. A static "already ran" guard is deliberately NOT used: it would
 * skip legitimate second recalculations in the same transaction.
 */
public with sharing class OpportunityLineItemTriggerHandler {
    public static void run(
        System.TriggerOperation operation,
        List<OpportunityLineItem> newRecords,
        List<OpportunityLineItem> oldRecords
    ) {
        switch on operation {
            when BEFORE_INSERT, BEFORE_UPDATE {
                QuotePricingService.validateDiscounts(newRecords);
            }
            when AFTER_INSERT, AFTER_UPDATE {
                QuotePricingService.recalculate(collectOpportunityIds(newRecords, oldRecords));
            }
            when AFTER_DELETE {
                QuotePricingService.recalculate(collectOpportunityIds(oldRecords, null));
            }
        }
    }

    private static Set<Id> collectOpportunityIds(
        List<OpportunityLineItem> primary,
        List<OpportunityLineItem> secondary
    ) {
        Set<Id> opportunityIds = new Set<Id>();
        for (OpportunityLineItem line : primary) {
            opportunityIds.add(line.OpportunityId);
        }
        if (secondary != null) {
            for (OpportunityLineItem line : secondary) {
                opportunityIds.add(line.OpportunityId);
            }
        }
        return opportunityIds;
    }
}
