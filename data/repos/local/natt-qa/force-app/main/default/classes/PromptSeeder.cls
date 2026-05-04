public with sharing class PromptSeeder {
    private class ResolvedSchema {
        String promptObjectName;
        String promptQuery;
        String promptPrompt;
        String promptSeries;
        String rulePromptLookup;
        String ruleStepName;
        String ruleStepDescription;
        String ruleQuery;
        String ruleOrder;
        String ruleStepType;
        String ruleOutputKey;
        String ruleActive;
    }

    public static Id seedOppWinLossPrompt() {
        ResolvedSchema s = resolveSchema();

        SObject prompt = Schema.getGlobalDescribe().get('Prompt__c').newSObject();
        prompt.put('Name', 'Opportunity Win/Loss Trend (90 days)');
        prompt.put(s.promptObjectName, 'Account');
        prompt.put(s.promptPrompt, promptText());
        prompt.put(s.promptQuery, null);
        prompt.put(s.promptSeries, null);
        insert prompt;

        List<SObject> steps = new List<SObject>();
        steps.add(buildRuleStep(s, (Id) prompt.get('Id'), 1, 'oppAggByStage', 'SOQL_AGG', 'Agg by Stage', null,
            'SELECT StageName, COUNT(Id), SUM(Amount) ' +
            'FROM Opportunity ' +
            'WHERE AccountId = \'{!Record.Id}\' ' +
            'AND CloseDate = LAST_N_DAYS:90 ' +
            'GROUP BY StageName ' +
            'ORDER BY COUNT(Id) DESC'
        ));
        steps.add(buildRuleStep(s, (Id) prompt.get('Id'), 2, 'topLost', 'SOQL_LIST', 'Top Lost Opps', null,
            'SELECT Id, Name, Amount, CloseDate, StageName, Owner.Name ' +
            'FROM Opportunity ' +
            'WHERE AccountId = \'{!Record.Id}\' ' +
            'AND IsClosed = true AND IsWon = false ' +
            'AND CloseDate = LAST_N_DAYS:90 ' +
            'ORDER BY CloseDate DESC ' +
            'LIMIT 5'
        ));
        steps.add(buildRuleStep(s, (Id) prompt.get('Id'), 3, 'topWon', 'SOQL_LIST', 'Top Won Opps', null,
            'SELECT Id, Name, Amount, CloseDate, StageName, Owner.Name ' +
            'FROM Opportunity ' +
            'WHERE AccountId = \'{!Record.Id}\' ' +
            'AND IsWon = true ' +
            'AND CloseDate = LAST_N_DAYS:90 ' +
            'ORDER BY CloseDate DESC ' +
            'LIMIT 5'
        ));
        insert steps;

        return (Id) prompt.get('Id');
    }

    private static SObject buildRuleStep(
        ResolvedSchema s,
        Id promptId,
        Integer orderVal,
        String outputKey,
        String stepType,
        String stepName,
        String stepDescription,
        String queryText
    ) {
        SObject step = Schema.getGlobalDescribe().get('Rule__c').newSObject();
        step.put('Name', stepName);
        step.put(s.rulePromptLookup, promptId);
        if (s.ruleStepName != 'Name') {
            step.put(s.ruleStepName, stepName);
        }
        if (s.ruleStepDescription != null) {
            step.put(s.ruleStepDescription, stepDescription);
        }
        step.put(s.ruleQuery, queryText);
        step.put(s.ruleOrder, orderVal);
        step.put(s.ruleStepType, stepType);
        step.put(s.ruleOutputKey, outputKey);
        step.put(s.ruleActive, true);
        return step;
    }

    private static String promptText() {
        return 'You are a Salesforce sales operations analyst.\n' +
            'Using the evidence JSON, summarize:\n' +
            '1) Total Opportunities by Stage (Won vs Lost vs Open) in last 90 days\n' +
            '2) Win rate and loss rate\n' +
            '3) Top 5 recently Lost opps with amount, close date, owner\n' +
            '4) Top 5 recently Won opps with amount, close date, owner\n' +
            '5) Key drivers/patterns: segment, owner, amount band, age\n' +
            'Output in clear markdown with bullets and a small table.';
    }

    private static ResolvedSchema resolveSchema() {
        // Prompt__c required fields
        SchemaIntrospector.assertFieldExists('Prompt__c', 'Object_Name__c');
        SchemaIntrospector.assertFieldExists('Prompt__c', 'Query__c');
        SchemaIntrospector.assertFieldExists('Prompt__c', 'Prompt__c');
        SchemaIntrospector.assertFieldExists('Prompt__c', 'Series_of_steps__c');

        ResolvedSchema s = new ResolvedSchema();
        s.promptObjectName = 'Object_Name__c';
        s.promptQuery = 'Query__c';
        s.promptPrompt = 'Prompt__c';
        s.promptSeries = 'Series_of_steps__c';

        // Rule__c fields with safe alias matching
        s.rulePromptLookup = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Prompt__c'}, true);
        s.ruleStepName = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Step_Name__c', 'Name'}, true);
        s.ruleStepDescription = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Step_Description__c'}, false);
        s.ruleQuery = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Query__c'}, true);
        s.ruleOrder = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Step_Order__c', 'Order__c'}, true);
        s.ruleStepType = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Step_Type__c'}, true);
        s.ruleOutputKey = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Output_Key__c'}, true);
        s.ruleActive = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Active__c'}, true);
        return s;
    }
}