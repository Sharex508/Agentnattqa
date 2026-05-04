/*****************************************************************************************************************************************************************************************
* NAME          : DataQualityScoreCalculatorController
* @description  : Controller class for DataQualityScoreCalculator
* @author       : Rajasekharreddy Kotella   
* @date         : 06-jan-2026
* @testclasses : DataQualityScoreCalculatorControllerTest
* MODIFICATION LOG:  
* --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
* DEVELOPER                				DATE                					DESCRIPTION 
* --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
* Rajasekharreddy Kotella            06-jan-2026           					CCRN-3529 : Initial Version
****************************************************************************************************************************************************************************************
*/ 
public class DataQualityScoreCalculatorController {
    
    /** 
    * @description - This method will brings the Data quality
    * @param String recordId
    * @param String field
    * @return String
    */
    @AuraEnabled
    public static String calculateScore(String recordId, String field) {
        Id a_RecordId= recordId;
        String sObjName = a_RecordId.getSObjectType().getDescribe().getName();
        String query = 'SELECT '+field+',Data_Quality_Description__c from ' +  sObjName + ' WHERE Id =: recordId';
        Object[] dataValue = Database.query(query);
        String objStr = JSON.serialize(dataValue[0]);
        Map<String,Object> mapJSON = (Map<String,Object>) JSON.deserializeUntyped(objStr);
        System.debug(mapJSON.get('Data_Quality_Description__c'));       
        return '{"decNPSScoreForAccount": '+ mapJSON.get(field)
                + ',"intTotalResponsesCount": '+'"'+mapJSON.get('Data_Quality_Description__c')+'"'
                + ',"strMessage": '+ '"success"' + '}';
    }
    
}