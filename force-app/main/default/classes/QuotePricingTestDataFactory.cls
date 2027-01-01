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
    public static final String DEMO_USER_ALIAS = 'qpdemo';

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

    // Creates a Standard User holding only the demo permission set, as a real end user of the LWC.
    // Setup-object DML (User, assignment) runs in its own runAs block to avoid MIXED_DML_OPERATION.
    public static User createDemoUser() {
        Profile standard = [SELECT Id FROM Profile WHERE Name = 'Standard User' WITH SYSTEM_MODE LIMIT 1];
        Id permissionSetId = [
            SELECT Id
            FROM PermissionSet
            WHERE Name = 'Quote_Pricing_Demo_User'
            WITH SYSTEM_MODE
            LIMIT 1
        ].Id;
        String uniqueKey = String.valueOf(Crypto.getRandomInteger()).replace('-', 'n');
        User demoUser = new User(
            Alias = DEMO_USER_ALIAS,
            Email = 'qp.demo.' + uniqueKey + '@example.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'DemoUser',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = standard.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'qp.demo.' + uniqueKey + '@example.com'
        );
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert as system demoUser;
            insert as system new PermissionSetAssignment(AssigneeId = demoUser.Id, PermissionSetId = permissionSetId);
        }
        return demoUser;
    }

    public static User loadDemoUser() {
        return [SELECT Id FROM User WHERE Alias = :DEMO_USER_ALIAS WITH SYSTEM_MODE LIMIT 1];
    }
}
