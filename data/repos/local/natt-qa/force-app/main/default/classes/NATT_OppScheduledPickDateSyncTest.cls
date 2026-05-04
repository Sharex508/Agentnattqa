@isTest
private class NATT_OppScheduledPickDateSyncTest {

    @testSetup
    static void setup() {
        
            Product2 prod = new Product2(
            Name = 'Base Unit Product', 
            IsActive = true,
            SBQQ__QuantityEditable__c = true,
            SBQQ__DefaultQuantity__c = 1,
            SBQQ__PricingMethod__c = 'List', 
            SBQQ__SubscriptionPricing__c = null
        );
        insert prod;
        
        Id pricebookId = Test.getStandardPricebookId();
        PricebookEntry pbe = new PricebookEntry(
            Pricebook2Id = pricebookId, 
            Product2Id = prod.Id, 
            UnitPrice = 100, 
            IsActive = true
        );
        insert pbe;

        
       Account acc = new Account(Name = 'Test Account', NATT_Division__c = 'Truck Trailer',
                NATT_Organization__c='NATT',
                NATT_Region__c='EAST');
        insert acc;
           
        Opportunity opp = new Opportunity(
            Name = 'Test Opp',
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30),
            AccountId = acc.Id,
            Pricebook2Id = pricebookId
        );
        insert opp;

        
        SBQQ__Quote__c quote = new SBQQ__Quote__c(
            SBQQ__Opportunity2__c = opp.Id,
            SBQQ__Account__c = acc.Id,
            SBQQ__Primary__c = true,
            SBQQ__PricebookId__c = pricebookId,
            SBQQ__StartDate__c = Date.today()
        );
        insert quote;

        
        Opportunity_Scheduled_Pick_Date__c oldOSPD = new Opportunity_Scheduled_Pick_Date__c(
            Opportunity__c = opp.Id,
            Scheduled_Date__c = Date.today().addDays(-1),
            Scheduled_Quantity__c = 99
        );
        insert oldOSPD;

        List<SBQQ__QuoteLine__c> qls = new List<SBQQ__QuoteLine__c>();
        qls.add(new SBQQ__QuoteLine__c(
            SBQQ__Quote__c = quote.Id,
            SBQQ__Product__c = prod.Id,
            SBQQ__Quantity__c = 5,
            SBQQ__ListPrice__c = 100,
            SBQQ__NetPrice__c = 100,
            SBQQ__SubscriptionTerm__c = null,
            NATT_Requested_Ship_Date__c = Date.today().addDays(10),
            NATT_Is_Base_Unit__c = true 
        ));
        
        Test.startTest();
        insert qls;
        Test.stopTest();
    }

    @isTest
    static void testReconcileSuccess() {
        
        SBQQ__QuoteLine__c ql = [SELECT Id, SBQQ__Quote__c, SBQQ__Quote__r.SBQQ__Opportunity2__c FROM SBQQ__QuoteLine__c LIMIT 1];
        
        NATT_OppScheduledPickDateSync.Request req = new NATT_OppScheduledPickDateSync.Request();
        req.quoteId = ql.SBQQ__Quote__c;
        req.oppId = ql.SBQQ__Quote__r.SBQQ__Opportunity2__c;
        
        List<NATT_OppScheduledPickDateSync.Request> requests = new List<NATT_OppScheduledPickDateSync.Request>{req};

        NATT_OppScheduledPickDateSync.analyzeAndOptionallyReconcile(requests);

        List<Opportunity_Scheduled_Pick_Date__c> results = [
            SELECT Id, Scheduled_Quantity__c 
            FROM Opportunity_Scheduled_Pick_Date__c 
            WHERE Opportunity__c = :req.oppId
        ];

        System.assertEquals(1, results.size(), 'Existing OSPD should be deleted and new one inserted');
        System.assertEquals(5, results[0].Scheduled_Quantity__c, 'Quantity should match the Quote Line');
    }

    @isTest
    static void testEmptyRequest() {
        NATT_OppScheduledPickDateSync.analyzeAndOptionallyReconcile(null);
        System.assert(true, 'Should handle null');
    }
}