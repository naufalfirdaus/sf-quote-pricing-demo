/**
 * Builds the records used by the quote pricing tests. Everything is created in
 * the test transaction; no org data is read (no SeeAllData).
 *
 * API 67.0+ runs DML and SOQL in user mode by default, and the running user of a
 * validation run need not hold FLS on every standard field (e.g. OpportunityLineItem.Discount).
 * Fixture DML therefore uses "as system" and fixture queries WITH SYSTEM_MODE explicitly;
 * access of the real user is tested only through QuotePricingController (USER_MODE).
 */
@IsTest
public class QuotePricingTestDataFactory {
    public static final String PRODUCT_NAME = 'Demo Widget';

    // Loaded once per test transaction so that building 200 lines costs a single query.
    private static PricebookEntry cachedEntry;

    public static PricebookEntry createPricebookEntry(Decimal listPrice) {
        Product2 product = new Product2(Name = PRODUCT_NAME, IsActive = true);
        insert as system product;
        PricebookEntry entry = new PricebookEntry(
            Pricebook2Id = Test.getStandardPricebookId(),
            Product2Id = product.Id,
            UnitPrice = listPrice,
            IsActive = true
        );
        insert as system entry;
        return entry;
    }

    private static PricebookEntry loadPricebookEntry() {
        if (cachedEntry == null) {
            cachedEntry = [SELECT Id, UnitPrice FROM PricebookEntry WHERE Product2.Name = :PRODUCT_NAME WITH SYSTEM_MODE LIMIT 1];
        }
        return cachedEntry;
    }

    public static Id loadPricebookEntryId() {
        return loadPricebookEntry().Id;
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

    // UnitPrice is the list price of the pricebook entry. With Discount set, the platform derives
    // TotalPrice = UnitPrice * Quantity * (1 - Discount / 100); TotalPrice itself must stay empty.
    public static OpportunityLineItem buildLine(
        Id opportunityId,
        Decimal quantity,
        Decimal discount
    ) {
        PricebookEntry entry = loadPricebookEntry();
        return new OpportunityLineItem(
            OpportunityId = opportunityId,
            PricebookEntryId = entry.Id,
            UnitPrice = entry.UnitPrice,
            Quantity = quantity,
            Discount = discount
        );
    }

    // Gives the running user the demo permission set, as a real end user of the LWC would have it.
    public static void assignDemoPermissionSet() {
        Id permissionSetId = [
            SELECT Id
            FROM PermissionSet
            WHERE Name = 'Quote_Pricing_Demo_User'
            WITH SYSTEM_MODE
            LIMIT 1
        ].Id;
        // runAs separates this setup-object DML from the non-setup DML of the caller (MIXED_DML_OPERATION)
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert as system new PermissionSetAssignment(
                AssigneeId = UserInfo.getUserId(),
                PermissionSetId = permissionSetId
            );
        }
    }
}
