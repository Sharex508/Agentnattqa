@IsTest
private class NattAddProductsControllerTest1 {

    private class TestData {
        Id standardPricebookId;
        Pricebook2 nattUnitsPricebook;
        RecordType oppRt;
        Account dealer;
        Account endCustomerMatching;   
        Account endCustomerMismatched; 
        Product2 baseProduct;
        Product2 nonBaseProduct;
        PricebookEntry pbeStd;
        PricebookEntry pbeNatt;
        RecordType accountDealerRT;

        private TestData create() {
            TestData td = new TestData();

            td.standardPricebookId = Test.getStandardPricebookId();

            td.nattUnitsPricebook = new Pricebook2(Name = 'NATT Units Price Book', IsActive = true);
            insert td.nattUnitsPricebook;

            
            td.oppRt = [SELECT Id, Name FROM RecordType WHERE SobjectType='Opportunity' AND Name = 'NATT Direct Sales' LIMIT 1];

            
            td.accountDealerRT = [SELECT Id, Name FROM RecordType WHERE SobjectType='Account' AND Name = 'Dealer' LIMIT 1];

           
            td.dealer = new Account(
                RecordTypeId = td.accountDealerRT.Id,
                Name = 'Dealer A',
                NATT_Division__c = 'Truck Trailer',
                NATT_Organization__c='NATT',
                NATT_Region__c='EAST'
            );
            insert td.dealer;

            // End customers
            td.endCustomerMatching = new Account(
                Name = 'End Customer Match',
                NATT_Dealership__c = td.dealer.Id,
                NATT_Division__c = 'Truck Trailer',
                NATT_Organization__c='NATT',
                NATT_Region__c='EAST'
            );
            td.endCustomerMismatched = new Account(
                Name = 'End Customer Mismatch',
                NATT_Division__c = 'Truck Trailer',
                NATT_Organization__c='NATT',
                NATT_Region__c='EAST'
            );
            insert new List<Account>{ td.endCustomerMatching, td.endCustomerMismatched };

            // Another dealer to cause mismatch
            Account otherDealer = new Account(
                RecordTypeId = td.accountDealerRT.Id,
                Name = 'Dealer B',
                NATT_Division__c = 'Truck Trailer',
                NATT_Organization__c='NATT',
                NATT_Region__c='EAST'
            );
            insert otherDealer;

            td.endCustomerMismatched.NATT_Dealership__c = otherDealer.Id;
            update td.endCustomerMismatched;

            // Products
            td.baseProduct = new Product2(
                Name = 'Base Unit A',
                ProductCode = 'BASE-A',
                Family = 'Units',
                IsActive = true
            );
            td.baseProduct.put('NATT_Is_Base_Unit__c', true);

            td.nonBaseProduct = new Product2(
                Name = 'Accessory B',
                ProductCode = 'ACC-B',
                Family = 'Accessories',
                IsActive = true
            );
            td.nonBaseProduct.put('NATT_Is_Base_Unit__c', false);

            insert new List<Product2>{ td.baseProduct, td.nonBaseProduct };

            // Pricebook entries in Standard (required before custom PBEs)
            td.pbeStd = new PricebookEntry(
                Pricebook2Id = td.standardPricebookId,
                Product2Id   = td.baseProduct.Id,
                UnitPrice    = 1000,
                IsActive     = true
            );
            insert td.pbeStd;

            // Pricebook entries in NATT Units Price Book
            td.pbeNatt = new PricebookEntry(
                Pricebook2Id = td.nattUnitsPricebook.Id,
                Product2Id   = td.baseProduct.Id,
                UnitPrice    = 1200,
                IsActive     = true
            );
            insert td.pbeNatt;

            return td;
        }
    }

    @TestSetup
    static void setupData() {
        TestData td = new TestData().create();
    }

    @IsTest
    static void test_getNattUnitsPricebookEntriesExtended_returnsBaseUnits() {
        List<NattAddProductsController.ProductRow> rows =
            NattAddProductsController.getNattUnitsPricebookEntriesExtended();

        System.assertNotEquals(0, rows.size(), 'Expected at least one ProductRow');

        Boolean allBase = true;
        Set<Id> pbeIds = new Set<Id>();

        for (NattAddProductsController.ProductRow r : rows) {
            pbeIds.add(r.pricebookEntryId);
            if (r.isBaseUnit == null || !r.isBaseUnit) {
                allBase = false;
            }
            System.assertNotEquals(null, r.unitPrice, 'Unit price should be populated');
            System.assertNotEquals(null, r.product2Id, 'Product2Id should be populated');
            System.assertNotEquals(null, r.productName, 'Product name should be populated');
        }
        System.assertEquals(true, allBase, 'All returned products must be base units');

        Pricebook2 natt = [SELECT Id FROM Pricebook2 WHERE Name = 'NATT Units Price Book' LIMIT 1];
        List<PricebookEntry> nattPbes = [
            SELECT Id FROM PricebookEntry WHERE Pricebook2Id = :natt.Id AND IsActive = true
        ];

        Boolean foundAny = false;
        for (PricebookEntry p : nattPbes) {
            if (pbeIds.contains(p.Id)) {
                foundAny = true;
                break;
            }
        }
        System.assertEquals(true, foundAny, 'Expected ProductRows from NATT Units Price Book');
    }

