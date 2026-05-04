@IsTest
public class OpportunityScheduleHandlerTest {

    private static Id unitsRtId() {
        return [
            SELECT Id
            FROM RecordType
            WHERE SObjectType = 'Opportunity'
            AND Name = 'Units'
            LIMIT 1
        ].Id;
    }

    private static Map<String, Id> createBaseUnitProductAndPbe() {
        Id stdPbId = Test.getStandardPricebookId();

        Product2 p = new Product2(
            Name = 'Base Unit ' + String.valueOf(Math.random()),
            IsActive = true,
            CanUseQuantitySchedule = true,
            CanUseRevenueSchedule = true,
            NATT_Is_Base_Unit__c = true
        );
        insert p;

        PricebookEntry pbe = new PricebookEntry(
            Pricebook2Id = stdPbId,
            Product2Id = p.Id,
            UnitPrice = 100,
            IsActive = true
        );
        insert pbe;

        return new Map<String, Id>{ 'prodId' => p.Id, 'pbeId' => pbe.Id };
    }

    private static Opportunity createOpp() {
        Opportunity opp = new Opportunity(
            Name = 'Opp ' + String.valueOf(Math.random()),
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(15),
            Pricebook2Id = Test.getStandardPricebookId(),
            RecordTypeId = unitsRtId()
        );
        insert opp;
        return opp;
    }

    @IsTest
    static void testEarlyReturn_NullAndEmpty() {
        Test.startTest();
        OpportunityScheduleHandler.syncPickDatesToSchedule(null);
        OpportunityScheduleHandler.syncPickDatesToSchedule(new List<Opportunity_Scheduled_Pick_Date__c>());
        Test.stopTest();
        System.assert(true, 'No exception expected');
    }

    @IsTest
    static void testEarlyReturn_NoOppIds() {
        Opportunity_Scheduled_Pick_Date__c pd = new Opportunity_Scheduled_Pick_Date__c(
            Scheduled_Date__c = Date.today().addDays(1),
            Scheduled_Quantity__c = 1
        );

        Test.startTest();
        OpportunityScheduleHandler.syncPickDatesToSchedule(new List<Opportunity_Scheduled_Pick_Date__c>{ pd });
        Test.stopTest();

        System.assert(true, 'No exception expected');
    }

   
    @IsTest
    static void testEarlyReturn_NoBaseUnitOLIs() {
        Opportunity opp = createOpp();

        
        Opportunity_Scheduled_Pick_Date__c pd = new Opportunity_Scheduled_Pick_Date__c(
            Opportunity__c = opp.Id,
            Scheduled_Date__c = Date.today().addDays(2)
            //Scheduled_Quantity__c = 1
        );
        insert pd;

        Test.startTest();
        OpportunityScheduleHandler.syncPickDatesToSchedule(new List<Opportunity_Scheduled_Pick_Date__c>{ pd });
        Test.stopTest();

        Integer cnt = [SELECT COUNT() FROM OpportunityLineItemSchedule];
        System.assertEquals(0, cnt, 'No schedules expected when there are no base unit OLIs');
    }

   
    @IsTest
    static void testSkip_PickDateIdNull() {
        Opportunity opp = createOpp();

       
        Opportunity_Scheduled_Pick_Date__c pd = new Opportunity_Scheduled_Pick_Date__c(
            Opportunity__c = opp.Id,
            Scheduled_Date__c = Date.today().addDays(3),
            Scheduled_Quantity__c = 3
        );

        Test.startTest();
        OpportunityScheduleHandler.syncPickDatesToSchedule(new List<Opportunity_Scheduled_Pick_Date__c>{ pd });
        Test.stopTest();

        System.assert(true, 'No exception expected');
    }

   
    @IsTest
    static void testSkip_MissingScheduledFields() {
        Opportunity opp = createOpp();

        Opportunity_Scheduled_Pick_Date__c pdMissingDate = new Opportunity_Scheduled_Pick_Date__c(
            Opportunity__c = opp.Id,
            Scheduled_Quantity__c = 1
        );
        Opportunity_Scheduled_Pick_Date__c pdMissingQty = new Opportunity_Scheduled_Pick_Date__c(
            Opportunity__c = opp.Id,
            Scheduled_Date__c = Date.today().addDays(5)
        );

        Test.startTest();
        OpportunityScheduleHandler.syncPickDatesToSchedule(
            new List<Opportunity_Scheduled_Pick_Date__c>{ pdMissingDate, pdMissingQty }
        );
        Test.stopTest();

        System.assert(true, 'No exception expected');
    }

