public with sharing class PromptEngine {
    public class RunResult {
        public String evidenceJson;
        public List<String> stepSummaries;
    }

    private class ResolvedSchema {
        String promptLookupOnRule;
        String ruleStepName;
        String ruleQuery;
        String ruleOrder;
        String ruleStepType;
        String ruleOutputKey;
        String ruleActive;
    }

    public static RunResult runPrompt(Id promptId, Id recordId) {
        if (promptId == null || recordId == null) {
            throw new AuraHandledException('promptId and recordId are required.');
        }

        ResolvedSchema s = resolveSchema();
        SObject prompt = loadPrompt(promptId);
        List<SObject> steps = loadSteps(promptId, s);

        List<Object> evidenceSteps = new List<Object>();
        List<String> summaries = new List<String>();

        Integer stepIndex = 0;
        for (SObject step : steps) {
            Boolean isActive = toBoolean(step.get(s.ruleActive), true);
            if (!isActive) {
                continue;
            }
            stepIndex++;
            String stepType = (String) step.get(s.ruleStepType);
            String outputKey = (String) step.get(s.ruleOutputKey);
            if (String.isBlank(outputKey)) {
                outputKey = 'step' + stepIndex;
            }
            String queryTemplate = (String) step.get(s.ruleQuery);
            String finalQuery = mergeRecordId(queryTemplate, recordId);

            List<Object> rows = executeStep(stepType, finalQuery);
            evidenceSteps.add(new Map<String, Object>{
                'key' => outputKey,
                'type' => stepType,
                'rows' => rows
            });
            summaries.add('Step ' + stepIndex + ' ' + outputKey + ': ' + rows.size() + ' rows');
        }

        Map<String, Object> evidence = new Map<String, Object>{
            'recordId' => String.valueOf(recordId),
            'promptId' => String.valueOf(promptId),
            'steps' => evidenceSteps
        };

        RunResult result = new RunResult();
        result.evidenceJson = JSON.serialize(evidence);
        result.stepSummaries = summaries;
        return result;
    }

    private static SObject loadPrompt(Id promptId) {
        Id pid = promptId;
        String q = 'SELECT Id, Name, Object_Name__c, Query__c, Prompt__c, Series_of_steps__c ' +
                   'FROM Prompt__c WHERE Id = :pid LIMIT 1';
        List<SObject> rows = Database.query(q);
        if (rows.isEmpty()) {
            throw new AuraHandledException('Prompt__c not found: ' + String.valueOf(promptId));
        }
        return rows[0];
    }

    private static List<SObject> loadSteps(Id promptId, ResolvedSchema s) {
        Id pid = promptId;
        String q =
            'SELECT Id, Name, ' + s.promptLookupOnRule + ', ' + s.ruleStepName + ', ' + s.ruleQuery + ', ' +
            s.ruleOrder + ', ' + s.ruleStepType + ', ' + s.ruleOutputKey + ', ' + s.ruleActive +
            ' FROM Rule__c' +
            ' WHERE ' + s.promptLookupOnRule + ' = :pid' +
            ' ORDER BY ' + s.ruleOrder + ' ASC NULLS LAST, CreatedDate ASC';
        return Database.query(q);
    }

    private static List<Object> executeStep(String stepType, String soql) {
        String t = String.isBlank(stepType) ? 'SOQL_LIST' : stepType.trim().toUpperCase();
        ensureSelectOnly(soql);
        List<SObject> raw;
        try {
            raw = Database.query(soql);
        } catch (QueryException qe) {
            if (t == 'SOQL_AGG') {
                String sanitized = sanitizeAggregateQuery(soql);
                if (sanitized != soql) {
                    raw = Database.query(sanitized);
                } else {
                    throw qe;
                }
            } else {
                throw qe;
            }
        }

        List<Object> rows = new List<Object>();
        if (t == 'SOQL_AGG') {
            for (SObject sObj : raw) {
                AggregateResult ar = (AggregateResult) sObj;
                rows.add(new Map<String, Object>(ar.getPopulatedFieldsAsMap()));
            }
            return rows;
        }

        for (SObject sObj : raw) {
            rows.add(new Map<String, Object>(sObj.getPopulatedFieldsAsMap()));
        }
        return rows;
    }

    // Handles legacy queries that use aliases like COUNT(Id) cnt / SUM(Amount) amt.
    private static String sanitizeAggregateQuery(String soql) {
        String q = soql;
        Map<String, String> aliasToExpr = new Map<String, String>();

        Pattern aggAlias = Pattern.compile(
            '(?i)(COUNT\\s*\\([^\\)]*\\)|SUM\\s*\\([^\\)]*\\)|AVG\\s*\\([^\\)]*\\)|MIN\\s*\\([^\\)]*\\)|MAX\\s*\\([^\\)]*\\))\\s+([A-Za-z_][A-Za-z0-9_]*)'
        );
        Matcher m = aggAlias.matcher(q);
        while (m.find()) {
            aliasToExpr.put(m.group(2).toLowerCase(), m.group(1));
        }
        q = q.replaceAll(
            '(?i)(COUNT\\s*\\([^\\)]*\\)|SUM\\s*\\([^\\)]*\\)|AVG\\s*\\([^\\)]*\\)|MIN\\s*\\([^\\)]*\\)|MAX\\s*\\([^\\)]*\\))\\s+[A-Za-z_][A-Za-z0-9_]*',
            '$1'
        );

        Pattern firstFieldAlias = Pattern.compile(
            '(?i)SELECT\\s+([A-Za-z_][A-Za-z0-9_\\.]*)\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*,'
        );
        Matcher fm = firstFieldAlias.matcher(q);
        if (fm.find()) {
            aliasToExpr.put(fm.group(2).toLowerCase(), fm.group(1));
            q = fm.replaceFirst('SELECT ' + fm.group(1) + ',');
        }

        for (String aliasKey : aliasToExpr.keySet()) {
            q = q.replaceAll('(?i)(ORDER\\s+BY\\s+)' + aliasKey + '(\\b)', '$1' + aliasToExpr.get(aliasKey) + '$2');
        }
        return q;
    }

    private static void ensureSelectOnly(String soql) {
        if (String.isBlank(soql)) {
            throw new AuraHandledException('Rule query is empty.');
        }
        String trimmed = soql.trim();
        if (!trimmed.toLowerCase().startsWith('select ')) {
            throw new AuraHandledException('Only SELECT queries are allowed in PromptEngine.');
        }
        String low = ' ' + trimmed.toLowerCase() + ' ';
        for (String bad : new List<String>{' insert ', ' update ', ' delete ', ' upsert ', ' merge ', ' undelete ', ' truncate '}) {
            if (low.contains(bad)) {
                throw new AuraHandledException('Only SELECT queries are allowed in PromptEngine.');
            }
        }
    }

    private static String mergeRecordId(String template, Id recordId) {
        String t = template == null ? '' : template;
        return t.replace('{!Record.Id}', String.valueOf(recordId));
    }

    private static Boolean toBoolean(Object value, Boolean defaultValue) {
        if (value == null) {
            return defaultValue;
        }
        if (value instanceof Boolean) {
            return (Boolean) value;
        }
        String s = String.valueOf(value).toLowerCase();
        if (s == 'true') return true;
        if (s == 'false') return false;
        return defaultValue;
    }

    private static ResolvedSchema resolveSchema() {
        SchemaIntrospector.assertFieldExists('Prompt__c', 'Object_Name__c');
        SchemaIntrospector.assertFieldExists('Prompt__c', 'Query__c');
        SchemaIntrospector.assertFieldExists('Prompt__c', 'Prompt__c');
        SchemaIntrospector.assertFieldExists('Prompt__c', 'Series_of_steps__c');

        ResolvedSchema s = new ResolvedSchema();
        s.promptLookupOnRule = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Prompt__c'}, true);
        s.ruleStepName = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Step_Name__c', 'Name'}, true);
        s.ruleQuery = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Query__c'}, true);
        s.ruleOrder = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Step_Order__c', 'Order__c'}, true);
        s.ruleStepType = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Step_Type__c'}, true);
        s.ruleOutputKey = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Output_Key__c'}, true);
        s.ruleActive = SchemaIntrospector.resolveField('Rule__c', new List<String>{'Active__c'}, true);
        return s;
    }
}