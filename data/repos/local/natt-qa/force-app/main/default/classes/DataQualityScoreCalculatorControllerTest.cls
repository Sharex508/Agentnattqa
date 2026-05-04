@isTest
public class DataQualityScoreCalculatorControllerTest {
    
    @testSetup()
    static void setupData() {
        Id accountRecordTypeId = [SELECT Id FROM RecordType WHERE SObjectType = 'Account' AND Name = 'Dealer' LIMIT 1].Id;
        
        Account objAccount = new Account(
            Name = 'Dealer',
            NATT_Organization__c = 'NATT',
            NATT_Region__c = 'East',
            RecordTypeId = accountRecordTypeId
        );
        insert objAccount;
    }
    
    /** 
* @description - test method to check score calculation
* @return void
*/
    @isTest
    static void calculateScore() {
        Account objAccount = [SELECT Id FROM Account LIMIT 1];
        Test.startTest();
        String strResponse = DataQualityScoreCalculatorController.calculateScore(objAccount.Id, 'Data_Quality_Score__c');
        Test.stopTest();
        Map<String, Object> mapStringToValues = (Map<String, Object>) JSON.deserializeUntyped(strResponse);
        String strMessage = String.valueOf(mapStringToValues.get('strMessage'));
        System.assert(strMessage == 'success','Responses not found for the account');        
    }
}