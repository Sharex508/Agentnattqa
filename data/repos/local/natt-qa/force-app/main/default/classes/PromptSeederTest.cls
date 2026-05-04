@IsTest
private class PromptSeederTest {
    @IsTest
    static void seedOppWinLossPrompt_createsPromptAndThreeOrderedSteps() {
        Test.startTest();
        Id promptId = PromptSeeder.seedOppWinLossPrompt();
        Test.stopTest();

        System.assertNotEquals(null, promptId, 'Prompt id should be returned.');

        Prompt__c prompt = [
            SELECT Id, Name, Object_Name__c, Prompt__c
            FROM Prompt__c
            WHERE Id = :promptId
            LIMIT 1
        ];
        System.assertEquals('Opportunity Win/Loss Trend (90 days)', prompt.Name);
        System.assertEquals('Account', prompt.Object_Name__c);
        System.assert(prompt.Prompt__c != null && prompt.Prompt__c.contains('Win rate and loss rate'));

        List<Rule__c> rules = [
            SELECT Id, Name, Output_Key__c, Step_Type__c, Order__c, Active__c
            FROM Rule__c
            WHERE Prompt__c = :promptId
            ORDER BY Order__c ASC
        ];
        System.assertEquals(3, rules.size(), 'Expected 3 rule steps.');
        System.assertEquals(1, Integer.valueOf(rules[0].Order__c));
        System.assertEquals(2, Integer.valueOf(rules[1].Order__c));
        System.assertEquals(3, Integer.valueOf(rules[2].Order__c));
        System.assertEquals(true, rules[0].Active__c);
        System.assertEquals(true, rules[1].Active__c);
        System.assertEquals(true, rules[2].Active__c);
        System.assertEquals('oppAggByStage', rules[0].Output_Key__c);
        System.assertEquals('topLost', rules[1].Output_Key__c);
        System.assertEquals('topWon', rules[2].Output_Key__c);
    }
}