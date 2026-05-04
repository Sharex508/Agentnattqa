@IsTest
private class PromptUtilityTest {
    @IsTest
    static void promptTemplateUtil_merges_tokens_and_collects_warnings() {
        Map<String, Object> ctx = new Map<String, Object>{
            'Record' => new Map<String, Object>{'Name' => 'Acme', 'Id' => '001000000000001AAA'},
            'Step' => new Map<String, Object>{
                'summary' => new Map<String, Object>{'total' => 3},
                'rows' => new List<Object>{new Map<String, Object>{'StageName' => 'Prospecting'}}
            }
        };

        PromptTemplateUtil.MergeResult merged = PromptTemplateUtil.mergeWithWarnings(
            'Hello {!Record.Name} {!Step.summary.total} {!Step.rows.StageName} {!Unknown.Token} {!Record.Missing__c}',
            ctx
        );

        System.assert(merged.merged.contains('Hello Acme 3 Prospecting'));
        System.assert(merged.warnings.size() >= 2);
        System.assertEquals('', PromptTemplateUtil.mergeTemplate(null, ctx));
    }

    @IsTest
    static void schemaIntrospector_covers_describe_and_failures() {
        List<Map<String, String>> described = SchemaIntrospector.describeObject('Account');
        System.assert(!described.isEmpty());

        SchemaIntrospector.assertFieldExists('Account', 'Name');
        String resolvedField = SchemaIntrospector.resolveField('Account', new List<String>{'name'}, true);
        System.assertEquals('name', resolvedField.toLowerCase());
        System.assertEquals(null, SchemaIntrospector.resolveField('Account', new List<String>{'DefinitelyMissingField__c'}, false));

        try {
            SchemaIntrospector.assertFieldExists('Account', 'DefinitelyMissingField__c');
            System.assert(false, 'Expected missing field exception.');
        } catch (SchemaIntrospector.SchemaIntrospectorException ex) {
            System.assert(ex.getMessage().contains('Missing field on Account'));
        }

        try {
            SchemaIntrospector.describeObject('DefinitelyMissingObject__c');
            System.assert(false, 'Expected missing object exception.');
        } catch (SchemaIntrospector.SchemaIntrospectorException ex) {
            System.assert(ex.getMessage().contains('Object not found'));
        }
    }

    @IsTest
    static void promptCatalog_returns_expected_prompts() {
        Prompt__c accountPrompt = PromptTestDataFactory.createPrompt('Account Prompt', 'Account', 'Prompt A');
        Prompt__c oppPrompt = PromptTestDataFactory.createPrompt('Opp Prompt', 'Opportunity', 'Prompt B');

        List<Prompt__c> accountRows = PromptCatalogController.getPromptsForObject('Account', null);
        System.assertEquals(1, accountRows.size());
        System.assertEquals(accountPrompt.Id, accountRows[0].Id);

        List<Prompt__c> promptRows = PromptCatalogController.getPromptsForObject(null, accountPrompt.Id);
        System.assertEquals(2, promptRows.size());
        System.assertEquals(accountPrompt.Id, promptRows[0].Id);

        List<Prompt__c> noContextRows = PromptCatalogController.getPromptsForObject(null, null);
        System.assertEquals(2, noContextRows.size());
        System.assertEquals(accountPrompt.Id, noContextRows[0].Id);

        System.assertEquals(1, PromptCatalogController.getPromptsForObject('Opportunity', null).size());
        System.assertEquals(oppPrompt.Id, PromptCatalogController.getPromptsForObject('Opportunity', null)[0].Id);

        List<Prompt__c> fallbackRows = PromptCatalogController.getPromptsForObject('Case', null);
        System.assertEquals(2, fallbackRows.size());
        System.assertEquals(accountPrompt.Id, fallbackRows[0].Id);
    }

