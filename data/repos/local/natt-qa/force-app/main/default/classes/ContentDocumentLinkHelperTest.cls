@IsTest
public class ContentDocumentLinkHelperTest { 
    @IsTest
    public static void Test1() {
        // Create test data for the LinkedEntity
        Account testAcc1 = new Account(
            Name = 'test acc TT',
            NATT_Division__c = 'Truck Trailer'
        );
        CONTAINER_Service_Agreement__c serviceAgreement = new CONTAINER_Service_Agreement__c(account__c =testAcc1.id );
        insert serviceAgreement;
        
        // Create test ContentDocumentLink records
        Blob beforeblob=Blob.valueOf('Unit Test Attachment Body');
        
        ContentVersion cv = new ContentVersion();
        cv.title = 'test content trigger';      
        cv.PathOnClient ='test';           
        cv.VersionData =beforeblob;          
        insert cv;         
        
        ContentVersion testContent = [SELECT id, ContentDocumentId FROM ContentVersion where Id = :cv.Id];
        
        ContentDocumentLink contentlink=new ContentDocumentLink();
        contentlink.LinkedEntityId=serviceAgreement.id;
        contentlink.ShareType= 'I';
        contentlink.Visibility = 'InternalUsers';
        contentlink.ContentDocumentId=testcontent.ContentDocumentId;
        
        insert contentlink;
        
        list<ContentDocumentLink> cdlList = new list<ContentDocumentLink>();
        cdlList.add(contentlink);
        Test.startTest();
        ContentDocumentLinkHelper.updateVisiblePermission(cdlList);
        Test.stopTest();
    }
    
    
    @IsTest
    public static void TestForCaseRecords() {
        // Create test data for the LinkedEntity
        Account testAcc1 = new Account(
            Name = 'test acc TT',
            NATT_Division__c = 'Truck Trailer'
        );
        
        // Create test ContentDocumentLink records
        Blob beforeblob=Blob.valueOf('Unit Test Attachment Body');
        
        ContentVersion cv = new ContentVersion();
        cv.title = 'test content trigger';      
        cv.PathOnClient ='test';           
        cv.VersionData =beforeblob;          
        insert cv;         
        
        Case testCase = new Case();
        testCase.RecordTypeId = Schema.SObjectType.Case.getRecordTypeInfosByDeveloperName()
            .get('NATT_Service_Engineering_Field_Service').getRecordTypeId();
        testCase.AccountId = testAcc1.Id;
        testcase.Type = 'Inspection Record';
        testcase.NATT_Engine_Hours__c = 123;
        testcase.NATT_Serial_Number__c = 'TestSerial#123';
        testcase.NATT_Fail_Date__c = Date.Today();
        testcase.Trailer_Asset_ID__c = 'TestAsset';
        testcase.Technician_ID__c = 'TestTech#123';
        Insert testCase;
        
        ContentVersion testContent = [SELECT id, ContentDocumentId FROM ContentVersion where Id = :cv.Id];
        
        ContentDocumentLink contentlink=new ContentDocumentLink();
        contentlink.LinkedEntityId=testCase.id;
        contentlink.ShareType= 'I';
        contentlink.Visibility = 'InternalUsers';
        contentlink.ContentDocumentId=testcontent.ContentDocumentId;
        
        insert contentlink;
        
        list<ContentDocumentLink> cdlList = new list<ContentDocumentLink>();
        cdlList.add(contentlink);
        Test.startTest();
        ContentDocumentLinkHelper.AfterInsertHandler(cdlList);
        Test.stopTest();
    }
}