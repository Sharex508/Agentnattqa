/********************************************************************************************************
* @author         (LTM)
* @description    This is a apex class to call License protal and send payload.
* @date           03/26/2026 [MM/DD/YYYY]
* 
* Modification Log:
* -------------------------------------------------------------------------------------------------------
* Developer                Date                   Modification ID      Description
* -------------------------------------------------------------------------------------------------------
* LTM               03/26/2026                                  		Initial version
*********************************************************************************************************/
public class KnowledgeArticleCalloutservice {
    
    public static void sendToExternal(List<KnowledgeArticlePayload> payloads) {
        String requestBody;
        try { 
            LicensePortalAPISetting__c config = LicensePortalAPISetting__c.getOrgDefaults();
            
            HttpRequest req = new HttpRequest();
            req.setEndpoint(config.License_Portal_Auth_URL__c);
            req.setHeader('Ocp-Apim-Subscription-Key', config.Api_Key__c);
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/json');
            req.setHeader('Accept', 'application/json');
            req.setTimeout(120000);
            requestBody = JSON.serialize(payloads);
            req.setBody(requestBody);
            
            Http http = new Http();
            String responseBody = null;
            HttpResponse res = http.send(req);
            responseBody = res.getBody();
            
            KnowledgeArticleCalloutPayload parsedResponse = (KnowledgeArticleCalloutPayload)JSON.deserialize(responseBody, KnowledgeArticleCalloutPayload.class);
            if(parsedResponse.statusCode != 200){
                KnowledgeArticleUtil.buildLog(requestBody, responseBody, null);
                 KnowledgeArticleUtil.sendNotification(payloads[0].articleTitle+' This article not '+payloads[0].eventType+'d' +' in the License Portal.', parsedResponse.message, payloads[0].articleId);
            }
            else {
                 KnowledgeArticleUtil.sendNotification(payloads[0].articleTitle, ' This article has been successfully '+payloads[0].eventType+'d' +' in the License Portal.', payloads[0].articleId);
            }
            
        } catch (Exception e) {
            KnowledgeArticleUtil.buildLog(requestBody, '', e);
            KnowledgeArticleUtil.sendNotification(payloads[0].articleTitle, e.getMessage(), payloads[0].articleId);

        }
    }
    
    public class KnowledgeArticleCalloutPayload {
        public Integer statusCode;
        public String operation;
        public String message;
        public String timestamp;
        public ResponseData data;
    }
    
    public class ResponseData {
        public String articleId;
        public String notificationId;
    }
    
}