    @IsTest
    static void testBaseOliBranch_CreateSchedule() {
        Map<String, Id> ids = createBaseUnitProductAndPbe();
        Opportunity opp = createOpp();

        
        OpportunityLineItem oli = new OpportunityLineItem(
            OpportunityId = opp.Id,
            Quantity = 5,
            UnitPrice = 100,
            PricebookEntryId = ids.get('pbeId')
        );
        insert oli;

       
        Opportunity_Scheduled_Pick_Date__c pd = new Opportunity_Scheduled_Pick_Date__c(
            Opportunity__c = opp.Id,
            Scheduled_Date__c = Date.today().addDays(6),
            Scheduled_Quantity__c = 5
        );
        insert pd;

        Test.startTest();
        OpportunityScheduleHandler.syncPickDatesToSchedule(new List<Opportunity_Scheduled_Pick_Date__c>{ pd });
        Test.stopTest();

        OpportunityLineItemSchedule sch = [
            SELECT Quantity, Revenue, ScheduleDate, Description
            FROM OpportunityLineItemSchedule
            WHERE OpportunityLineItemId = :oli.Id
            LIMIT 1
        ];
        System.assertEquals(5, sch.Quantity);
        System.assertEquals(500, sch.Revenue); // 100 * 5
        System.assertEquals(Date.today().addDays(6), sch.ScheduleDate);
        System.assertEquals(String.valueOf(pd.Id), sch.Description);
    }

  
    @IsTest
    static void testBaseOliBranch_UpsertExistingSchedule() {
        Map<String, Id> ids = createBaseUnitProductAndPbe();
        Opportunity opp = createOpp();

        OpportunityLineItem oli = new OpportunityLineItem(
            OpportunityId = opp.Id,
            Quantity = 2,
            UnitPrice = 100,
            PricebookEntryId = ids.get('pbeId')
        );
        insert oli;

        Opportunity_Scheduled_Pick_Date__c pd = new Opportunity_Scheduled_Pick_Date__c(
            Opportunity__c = opp.Id,
            Scheduled_Date__c = Date.today().addDays(2),
            Scheduled_Quantity__c = 2
        );
        insert pd;
        

        OpportunityLineItemSchedule existing = new OpportunityLineItemSchedule(
            OpportunityLineItemId = oli.Id,
            Type = 'Both',
            Description = String.valueOf(pd.Id),
            Quantity = 2,
            Revenue = 200,
            ScheduleDate = Date.today().addDays(2)
        );
        insert existing;

         pd.Scheduled_Date__c = Date.today().addDays(9);
        update pd;

        Test.startTest();
        OpportunityScheduleHandler.syncPickDatesToSchedule(new List<Opportunity_Scheduled_Pick_Date__c>{ pd });
        Test.stopTest();

        OpportunityLineItemSchedule after = [
            SELECT Quantity, Revenue, ScheduleDate
            FROM OpportunityLineItemSchedule
            WHERE Id = :existing.Id
        ];
        System.assertEquals(2, after.Quantity);
        System.assertEquals(200, after.Revenue);
        System.assertEquals(Date.today().addDays(9), after.ScheduleDate);
    }

    
    @IsTest
    static void testQuoteBranch_InsertSchedule() {
        Map<String, Id> ids = createBaseUnitProductAndPbe();
        Opportunity opp = createOpp();

       
        SBQQ__Quote__c q = new SBQQ__Quote__c(SBQQ__Opportunity2__c = opp.Id);
        insert q;

        SBQQ__QuoteLine__c ql = new SBQQ__QuoteLine__c(
            SBQQ__Quote__c = q.Id,
            SBQQ__Product__c = ids.get('prodId'),
            SBQQ__Quantity__c = 3,
            NATT_Requested_Ship_Date__c = Date.today().addDays(7)
        );
        insert ql;

        
        OpportunityLineItem oliFromQuote = new OpportunityLineItem(
            OpportunityId = opp.Id,
            Quantity = 3,
            UnitPrice = 100,
            PricebookEntryId = ids.get('pbeId'),
            SBQQ__QuoteLine__c = ql.Id
        );
        insert oliFromQuote;

        
        Opportunity_Scheduled_Pick_Date__c pd = new Opportunity_Scheduled_Pick_Date__c(
            Opportunity__c = opp.Id,
            Scheduled_Date__c = Date.today().addDays(7),
            Scheduled_Quantity__c = 3
        );
        insert pd;

        Test.startTest();
        OpportunityScheduleHandler.syncPickDatesToSchedule(new List<Opportunity_Scheduled_Pick_Date__c>{ pd });
        Test.stopTest();

        OpportunityLineItemSchedule sch = [
            SELECT Quantity, ScheduleDate, OpportunityLineItemId
            FROM OpportunityLineItemSchedule
            WHERE OpportunityLineItemId = :oliFromQuote.Id
            LIMIT 1
        ];
        System.assertEquals(3, sch.Quantity);
        System.assertEquals(Date.today().addDays(7), sch.ScheduleDate);
    }
}