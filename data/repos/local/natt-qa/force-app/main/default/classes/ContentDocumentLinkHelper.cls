/* Created a Apex class to create a ContentDocumentLinkHelper to update the logic while document upload
* Created by : Rajasekharreddy Kotella
* Created on : 04-10-2024
* Class Name : ServiceAgreementTriggerHelper
*/
public class ContentDocumentLinkHelper {
    public static void updateVisiblePermission(list<ContentDocumentLink> cdlList ){
        for (ContentDocumentLink cdl : cdlList) {
            if (cdl.LinkedEntityId.getSObjectType().getDescribe().getName() == 'CONTAINER_Service_Agreement__c') {
                cdl.visibility = 'AllUsers';
                cdl.ShareType = 'V';
            }
        }
    }
    
    //CAP-13554 - Changes 
    public static void AfterInsertHandler(list<ContentDocumentLink> cdlList)
    {   
        //get the case record to be updated
        list<case> updatecaserecs = new list<case>();
        Id CaseRecTypeId = Schema.SObjectType.Case.getRecordTypeInfosByDeveloperName()
            .get('NATT_Service_Engineering_Field_Service').getRecordTypeId();
        
        list<id> caseIds = new list<id>();
        for (ContentDocumentLink cdl : cdlList) {
            if (cdl.LinkedEntityId.getSObjectType().getDescribe().getName() == 'case') {
                caseIds.add(cdl.LinkedEntityId);
                
            }
            
            updatecaserecs = new list<case>();
            list<Case> lstCase = [Select id,Status,IsClosed,RecordTypeId,NATT_Close_Reason__c 
                                  from case 
                                  where ID In: caseIds and Type = 'Inspection Record'   ];
            for (Case CaseRec : lstCase )
            {
                if (CaseRec.RecordTypeId == CaseRecTypeId && CaseRec.IsClosed==false)
                {
                    CaseRec.Status = 'Closed';
                    CaseRec.NATT_Close_Reason__c = 'Technical Information Provided';
                    updatecaserecs.add(CaseRec);
                }
            }
        }
        try {
            update updatecaserecs;
            System.debug('Case updated Successfully !!!');  
        }
        catch(Exception e)
        {
           System.debug('Error updating case'  + e);   
        }
    }
}