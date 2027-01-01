/**
 * Tests for QuotePricingService and OpportunityLineItemTrigger.
 *
 * ASSUMPTION (no seam): tier thresholds are read from the Discount_Approval_Threshold__mdt
 * records deployed with this project (10 / 25 / 100 percent). deployedThresholdsMatchAssumption
 * states that precondition explicitly, so an org with different records fails with a clear message.
 * The list price of the test product is 100.
 */
@IsTest
private class QuotePricingServiceTest {
    @TestSetup
    static void setup() {
        QuotePricingTestDataFactory.createPricebookEntry(100);
    }

    private static Opportunity reload(Id opportunityId) {
        return [
            SELECT Id, Total_Discount_Percent__c, Required_Approval_Level__c, Discount_Status__c
            FROM Opportunity
            WHERE Id = :opportunityId
            WITH SYSTEM_MODE
        ];
    }

    private static Opportunity createOpportunityWithLine(Decimal quantity, Decimal discount) {
        Opportunity opportunity = QuotePricingTestDataFactory.buildOpportunities(1)[0];
        insert as system opportunity;
        insert as system QuotePricingTestDataFactory.buildLine(opportunity.Id, quantity, discount);
        return reload(opportunity.Id);
    }

    private static void assertPercent(Decimal expected, Decimal actual, String label) {
        Assert.isNotNull(actual, label + ' must be populated');
        Assert.isTrue(expected == actual, label + ': expected ' + expected + ' but was ' + actual);
    }

    // Decimal is NOT used as a Map key: 10 and 10.0 (the scale of the deployed record) are equal
    // with == but are different keys, which made Map.get(10) return null. Compare with == instead.
    private static List<Discount_Approval_Threshold__mdt> activeTiersWithMax(Decimal maxPercent) {
        List<Discount_Approval_Threshold__mdt> matches = new List<Discount_Approval_Threshold__mdt>();
        for (Discount_Approval_Threshold__mdt tier : QuotePricingService.getThresholds()) {
            if (tier.Active__c == true && tier.Max_Discount_Percent__c == maxPercent) {
                matches.add(tier);
            }
        }
        return matches;
    }

    private static void assertTier(Decimal maxPercent, String expectedLevel, Boolean expectedApproval) {
        List<Discount_Approval_Threshold__mdt> matches = activeTiersWithMax(maxPercent);
        Assert.areEqual(1, matches.size(), 'Exactly one active tier expected up to ' + maxPercent + ' percent');
        Assert.areEqual(expectedLevel, matches[0].Approval_Level__c, 'Tier up to ' + maxPercent + ' percent');
        Assert.areEqual(expectedApproval, matches[0].Requires_Approval__c, 'Approval flag up to ' + maxPercent);
    }

    @IsTest
    static void deployedThresholdsMatchAssumption() {
        Integer activeCount = 0;
        for (Discount_Approval_Threshold__mdt tier : QuotePricingService.getThresholds()) {
            if (tier.Active__c == true) {
                activeCount++;
            }
        }
        Assert.areEqual(3, activeCount, 'Expected exactly 3 active tiers in the deployed metadata');
        assertTier(10, 'Auto Approved', false);
        assertTier(25, 'Manager', true);
        assertTier(100, 'Director', true);
    }

    @IsTest
    static void lowDiscountNeedsNoApproval() {
        Opportunity result = createOpportunityWithLine(2, 5);
        assertPercent(5, result.Total_Discount_Percent__c, 'Discount');
        Assert.areEqual('Auto Approved', result.Required_Approval_Level__c, 'Approval level');
        Assert.areEqual('Not Required', result.Discount_Status__c, 'Status');
    }

    @IsTest
    static void mediumDiscountNeedsManager() {
        Opportunity result = createOpportunityWithLine(1, 15);
        assertPercent(15, result.Total_Discount_Percent__c, 'Discount');
        Assert.areEqual('Manager', result.Required_Approval_Level__c, 'Approval level');
        Assert.areEqual('Pending Approval', result.Discount_Status__c, 'Status');
    }

    @IsTest
    static void highDiscountNeedsDirector() {
        Opportunity result = createOpportunityWithLine(1, 30);
        assertPercent(30, result.Total_Discount_Percent__c, 'Discount');
        Assert.areEqual('Director', result.Required_Approval_Level__c, 'Approval level');
        Assert.areEqual('Pending Approval', result.Discount_Status__c, 'Status');
    }

