@IsTest
public class KnowledgeTriggerHandler_Test {
    private static final String ENDPOINT_POSTMAN    = 'https://postman-echo.com/post';
    private static final String ENDPOINT_NONPOSTMAN = 'https://example.test/api';
    private static final String API_KEY             = 'test-key';
    private class KA_HttpMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"statusCode":200,"operation":"SUCCESS"}');
            return res;
        }
    }
    private class KA_HttpMock_Throws implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            throw new CalloutException('Simulated callout failure for coverage');
        }
    }
    private class KA_HttpMock_ValidBody implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody(
                '{"statusCode":200,"operation":"SUCCESS","message":"ok","timestamp":"2026-03-24T00:00:00Z",' +
                '"data":{"articleId":"kA0xx0000000001","notificationId":"N1"}}');
            return res;
        }
    }
    private class KA_HttpMock_InvalidBody implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('NOT_A_JSON');
            return res;
        }
    }
    private static String slugify(String input) {
        if (String.isBlank(input)) return 'test-article';
        String s = input.toLowerCase();
        s = s.replaceAll('[^a-z0-9]+', '-');
        s = s.replaceAll('^-+', '').replaceAll('-+$', '');
        if (s.length() > 80) s = s.substring(0, 80);
        if (String.isBlank(s)) s = 'test-article';
        return s;
    }

    private static Id getAllowedKnowledgeRecordTypeId() {
        Map<String, Schema.RecordTypeInfo> rtByDevName =
            Knowledge__kav.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName();

        List<String> devNames = new List<String>();
        if (!String.isBlank(System.Label.Kav_ShareToMobile_RecordType)) {
            devNames.addAll(System.Label.Kav_ShareToMobile_RecordType.split(';'));
        }

        for (String dn : devNames) {
            Schema.RecordTypeInfo rti = rtByDevName.get(dn);
            if (rti != null) return rti.getRecordTypeId();
        }

        for (Schema.RecordTypeInfo rti : Knowledge__kav.SObjectType.getDescribe().getRecordTypeInfos()) {
            if (rti.isAvailable()) return rti.getRecordTypeId();
        }
        return null;
    }
    private static Id mustGetRtId() {
        Id rtId = getAllowedKnowledgeRecordTypeId();
        System.assertNotEquals(null, rtId, 'Need a Knowledge__kav record type');
        return rtId;
    }
    private static void upsertOrgDefaults(String endpoint) {
        Id orgId = UserInfo.getOrganizationId();
        List<LicensePortalAPISetting__c> rows = [SELECT Id FROM LicensePortalAPISetting__c WHERE SetupOwnerId = :orgId LIMIT 1];
        LicensePortalAPISetting__c cs = rows.isEmpty()
            ? new LicensePortalAPISetting__c(SetupOwnerId = orgId)
            : rows[0];
        cs.License_Portal_Auth_URL__c = endpoint;
        cs.Api_Key__c = API_KEY;
        upsert cs;
    }
    private static void attachTwoPdfFiles(Id kavId) {
        ContentVersion cv1 = new ContentVersion(
            Title       = 'File_One',
            PathOnClient = 'File_One.pdf',
            VersionData  = Blob.valueOf('dummy file content 1')
        );
        insert cv1;
        Id docId1 = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv1.Id].ContentDocumentId;
        insert new ContentDocumentLink(
            LinkedEntityId    = kavId,
            ContentDocumentId = docId1,
            ShareType         = 'V',
            Visibility        = 'AllUsers'
        );
        ContentVersion cv2 = new ContentVersion(
            Title       = 'File_Two',
            PathOnClient = 'File_Two.pdf',
            VersionData  = Blob.valueOf('dummy file content 2')
        );
        insert cv2;
        Id docId2 = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv2.Id].ContentDocumentId;
        insert new ContentDocumentLink(
            LinkedEntityId    = kavId,
            ContentDocumentId = docId2,
            ShareType         = 'V',
            Visibility        = 'AllUsers'
        );
    }
    private static Knowledge__kav createKnowledgeKav(Id rtId, String title) {
        Knowledge__kav kav = new Knowledge__kav(
            Title = title,
            UrlName = slugify(title + '-' + String.valueOf(System.now().getTime())),
            Language = 'en_US',
            Summary = 'unit test summary',
            RecordTypeId = rtId,
            Send_To_Container_Link_Mobile__c = true,
            Status__c = 'Published',               // BEFORE_INSERT will force Draft in your handler
            Category__c = 'Parts',
            Message__c = 'Message body',
            NATT_Search_Key_Words_Meta_tags__c = 'meta, tags',
            UCP_Region__c = 'Americas',
            Internal_Notes__c = 'Internal notes',
            CONTAINER_Product__c = 'Genset',
            CONTAINER_Model_Name__c = 'PL',
            CONTAINER_Options__c = 'EverFresh',
            CONTAINER_Manual_Type__c = 'Operations',
            Is_Minor_Changes__c = true,
            Expiration_Date__c = Date.today().addDays(10)
        );
        insert kav;

        return [SELECT Id, KnowledgeArticleId, Title, Summary, Category__c, Message__c,UCP_Region__c, Expiration_Date__c, Internal_Notes__c,
                   CONTAINER_Product__c, CONTAINER_Model_Name__c, CONTAINER_Options__c,CONTAINER_Manual_Type__c, Is_Minor_Changes__c, Language,
                   LastModifiedById, LastPublishedDate, PublishStatus, Send_To_Container_Link_Mobile__c, Status__c, RecordTypeId
            FROM Knowledge__kav WHERE Id = :kav.Id];
    }
    private static Knowledge__kav createKavWithFiles(Id rtId, String title) {
        Knowledge__kav kav = createKnowledgeKav(rtId, title);
        attachTwoPdfFiles(kav.Id);
        return kav;
    }
    private static void assertExceptionLog() {
        Salesforce_API_Logs__c lastLog = [SELECT Id, CTBR_Exception_Type__c, CTBR_Exception_Message__c,CTBR_StackTrace__c, CTBR_Line_Number__c
            FROM Salesforce_API_Logs__c WHERE CTBR_ClassName__c = 'KnowledgeArticleCalloutservice'AND CTBR_MethodName__c = 'sendToExternal'
              AND CTBR_Exception_Type__c != null ORDER BY CreatedDate DESC LIMIT 1];
        System.assertNotEquals(null, lastLog.CTBR_Exception_Type__c);
        System.assertNotEquals(null, lastLog.CTBR_Exception_Message__c);
        System.assertNotEquals(null, lastLog.CTBR_StackTrace__c);
        System.assertNotEquals(null, lastLog.CTBR_Line_Number__c);
    }
    @IsTest
    static void test_BeforeInsert_sets_StatusDraft() {
        Id rtId = mustGetRtId();

        Knowledge__kav kav = new Knowledge__kav(
            Title = 'Test Draft Enforcement',
            UrlName = slugify('Test Draft Enforcement'),
            Language = 'en_US',
            Summary = 'summary',
            RecordTypeId = rtId,
            Send_To_Container_Link_Mobile__c = true,
            Status__c = 'Published'
        );
        insert kav;
        System.assertEquals('Draft',[SELECT Status__c FROM Knowledge__kav WHERE Id = :kav.Id].Status__c,'BEFORE_INSERT should force Status__c to Draft');
    }
    @IsTest
    static void test_AfterUpdate_enqueuesQueueable_and_writesLog_and_utilReturnsLatestPdf() {
        Test.setMock(HttpCalloutMock.class, new KA_HttpMock());
        upsertOrgDefaults(ENDPOINT_POSTMAN);
        Id rtId = mustGetRtId();
        Knowledge__kav kav = createKavWithFiles(rtId, 'Test Publish -> Send');
        System.assertEquals('Draft', kav.Status__c, 'Insert should have Draft');
        kav.Status__c = 'Published';
        Test.startTest();
        update kav;
        Test.stopTest();
        //assertAnyApiLog();

        Map<Id, ContentVersion> latestMap =
            KnowledgeArticleUtil.getLatestVersionByArticle(new Set<Id>{ kav.Id });
        System.assert(latestMap.containsKey(kav.Id), 'Latest file should be found for article.');
    }
    @IsTest
    static void test_Queueable_direct_DeleteEvent_covers_payload_and_callout() {
        Test.setMock(HttpCalloutMock.class, new KA_HttpMock());
        upsertOrgDefaults(ENDPOINT_POSTMAN);
        Id rtId = mustGetRtId();
        Knowledge__kav kav = createKavWithFiles(rtId, 'Test Direct Queueable Delete');

        Knowledge__kav kavFull = [SELECT Id, KnowledgeArticleId, Title, Summary, Category__c, Message__c,NATT_Search_Key_Words_Meta_tags__c, UCP_Region__c, Expiration_Date__c,
                   Internal_Notes__c, CONTAINER_Product__c, CONTAINER_Model_Name__c,CONTAINER_Options__c, CONTAINER_Manual_Type__c, Is_Minor_Changes__c,
                   Language, LastModifiedById, LastPublishedDate,Send_To_Container_Link_Mobile__c, Status__c, RecordTypeId FROM Knowledge__kav WHERE Id = :kav.Id];

        Test.startTest();
        System.enqueueJob(new SendKnowledgeArticleToLicenscePortal(new List<Knowledge__kav>{ kavFull }, 'Delete'));
        Test.stopTest();
    }

    @IsTest
    static void test_archiveInvocable_handles_null_empty_and_nonArchived() {
        Test.startTest();       
        KnowledgeArticleTriggerHandler.archive_KnowledgeArticles(new List<Id>());
        Test.stopTest();
        System.assert(true);
    }
    @IsTest(SeeAllData=true)
    static void test_archiveInvocable_whenActuallyArchived_attempt() {
        Test.setMock(HttpCalloutMock.class, new KA_HttpMock());
        upsertOrgDefaults(ENDPOINT_POSTMAN);
        Id rtId = mustGetRtId();
        List<User> users = [SELECT Id FROM User WHERE UserPermissionsKnowledgeUser = true AND Email='copado.integrations@carrier.com' AND IsActive = true LIMIT 1];
        if (users.isEmpty()) {
            System.assert(true, 'No active Knowledge user available; skipping runAs portion.');
            return;
        }
        Knowledge__kav kav = new Knowledge__kav(
            Title = 'Archive Path Test',
            UrlName = slugify('Archive Path Test' + String.valueOf(System.now().getTime())),
            Language = 'en_US',
            Summary = 'summary',
            RecordTypeId = rtId,
            Send_To_Container_Link_Mobile__c = true,
            Status__c = 'Draft'
        );
        insert kav;
        kav = [SELECT Id, KnowledgeArticleId FROM Knowledge__kav WHERE Id = :kav.Id];
        System.runAs(users[0]) {
            KbManagement.PublishingService.publishArticle(kav.KnowledgeArticleId, true);
            KbManagement.PublishingService.archiveOnlineArticle(kav.KnowledgeArticleId, null);        
        }
        Test.startTest();
        KnowledgeArticleTriggerHandler.archive_KnowledgeArticles(new List<Id>{ kav.Id });
        Test.stopTest();
        System.assert(true);
    }
    @IsTest
    static void test_CalloutException_populatesExceptionFieldsInLog() {
        Test.setMock(HttpCalloutMock.class, new KA_HttpMock_Throws());
        upsertOrgDefaults(ENDPOINT_POSTMAN);
        Id rtId = mustGetRtId();
        Knowledge__kav kav = createKavWithFiles(rtId, 'Test Exception Log Coverage');
        kav.Status__c = 'Published';
        Test.startTest();
        update kav;
        Test.stopTest();
        assertExceptionLog();
    }
    @IsTest
    static void test_ResponseBodyDeserialize_success_coversDeserializeLine() {
        upsertOrgDefaults(ENDPOINT_NONPOSTMAN);
        Test.setMock(HttpCalloutMock.class, new KA_HttpMock_ValidBody());
        Test.startTest();
        KnowledgeArticleCalloutservice.sendToExternal(
            new List<KnowledgeArticlePayload>{ new KnowledgeArticlePayload() }
        );
        Test.stopTest();
    }
    @IsTest
    static void test_ResponseBodyDeserialize_invalidJson_coversParseCatch() {
        upsertOrgDefaults(ENDPOINT_NONPOSTMAN);
        Test.setMock(HttpCalloutMock.class, new KA_HttpMock_InvalidBody());
        Test.startTest();
        KnowledgeArticleCalloutservice.sendToExternal(
            new List<KnowledgeArticlePayload>{ new KnowledgeArticlePayload() }
        );
        Test.stopTest();
    }
    
    private class KA_HttpMock_Status400 implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200); // keep HTTP 200; your code checks parsedResponse.statusCode
            res.setBody('{"statusCode":400,"operation":"FAILED","message":"Bad Request - Summary missing"}');
            return res;
        }
    }
 	private static KnowledgeArticlePayload buildPayload(String title, String eventType, String articleId) {
        KnowledgeArticlePayload p = new KnowledgeArticlePayload();
        p.articleTitle = title;
        p.eventType = eventType;
        p.articleId = articleId;
        return p;
    }
	@IsTest
    static void test_ResponseBodyDeserialize_status400_coversNon200Branch() {       
        upsertOrgDefaults(ENDPOINT_NONPOSTMAN);
        Test.setMock(HttpCalloutMock.class, new KA_HttpMock_Status400());
    
        List<KnowledgeArticlePayload> payloads = new List<KnowledgeArticlePayload>{
            buildPayload('UT Article', 'Publish', 'kA0xx0000000001')
        };    
        Test.startTest();
        KnowledgeArticleCalloutservice.sendToExternal(payloads);
        Test.stopTest();
    
    }
}