/**
 * Tests for QuotePricingController. Thresholds come from the deployed
 * Discount_Approval_Threshold__mdt records (10 / 25 / 100 percent), see QuotePricingServiceTest.
 */
@IsTest
private class QuotePricingControllerTest {
    @TestSetup
    static void setup() {
        User demoUser = QuotePricingTestDataFactory.createDemoUser();
        QuotePricingTestDataFactory.createPricebookEntry(100);
        List<Opportunity> opportunities = QuotePricingTestDataFactory.buildOpportunities(3);
        opportunities[0].Name = 'With Lines';
        opportunities[1].Name = 'Without Lines';
        opportunities[2].Name = 'Many Lines';
        // Owned by the demo user, so record access does not depend on the org-wide defaults.
        for (Opportunity opportunity : opportunities) {
            opportunity.OwnerId = demoUser.Id;
        }
        insert as system opportunities;

        List<OpportunityLineItem> lines = new List<OpportunityLineItem>{
            QuotePricingTestDataFactory.buildLine(opportunities[0].Id, 1, 0),
            QuotePricingTestDataFactory.buildLine(opportunities[0].Id, 3, 20)
        };
        for (Integer i = 0; i < 200; i++) {
            lines.add(QuotePricingTestDataFactory.buildLine(opportunities[2].Id, 1, 10));
        }
        insert as system lines;
    }

    private static Id opportunityId(String name) {
        return [SELECT Id FROM Opportunity WHERE Name = :name WITH SYSTEM_MODE LIMIT 1].Id;
    }

    private static void assertDecimal(Decimal expected, Decimal actual, String label) {
        Assert.isNotNull(actual, label + ' must be populated');
        Assert.isTrue(expected == actual, label + ': expected ' + expected + ' but was ' + actual);
    }

    private static String errorMessageFor(Id recordId) {
        try {
            QuotePricingController.getPricingSummary(recordId);
        } catch (AuraHandledException e) {
            return e.getMessage();
        }
        return null;
    }

    // The controller reads in USER_MODE, so every call runs as the dedicated demo user (Standard User
    // profile + Quote_Pricing_Demo_User), never as the admin that runs the validation.
    private static QuotePricingController.SummaryDto summaryAsDemoUser(Id recordId) {
        QuotePricingController.SummaryDto summary;
        System.runAs(QuotePricingTestDataFactory.loadDemoUser()) {
            summary = QuotePricingController.getPricingSummary(recordId);
        }
        return summary;
    }

    private static String errorMessageAsDemoUser(Id recordId) {
        String message;
        System.runAs(QuotePricingTestDataFactory.loadDemoUser()) {
            message = errorMessageFor(recordId);
        }
        return message;
    }

    // Diagnosis: runs the exact two controller queries as the demo user; a failure names the fields.
    @IsTest
    static void demoUserCanReadEveryFieldTheControllerQueries() {
        Id targetId = opportunityId('With Lines');
        Map<String, Set<String>> inaccessible = new Map<String, Set<String>>();
        System.runAs(QuotePricingTestDataFactory.loadDemoUser()) {
            try {
                QuotePricingController.queryOpportunity(targetId);
            } catch (QueryException e) {
                inaccessible.putAll(e.getInaccessibleFields());
            }
            try {
                QuotePricingController.queryLines(targetId);
            } catch (QueryException e) {
                inaccessible.putAll(e.getInaccessibleFields());
            }
        }
        Assert.isTrue(inaccessible.isEmpty(), 'Fields the demo user cannot read: ' + inaccessible);
    }

    @IsTest
    static void returnsLinesTotalsAndApprovalLevel() {
        QuotePricingController.SummaryDto summary = summaryAsDemoUser(
            opportunityId('With Lines')
        );

        Assert.areEqual(2, summary.lines.size(), 'Line count');
        assertDecimal(400, summary.totalListPrice, 'Total list price');
        assertDecimal(340, summary.totalNetPrice, 'Total net price');
        assertDecimal(15, summary.discountPercent, 'Weighted discount');
        Assert.areEqual('Manager', summary.approvalLevel, 'Approval level');
        Assert.isTrue(summary.requiresApproval, 'Manager tier requires approval');
        Assert.areEqual('Pending Approval', summary.discountStatus, 'Status maintained by the trigger');
        for (QuotePricingController.LineDto line : summary.lines) {
            Assert.isNotNull(line.id, 'Line Id');
            Assert.areEqual(QuotePricingTestDataFactory.PRODUCT_NAME, line.productName, 'Product name');
            assertDecimal(100, line.listPrice, 'Unit list price');
        }
    }

    @IsTest
    static void opportunityWithoutLinesReturnsEmptySummary() {
        QuotePricingController.SummaryDto summary = summaryAsDemoUser(
            opportunityId('Without Lines')
        );

        Assert.areEqual(0, summary.lines.size(), 'Line count');
        assertDecimal(0, summary.totalListPrice, 'Total list price');
        assertDecimal(0, summary.totalNetPrice, 'Total net price');
        assertDecimal(0, summary.discountPercent, 'Weighted discount');
        Assert.areEqual('Auto Approved', summary.approvalLevel, 'Approval level');
        Assert.isFalse(summary.requiresApproval, 'No approval needed');
    }