    @IsTest
    static void weightedAverageUsesListPriceWeights() {
        Opportunity opportunity = QuotePricingTestDataFactory.buildOpportunities(1)[0];
        insert as system opportunity;
        // list totals 100 and 300 -> weighted average 15, a simple average would be 10
        insert as system new List<OpportunityLineItem>{
            QuotePricingTestDataFactory.buildLine(opportunity.Id, 1, 0),
            QuotePricingTestDataFactory.buildLine(opportunity.Id, 3, 20)
        };

        Opportunity result = reload(opportunity.Id);
        assertPercent(15, result.Total_Discount_Percent__c, 'Weighted discount');
        Assert.areEqual('Manager', result.Required_Approval_Level__c, 'Approval level');

        List<OpportunityLineItem> lines = [
            SELECT Id, ListPrice, Quantity, Discount, TotalPrice
            FROM OpportunityLineItem
            WHERE OpportunityId = :opportunity.Id
            WITH SYSTEM_MODE
        ];
        QuotePricingService.PricingResult pricing = QuotePricingService.summarize(
            lines,
            QuotePricingService.getThresholds()
        );
        assertPercent(400, pricing.totalListPrice, 'Total list price');
        assertPercent(340, pricing.totalNetPrice, 'Total net price');
        assertPercent(15, pricing.discountPercent, 'Summary discount');
        Assert.isTrue(pricing.requiresApproval, 'Manager tier requires approval');
    }

    @IsTest
    static void resolveThresholdHonoursBoundariesOfDeployedTiers() {
        List<Discount_Approval_Threshold__mdt> tiers = QuotePricingService.getThresholds();
        Assert.areEqual('Auto Approved', DiscountTierResolver.resolve(10, tiers).Approval_Level__c, 'at 10');
        Assert.areEqual('Manager', DiscountTierResolver.resolve(10.01, tiers).Approval_Level__c, 'at 10.01');
        Assert.areEqual('Manager', DiscountTierResolver.resolve(25, tiers).Approval_Level__c, 'at 25');
        Assert.areEqual('Director', DiscountTierResolver.resolve(25.01, tiers).Approval_Level__c, 'at 25.01');
        Assert.areEqual('Director', DiscountTierResolver.resolve(100, tiers).Approval_Level__c, 'at 100');
    }

    @IsTest
    static void resolveThresholdIgnoresInactiveAndFallsBackToHighestTier() {
        List<Discount_Approval_Threshold__mdt> tiers = new List<Discount_Approval_Threshold__mdt>{
            new Discount_Approval_Threshold__mdt(
                Max_Discount_Percent__c = 5,
                Approval_Level__c = 'Low',
                Active__c = true
            ),
            new Discount_Approval_Threshold__mdt(
                Max_Discount_Percent__c = 20,
                Approval_Level__c = 'Retired',
                Active__c = false
            ),
            new Discount_Approval_Threshold__mdt(
                Max_Discount_Percent__c = 50,
                Approval_Level__c = 'High',
                Active__c = true
            )
        };
        Assert.areEqual('High', DiscountTierResolver.resolve(12, tiers).Approval_Level__c, 'inactive tier skipped');
        Assert.areEqual('High', DiscountTierResolver.resolve(80, tiers).Approval_Level__c, 'above all tiers');
        Assert.isNull(
            DiscountTierResolver.resolve(1, new List<Discount_Approval_Threshold__mdt>()),
            'no tiers configured'
        );
    }

    @IsTest
    static void negativeDiscountIsRejected() {
        Opportunity opportunity = QuotePricingTestDataFactory.buildOpportunities(1)[0];
        insert as system opportunity;
        OpportunityLineItem line = QuotePricingTestDataFactory.buildLine(opportunity.Id, 1, -1);

        Database.SaveResult result = Database.insert(line, false, AccessLevel.SYSTEM_MODE);

        Assert.isFalse(result.isSuccess(), 'A negative discount must not be saved');
        Assert.areEqual(
            QuotePricingService.ERROR_DISCOUNT_RANGE,
            result.getErrors()[0].getMessage(),
            'Error message'
        );
    }

    @IsTest
    static void discountAboveHundredIsRejected() {
        Opportunity opportunity = QuotePricingTestDataFactory.buildOpportunities(1)[0];
        insert as system opportunity;
        OpportunityLineItem line = QuotePricingTestDataFactory.buildLine(opportunity.Id, 1, 101);

        Database.SaveResult result = Database.insert(line, false, AccessLevel.SYSTEM_MODE);

        Assert.isFalse(result.isSuccess(), 'A discount above 100 must not be saved');
        Assert.areEqual(
            QuotePricingService.ERROR_DISCOUNT_RANGE,
            result.getErrors()[0].getMessage(),
            'Error message'
        );
    }

