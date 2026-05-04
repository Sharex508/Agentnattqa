/*********************
Name of Class: NATT_OppScheduledPickDateSync
======================================================
Purpose:
NATT Opportunity/Quote Sync
======================================================
History
-------
AUTHOR                  DATE           DETAIL                 Description
Mahesh Meesala        18/03/2026      INITIAL Dev        NATT Opportunity/Quote Sync
*********************/

public with sharing class NATT_OppScheduledPickDateSync {
    
    public class Request {
        @InvocableVariable(required=true)
        public String quoteId;
        
        @InvocableVariable(required=true)
        public String oppId;
    }
    
    @InvocableMethod(
        label='NATT: Analyze & Reconcile Opportunity Scheduled Pick Dates'
        description='Analyzes Base Unit quote lines vs Opportunity_Scheduled_Pick_Date__c'
    )
    public static void analyzeAndOptionallyReconcile(List<Request> requests) {
        if (requests == null || requests.isEmpty()) return;

        Set<Id> quoteIds = new Set<Id>();
        Set<Id> oppIds = new Set<Id>();
        for (Request req : requests) {
            if(req.quoteId != null) quoteIds.add(req.quoteId);
            if(req.oppId != null) oppIds.add(req.oppId);
        }

        //  Fetch current Quote Lines with NATT_Is_Base_Unit__c = true
        List<SBQQ__QuoteLine__c> allQLs = [
            SELECT Id, SBQQ__Quote__c, SBQQ__Quote__r.SBQQ__Opportunity2__c, NATT_Requested_Ship_Date__c, SBQQ__Quantity__c 
            FROM SBQQ__QuoteLine__c WHERE SBQQ__Quote__c IN :quoteIds AND NATT_Is_Base_Unit__c = true AND NATT_Requested_Ship_Date__c != null
            AND SBQQ__Quantity__c != null AND SBQQ__Quantity__c > 0];
        
        //  Fetch all existing Opportunity Requested Ship Date records for these Opportunities
        List<Opportunity_Scheduled_Pick_Date__c> allExistingOSPDs = [SELECT Id FROM Opportunity_Scheduled_Pick_Date__c
            WHERE Opportunity__c IN :oppIds];

        // DELETE existing records Opportunity Requested Ship Date
        if (!allExistingOSPDs.isEmpty()) {
            try {
                delete allExistingOSPDs;
            } catch (DmlException e) {
                System.debug('Error deleting existing OSPDs: ' + e.getMessage());
            }
        }

        // Prepare new records to insert=>Opportunity Requested Ship Date
        List<Opportunity_Scheduled_Pick_Date__c> toInsert = new List<Opportunity_Scheduled_Pick_Date__c>();
        
        for (SBQQ__QuoteLine__c ql : allQLs) {
            toInsert.add(new Opportunity_Scheduled_Pick_Date__c(
                Opportunity__c = ql.SBQQ__Quote__r.SBQQ__Opportunity2__c,
                Scheduled_Date__c = ql.NATT_Requested_Ship_Date__c,
                Scheduled_Quantity__c = ql.SBQQ__Quantity__c
            ));
        }
        
        // INSERT new records for Opportunity Requested Ship Date
        if (!toInsert.isEmpty()) {
            try {
                insert toInsert;
            } catch (DmlException e) {
                System.debug('Error inserting new OSPDs: ' + e.getMessage());
            }
        }
    }
}