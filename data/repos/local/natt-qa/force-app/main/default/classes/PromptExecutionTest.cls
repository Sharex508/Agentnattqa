@IsTest
private class PromptExecutionTest {
    @IsTest
    static void promptEngine_runs_steps_and_handles_errors() {
        Account accountRow = PromptTestDataFactory.createAccount('Engine Test Account');
        Opportunity opp = PromptTestDataFactory.createOpportunity(accountRow.Id, 'Prospecting');

        Prompt__c promptRow = PromptTestDataFactory.createPrompt(
            'Engine Prompt',
            'Account',
            'Summary for {!Record.Name}'
        );
        PromptTestDataFactory.createRule(
            promptRow.Id,
            1,
            'accountRow',
            'SOQL_SINGLE',
            'Account Row',
            'SELECT Id, Name FROM Account WHERE Id = \'{!Record.Id}\'',
            true,
            null,
            null
        );
        PromptTestDataFactory.createRule(
            promptRow.Id,
            2,
            'oppAgg',
            'SOQL_AGG',
            'Opp Agg',
            'SELECT StageName, COUNT(Id) cnt FROM Opportunity WHERE AccountId = \'{!Record.Id}\' GROUP BY StageName ORDER BY cnt DESC',
            true,
            null,
            null
        );
        PromptTestDataFactory.createRule(
            promptRow.Id,
            3,
            'inactiveStep',
            'SOQL_LIST',
            'Inactive',
            'SELECT Id FROM Account',
            false,
            null,
            null
        );

        PromptEngine.RunResult result = PromptEngine.runPrompt(promptRow.Id, accountRow.Id);
        System.assert(result.evidenceJson.contains('accountRow'));
        System.assert(result.evidenceJson.contains('oppAgg'));
        System.assertEquals(2, result.stepSummaries.size());
        System.assert(result.stepSummaries[0].contains('accountRow'));

        Prompt__c badPrompt = PromptTestDataFactory.createPrompt('Bad Engine Prompt', 'Account', 'Bad');
        PromptTestDataFactory.createRule(
            badPrompt.Id,
            1,
            'badStep',
            'SOQL_LIST',
            'Bad Step',
            'UPDATE Account SET Name = \'x\'',
            true,
            null,
            null
        );

        Boolean engineGuardFired = false;
        try {
            PromptEngine.runPrompt(badPrompt.Id, accountRow.Id);
        } catch (Exception ex) {
            engineGuardFired = true;
        }
        System.assertEquals(true, engineGuardFired);
    }

    @IsTest
    static void promptEvidenceBuilder_builds_context_applies_conditions_and_skips_steps() {
        Account accountRow = PromptTestDataFactory.createAccount('Evidence Test Account');
        Prompt__c promptRow = PromptTestDataFactory.createPrompt(
            'Evidence Prompt',
            'Account',
            'Explain {!Record.Name} and {!Record.DoesNotExist__c}'
        );

        Rule__c stepOne = PromptTestDataFactory.createRule(
            promptRow.Id,
            1,
            'accountRow',
            'SOQL_SINGLE',
            'Account Row',
            'SELECT Id, Name FROM Account',
            true,
            null,
            'Uses {!Record.Name}'
        );
        PromptTestDataFactory.createCondition(stepOne.Id, 1, 'Name', '=', 'token', '{!Record.Name}', 'AND');

        PromptTestDataFactory.createRule(
            promptRow.Id,
            2,
            'jsonBlob',
            'STATIC_JSON',
            'Json Blob',
            '{"status":"ok","text":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}',
            true,
            '{!Step.accountRow}',
            null
        );

        PromptTestDataFactory.createRule(
            promptRow.Id,
            3,
            'skipped',
            'SOQL_LIST',
            'Skipped',
            'SELECT Id FROM Account',
            true,
            'false',
            null
        );

        List<Rule__c> steps = [
            SELECT Id, Name, Prompt__c, Query__c, Step_Name__c, Step_Description__c, Order__c,
                   Output_Key__c, Step_Type__c, Active__c, Condition_Expr__c
            FROM Rule__c
            WHERE Prompt__c = :promptRow.Id
            ORDER BY Order__c
        ];

        PromptEvidenceBuilder.BuildResult build = PromptEvidenceBuilder.buildEvidence('Account', accountRow.Id, promptRow, steps);
        System.assertNotEquals(null, build.evidence);
        System.assertNotEquals(null, build.context);
        System.assert(build.warnings.size() > 0);
        List<Object> summaries = (List<Object>) build.evidence.get('steps');
        System.assertEquals(3, summaries.size());
        System.assertEquals(true, ((Map<String, Object>) summaries[2]).get('skipped'));
        Map<String, Object> stepCtx = (Map<String, Object>) build.context.get('Step');
        System.assert(stepCtx.containsKey('accountRow'));
        System.assert(stepCtx.containsKey('jsonBlob'));
    }

