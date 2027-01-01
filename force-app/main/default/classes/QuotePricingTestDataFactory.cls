/**
 * Builds the records used by the quote pricing tests. Everything is created in
 * the test transaction; no org data is read (no SeeAllData).
 */
@IsTest
public class QuotePricingTestDataFactory {
    public static final String PRODUCT_NAME = 'Demo Widget';

    // Loaded once per test transaction so that building 200 lines costs a single query.
    private static Id cachedEntryId;

    public static PricebookEntry createPricebookEntry(Decimal listPrice) {
        Product2 product = new Product2(Name = PRODUCT_NAME, IsActive = true);
        insert product;
        PricebookEntry entry = new PricebookEntry(
            Pricebook2Id = Test.getStandardPricebookId(),
            Product2Id = product.Id,
            UnitPrice = listPrice,
            IsActive = true
        );
        insert entry;
        return entry;
    }

    public static Id loadPricebookEntryId() {
        if (cachedEntryId == null) {
            cachedEntryId = [SELECT Id FROM PricebookEntry WHERE Product2.Name = :PRODUCT_NAME LIMIT 1].Id;
        }
        return cachedEntryId;
    }

    public static List<Opportunity> buildOpportunities(Integer count) {
        List<Opportunity> opportunities = new List<Opportunity>();
        for (Integer i = 0; i < count; i++) {
            opportunities.add(
                new Opportunity(
                    Name = 'Demo Opportunity ' + i,
                    StageName = 'Prospecting',
                    CloseDate = Date.today().addDays(30),
                    Pricebook2Id = Test.getStandardPricebookId()
                )
            );
        }
        return opportunities;
    }

    // UnitPrice is left empty on purpose: Salesforce derives it from ListPrice and Discount.
    public static OpportunityLineItem buildLine(
        Id opportunityId,
        Decimal quantity,
        Decimal discount
    ) {
        return new OpportunityLineItem(
            OpportunityId = opportunityId,
            PricebookEntryId = loadPricebookEntryId(),
            Quantity = quantity,
            Discount = discount
        );
    }
}
