/**
 * Read-only controller for the quotePricingSummary LWC.
 * Never writes: when the approval tiers changed since the last roll-up, it only flags isOutOfDate
 * and shows the status the next recalculation would produce.
 * All queries run WITH USER_MODE so sharing, CRUD and FLS of the running user apply.
 */
public with sharing class QuotePricingController {
    public static final String ERROR_ID_REQUIRED = 'Opportunity Id is required.';
    public static final String ERROR_NOT_FOUND = 'Opportunity not found or you do not have access to it.';
    public static final String ERROR_NO_ACCESS = 'You do not have access to the pricing data of this opportunity.';

    public class LineDto {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String productName;
        @AuraEnabled
        public Decimal quantity;
        @AuraEnabled
        public Decimal listPrice;
        @AuraEnabled
        public Decimal discountPercent;
        @AuraEnabled
        public Decimal netPrice;
    }

    public class SummaryDto {
        @AuraEnabled
        public List<LineDto> lines = new List<LineDto>();
        @AuraEnabled
        public Decimal totalListPrice;
        @AuraEnabled
        public Decimal totalNetPrice;
        @AuraEnabled
        public Decimal discountPercent;
        @AuraEnabled
        public String approvalLevel;
        @AuraEnabled
        public Boolean requiresApproval;
        @AuraEnabled
        public String discountStatus;
        @AuraEnabled
        public String effectiveStatus;
        @AuraEnabled
        public Boolean isOutOfDate = false;
    }

    @AuraEnabled(cacheable=true)
    public static SummaryDto getPricingSummary(Id opportunityId) {
        if (opportunityId == null) {
            throw auraError(ERROR_ID_REQUIRED);
        }

        List<Opportunity> opportunities;
        List<OpportunityLineItem> lines;
        try {
            opportunities = queryOpportunity(opportunityId);
            lines = queryLines(opportunityId);
        } catch (QueryException e) {
            // Field names go to the debug log only; the user sees the generic no-access message.
            System.debug(LoggingLevel.WARN, 'Pricing summary query blocked. Inaccessible fields: ' + e.getInaccessibleFields());
            throw auraError(ERROR_NO_ACCESS);
        }
        if (opportunities.isEmpty()) {
            throw auraError(ERROR_NOT_FOUND);
        }

        QuotePricingService.PricingResult pricing = QuotePricingService.summarize(
            lines,
            QuotePricingService.getThresholds()
        );
        SummaryDto summary = new SummaryDto();
        summary.totalListPrice = pricing.totalListPrice;
        summary.totalNetPrice = pricing.totalNetPrice;
        summary.discountPercent = pricing.discountPercent;
        summary.approvalLevel = pricing.approvalLevel;
        summary.requiresApproval = pricing.requiresApproval;
        Opportunity stored = opportunities[0];
        summary.discountStatus = stored.Discount_Status__c;
        // A never-priced opportunity (no lines, nothing stored) has nothing to be out of date.
        Boolean neverPriced =
            lines.isEmpty() && stored.Total_Discount_Percent__c == null && stored.Required_Approval_Level__c == null;
        summary.isOutOfDate = !neverPriced && !QuotePricingService.isStoredInSync(stored, pricing);
        // Same rule the roll-up would apply on its next run, so badge and status never disagree.
        summary.effectiveStatus = neverPriced
            ? stored.Discount_Status__c
            : QuotePricingService.nextStatus(stored, pricing);
        for (OpportunityLineItem line : lines) {
            LineDto dto = new LineDto();
            dto.id = line.Id;
            dto.productName = line.Product2.Name;
            dto.quantity = line.Quantity;
            dto.listPrice = line.ListPrice;
            dto.discountPercent = line.Discount;
            dto.netPrice = line.TotalPrice;
            summary.lines.add(dto);
        }
        return summary;
    }

    // The two queries live in package-visible methods so the field-access test runs exactly what the controller runs.
    @TestVisible
    private static List<Opportunity> queryOpportunity(Id opportunityId) {
        return [
            SELECT Id, Total_Discount_Percent__c, Required_Approval_Level__c, Discount_Status__c
            FROM Opportunity
            WHERE Id = :opportunityId
            WITH USER_MODE
            LIMIT 1
        ];
    }

    @TestVisible
    private static List<OpportunityLineItem> queryLines(Id opportunityId) {
        return [
            SELECT Id, Product2.Name, Quantity, ListPrice, Discount, TotalPrice
            FROM OpportunityLineItem
            WHERE OpportunityId = :opportunityId
            WITH USER_MODE
            ORDER BY CreatedDate, Id
        ];
    }

    // setMessage makes getMessage() return the text the client sees (also in tests)
    private static AuraHandledException auraError(String message) {
        AuraHandledException error = new AuraHandledException(message);
        error.setMessage(message);
        return error;
    }
}