    @IsTest
    static void twoHundredLinesAreReturned() {
        QuotePricingController.SummaryDto summary = summaryAsDemoUser(
            opportunityId('Many Lines')
        );

        Assert.areEqual(200, summary.lines.size(), 'Line count');
        assertDecimal(20000, summary.totalListPrice, 'Total list price');
        assertDecimal(18000, summary.totalNetPrice, 'Total net price');
        assertDecimal(10, summary.discountPercent, 'Weighted discount');
        Assert.areEqual('Auto Approved', summary.approvalLevel, 'Approval level');
    }

    @IsTest
    static void storedValuesInSyncAreNotOutOfDate() {
        QuotePricingController.SummaryDto summary = summaryAsDemoUser(
            opportunityId('With Lines')
        );

        Assert.isFalse(summary.isOutOfDate, 'Stored values match the calculation');
        Assert.areEqual('Pending Approval', summary.effectiveStatus, 'Effective status');
    }

    @IsTest
    static void opportunityWithoutLinesIsNotOutOfDate() {
        QuotePricingController.SummaryDto summary = summaryAsDemoUser(
            opportunityId('Without Lines')
        );

        Assert.isFalse(summary.isOutOfDate, 'Nothing stored, nothing to compare');
        Assert.areEqual('Not Required', summary.effectiveStatus, 'Effective status');
    }

    // Simulates a result saved under older tiers: the calculation now says Manager / Pending,
    // while the record still holds "Auto Approved" / "Not Required" from before the tiers changed.
    @IsTest
    static void staleNoApprovalResultIsFlaggedAndStatusFollowsCalculation() {
        Id targetId = opportunityId('With Lines');
        update as system new Opportunity(
            Id = targetId,
            Total_Discount_Percent__c = 5,
            Required_Approval_Level__c = 'Auto Approved',
            Discount_Status__c = 'Not Required'
        );

        QuotePricingController.SummaryDto summary = summaryAsDemoUser(targetId);

        Assert.isTrue(summary.isOutOfDate, 'Stored values differ from the calculation');
        Assert.areEqual('Manager', summary.approvalLevel, 'Fresh approval level');
        Assert.areEqual('Not Required', summary.discountStatus, 'Stored status is passed through');
        Assert.areEqual('Pending Approval', summary.effectiveStatus, 'Effective status follows the calculation');
    }

    // Stored result says approval was needed and Approved, the calculation says none is needed now.
    @IsTest
    static void staleApprovalResultShowsNotRequiredWhenNoLongerNeeded() {
        Id targetId = opportunityId('Many Lines');
        update as system new Opportunity(
            Id = targetId,
            Total_Discount_Percent__c = 10,
            Required_Approval_Level__c = 'Manager',
            Discount_Status__c = 'Approved'
        );

        QuotePricingController.SummaryDto summary = summaryAsDemoUser(targetId);

        Assert.isTrue(summary.isOutOfDate, 'Stored level differs from the calculation');
        Assert.isFalse(summary.requiresApproval, 'Fresh calculation needs no approval');
        Assert.areEqual('Approved', summary.discountStatus, 'Stored status is passed through');
        Assert.areEqual('Not Required', summary.effectiveStatus, 'Effective status follows the calculation');
    }

    @IsTest
    static void missingIdIsRejected() {
        Assert.areEqual(QuotePricingController.ERROR_ID_REQUIRED, errorMessageAsDemoUser(null), 'Error message');
    }

    @IsTest
    static void unknownOpportunityIsRejected() {
        Opportunity doomed = QuotePricingTestDataFactory.buildOpportunities(1)[0];
        insert as system doomed;
        delete as system doomed;

        Assert.areEqual(QuotePricingController.ERROR_NOT_FOUND, errorMessageAsDemoUser(doomed.Id), 'Error message');
    }

    // Requires the standard "Minimum Access - Salesforce" profile (present in scratch and dev orgs).
    @IsTest
    static void userWithoutObjectAccessIsRejected() {
        Id targetId = opportunityId('With Lines');
        Profile minimumAccess = [SELECT Id FROM Profile WHERE Name = 'Minimum Access - Salesforce' WITH SYSTEM_MODE LIMIT 1];
        String uniqueKey = String.valueOf(Crypto.getRandomInteger()).replace('-', 'n');
        User restricted = new User(
            Alias = 'qpnone',
            Email = 'qp.noaccess.' + uniqueKey + '@example.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'NoAccess',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = minimumAccess.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'qp.noaccess.' + uniqueKey + '@example.com'
        );
        insert as system restricted;

        String message;
        System.runAs(restricted) {
            message = errorMessageFor(targetId);
        }
        Assert.areEqual(QuotePricingController.ERROR_NO_ACCESS, message, 'Error message');
    }
}
