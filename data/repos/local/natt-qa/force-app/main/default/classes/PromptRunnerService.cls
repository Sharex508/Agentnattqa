public with sharing class PromptRunnerService {
    public class PromptRunResult {
        @AuraEnabled public Id runId;
        @AuraEnabled public String status;
        @AuraEnabled public String responseText;
        @AuraEnabled public List<String> warnings;
        @AuraEnabled public Integer stepCount;
        @AuraEnabled public Integer latencyMs;
        @AuraEnabled public String calloutTarget;
    }

    @AuraEnabled
    public static PromptRunResult run(Id promptId, Id contextRecordId) {
        return runInternal(promptId, contextRecordId, null, null);
    }

    @AuraEnabled
    public static PromptRunResult runWithOptions(Id promptId, Id contextRecordId, String endpointUrl, String modelName) {
        return runInternal(promptId, contextRecordId, endpointUrl, modelName);
    }

    private static PromptRunResult runInternal(Id promptId, Id contextRecordId, String endpointUrl, String modelName) {
        if (promptId == null || contextRecordId == null) {
            throw new AuraHandledException('promptId and contextRecordId are required.');
        }

        Prompt__c promptRec = [
            SELECT Id, Name, Object_Name__c, Query__c, Prompt__c, Series_of_steps__c
            FROM Prompt__c
            WHERE Id = :promptId
            LIMIT 1
        ];

        List<Rule__c> steps = [
            SELECT Id, Name, Prompt__c, Query__c, Step_Name__c, Step_Description__c, Order__c,
                   Output_Key__c, Step_Type__c, Active__c, Condition_Expr__c
            FROM Rule__c
            WHERE Prompt__c = :promptId
            ORDER BY Order__c ASC NULLS LAST, CreatedDate ASC
        ];

        String objectApi = contextRecordId.getSObjectType().getDescribe().getName();

        PromptRun__c runRec = new PromptRun__c();
        runRec.Prompt__c = promptId;
        runRec.Context_Record_Id__c = String.valueOf(contextRecordId);
        runRec.Context_Object__c = objectApi;
        runRec.Started_At__c = System.now();
        runRec.Input_JSON__c = JSON.serialize(new Map<String, Object>{
            'promptId' => promptId,
            'contextRecordId' => contextRecordId,
            'contextObject' => objectApi,
            'endpointUrl' => endpointUrl,
            'modelName' => modelName
        });

        Long started = DateTime.now().getTime();
        Map<String, Object> evidenceForAudit;
        String finalPromptForAudit;

        try {
            PromptEvidenceBuilder.BuildResult build = PromptEvidenceBuilder.buildEvidence(objectApi, contextRecordId, promptRec, steps);
            evidenceForAudit = build.evidence;

            PromptTemplateUtil.MergeResult mergedPrompt = PromptTemplateUtil.mergeWithWarnings(promptRec.Prompt__c, build.context);
            build.warnings.addAll(mergedPrompt.warnings);

            String finalPrompt = sanitizePrompt(mergedPrompt.merged);
            if (String.isBlank(finalPrompt)) {
                finalPrompt = 'Provide an evidence-based response using the attached Salesforce context.';
            }
            finalPromptForAudit = finalPrompt;

            GptOssClient.InvokeOptions options = new GptOssClient.InvokeOptions();
            options.endpointUrl = endpointUrl;
            options.model = modelName;
            GptOssClient.InvokeResult llm = GptOssClient.invoke(finalPrompt, build.evidence, options);

            if (!String.isBlank(llm.endpointUsed)) {
                build.warnings.add('Callout target: ' + llm.endpointUsed);
            }

            Long finished = DateTime.now().getTime();
            Integer latencyMs = Integer.valueOf(finished - started);

            runRec.Status__c = 'SUCCESS';
            runRec.Finished_At__c = System.now();
            runRec.Latency_ms__c = latencyMs;
            runRec.Evidence_JSON__c = JSON.serialize(build.evidence);
            runRec.Final_Prompt__c = finalPrompt;
            runRec.LLM_Response__c = llm.answer;
            insert runRec;

            PromptRunResult out = new PromptRunResult();
            out.runId = runRec.Id;
            out.status = runRec.Status__c;
            out.responseText = llm.answer;
            out.warnings = build.warnings;
            out.stepCount = ((List<Object>) build.evidence.get('steps')).size();
            out.latencyMs = latencyMs;
            out.calloutTarget = llm.endpointUsed;
            return out;
        } catch (AuraHandledException ahe) {
            Long finishedErr = DateTime.now().getTime();
            Integer latencyErr = Integer.valueOf(finishedErr - started);
            runRec.Status__c = 'ERROR';
            runRec.Finished_At__c = System.now();
            runRec.Latency_ms__c = latencyErr;
            if (evidenceForAudit != null) {
                runRec.Evidence_JSON__c = JSON.serialize(evidenceForAudit);
            }
            if (!String.isBlank(finalPromptForAudit)) {
                runRec.Final_Prompt__c = finalPromptForAudit;
            }
            runRec.Error__c = ahe.getMessage();
            if (runRec.Id == null) {
                insert runRec;
            } else {
                update runRec;
            }
            throw ahe;
        } catch (Exception ex) {
            Long finishedErr = DateTime.now().getTime();
            Integer latencyErr = Integer.valueOf(finishedErr - started);
            runRec.Status__c = 'ERROR';
            runRec.Finished_At__c = System.now();
            runRec.Latency_ms__c = latencyErr;
            if (evidenceForAudit != null) {
                runRec.Evidence_JSON__c = JSON.serialize(evidenceForAudit);
            }
            if (!String.isBlank(finalPromptForAudit)) {
                runRec.Final_Prompt__c = finalPromptForAudit;
            }
            String errMsg = ex.getMessage();
            if (String.isBlank(errMsg)) {
                errMsg = ex.getTypeName();
            }
            runRec.Error__c = errMsg;
            if (runRec.Id == null) {
                insert runRec;
            } else {
                update runRec;
            }
            throw new AuraHandledException('Prompt run failed: ' + errMsg);
        }
    }

    private static String sanitizePrompt(String rawPrompt) {
        if (String.isBlank(rawPrompt)) {
            return rawPrompt;
        }
        String cleaned = rawPrompt.replaceAll('(?i)<br\\s*/?>', '\n');
        cleaned = cleaned.replaceAll('(?i)</p>', '\n');
        cleaned = cleaned.replaceAll('(?i)<[^>]+>', ' ');
        cleaned = cleaned.replace('&nbsp;', ' ');
        cleaned = cleaned.replace('&amp;', '&');
        cleaned = cleaned.replace('&lt;', '<');
        cleaned = cleaned.replace('&gt;', '>');
        cleaned = cleaned.replaceAll('[ \\t\\x0B\\f\\r]+', ' ');
        cleaned = cleaned.replaceAll('\\n\\s*\\n+', '\n\n');
        return cleaned.trim();
    }
}