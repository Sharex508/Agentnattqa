/********************************************************************************************************
* @author         (LTM)
* @description    This is a apex class to get latest file related to Knowledge article.
* @date           03/26/2026 [MM/DD/YYYY]
* 
* Modification Log:
* -------------------------------------------------------------------------------------------------------
* Developer                Date                   Modification ID      Description
* -------------------------------------------------------------------------------------------------------
* LTM               03/26/2026                                  		Initial version
*********************************************************************************************************/
public class KnowledgeArticleUtil {
    
    /**
* Returns latest ContentVersion (IsLatest=true) per Knowledge__kav article
* across all ContentDocumentLinks. Chooses the newest pdf file by date.
*/
    private static final String FILE_TYPE='pdf';
    
    public static Map<Id, ContentVersion> getLatestVersionByArticle(Set<Id> articleIds) {
        Map<Id, ContentVersion> latestByArticle = new Map<Id, ContentVersion>();
        if (articleIds == null || articleIds.isEmpty()) return latestByArticle;
        
        Map<Id, List<ContentDocumentLink>> linksByArticle = new Map<Id, List<ContentDocumentLink>>();
        Set<Id> docIds = new Set<Id>();
        
        for (ContentDocumentLink cdl : [SELECT LinkedEntityId, ContentDocumentId FROM ContentDocumentLink 
                                        WHERE LinkedEntityId IN :articleIds]) 
        {
            docIds.add(cdl.ContentDocumentId);
            if (!linksByArticle.containsKey(cdl.LinkedEntityId)) {
                linksByArticle.put(cdl.LinkedEntityId, new List<ContentDocumentLink>());
            }
            linksByArticle.get(cdl.LinkedEntityId).add(cdl);
        }
        
        Map<Id, ContentVersion> latestVersionByDoc = new Map<Id, ContentVersion>();
        if (!docIds.isEmpty()) {
            String soql ='SELECT Id, ContentDocumentId, Title, FileExtension, FileType, ContentSize,' +
                'ContentModifiedDate, CreatedDate FROM ContentVersion WHERE ContentDocumentId IN :docIds AND '+
                'IsLatest = true AND FileExtension =: FILE_TYPE ORDER BY CreatedDate DESC';
            
            for (ContentVersion cv : Database.query(soql)) {
                latestVersionByDoc.put(cv.ContentDocumentId, cv);
            }
        }
        for (Id articleId : articleIds) {
            ContentVersion latestCV;
            List<ContentDocumentLink> links = linksByArticle.get(articleId);
            if (links == null) continue;
            for (ContentDocumentLink l : links) 
            {
                ContentVersion cv = latestVersionByDoc.get(l.ContentDocumentId);
                if (cv == null) continue;
                if (latestCV == null) {
                    latestCV = cv;
                } 
                else {
                    // fallback to CreatedDate
                    Datetime latestTime =  latestCV.CreatedDate;
                    Datetime currTime   =  cv.CreatedDate;
                    if (currTime != null && latestTime != null && currTime.getTime() > latestTime.getTime()) {
                        latestCV = cv;
                    }
                }
            }
            if (latestCV != null) {
                latestByArticle.put(articleId, latestCV);
            }
        }
        
        return latestByArticle;
    }
    
    public static void sendNotification(String title, string body, Id kavId){
        CustomNotificationType cnt = [SELECT Id FROM CustomNotificationType WHERE DeveloperName = 'Send_Notification_to_Owner' LIMIT 1];
        Messaging.CustomNotification notification = new Messaging.CustomNotification();
        notification.setTitle(title);
        notification.setBody(body);
        notification.setTargetId(kavId);
        notification.setNotificationTypeId(cnt.Id);
        Set<String> recipients = new Set<String>();
        recipients.add(UserInfo.getUserId());
        notification.send(recipients);   
    }
    
    public static void buildLog(String request, String body, Exception ex) {
        Salesforce_API_Logs__c log = new Salesforce_API_Logs__c();
        log.CTBR_ClassName__c = 'KnowledgeArticleCalloutservice';
        log.CTBR_MethodName__c = 'sendToExternal';
        log.CTBR_Request_From_Salesforce__c = request;
        log.CTBR_Response_From_SAP__c = body;
        
        if (ex != null) {
            log.CTBR_StackTrace__c = ex.getStackTraceString();
            log.CTBR_Exception_Type__c = ex.getTypeName();
            log.CTBR_Exception_Message__c = ex.getMessage();
            log.CTBR_Line_Number__c = ex.getLineNumber();
        }
        
        insert log;
    }
}