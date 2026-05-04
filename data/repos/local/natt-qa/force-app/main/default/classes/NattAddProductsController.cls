public with sharing class NattAddProductsController {

    public class ProductRow {
        @AuraEnabled public Id      pricebookEntryId;
        @AuraEnabled public Id      product2Id;
        @AuraEnabled public String  productName;
        @AuraEnabled public String  productCode;
        @AuraEnabled public Decimal unitPrice;
        @AuraEnabled public String  description;
        @AuraEnabled public String  family;
        @AuraEnabled public Boolean isBaseUnit;
    }

    public class LineItemIn {
        @AuraEnabled public Id      pricebookEntryId;
        @AuraEnabled public Decimal quantity;
        @AuraEnabled public Decimal salesPrice;
    }

    public class ValidateResult {
        @AuraEnabled public Boolean ok;
        @AuraEnabled public String  message;
    }

    public class RequestedShipDateWrapper {
        @AuraEnabled public Date    requestedShipDate;
        @AuraEnabled public Integer requestedQuantity;
    }

    
    @AuraEnabled(cacheable = true)
    public static List<ProductRow> getNattUnitsPricebookEntriesExtended() {

        Pricebook2 pb = [SELECT Id FROM Pricebook2 WHERE Name = 'NATT Units Price Book' LIMIT 1];

        List<PricebookEntry> pbes = [SELECT Id, UnitPrice, Product2Id, Product2.Name, Product2.ProductCode, Product2.Description, Product2.Family, Product2.NATT_Is_Base_Unit__c FROM PricebookEntry
            WHERE IsActive = true AND Pricebook2.IsActive = true AND Pricebook2Id = :pb.Id AND Product2.IsActive = true AND Product2.NATT_Is_Base_Unit__c = true];

        List<ProductRow> outRows = new List<ProductRow>();

        for (PricebookEntry p : pbes) {
            ProductRow r = new ProductRow();
            r.pricebookEntryId = p.Id;
            r.product2Id       = p.Product2Id;
            r.productName      = p.Product2.Name;
            r.productCode      = p.Product2.ProductCode;
            r.unitPrice        = p.UnitPrice;
            r.description      = p.Product2.Description;
            r.family           = p.Product2.Family;
            r.isBaseUnit       = (Boolean) p.Product2.get('NATT_Is_Base_Unit__c');

            outRows.add(r);
        }

        return outRows;
    }

   
    @AuraEnabled(cacheable = false)
    public static ValidateResult validateEndCustomer(Id oppAccountId, Id endCustomerId) {

        ValidateResult res = new ValidateResult();
        res.ok = true;
        res.message = null;

        if (oppAccountId == null || endCustomerId == null) {
            return res;
        }

        Account ec = [SELECT NATT_Dealership__c FROM Account WHERE Id = :endCustomerId LIMIT 1];

        if (ec.NATT_Dealership__c == null || ec.NATT_Dealership__c != oppAccountId) {
            res.ok = false;
            res.message = 'The selected End Customer is not associated with this Dealership.';
        }
        return res;
    }

    
    @AuraEnabled(cacheable = false)
    public static Id createOpportunityWithProducts( String oppDraftJson,Id recordTypeId,String itemsJson, String requestedShipDateJson) {
        if (String.isBlank(oppDraftJson)) {
            throw new AuraHandledException('Opportunity payload is empty.');
        }

        if (String.isBlank(itemsJson)) {
            throw new AuraHandledException('Product payload is empty.');
        }

        Map<String, Object> oppMap =(Map<String, Object>) JSON.deserializeUntyped(oppDraftJson);

        List<Object> itemsRaw =(List<Object>) JSON.deserializeUntyped(itemsJson);

        Opportunity opp = new Opportunity();
        opp.RecordTypeId = recordTypeId;

        if (oppMap.containsKey('Name')) {
            opp.Name = (String) oppMap.get('Name');
        }
        if (oppMap.containsKey('StageName')) {
            opp.StageName = (String) oppMap.get('StageName');
        }
        if (String.isBlank(opp.StageName)) {
            opp.StageName = 'Prospecting';
        }
        if (oppMap.containsKey('CloseDate') &&
            oppMap.get('CloseDate') != null) {

            opp.CloseDate = Date.valueOf((String) oppMap.get('CloseDate'));
        }
        if (oppMap.containsKey('OwnerId')) {
            opp.OwnerId = (String) oppMap.get('OwnerId');
        }
        if (oppMap.containsKey('AccountId')) {
            opp.AccountId = (String) oppMap.get('AccountId');
        }

        if (oppMap.containsKey('Product__c')) {
            opp.put('Product__c', oppMap.get('Product__c'));
        }
        if (oppMap.containsKey('NATT_Stock__c')) {
            opp.put('NATT_Stock__c', oppMap.get('NATT_Stock__c'));
        }
        if (oppMap.containsKey('Total_Quantity__c')) {
            opp.put('Total_Quantity__c', oppMap.get('Total_Quantity__c'));
        }
        if (oppMap.containsKey('Expected_Revenue__c')) {
            opp.put('Expected_Revenue__c', oppMap.get('Expected_Revenue__c'));
        }
        if (oppMap.containsKey('NATT_End_Customer__c')) {
            //opp.put('NATT_End_Customer__c', oppMap.get('NATT_End_Customer__c'));
            
            Object ecObj = oppMap.get('NATT_End_Customer__c');
                String ecStr = (ecObj == null) ? null : String.valueOf(ecObj);
            
                if (String.isBlank(ecStr) || ecStr == 'null') {
                    // treat cleared lookup as null (do not set on opp)
                    opp.put('NATT_End_Customer__c', null);
                } else {
                    opp.put('NATT_End_Customer__c', (Id) ecStr);
                }

        }
        if (oppMap.containsKey('NATT_Billing_Address__c')) {
            opp.put('NATT_Billing_Address__c',oppMap.get('NATT_Billing_Address__c'));
        }
        if (oppMap.containsKey('NATT_Shipping_Address__c')) {
            opp.put('NATT_Shipping_Address__c',oppMap.get('NATT_Shipping_Address__c'));
        }

        String recordTypeDevName = [SELECT DeveloperName FROM RecordType WHERE Id = :recordTypeId LIMIT 1 ].DeveloperName;

        enforceEndCustomerRule(opp, recordTypeDevName);
        insert opp;

        OpportunityQuoteCreationController.updatePricebookOnOpportunity(opp.Id, recordTypeId);

        List<OpportunityLineItem> olis = new List<OpportunityLineItem>();

        for (Object o : itemsRaw) {
            Map<String, Object> m = (Map<String, Object>) o;

            Id pbeId = (Id) m.get('pricebookEntryId');

            Decimal qty = (m.get('quantity') == null)
                ? 1
                : Decimal.valueOf(String.valueOf(m.get('quantity')));

            Decimal price = (m.get('salesPrice') == null)
                ? null
                : Decimal.valueOf(String.valueOf(m.get('salesPrice')));

            OpportunityLineItem oli =
                new OpportunityLineItem();

            oli.OpportunityId    = opp.Id;
            oli.PricebookEntryId = pbeId;
            oli.Quantity         = qty;

            if (price != null) {
                oli.UnitPrice = price;
            }

            olis.add(oli);
        }

        insert olis;

        List<RequestedShipDateWrapper> rsdList =
            (List<RequestedShipDateWrapper>) JSON.deserialize( requestedShipDateJson, List<RequestedShipDateWrapper>.class);

        List<Opportunity_Scheduled_Pick_Date__c> shipDates = new List<Opportunity_Scheduled_Pick_Date__c>();

        for (RequestedShipDateWrapper rsd : rsdList) {
            if (rsd.requestedShipDate == null || rsd.requestedQuantity == null) {

                throw new AuraHandledException( 'Requested Ship Date and Quantity are required.' );
            }

            shipDates.add(
                new Opportunity_Scheduled_Pick_Date__c(
                    Opportunity__c        = opp.Id,
                    Scheduled_Date__c     = rsd.requestedShipDate,
                    Scheduled_Quantity__c = rsd.requestedQuantity
                )
            );
        }

        insert shipDates;

        return opp.Id;
    }

    private static void enforceEndCustomerRule(Opportunity opp,String recordTypeDevName) {
        if (String.isBlank(recordTypeDevName)) return;
        if (opp.AccountId == null) return;
        //if (opp.get('NATT_End_Customer__c') == null) return;
       
        Object ecObj = opp.get('NATT_End_Customer__c');
        String ecStr = (ecObj == null) ? null : String.valueOf(ecObj);
        if (String.isBlank(ecStr) || ecStr == 'null') return;
        
        Id endCustomerId = (Id) ecStr;


        if (!recordTypeDevName.startsWith('NATT') && !recordTypeDevName.startsWith('MX') && !recordTypeDevName.startsWith('CTM')  && !recordTypeDevName.startsWith('CTBR')) {
            return;
        }

        //Id endCustomerId =(Id) opp.get('NATT_End_Customer__c');

        Account endCustomer = [SELECT NATT_Dealership__c FROM Account WHERE Id = :endCustomerId LIMIT 1];

        if (endCustomer.NATT_Dealership__c != null && endCustomer.NATT_Dealership__c != opp.AccountId) {

            throw new AuraHandledException('The End Customer you selected does not belong to this Dealership.');
        }
    }
}