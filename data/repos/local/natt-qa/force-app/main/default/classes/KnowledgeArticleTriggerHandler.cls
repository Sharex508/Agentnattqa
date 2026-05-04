/********************************************************************************************************
* @author         (LTM)
* @description    This is a apex class to prepare data to send notification to License protal.
* @date           03/26/2026 [MM/DD/YYYY]
* 
* Modification Log:
* -------------------------------------------------------------------------------------------------------
* Developer                Date                       Description
* -------------------------------------------------------------------------------------------------------
* LTM               03/26/2026                                  		Initial version
*********************************************************************************************************/
public class KnowledgeArticleTriggerHandler {
    
    private static final List<String> ALLOWED_RECORDTYPE_DEVNAMES = System.Label.Kav_ShareToMobile_RecordType.split(';');
    
    @TestVisible private static final String STATUS_PUBLISHED = 'Published';
    @TestVisible private static final String PUBLISHSTATUS_ARCHIVED = 'Archived';
    
    private static final String EVENT_TYPE_DELETE = 'Delete';
    private static final String EVENT_TYPE_UPDATE = 'Update';
    //Trigger operation: Before insert and After update
    public static void run(System.TriggerOperation op,List<Knowledge__kav> newList) 
    {
        if (op == System.TriggerOperation.BEFORE_INSERT) {
        for (Knowledge__kav kav : newList) {
            kav.Status__c = 'Draft';
        }
    }
        else if (op == System.TriggerOperation.AFTER_UPDATE) {
            filterKnowledgeArticles(op, newList);
        }
        
    }
    // Once Knowledge article ARCHIVED then send payload to license portal to delete article. 
    @InvocableMethod(label='Get Knowledge Ids')
    public static void archive_KnowledgeArticles(List<Id> kavIds) {
        
        List<Knowledge__kav> result = new List<Knowledge__kav>();
        Set<Id> allowedRecordTypeIds = recordTypeSet();
        
        List<Knowledge__kav> newList = [
            SELECT Id, KnowledgeArticleId, Title, Summary,Category__c,NATT_Search_Key_Words_Meta_tags__c,Message__c,
            UCP_Region__c,Expiration_Date__c,Internal_Notes__c,CONTAINER_Product__c,CONTAINER_Model_Name__c,CONTAINER_Options__c,
            CONTAINER_Manual_Type__c,CONTAINER_Question_Answer__c,Is_Minor_Changes__c,Language, LastModifiedById, 
            LastPublishedDate,PublishStatus, Send_To_Container_Link_Mobile__c, Status__c, RecordTypeId
            FROM Knowledge__kav
            WHERE Id IN :kavIds
        ];
        
        for (Knowledge__kav kav : newList) {
            Boolean isEligibleToShare = kav.PublishStatus == PUBLISHSTATUS_ARCHIVED && kav.Send_To_Container_Link_Mobile__c == true && allowedRecordTypeIds.contains(kav.RecordTypeId);
            
            if (!isEligibleToShare) continue;
            result.add(kav);
        }
        
        if (!result.isEmpty()) {
            System.enqueueJob(new SendKnowledgeArticleToLicenscePortal(result, EVENT_TYPE_DELETE));
        }
    }
    
    //After Publishing the article check eligibility and share to License portal to create or update article.
    private static void filterKnowledgeArticles(System.TriggerOperation op,List<Knowledge__kav> newList) {
        List<Knowledge__kav> newArticles = new List<Knowledge__kav>();
        List<Knowledge__kav> newFinalArticles = new List<Knowledge__kav>();
        
        for(Knowledge__kav kav : newList){
            if(kav.Status__c == STATUS_PUBLISHED && kav.Send_To_Container_Link_Mobile__c == true){
                newArticles.add(kav);
            }
        }
        if(!newArticles.isEmpty()){
            Set<Id> allowedRecordTypeIds = recordTypeSet();
            for (Knowledge__kav kav : newArticles) {
                Boolean isEligibleToShare = allowedRecordTypeIds.contains(kav.RecordTypeId);
                if (!isEligibleToShare) continue;
                if (op == System.TriggerOperation.AFTER_UPDATE) {
                    newFinalArticles.add(kav);
                }
            }
            if (!newFinalArticles.isEmpty()) {
                System.enqueueJob(new SendKnowledgeArticleToLicenscePortal(newFinalArticles, EVENT_TYPE_UPDATE));
            }
        }
    }
    
    // As of now only UCP Container record type
    public static Set<Id> recordTypeSet() {
        Map<String, Schema.RecordTypeInfo> rtByDevName = Knowledge__kav.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName();
        
        Set<Id> allowedRtIds = new Set<Id>();
        for (String devName : ALLOWED_RECORDTYPE_DEVNAMES) {
            Schema.RecordTypeInfo rti = rtByDevName.get(devName);
            if (rti != null){
                allowedRtIds.add(rti.getRecordTypeId());
            }
        }
        return allowedRtIds;
    }
    
}