    @IsTest
    static void discountBoundariesZeroAndHundredAreAccepted() {
        Opportunity opportunity = QuotePricingTestDataFactory.buildOpportunities(1)[0];
        insert as system opportunity;

        List<Database.SaveResult> results = Database.insert(
            new List<OpportunityLineItem>{
                QuotePricingTestDataFactory.buildLine(opportunity.Id, 1, 0),
                QuotePricingTestDataFactory.buildLine(opportunity.Id, 1, 100)
            },
            false,
            AccessLevel.SYSTEM_MODE
        );

        Assert.isTrue(results[0].isSuccess(), 'Discount 0 must be accepted');
        Assert.isTrue(results[1].isSuccess(), 'Discount 100 must be accepted');
        assertPercent(50, reload(opportunity.Id).Total_Discount_Percent__c, 'Weighted discount');
    }

    @IsTest
    static void deletingLineRecalculates() {
        Opportunity opportunity = QuotePricingTestDataFactory.buildOpportunities(1)[0];
        insert as system opportunity;
        OpportunityLineItem cheap = QuotePricingTestDataFactory.buildLine(opportunity.Id, 1, 0);
        OpportunityLineItem steep = QuotePricingTestDataFactory.buildLine(opportunity.Id, 1, 30);
        insert as system new List<OpportunityLineItem>{ cheap, steep };
        Assert.areEqual('Manager', reload(opportunity.Id).Required_Approval_Level__c, 'Before delete: 15 percent');

        delete as system steep;

        Opportunity result = reload(opportunity.Id);
        assertPercent(0, result.Total_Discount_Percent__c, 'Discount after delete');
        Assert.areEqual('Auto Approved', result.Required_Approval_Level__c, 'Approval level after delete');
        Assert.areEqual('Not Required', result.Discount_Status__c, 'Status after delete');
    }

    @IsTest
    static void approvedStatusIsKeptWhenDiscountIsUnchanged() {
        Opportunity opportunity = QuotePricingTestDataFactory.buildOpportunities(1)[0];
        insert as system opportunity;
        OpportunityLineItem line = QuotePricingTestDataFactory.buildLine(opportunity.Id, 1, 15);
        insert as system line;
        update as system new Opportunity(Id = opportunity.Id, Discount_Status__c = 'Approved');

        update as system new OpportunityLineItem(Id = line.Id, Description = 'Note only');

        Assert.areEqual('Approved', reload(opportunity.Id).Discount_Status__c, 'Approval decision must survive');
    }

    @IsTest
    static void approvedStatusResetsWhenDiscountChanges() {
        Opportunity opportunity = QuotePricingTestDataFactory.buildOpportunities(1)[0];
        insert as system opportunity;
        OpportunityLineItem line = QuotePricingTestDataFactory.buildLine(opportunity.Id, 1, 15);
        insert as system line;
        update as system new Opportunity(Id = opportunity.Id, Discount_Status__c = 'Approved');

        update as system new OpportunityLineItem(Id = line.Id, Discount = 20);

        Opportunity result = reload(opportunity.Id);
        assertPercent(20, result.Total_Discount_Percent__c, 'Discount');
        Assert.areEqual('Pending Approval', result.Discount_Status__c, 'Changed discount needs a new decision');
    }

    @IsTest
    static void twoHundredOpportunitiesAreRolledUpInOneTransaction() {
        List<Opportunity> opportunities = QuotePricingTestDataFactory.buildOpportunities(200);
        insert as system opportunities;
        List<OpportunityLineItem> lines = new List<OpportunityLineItem>();
        for (Integer i = 0; i < 200; i++) {
            Integer bucket = Math.mod(i, 3);
            Decimal discount = 5;
            if (bucket == 1) {
                discount = 15;
            } else if (bucket == 2) {
                discount = 30;
            }
            lines.add(QuotePricingTestDataFactory.buildLine(opportunities[i].Id, 1, discount));
        }

        Test.startTest();
        insert as system lines;
        Test.stopTest();

        Map<String, Integer> countByLevel = new Map<String, Integer>();
        for (AggregateResult row : [
            SELECT Required_Approval_Level__c lvl, COUNT(Id) cnt
            FROM Opportunity
            WHERE Id IN :opportunities
            WITH SYSTEM_MODE
            GROUP BY Required_Approval_Level__c
        ]) {
            countByLevel.put((String) row.get('lvl'), (Integer) row.get('cnt'));
        }
        Assert.areEqual(3, countByLevel.size(), 'Three tiers expected');
        Assert.areEqual(67, countByLevel.get('Auto Approved'), 'Auto Approved count');
        Assert.areEqual(67, countByLevel.get('Manager'), 'Manager count');
        Assert.areEqual(66, countByLevel.get('Director'), 'Director count');
        Assert.areEqual(
            133,
            [SELECT COUNT() FROM Opportunity WHERE Id IN :opportunities AND Discount_Status__c = 'Pending Approval' WITH SYSTEM_MODE],
            'Pending count'
        );
    }

