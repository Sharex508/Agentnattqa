/********************************************************************************************************
* @author         (LTM)
* @description    This Quauable class to prepare data to send notification to external protal.
* @date           03/26/2026 [MM/DD/YYYY]
* 
* Modification Log:
* -------------------------------------------------------------------------------------------------------
* Developer                Date                  Description
* -------------------------------------------------------------------------------------------------------
* LTM               03/26/2026              Initial version
*********************************************************************************************************/

public class SendKnowledgeArticleToLicenscePortal implements Queueable, Database.AllowsCallouts {
    private List<Knowledge__kav> articles;
    private String eventType;
    
    public SendKnowledgeArticleToLicenscePortal(List<Knowledge__kav> articles, String eventType) {
        this.articles = articles;
        this.eventType = eventType;
    }
    
    public void execute(QueueableContext qc) {
        
        Set<Id> articleIds = new Set<Id>();
        
        for (Knowledge__kav a : articles) {
            articleIds.add(a.Id);
        }
        
        Map<Id, ContentVersion> latestFileByArticle = KnowledgeArticleUtil.getLatestVersionByArticle(articleIds);
        
        List<KnowledgeArticlePayload> payloads = new List<KnowledgeArticlePayload>();
        String baseUrl = URL.getOrgDomainUrl().toExternalForm();
        
        for (Knowledge__kav a : articles) {
            
            KnowledgeArticlePayload p = new KnowledgeArticlePayload();
            p.eventType               		= eventType;
            p.articleDescription      		= a.Message__c;
            p.articleId               		= String.valueOf(a.KnowledgeArticleId);
            p.articleContentType      		= a.Category__c;
            p.articleTitle            		= a.Title;
            p.articleSummary          		= a.Summary;            
            p.articleLanguage         		= a.Language;
            p.articleMinorChanges	  		= a.Is_Minor_Changes__c;
            p.SearchKeyMetaTags 			= a.NATT_Search_Key_Words_Meta_tags__c;
            p.articleRegion					= a.UCP_Region__c;
            p.articleInternalNotes 			= a.Internal_Notes__c;
            p.articleProduct				= a.CONTAINER_Product__c;
            p.articleModelName				= a.CONTAINER_Model_Name__c;
            p.articleOptions				= a.CONTAINER_Options__c;
            p.articleManualType				= a.CONTAINER_Manual_Type__c;
            p.IsMinorChanges				= a.Is_Minor_Changes__c;
            p.articleAuthor 				= UserInfo.getName();
            p.articleExpirationDate    		= a.Expiration_Date__c;
            p.articleLastPublishedDate 		= System.now();
            
            ContentVersion latestCV = latestFileByArticle.get(a.Id);
            if (latestCV != null) {
                p.fileContentVersionId 		= latestCV.Id;
                p.fileName             		= latestCV.Title +(String.isBlank(latestCV.FileExtension) ? '' : '.' + latestCV.FileExtension);
                p.fileType             		= latestCV.FileType;
                p.fileExtension        		= String.isBlank(latestCV.FileExtension) ? '' : '.' + latestCV.FileExtension;
                p.fileContentSize      		= latestCV.ContentSize;
                p.documentLink         		= baseUrl + '/services/data/v60.0/sobjects/ContentVersion/' +latestCV.Id + '/VersionData';
            }
            payloads.add(p);
        }
        
        if (!payloads.isEmpty()) {
             KnowledgeArticleCalloutservice.sendToExternal(payloads);
        }
    }
}