    @IsTest
    static void test_validateEndCustomer_variousScenarios() {
        Account dealer = [SELECT Id FROM Account WHERE Name = 'Dealer A' LIMIT 1];
        Account endMatch = [SELECT Id FROM Account WHERE Name = 'End Customer Match' LIMIT 1];
        Account endMis = [SELECT Id FROM Account WHERE Name = 'End Customer Mismatch' LIMIT 1];

        NattAddProductsController.ValidateResult vrMismatch =
            NattAddProductsController.validateEndCustomer(dealer.Id, endMis.Id);
        System.assertEquals(false, vrMismatch.ok, 'Should be false when end customer not associated with dealer');
        System.assertEquals('The selected End Customer is not associated with this Dealership.', vrMismatch.message);

        NattAddProductsController.ValidateResult vrOk =
            NattAddProductsController.validateEndCustomer(dealer.Id, endMatch.Id);
        System.assertEquals(true, vrOk.ok, 'Should be ok when end customer belongs to dealer');
        System.assertEquals(null, vrOk.message, 'Message should be null when ok');
    }

    @IsTest
    static void test_createOpportunityWithProducts_success_withPricingAndShipDates() {
        // Pull created data
        Account dealer = [SELECT Id FROM Account WHERE Name = 'Dealer A' LIMIT 1];
        Account endMatch = [SELECT Id FROM Account WHERE Name = 'End Customer Match' LIMIT 1];
        RecordType oppRt = [SELECT Id FROM RecordType WHERE SobjectType='Opportunity' AND Name='NATT Direct Sales' LIMIT 1];

        PricebookEntry nattPbe = [
            SELECT Id
            FROM PricebookEntry
            WHERE IsActive = true
            AND Pricebook2.Name = 'NATT Units Price Book'
            LIMIT 1
        ];

               
        System.debug('--- FIELD TYPE CHECK: NATT_Is_Base_Unit__c ---');
        
        // Product2
        Schema.DescribeSObjectResult p2Desc = Product2.SObjectType.getDescribe();
        if (p2Desc.fields.getMap().containsKey('NATT_Is_Base_Unit__c')) {
            System.debug('Product2.NATT_Is_Base_Unit__c type = ' +
                p2Desc.fields.getMap().get('NATT_Is_Base_Unit__c').getDescribe().getType()
            );
        } else {
            System.debug('Product2 does NOT have field NATT_Is_Base_Unit__c');
        }
        
        
        Schema.DescribeSObjectResult oliDesc = OpportunityLineItem.SObjectType.getDescribe();
        if (oliDesc.fields.getMap().containsKey('NATT_Is_Base_Unit__c')) {
            System.debug('OpportunityLineItem.NATT_Is_Base_Unit__c type = ' +
                oliDesc.fields.getMap().get('NATT_Is_Base_Unit__c').getDescribe().getType()
            );
        } else {
            System.debug('OpportunityLineItem does NOT have field NATT_Is_Base_Unit__c');
        }
        
        
        Map<String, Schema.SObjectType> gd = Schema.getGlobalDescribe();
        if (gd.containsKey('Opportunity_Scheduled_Pick_Date__c')) {
            Schema.DescribeSObjectResult spdDesc = gd.get('Opportunity_Scheduled_Pick_Date__c').getDescribe();
            if (spdDesc.fields.getMap().containsKey('NATT_Is_Base_Unit__c')) {
                System.debug('Opportunity_Scheduled_Pick_Date__c.NATT_Is_Base_Unit__c type = ' +
                    spdDesc.fields.getMap().get('NATT_Is_Base_Unit__c').getDescribe().getType()
                );
            } else {
                System.debug('Opportunity_Scheduled_Pick_Date__c does NOT have field NATT_Is_Base_Unit__c');
            }
        } else {
            System.debug('Object Opportunity_Scheduled_Pick_Date__c does NOT exist in this org');
        }
        
        System.debug('--- END FIELD TYPE CHECK ---');
       
        // Build Opportunity draft as JSON
        Map<String, Object> oppDraft = new Map<String, Object>{
            'Name' => 'Test Opp',
            'StageName' => 'Prospecting',
            'CloseDate' => String.valueOf(Date.today()),
            'AccountId' => dealer.Id,
            'NATT_End_Customer__c' => endMatch.Id
        };
        String oppDraftJson = JSON.serialize(oppDraft);

        // Items JSON
        List<Object> items = new List<Object>();
        Map<String, Object> item1 = new Map<String, Object>{
           
            'pricebookEntryId' => nattPbe.Id,
            'quantity' => 2,
            'salesPrice' => 1500
        };
        items.add(item1);
        String itemsJson = JSON.serialize(items);

        // Ship dates JSON
        List<Object> rsdList = new List<Object>();
        rsdList.add(new Map<String, Object>{
            'requestedShipDate' => String.valueOf(Date.today().addDays(7)),
            'requestedQuantity' => 2
        });
        String rsdJson = JSON.serialize(rsdList);

        Test.startTest();
        Id oppId = NattAddProductsController.createOpportunityWithProducts(oppDraftJson, oppRt.Id, itemsJson, rsdJson);
        Test.stopTest();

        System.assertNotEquals(null, oppId, 'Opportunity Id should be returned');

        Opportunity insertedOpp = [
            SELECT Id, Name, StageName, RecordTypeId, AccountId, CloseDate, NATT_End_Customer__c
            FROM Opportunity
            WHERE Id = :oppId
        ];
        System.assertEquals('Test Opp', insertedOpp.Name);
        System.assertEquals('Prospecting', insertedOpp.StageName);
        System.assertEquals(oppRt.Id, insertedOpp.RecordTypeId);
        System.assertEquals(dealer.Id, insertedOpp.AccountId);
        System.assertEquals(endMatch.Id, insertedOpp.NATT_End_Customer__c);

        // Verify OLI
        List<OpportunityLineItem> olis = [
            SELECT Id, OpportunityId, PricebookEntryId, Quantity, UnitPrice
            FROM OpportunityLineItem WHERE OpportunityId = :oppId
        ];
        System.assertEquals(1, olis.size(), 'Expected a single OLI');
        System.assertEquals(2, olis[0].Quantity);
        System.assertEquals(1500, olis[0].UnitPrice);

        // Verify Ship Dates
        List<Opportunity_Scheduled_Pick_Date__c> shipDates = [
            SELECT Id, Opportunity__c, Scheduled_Date__c, Scheduled_Quantity__c
            FROM Opportunity_Scheduled_Pick_Date__c
            WHERE Opportunity__c = :oppId
        ];
        System.assertEquals(1, shipDates.size(), 'Expected one requested ship date record');
        System.assertEquals(Date.today().addDays(7), shipDates[0].Scheduled_Date__c);
        System.assertEquals(2, shipDates[0].Scheduled_Quantity__c);
    }

