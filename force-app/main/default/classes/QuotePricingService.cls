/**
 * Pricing and discount-approval rules for opportunities.
 *
 * - validateDiscounts: rejects line discounts outside 0..100.
 * - recalculate: rolls the line items of each opportunity up into
 *   Total_Discount_Percent__c, Required_Approval_Level__c and Discount_Status__c.
 * - summarize: pure calculation shared by the roll-up and the LWC controller.
 *
 * Approval tiers come from Discount_Approval_Threshold__mdt (never hardcoded).
 * The roll-up is system-maintained data, so it is written in system mode
 * (sharing is still enforced by "with sharing"); the read-only LWC controller
 * uses USER_MODE instead.
 */
public with sharing class QuotePricingService {
    public static final String STATUS_NOT_REQUIRED = 'Not Required';
    public static final String STATUS_PENDING = 'Pending Approval';
    public static final String STATUS_APPROVED = 'Approved';
    public static final String STATUS_REJECTED = 'Rejected';
    public static final String LEVEL_NOT_CONFIGURED = 'Not configured';
    public static final String ERROR_DISCOUNT_RANGE = 'Discount must be between 0 and 100 percent.';

    public class PricingResult {
        public Decimal totalListPrice = 0;
        public Decimal totalNetPrice = 0;
        public Decimal discountPercent = 0;
        public String approvalLevel;
        public Boolean requiresApproval = false;
    }

    public static void validateDiscounts(List<OpportunityLineItem> lines) {
        for (OpportunityLineItem line : lines) {
            if (line.Discount != null && (line.Discount < 0 || line.Discount > 100)) {
                line.addError(ERROR_DISCOUNT_RANGE);
            }
        }
    }

    public static List<Discount_Approval_Threshold__mdt> getThresholds() {
        return Discount_Approval_Threshold__mdt.getAll().values();
    }

    /**
     * Totals list price vs. net price and computes the list-price weighted
     * average discount for one opportunity's line items.
     */
    public static PricingResult summarize(
        List<OpportunityLineItem> lines,
        List<Discount_Approval_Threshold__mdt> thresholds
    ) {
        Decimal listTotal = 0;
        Decimal netTotal = 0;
        Decimal weightedDiscount = 0;
        for (OpportunityLineItem line : lines) {
            Decimal lineDiscount = orZero(line.Discount);
            Decimal lineList = orZero(line.ListPrice) * orZero(line.Quantity);
            Decimal lineNet;
            if (line.TotalPrice != null) {
                lineNet = line.TotalPrice;
            } else {
                lineNet = lineList * (100 - lineDiscount) / 100;
            }
            listTotal += lineList;
            netTotal += lineNet;
            weightedDiscount += lineList * lineDiscount;
        }

        PricingResult result = new PricingResult();
        result.totalListPrice = listTotal;
        result.totalNetPrice = netTotal;
        if (listTotal > 0) {
            result.discountPercent = weightedDiscount.divide(listTotal, 2, RoundingMode.HALF_UP);
        }

        Discount_Approval_Threshold__mdt tier = DiscountTierResolver.resolve(result.discountPercent, thresholds);
        if (tier == null) {
            result.approvalLevel = LEVEL_NOT_CONFIGURED;
            result.requiresApproval = true;
        } else {
            result.approvalLevel = tier.Approval_Level__c;
            result.requiresApproval = tier.Requires_Approval__c == true;
        }
        return result;
    }

    public static void recalculate(Set<Id> opportunityIds) {
        if (opportunityIds == null || opportunityIds.isEmpty()) {
            return;
        }
        Map<Id, List<OpportunityLineItem>> linesByOpportunity = loadLines(opportunityIds);
        Map<Id, Opportunity> existingById = new Map<Id, Opportunity>(
            [
                SELECT Id, Total_Discount_Percent__c, Required_Approval_Level__c, Discount_Status__c
                FROM Opportunity
                WHERE Id IN :opportunityIds
                WITH SYSTEM_MODE
            ]
        );

        List<Discount_Approval_Threshold__mdt> thresholds = getThresholds();
        List<Opportunity> changed = new List<Opportunity>();
        for (Opportunity existing : existingById.values()) {
            PricingResult result = summarize(linesByOpportunity.get(existing.Id), thresholds);
            Opportunity change = buildUpdate(existing, result);
            if (change != null) {
                changed.add(change);
            }
        }
        if (!changed.isEmpty()) {
            update as system changed;
        }
    }

    private static Map<Id, List<OpportunityLineItem>> loadLines(Set<Id> opportunityIds) {
        Map<Id, List<OpportunityLineItem>> linesByOpportunity = new Map<Id, List<OpportunityLineItem>>();
        for (Id opportunityId : opportunityIds) {
            linesByOpportunity.put(opportunityId, new List<OpportunityLineItem>());
        }
        for (OpportunityLineItem line : [
            SELECT Id, OpportunityId, ListPrice, Quantity, Discount, TotalPrice
            FROM OpportunityLineItem
            WHERE OpportunityId IN :opportunityIds
            WITH SYSTEM_MODE
        ]) {
            linesByOpportunity.get(line.OpportunityId).add(line);
        }
        return linesByOpportunity;
    }

    // Returns null when the stored values already match, so unchanged opportunities are not updated.
    private static Opportunity buildUpdate(Opportunity existing, PricingResult result) {
        String status = nextStatus(existing, result);
        Boolean unchanged =
            sameValue(existing.Total_Discount_Percent__c, result.discountPercent) &&
            existing.Required_Approval_Level__c == result.approvalLevel &&
            existing.Discount_Status__c == status;
        if (unchanged) {
            return null;
        }
        return new Opportunity(
            Id = existing.Id,
            Total_Discount_Percent__c = result.discountPercent,
            Required_Approval_Level__c = result.approvalLevel,
            Discount_Status__c = status
        );
    }

    /**
     * No approval needed -> Not Required. Approval needed -> Pending Approval,
     * unless the discount and level are unchanged and a decision already exists.
     */
    public static String nextStatus(Opportunity existing, PricingResult result) {
        if (!result.requiresApproval) {
            return STATUS_NOT_REQUIRED;
        }
        Boolean unchanged = isStoredInSync(existing, result);
        // restricted picklist: any value other than blank / Not Required is a live decision
        Boolean hasState =
            String.isNotBlank(existing.Discount_Status__c) && existing.Discount_Status__c != STATUS_NOT_REQUIRED;
        if (unchanged && hasState) {
            return existing.Discount_Status__c;
        }
        return STATUS_PENDING;
    }

    // True when the stored roll-up percent and level equal a fresh calculation.
    public static Boolean isStoredInSync(Opportunity existing, PricingResult result) {
        return sameValue(existing.Total_Discount_Percent__c, result.discountPercent) &&
            existing.Required_Approval_Level__c == result.approvalLevel;
    }

    public static Boolean sameValue(Decimal left, Decimal right) {
        if (left == null || right == null) {
            return false;
        }
        return left == right;
    }

    private static Decimal orZero(Decimal value) {
        if (value == null) {
            return 0;
        }
        return value;
    }
}