    @IsTest
    static void promptQueryService_runs_queries_and_applies_conditions() {
        Account accountRow = PromptTestDataFactory.createAccount('Query Test Account');
        PromptQueryService.ConditionRow cond = new PromptQueryService.ConditionRow();
        cond.fieldApiName = 'Name';
        cond.operator = '=';
        cond.valueType = 'token';
        cond.value = '{!Record.Name}';
        cond.logical = 'AND';

        PromptQueryService.ConditionRow badOp = new PromptQueryService.ConditionRow();
        badOp.fieldApiName = 'Name';
        badOp.operator = 'BAD';
        badOp.valueType = 'literal';
        badOp.value = 'x';
        badOp.logical = 'AND';

        PromptQueryService.ConditionRow badField = new PromptQueryService.ConditionRow();
        badField.fieldApiName = 'Missing_Field__c';
        badField.operator = '=';
        badField.valueType = 'literal';
        badField.value = 'x';
        badField.logical = 'OR';

        Map<String, Object> mergeCtx = new Map<String, Object>{
            'Record' => new Map<String, Object>{'Name' => accountRow.Name}
        };

        PromptQueryService.SoqlBuildResult built = PromptQueryService.applyRuleConditions(
            'SELECT Id, Name FROM Account ORDER BY Name',
            new List<PromptQueryService.ConditionRow>{cond, badOp, badField},
            mergeCtx
        );
        System.assert(built.soql.contains('WHERE (Name = \'Query Test Account\')'));
        System.assert(built.warnings.size() >= 2);

        Object singleRow = PromptQueryService.runStepQuery('SOQL_SINGLE', 'SELECT Id, Name FROM Account WHERE Id = \'' + accountRow.Id + '\'', 5);
        System.assert(singleRow instanceof Map<String, Object>);
        System.assertEquals(accountRow.Id, (Id) ((Map<String, Object>) singleRow).get('Id'));

        Object listRows = PromptQueryService.runStepQuery('SOQL_LIST', 'SELECT Id, Name FROM Account WHERE Id = \'' + accountRow.Id + '\'', 5);
        System.assertEquals(1, ((List<Map<String, Object>>) listRows).size());

        Object jsonRows = PromptQueryService.runStepQuery('STATIC_JSON', '{"ok":true}', 5);
        System.assertEquals(true, ((Map<String, Object>) jsonRows).get('ok'));

        Boolean queryGuardFired = false;
        try {
            PromptQueryService.runStepQuery('SOQL_LIST', 'DELETE FROM Account', 5);
        } catch (Exception ex) {
            queryGuardFired = true;
        }
        System.assertEquals(true, queryGuardFired);

        Map<String, Object> mapped = PromptQueryService.toMap(accountRow);
        System.assertEquals(false, mapped.containsKey('attributes'));
        System.assertEquals(1, PromptQueryService.toMapList(new List<SObject>{accountRow}).size());
    }

    @IsTest
    static void promptTemplateUtil_covers_additional_token_shapes() {
        Map<String, Object> recordCtx = new Map<String, Object>{'Name' => 'Acme'};
        Map<String, Object> stepCtx = new Map<String, Object>{
            'rawMap' => new Map<String, Object>{'nested' => 'value'},
            'scalarValue' => 'done',
            'numberList' => new List<Object>{1, 2, 3},
            'oddValue' => 5
        };
        Map<String, Object> ctx = new Map<String, Object>{
            'Record' => recordCtx,
            'Step' => stepCtx
        };

        PromptTemplateUtil.MergeResult merged = PromptTemplateUtil.mergeWithWarnings(
            '{!Record} {!Step.rawMap} {!Step.scalarValue} {!Step.oddValue.more} {!Step.missing} {!Step} {!Record.Nope__c} {!Other.Token}',
            ctx
        );
        System.assert(merged.merged.contains('Acme'));
        System.assert(merged.merged.contains('done'));
        System.assert(merged.warnings.size() >= 4);

        PromptTemplateUtil.MergeResult missingRecord = PromptTemplateUtil.mergeWithWarnings('{!Record.Name}', new Map<String, Object>());
        System.assertEquals('', missingRecord.merged);
        System.assertEquals(true, missingRecord.warnings[0].contains('Missing Record context'));

        PromptTemplateUtil.MergeResult missingStep = PromptTemplateUtil.mergeWithWarnings('{!Step.someValue}', new Map<String, Object>());
        System.assertEquals('', missingStep.merged);
        System.assertEquals(true, missingStep.warnings[0].contains('Missing Step context'));
    }

