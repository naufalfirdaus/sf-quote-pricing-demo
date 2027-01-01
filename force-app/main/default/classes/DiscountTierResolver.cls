/** Pure tier lookup over Discount_Approval_Threshold__mdt records; no queries, no DML. */
public with sharing class DiscountTierResolver {
    /**
     * Picks the active tier with the smallest Max_Discount_Percent__c that is
     * greater than or equal to the discount. A discount above every tier falls
     * back to the highest tier. Returns null when no active tier exists.
     */
    public static Discount_Approval_Threshold__mdt resolve(
        Decimal discountPercent,
        List<Discount_Approval_Threshold__mdt> thresholds
    ) {
        Discount_Approval_Threshold__mdt match;
        Discount_Approval_Threshold__mdt highest;
        for (Discount_Approval_Threshold__mdt tier : thresholds) {
            if (!isUsable(tier)) {
                continue;
            }
            if (highest == null || tier.Max_Discount_Percent__c > highest.Max_Discount_Percent__c) {
                highest = tier;
            }
            if (tier.Max_Discount_Percent__c < discountPercent) {
                continue;
            }
            if (match == null || tier.Max_Discount_Percent__c < match.Max_Discount_Percent__c) {
                match = tier;
            }
        }
        if (match != null) {
            return match;
        }
        return highest;
    }

    private static Boolean isUsable(Discount_Approval_Threshold__mdt tier) {
        return tier.Active__c == true && tier.Max_Discount_Percent__c != null;
    }
}
