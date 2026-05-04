public with sharing class PromptEvidenceBuilder {
    private static final Integer MAX_STEP_ROWS = 50;
    private static final Integer MAX_TEXT_CHARS = 2000;

    public class BuildResult {
        public Map<String, Object> evidence;
        public Map<String, Object> context;
        public List<String> warnings;
    }

    public static BuildResult buildEvidence(String objectApi, Id recordId, Prompt__c promptRec, List<Rule__c> steps) {
        BuildResult out = new BuildResult();
        out.warnings = new List<String>();

        Map<String, Object> recordCtx = loadRecordContext(objectApi, recordId, promptRec, steps, out.warnings);
        Map<String, Object> stepOutputs = new Map<String, Object>();
        List<Object> stepSummaries = new List<Object>();
        Map<Id, List<PromptQueryService.ConditionRow>> conditionsByRuleId = loadRuleConditions(steps);

        if (steps == null) {
            steps = new List<Rule__c>();
        }

        Integer i = 0;
        for (Rule__c step : steps) {
            i++;
            if (step.Active__c == false) {
                continue;
            }
            String key = String.isBlank(step.Output_Key__c) ? (String.isBlank(step.Step_Name__c) ? ('step_' + i) : step.Step_Name__c) : step.Output_Key__c;

            if (!evaluateCondition(step.Condition_Expr__c, stepOutputs)) {
                Map<String, Object> skipped = new Map<String, Object>{
                    'name' => step.Step_Name__c,
                    'key' => key,
                    'type' => step.Step_Type__c,
                    'skipped' => true,
                    'reason' => 'Condition_Expr__c evaluated false'
                };
                stepSummaries.add(skipped);
                continue;
            }

            Map<String, Object> mergeCtx = new Map<String, Object>{
                'Record' => recordCtx,
                'Step' => stepOutputs
            };
            PromptTemplateUtil.MergeResult merged = PromptTemplateUtil.mergeWithWarnings(step.Query__c, mergeCtx);
            out.warnings.addAll(merged.warnings);
            String finalSoql = merged.merged;

            List<PromptQueryService.ConditionRow> stepConditions = conditionsByRuleId.get(step.Id);
            if (stepConditions != null && !stepConditions.isEmpty()) {
                PromptQueryService.SoqlBuildResult condBuilt = PromptQueryService.applyRuleConditions(finalSoql, stepConditions, mergeCtx);
                out.warnings.addAll(condBuilt.warnings);
                finalSoql = condBuilt.soql;
            }

            Object data = PromptQueryService.runStepQuery(step.Step_Type__c, finalSoql, MAX_STEP_ROWS);
            Object trimmed = trimData(data, MAX_STEP_ROWS, MAX_TEXT_CHARS);
            stepOutputs.put(key, trimmed);

            Integer rows = estimateRows(trimmed);
            Map<String, Object> summary = new Map<String, Object>{
                'name' => step.Step_Name__c,
                'key' => key,
                'type' => step.Step_Type__c,
                'rows' => rows,
                'data' => trimmed,
                'conditionsApplied' => stepConditions == null ? 0 : stepConditions.size()
            };
            stepSummaries.add(summary);
        }

        out.context = new Map<String, Object>{
            'Record' => recordCtx,
            'Step' => stepOutputs
        };

        out.evidence = new Map<String, Object>{
            'record' => recordCtx,
            'steps' => stepSummaries,
            'warnings' => out.warnings
        };
        return out;
    }

    private static Map<Id, List<PromptQueryService.ConditionRow>> loadRuleConditions(List<Rule__c> steps) {
        Map<Id, List<PromptQueryService.ConditionRow>> out = new Map<Id, List<PromptQueryService.ConditionRow>>();
        if (steps == null || steps.isEmpty()) {
            return out;
        }

        Set<Id> stepIds = new Set<Id>();
        for (Rule__c step : steps) {
            if (step != null && step.Id != null) {
                stepIds.add(step.Id);
            }
        }
        if (stepIds.isEmpty()) {
            return out;
        }

        for (RuleCondition__c row : [
            SELECT Rule__c, Sequence__c, Field_API__c, Operator__c, Value_Type__c, Value__c, Logical_Operator__c, Active__c
            FROM RuleCondition__c
            WHERE Rule__c IN :stepIds
            AND Active__c = true
            ORDER BY Rule__c, Sequence__c ASC NULLS LAST, CreatedDate ASC
        ]) {
            if (!out.containsKey(row.Rule__c)) {
                out.put(row.Rule__c, new List<PromptQueryService.ConditionRow>());
            }
            PromptQueryService.ConditionRow c = new PromptQueryService.ConditionRow();
            c.fieldApiName = row.Field_API__c;
            c.operator = row.Operator__c;
            c.valueType = row.Value_Type__c;
            c.value = row.Value__c;
            c.logical = row.Logical_Operator__c;
            out.get(row.Rule__c).add(c);
        }
        return out;
    }

    private static Map<String, Object> loadRecordContext(String objectApi, Id recordId, Prompt__c promptRec, List<Rule__c> steps, List<String> warnings) {
        Schema.SObjectType t = recordId.getSObjectType();
        Schema.DescribeSObjectResult d = t.getDescribe();
        Map<String, Schema.SObjectField> fields = d.fields.getMap();

        Set<String> wanted = new Set<String>{'Id'};
        if (fields.containsKey('Name')) {
            wanted.add('Name');
        }

        Set<String> fromTokens = extractRecordTokens(new List<String>{
            promptRec == null ? null : promptRec.Prompt__c,
            promptRec == null ? null : promptRec.Query__c,
            promptRec == null ? null : promptRec.Series_of_steps__c
        });
        for (Rule__c r : steps == null ? new List<Rule__c>() : steps) {
            fromTokens.addAll(extractRecordTokens(new List<String>{r.Query__c, r.Step_Description__c}));
        }
        for (String f : fromTokens) {
            if (fields.containsKey(f)) {
                wanted.add(f);
            } else {
                warnings.add('Record field token not found on ' + d.getName() + ': ' + f);
            }
        }

        String soql = 'SELECT ' + String.join(new List<String>(wanted), ',') + ' FROM ' + d.getName() + ' WHERE Id = :recordId LIMIT 1';
        SObject row = Database.query(soql);
        return PromptQueryService.toMap(row);
    }

    private static Set<String> extractRecordTokens(List<String> texts) {
        Set<String> out = new Set<String>();
        Pattern p = Pattern.compile('\\{!Record\\.([A-Za-z0-9_]+)\\}');
        for (String txt : texts) {
            if (String.isBlank(txt)) {
                continue;
            }
            Matcher m = p.matcher(txt);
            while (m.find()) {
                out.add(m.group(1));
            }
        }
        return out;
    }

    private static Boolean evaluateCondition(String expr, Map<String, Object> stepOutputs) {
        if (String.isBlank(expr)) {
            return true;
        }
        String norm = expr.trim().toLowerCase();
        if (norm == 'true') {
            return true;
        }
        if (norm == 'false') {
            return false;
        }
        if (expr.startsWith('{!Step.') && expr.endsWith('}')) {
            String tokenExpr = expr.substring(2, expr.length() - 1);
            List<String> parts = tokenExpr.split('\\.');
            if (parts.size() >= 2 && parts[0] == 'Step') {
                Object v = stepOutputs.get(parts[1]);
                return v != null;
            }
        }
        return true;
    }

    private static Integer estimateRows(Object data) {
        if (data instanceof List<Object>) {
            return ((List<Object>) data).size();
        }
        if (data instanceof Map<String, Object>) {
            return ((Map<String, Object>) data).isEmpty() ? 0 : 1;
        }
        return data == null ? 0 : 1;
    }

    private static Object trimData(Object input, Integer maxRows, Integer maxText) {
        if (input == null) {
            return null;
        }
        if (input instanceof String) {
            String s = (String) input;
            return s.length() > maxText ? s.substring(0, maxText) + '...' : s;
        }
        if (input instanceof List<Object>) {
            List<Object> inRows = (List<Object>) input;
            List<Object> outRows = new List<Object>();
            Integer lim = Math.min(inRows.size(), maxRows);
            for (Integer i = 0; i < lim; i++) {
                outRows.add(trimData(inRows[i], maxRows, maxText));
            }
            if (inRows.size() > maxRows) {
                outRows.add(new Map<String, Object>{'truncated' => true, 'originalSize' => inRows.size()});
            }
            return outRows;
        }
        if (input instanceof Map<String, Object>) {
            Map<String, Object> inMap = (Map<String, Object>) input;
            Map<String, Object> outMap = new Map<String, Object>();
            for (String k : inMap.keySet()) {
                outMap.put(k, trimData(inMap.get(k), maxRows, maxText));
            }
            return outMap;
        }
        return input;
    }
}