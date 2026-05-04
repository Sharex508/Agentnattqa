public with sharing class PromptCatalogController {
    @AuraEnabled(cacheable=true)
    public static List<Prompt__c> getPromptsForObject(String objectApiName, Id contextRecordId) {
        if (String.isBlank(objectApiName) && contextRecordId != null) {
            objectApiName = contextRecordId.getSObjectType().getDescribe().getName();
        }

        if (String.isBlank(objectApiName) || objectApiName == 'Prompt__c') {
            return queryAllPrompts();
        }

        List<Prompt__c> scopedPrompts = [
            SELECT Id, Name, Object_Name__c
            FROM Prompt__c
            WHERE Object_Name__c = :objectApiName
            ORDER BY Name
            LIMIT 200
        ];
        if (!scopedPrompts.isEmpty()) {
            return scopedPrompts;
        }
        return queryAllPrompts();
    }

    private static List<Prompt__c> queryAllPrompts() {
        return [
            SELECT Id, Name, Object_Name__c
            FROM Prompt__c
            ORDER BY Name
            LIMIT 200
        ];
    }
}