    @IsTest
    static void promptQueryService_covers_edge_cases() {
        System.assertEquals(true, PromptQueryService.runStepQuery('STATIC_JSON', null, 5) instanceof Map<String, Object>);
        System.assertEquals(0, ((Map<String, Object>) PromptQueryService.runStepQuery('STATIC_JSON', null, 5)).size());

        PromptQueryService.SoqlBuildResult emptyBuild = PromptQueryService.applyRuleConditions(null, new List<PromptQueryService.ConditionRow>(), new Map<String, Object>());
        System.assertEquals(null, emptyBuild.soql);

        PromptQueryService.ConditionRow missingFrom = new PromptQueryService.ConditionRow();
        missingFrom.fieldApiName = 'Name';
        missingFrom.operator = '=';
        missingFrom.valueType = 'literal';
        missingFrom.value = 'Acme';
        PromptQueryService.SoqlBuildResult noFromBuild = PromptQueryService.applyRuleConditions('SELECT Id', new List<PromptQueryService.ConditionRow>{missingFrom}, null);
        System.assertEquals(true, noFromBuild.warnings[0].contains('unable to determine FROM object'));

        PromptQueryService.SoqlBuildResult badObjectBuild = PromptQueryService.applyRuleConditions('SELECT Id FROM DefinitelyMissingObject__c', new List<PromptQueryService.ConditionRow>{missingFrom}, null);
        System.assertEquals(true, badObjectBuild.warnings[0].contains('object not found'));

        PromptQueryService.ConditionRow blankValue = new PromptQueryService.ConditionRow();
        blankValue.fieldApiName = 'Name';
        blankValue.operator = '=';
        blankValue.valueType = 'token';
        blankValue.value = '{!Record.MissingValue}';
        PromptQueryService.SoqlBuildResult blankValueBuild = PromptQueryService.applyRuleConditions(
            'SELECT Id FROM Account WHERE Name != null',
            new List<PromptQueryService.ConditionRow>{blankValue},
            new Map<String, Object>{'Record' => new Map<String, Object>()}
        );
        System.assertEquals(true, blankValueBuild.warnings[0].contains('Missing record field'));

        PromptQueryService.ConditionRow inCond = new PromptQueryService.ConditionRow();
        inCond.fieldApiName = 'Name';
        inCond.operator = 'IN';
        inCond.valueType = 'literal';
        inCond.value = 'Acme, Beta';
        inCond.logical = 'OR';

        PromptQueryService.ConditionRow invalidNumber = new PromptQueryService.ConditionRow();
        invalidNumber.fieldApiName = 'NumberOfEmployees';
        invalidNumber.operator = '=';
        invalidNumber.valueType = 'literal';
        invalidNumber.value = 'abc';
        invalidNumber.logical = 'AND';

        PromptQueryService.SoqlBuildResult existingWhereBuild = PromptQueryService.applyRuleConditions(
            'SELECT Id FROM Account WHERE Name != null LIMIT 5',
            new List<PromptQueryService.ConditionRow>{inCond, invalidNumber},
            null
        );
        System.assertEquals(true, existingWhereBuild.soql.contains('AND (Name IN'));
        System.assertEquals(true, existingWhereBuild.soql.contains('LIMIT 5'));
        System.assert(existingWhereBuild.warnings.size() > 0);

        PromptQueryService.ConditionRow boolCond = new PromptQueryService.ConditionRow();
        boolCond.fieldApiName = 'IsActive';
        boolCond.operator = '=';
        boolCond.valueType = 'literal';
        boolCond.value = 'true';
        boolCond.logical = 'AND';

        PromptQueryService.ConditionRow invalidBool = new PromptQueryService.ConditionRow();
        invalidBool.fieldApiName = 'IsActive';
        invalidBool.operator = '=';
        invalidBool.valueType = 'literal';
        invalidBool.value = 'maybe';
        invalidBool.logical = 'AND';

        PromptQueryService.SoqlBuildResult userBuild = PromptQueryService.applyRuleConditions(
            'SELECT Id FROM User ORDER BY Name',
            new List<PromptQueryService.ConditionRow>{boolCond, invalidBool, null},
            null
        );
        System.assertEquals(true, userBuild.soql.contains('IsActive = true'));
        System.assert(userBuild.warnings.size() > 0);

        PromptTestDataFactory.createAccount('Edge Query Account');
        System.assertEquals(0, ((Map<String, Object>) PromptQueryService.runStepQuery('SOQL_SINGLE', 'SELECT Id FROM Account WHERE Id = null', 1)).size());
        System.assertEquals(1, ((List<Map<String, Object>>) PromptQueryService.runStepQuery('SOQL_LIST', 'SELECT Id FROM Account LIMIT 1', 5)).size());
        System.assertEquals(0, PromptQueryService.toMap(null).size());
        System.assertEquals(0, PromptQueryService.toMapList(null).size());

        Boolean emptyQueryRaised = false;
        try {
            PromptQueryService.runStepQuery('SOQL_LIST', null, 5);
        } catch (Exception ex) {
            emptyQueryRaised = true;
        }
        System.assertEquals(true, emptyQueryRaised);
    }

}