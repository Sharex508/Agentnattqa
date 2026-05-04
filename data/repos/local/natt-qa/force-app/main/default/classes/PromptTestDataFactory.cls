@IsTest
public class PromptTestDataFactory {
    public static Account createAccount(String name) {
        Account accountRow = new Account(
            Name = name,
            NATT_Organization__c = 'CTB',
            NATT_Region__c = 'Southeast'
        );
        insert accountRow;
        return accountRow;
    }

    public static Opportunity createOpportunity(Id accountId, String stageName) {
        Opportunity opp = new Opportunity(
            Name = 'Test Opportunity ' + String.valueOf(Math.mod(Crypto.getRandomInteger(), 1000000)),
            AccountId = accountId,
            StageName = stageName,
            CloseDate = Date.today().addDays(30)
        );
        insert opp;
        return opp;
    }

    public static Prompt__c createPrompt(String name, String objectName, String promptText) {
        Prompt__c promptRow = new Prompt__c(
            Name = name,
            Object_Name__c = objectName,
            Prompt__c = promptText,
            Query__c = null,
            Series_of_steps__c = null
        );
        insert promptRow;
        return promptRow;
    }

    public static Rule__c createRule(
        Id promptId,
        Integer orderVal,
        String outputKey,
        String stepType,
        String stepName,
        String queryText,
        Boolean active,
        String conditionExpr,
        String stepDescription
    ) {
        Rule__c ruleRow = new Rule__c(
            Name = stepName,
            Prompt__c = promptId,
            Order__c = orderVal,
            Output_Key__c = outputKey,
            Step_Type__c = stepType,
            Step_Name__c = stepName,
            Query__c = queryText,
            Active__c = active,
            Condition_Expr__c = conditionExpr,
            Step_Description__c = stepDescription
        );
        insert ruleRow;
        return ruleRow;
    }

    public static RuleCondition__c createCondition(
        Id ruleId,
        Integer sequence,
        String fieldApi,
        String operator,
        String valueType,
        String value,
        String logical
    ) {
        RuleCondition__c row = new RuleCondition__c(
            Rule__c = ruleId,
            Sequence__c = sequence,
            Field_API__c = fieldApi,
            Operator__c = operator,
            Value_Type__c = valueType,
            Value__c = value,
            Logical_Operator__c = logical,
            Active__c = true
        );
        insert row;
        return row;
    }

    public static User createStandardUser(String uniqueTag) {
        Profile profile = [SELECT Id FROM Profile WHERE UserType = 'Standard' LIMIT 1];
        String unique = String.valueOf(DateTime.now().getTime()) + uniqueTag;
        User userRow = new User(
            LastName = 'PromptUser',
            Alias = ('pu' + uniqueTag).left(8),
            Email = 'prompt+' + unique + '@example.com',
            Username = 'prompt+' + unique + '@example.com',
            CommunityNickname = ('prompt' + unique).left(40),
            TimeZoneSidKey = 'America/New_York',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            ProfileId = profile.Id
        );
        insert userRow;
        return userRow;
    }
}