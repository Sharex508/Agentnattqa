public class OpportunityScheduleHandler {
    
    public static void syncPickDatesToSchedule(List<Opportunity_Scheduled_Pick_Date__c> pickDates) {
        Boolean flagOppOli = false;
        if (pickDates == null || pickDates.isEmpty()) return;
        
        Set<Id> oppIds = new Set<Id>();
        for (Opportunity_Scheduled_Pick_Date__c pd : pickDates) {
            if (pd.Opportunity__c != null) oppIds.add(pd.Opportunity__c);
        }
        if (oppIds.isEmpty()) return;
        
        
        List<OpportunityLineItem> baseUnitOLIs = [
            SELECT Id, OpportunityId, UnitPrice, Product2.Name,
            Product2.CanUseQuantitySchedule, Product2.CanUseRevenueSchedule
            FROM OpportunityLineItem
            WHERE OpportunityId IN :oppIds 
            AND Product2.NATT_Is_Base_Unit__c = true and SBQQ__QuoteLine__c = null
            AND Opportunity.RecordType.Name IN ('Units', 'CTBR Units', 'CONTAINER Opportunity')
            ORDER BY CreatedDate ASC 
        ];
        
        List<OpportunityLineItem> baseUnitOLIFromQuote = [
            SELECT Id, OpportunityId, UnitPrice, Product2.Name,
            Product2.CanUseQuantitySchedule, Product2.CanUseRevenueSchedule, 
            SBQQ__QuoteLine__r.NATT_Requested_Ship_Date__c,
            SBQQ__QuoteLine__r.SBQQ__Quantity__c,
            SBQQ__QuoteLine__r.NATT_Net_Total__c
            FROM OpportunityLineItem
            WHERE OpportunityId IN :oppIds 
            AND Product2.NATT_Is_Base_Unit__c = true and SBQQ__QuoteLine__c != null
            AND Opportunity.RecordType.Name IN ('Units', 'CTBR Units', 'CONTAINER Opportunity')
            ORDER BY CreatedDate ASC 
        ];
        
        //if (baseUnitOLIs.isEmpty()) return;
        
        if(baseUnitOLIs.isEmpty() && baseUnitOLIFromQuote.isEmpty())
        {
            return;
        }
        else if ((baseUnitOLIs.isEmpty() == false) && baseUnitOLIFromQuote.isEmpty() )
        {
            flagOppOli = true;
        }
        else if (baseUnitOLIs.isEmpty()  && ( baseUnitOLIFromQuote.isEmpty()== false) )
        {
            flagOppOli = false;
        }
        
        if (flagOppOli)
        {
            Set<Id> oliIds = new Map<Id, OpportunityLineItem>(baseUnitOLIs).keySet();
            
            //  Query existing schedules and map them by "OLI_ID + PickDate_ID"
            
            Map<String, OpportunityLineItemSchedule> existingSchedMap = new Map<String, OpportunityLineItemSchedule>();
            
            for (OpportunityLineItemSchedule existingSched : [
                
                SELECT Id, OpportunityLineItemId, Description 
                
                FROM OpportunityLineItemSchedule 
                
                WHERE OpportunityLineItemId IN :oliIds
                
            ]) {
                
                if (String.isNotBlank(existingSched.Description)) {
                    
                    try {
                        
                        Id pickDateId = (Id)existingSched.Description.trim();
                        
                        String key = existingSched.OpportunityLineItemId + '_' + pickDateId;
                        
                        existingSchedMap.put(key, existingSched);
                        
                    } catch (Exception e) {
                        
                    }
                    
                }
                
            }
            
            List<OpportunityLineItemSchedule> schedulesToUpsert = new List<OpportunityLineItemSchedule>();
            
            for (Opportunity_Scheduled_Pick_Date__c pd : pickDates) {
                
                if (pd.Id == null) continue; 
                
                Boolean errorAdded = false;
                
                if (pd.Scheduled_Date__c == null || pd.Scheduled_Quantity__c == null) continue;
                
                for (OpportunityLineItem oli : baseUnitOLIs) {
                    
                    if (oli.OpportunityId != pd.Opportunity__c) continue;
                    
                    if (!oli.Product2.CanUseQuantitySchedule || !oli.Product2.CanUseRevenueSchedule) {
                        
                        if (!errorAdded) {
                            
                            pd.addError('Scheduling cannot proceed for product "' + oli.Product2.Name + '" because it does not support both Quantity and Revenue scheduling. Please update the product configuration to enable these options.');
                            
                            errorAdded = true;
                            
                        }
                        
                        continue; 
                        
                    }
                    
                    
                    
                    String uniqueKey = oli.Id + '_' + pd.Id;
                    
                    OpportunityLineItemSchedule sched;
                    
                    if (existingSchedMap.containsKey(uniqueKey)) {
                        
                        sched = existingSchedMap.get(uniqueKey);
                        
                    } else {
                        
                        sched = new OpportunityLineItemSchedule();
                        
                        sched.OpportunityLineItemId = oli.Id;
                        
                        sched.Type = 'Both';
                        
                        sched.Description = String.valueOf(pd.Id); 
                        
                    }
                    
                    
                    
                    sched.Quantity = pd.Scheduled_Quantity__c;
                    
                    sched.Revenue = oli.UnitPrice * pd.Scheduled_Quantity__c;
                    
                    sched.ScheduleDate = pd.Scheduled_Date__c;
                    
                    schedulesToUpsert.add(sched);
                    
                }
                
            }
            
            if (!schedulesToUpsert.isEmpty()) {
                
                upsert schedulesToUpsert;
                
            }
        }
        
        else if (flagOppOli==false)
        {
            List<OpportunityLineItemSchedule> schedulesToUpsert = new List<OpportunityLineItemSchedule>();
            for (OpportunityLineItem oli : baseUnitOLIFromQuote) {
                
                if (!oli.Product2.CanUseQuantitySchedule ||!oli.Product2.CanUseRevenueSchedule) {
                    continue;
                }
                
                OpportunityLineItemSchedule sched = new OpportunityLineItemSchedule();
                sched = new OpportunityLineItemSchedule();
                sched.OpportunityLineItemId = oli.Id;
                sched.Type = 'Both';
                sched.Revenue = oli.SBQQ__QuoteLine__r.NATT_Net_Total__c;
                sched.Quantity = oli.SBQQ__QuoteLine__r.SBQQ__Quantity__c;
                sched.ScheduleDate = oli.SBQQ__QuoteLine__r.NATT_Requested_Ship_Date__c;
                schedulesToUpsert.add(sched);
            }
            if (!schedulesToUpsert.isEmpty()) {
                insert schedulesToUpsert;
            }
            
        }
    }
}