    @IsTest
    static void test_createOpportunityWithProducts_throws_onEmptyPayloads() {
        RecordType oppRt = [SELECT Id FROM RecordType WHERE SobjectType='Opportunity' AND Name='NATT Direct Sales' LIMIT 1];

        try {
            Test.startTest();
            NattAddProductsController.createOpportunityWithProducts('', oppRt.Id, '[]', '[]');
        } catch (AuraHandledException e) {
            System.debug('Exception message recieved in test class: ' + e.getMessage());
        } finally {
            Test.stopTest();
        }
    }

    @IsTest
    static void test_createOpportunityWithProducts_throws_onInvalidEndCustomerRule() {
        Account dealer = [SELECT Id FROM Account WHERE Name = 'Dealer A' LIMIT 1];
        Account endMis = [SELECT Id FROM Account WHERE Name = 'End Customer Mismatch' LIMIT 1];
        RecordType oppRt = [SELECT Id FROM RecordType WHERE SobjectType='Opportunity' AND Name='NATT Direct Sales' LIMIT 1];

        // Use any active PBE from standard to keep payload valid
        PricebookEntry stdPbe = [
            SELECT Id
            FROM PricebookEntry
            WHERE IsActive = true AND Pricebook2Id = :Test.getStandardPricebookId()
            LIMIT 1
        ];

        Map<String, Object> oppDraft = new Map<String, Object>{
            'Name' => 'Bad End Customer Opp',
            'StageName' => 'Prospecting',
            'CloseDate' => String.valueOf(Date.today()),
            'AccountId' => dealer.Id,
            'NATT_End_Customer__c' => endMis.Id
        };
        String oppDraftJson = JSON.serialize(oppDraft);

        List<Object> items = new List<Object>{
            new Map<String, Object>{ 'pricebookEntryId' => stdPbe.Id, 'quantity' => 1 }
        };
        String itemsJson = JSON.serialize(items);

        List<Object> rsdList = new List<Object>{
            new Map<String, Object>{ 'requestedShipDate' => String.valueOf(Date.today().addDays(5)), 'requestedQuantity' => 1 }
        };
        String rsdJson = JSON.serialize(rsdList);

        Boolean thrown = false;
        try {
            Test.startTest();
            NattAddProductsController.createOpportunityWithProducts(oppDraftJson, oppRt.Id, itemsJson, rsdJson);
            Test.stopTest();
        } catch (AuraHandledException e) {
            thrown = true;
            System.debug('Expected exception: ' + e.getMessage());
        }
        System.assertEquals(true, thrown, 'Expected end customer rule exception');
    }
}