    @IsTest
    static void twoHundredLinesOnOneOpportunityAreRolledUp() {
        Opportunity opportunity = QuotePricingTestDataFactory.buildOpportunities(1)[0];
        insert as system opportunity;
        List<OpportunityLineItem> lines = new List<OpportunityLineItem>();
        for (Integer i = 0; i < 200; i++) {
            Decimal discount = 10;
            if (Math.mod(i, 2) == 1) {
                discount = 30;
            }
            lines.add(QuotePricingTestDataFactory.buildLine(opportunity.Id, 1, discount));
        }

        Test.startTest();
        insert as system lines;
        Test.stopTest();

        Opportunity result = reload(opportunity.Id);
        assertPercent(20, result.Total_Discount_Percent__c, 'Discount');
        Assert.areEqual('Manager', result.Required_Approval_Level__c, 'Approval level');
    }

    // Read-only fields (ListPrice, TotalPrice) cannot be set through the constructor, so the
    // in-memory line is built from JSON. Tiers are in-memory too: pure logic, no org data.
    private static OpportunityLineItem inMemoryLine(Map<String, Object> fields) {
        return (OpportunityLineItem) JSON.deserialize(JSON.serialize(fields), OpportunityLineItem.class);
    }

    private static List<Discount_Approval_Threshold__mdt> inMemoryTiers() {
        return new List<Discount_Approval_Threshold__mdt>{
            new Discount_Approval_Threshold__mdt(
                Max_Discount_Percent__c = 10,
                Approval_Level__c = 'Low',
                Requires_Approval__c = false,
                Active__c = true
            ),
            new Discount_Approval_Threshold__mdt(
                Max_Discount_Percent__c = 50,
                Approval_Level__c = 'High',
                Requires_Approval__c = true,
                Active__c = true
            )
        };
    }

    @IsTest
    static void summarizeComputesNetFromDiscountWhenTotalPriceIsMissing() {
        List<OpportunityLineItem> lines = new List<OpportunityLineItem>{
            inMemoryLine(new Map<String, Object>{ 'Quantity' => 2, 'ListPrice' => 50, 'Discount' => 20 }),
            inMemoryLine(new Map<String, Object>{ 'Quantity' => 1, 'ListPrice' => 100 })
        };

        QuotePricingService.PricingResult pricing = QuotePricingService.summarize(lines, inMemoryTiers());

        assertPercent(200, pricing.totalListPrice, 'Total list price');
        assertPercent(180, pricing.totalNetPrice, 'Total net price');
        assertPercent(10, pricing.discountPercent, 'Weighted discount');
        Assert.areEqual('Low', pricing.approvalLevel, 'Approval level');
        Assert.isFalse(pricing.requiresApproval, 'Low tier needs no approval');
    }

    @IsTest
    static void summarizePrefersStoredTotalPrice() {
        List<OpportunityLineItem> lines = new List<OpportunityLineItem>{
            inMemoryLine(
                new Map<String, Object>{ 'Quantity' => 1, 'ListPrice' => 100, 'Discount' => 30, 'TotalPrice' => 70 }
            )
        };

        QuotePricingService.PricingResult pricing = QuotePricingService.summarize(lines, inMemoryTiers());

        assertPercent(70, pricing.totalNetPrice, 'Total net price');
        Assert.areEqual('High', pricing.approvalLevel, 'Approval level');
        Assert.isTrue(pricing.requiresApproval, 'High tier needs approval');
    }

    @IsTest
    static void summarizeWithoutTiersIsNotConfiguredAndRequiresApproval() {
        QuotePricingService.PricingResult pricing = QuotePricingService.summarize(
            new List<OpportunityLineItem>(),
            new List<Discount_Approval_Threshold__mdt>()
        );

        Assert.areEqual(QuotePricingService.LEVEL_NOT_CONFIGURED, pricing.approvalLevel, 'Approval level');
        Assert.isTrue(pricing.requiresApproval, 'Unconfigured tiers fail closed');
    }
}