    @IsTest
    static void promptRunnerService_persists_success_and_error_runs() {
        Account accountRow = PromptTestDataFactory.createAccount('Runner Test Account');
        Prompt__c promptRow = PromptTestDataFactory.createPrompt(
            'Runner Prompt',
            'Account',
            '<p>Hello {!Record.Name}</p><br/>More'
        );
        PromptTestDataFactory.createRule(
            promptRow.Id,
            1,
            'accountRow',
            'SOQL_SINGLE',
            'Account Row',
            'SELECT Id, Name FROM Account WHERE Id = \'{!Record.Id}\'',
            true,
            null,
            null
        );

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"final_answer":"Runner answer"}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());

        Test.startTest();
        PromptRunnerService.PromptRunResult success = PromptRunnerService.runWithOptions(
            promptRow.Id,
            accountRow.Id,
            'https://example.com/sf-repo-ai/feature-explain',
            'unit-model'
        );
        Test.stopTest();

        System.assertEquals('SUCCESS', success.status);
        System.assertEquals('Runner answer', success.responseText);
        System.assertEquals(1, success.stepCount);
        System.assert(success.calloutTarget.contains('/sf-repo-ai/feature-explain'));

        PromptRun__c successRun = [
            SELECT Id, Status__c, Final_Prompt__c, LLM_Response__c, Error__c
            FROM PromptRun__c
            WHERE Id = :success.runId
        ];
        System.assertEquals('SUCCESS', successRun.Status__c);
        System.assert(successRun.Final_Prompt__c.contains('Hello ' + accountRow.Name));
        System.assert(successRun.Final_Prompt__c.contains('More'));
        System.assertEquals('Runner answer', successRun.LLM_Response__c);
        System.assertEquals(null, successRun.Error__c);

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 500;
        PromptHttpMock.responseBody = 'boom';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());

        Boolean calloutFailureRaised = false;
        try {
            PromptRunnerService.runWithOptions(
                promptRow.Id,
                accountRow.Id,
                'https://example.com/sf-repo-ai/feature-explain',
                'unit-model'
            );
        } catch (Exception ex) {
            calloutFailureRaised = true;
        }
        System.assertEquals(true, calloutFailureRaised);

        PromptRun__c errorRun = [
            SELECT Id, Status__c, Error__c
            FROM PromptRun__c
            WHERE Prompt__c = :promptRow.Id AND Status__c = 'ERROR'
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        System.assertEquals('ERROR', errorRun.Status__c);
        System.assert(!String.isBlank(errorRun.Error__c));

        Id nullPromptId;
        Boolean argumentValidationRaised = false;
        try {
            PromptRunnerService.run(nullPromptId, accountRow.Id);
        } catch (Exception ex) {
            argumentValidationRaised = true;
        }
        System.assertEquals(true, argumentValidationRaised);
    }

    @IsTest
    static void promptRunnerService_covers_default_prompt_and_generic_error_branch() {
        Account accountRow = PromptTestDataFactory.createAccount('Runner Fallback Account');
        Prompt__c blankPrompt = PromptTestDataFactory.createPrompt('Blank Prompt', 'Account', '   ');
        PromptTestDataFactory.createRule(
            blankPrompt.Id,
            1,
            'jsonBlob',
            'STATIC_JSON',
            'Json Blob',
            '{"ok":true}',
            true,
            null,
            null
        );

        PromptHttpMock.reset();
        PromptHttpMock.statusCode = 200;
        PromptHttpMock.responseBody = '{"answer":"Fallback answer"}';
        Test.setMock(HttpCalloutMock.class, new PromptHttpMock());
        Test.startTest();
        PromptRunnerService.PromptRunResult fallbackResult = PromptRunnerService.runWithOptions(
            blankPrompt.Id,
            accountRow.Id,
            'https://example.com/v1/chat/completions',
            'fallback-model'
        );
        Test.stopTest();
        System.assertEquals('SUCCESS', fallbackResult.status);
        PromptRun__c fallbackRun = [SELECT Final_Prompt__c FROM PromptRun__c WHERE Id = :fallbackResult.runId];
        System.assertEquals('Provide an evidence-based response using the attached Salesforce context.', fallbackRun.Final_Prompt__c);

        Id fakeMissingAccountId = Id.valueOf('001000000000999AAA');
        Boolean genericFailureRaised = false;
        try {
            PromptRunnerService.runWithOptions(
                blankPrompt.Id,
                fakeMissingAccountId,
                'https://example.com/v1/chat/completions',
                'fallback-model'
            );
        } catch (Exception ex) {
            genericFailureRaised = true;
        }
        System.assertEquals(true, genericFailureRaised);

        PromptRun__c genericErrorRun = [
            SELECT Status__c, Error__c
            FROM PromptRun__c
            WHERE Prompt__c = :blankPrompt.Id AND Status__c = 'ERROR'
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        System.assertEquals('ERROR', genericErrorRun.Status__c);
        System.assert(!String.isBlank(genericErrorRun.Error__c));
    }

}