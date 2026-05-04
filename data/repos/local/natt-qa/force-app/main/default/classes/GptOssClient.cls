public with sharing class GptOssClient {
    public static final String DEFAULT_NAMED_CREDENTIAL = 'NC_GPT_OSS';
    public static final String DEFAULT_MODEL = 'gpt-oss:20b';
    public static final String DEFAULT_API_PATH = '/sf-repo-ai/feature-explain';
    public static final String DEFAULT_CONFIG_DEV_NAME = 'Default';

    public class InvokeOptions {
        @AuraEnabled public String endpointUrl;
        @AuraEnabled public String namedCredential;
        @AuraEnabled public String apiPath;
        @AuraEnabled public String model;
        @AuraEnabled public Decimal temperature;
    }

    public class InvokeResult {
        public String answer;
        public String rawBody;
        public Integer statusCode;
        public String endpointUsed;
    }

    @TestVisible private static Boolean disableConfigEndpointForTests = false;
    @TestVisible private static Boolean disableAskNormalizationForTests = false;

    private class EffectiveSettings {
        public String endpointUrl;
        public String namedCredential;
        public String apiPath;
        public String model;
        public Decimal temperature;
    }

    public static InvokeResult invoke(String finalPrompt, Map<String, Object> evidence) {
        return invoke(finalPrompt, evidence, new InvokeOptions());
    }

    public static InvokeResult invoke(String finalPrompt, Map<String, Object> evidence, InvokeOptions options) {
        if (evidence == null) {
            evidence = new Map<String, Object>();
        }
        EffectiveSettings settings = resolveEffectiveSettings(options);

        HttpRequest req = new HttpRequest();
        req.setMethod('POST');
        req.setEndpoint(resolveEndpoint(settings));
        req.setHeader('Content-Type', 'application/json');
        req.setTimeout(120000); // 120 seconds

        Map<String, Object> body = buildRequestBody(settings, finalPrompt, evidence);
        req.setBody(JSON.serialize(body));

        Http http = new Http();
        HttpResponse res = http.send(req);
        if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
            throw new AuraHandledException('GPT call failed: HTTP ' + res.getStatusCode() + ' - ' + res.getBody());
        }

        InvokeResult out = new InvokeResult();
        out.statusCode = res.getStatusCode();
        out.endpointUsed = req.getEndpoint();
        out.rawBody = res.getBody();
        out.answer = extractAnswer(out.rawBody);
        return out;
    }

    private static Map<String, Object> buildRequestBody(EffectiveSettings settings, String finalPrompt, Map<String, Object> evidence) {
        String question = finalPrompt == null ? '' : finalPrompt;
        if (isFeatureExplainEndpoint(settings)) {
            return new Map<String, Object>{
                'prompt' => question,
                'data' => evidence,
                'model' => settings.model
            };
        }

        if (isSfRepoAskEndpoint(settings)) {
            Map<String, Object> body = new Map<String, Object>{
                'question' => question,
                'model' => settings.model,
                'use_sfdc' => false,
                'hybrid' => true,
                'k' => 8,
                'evidence_only' => true,
                'evidence' => evidence
            };
            Map<String, Object> recordData = evidence == null ? null : (Map<String, Object>) evidence.get('record');
            if (recordData != null) {
                if (recordData.containsKey('Id') && recordData.get('Id') != null) {
                    body.put('record_id', String.valueOf(recordData.get('Id')));
                }
                Object attrObj = recordData.get('attributes');
                if (attrObj instanceof Map<String, Object>) {
                    Object typeObj = ((Map<String, Object>) attrObj).get('type');
                    if (typeObj != null) {
                        body.put('object_api_name', String.valueOf(typeObj));
                    }
                }
            }
            return body;
        }

        List<Object> messages = new List<Object>{
            new Map<String, Object>{
                'role' => 'system',
                'content' => 'You are a Salesforce org helper. Use only provided evidence JSON. If missing data, say so.'
            },
            new Map<String, Object>{
                'role' => 'user',
                'content' => question
            },
            new Map<String, Object>{
                'role' => 'user',
                'content' => 'Evidence JSON:\n' + JSON.serialize(evidence)
            }
        };

        return new Map<String, Object>{
            'model' => settings.model,
            'messages' => messages,
            'temperature' => settings.temperature,
            'prompt' => question,
            'evidence' => evidence
        };
    }

    private static Boolean isFeatureExplainEndpoint(EffectiveSettings settings) {
        String apiPath = settings.apiPath == null ? '' : settings.apiPath.toLowerCase();
        String endpointUrl = settings.endpointUrl == null ? '' : settings.endpointUrl.toLowerCase();
        return apiPath.contains('/sf-repo-ai/feature-explain') || endpointUrl.contains('/sf-repo-ai/feature-explain');
    }

    private static Boolean isSfRepoAskEndpoint(EffectiveSettings settings) {
        String apiPath = settings.apiPath == null ? '' : settings.apiPath.toLowerCase();
        String endpointUrl = settings.endpointUrl == null ? '' : settings.endpointUrl.toLowerCase();
        return apiPath.contains('/sf-repo-ai/ask') || endpointUrl.contains('/sf-repo-ai/ask');
    }

    private static EffectiveSettings resolveEffectiveSettings(InvokeOptions options) {
        EffectiveSettings out = new EffectiveSettings();
        out.namedCredential = DEFAULT_NAMED_CREDENTIAL;
        out.apiPath = DEFAULT_API_PATH;
        out.model = DEFAULT_MODEL;
        out.temperature = 0.1;

        PromptRunner_Config__mdt cfg = PromptRunner_Config__mdt.getInstance(DEFAULT_CONFIG_DEV_NAME);
        if (cfg != null) {
            if (!String.isBlank(cfg.Named_Credential__c)) {
                out.namedCredential = cfg.Named_Credential__c.trim();
            }
            if (!String.isBlank(cfg.Api_Path__c)) {
                out.apiPath = normalizePromptRunnerPath(cfg.Api_Path__c.trim());
            }
            if (!String.isBlank(cfg.Model__c)) {
                out.model = cfg.Model__c.trim();
            }
            if (cfg.Temperature__c != null) {
                out.temperature = cfg.Temperature__c;
            }
            if (!(Test.isRunningTest() && disableConfigEndpointForTests) && cfg.Use_Direct_Endpoint__c && !String.isBlank(cfg.Endpoint_URL__c)) {
                out.endpointUrl = normalizePromptRunnerEndpoint(cfg.Endpoint_URL__c.trim());
            }
        }

        if (options != null) {
            if (!String.isBlank(options.namedCredential)) {
                out.namedCredential = options.namedCredential.trim();
            }
            if (!String.isBlank(options.apiPath)) {
                out.apiPath = normalizePromptRunnerPath(options.apiPath.trim());
            }
            if (!String.isBlank(options.model)) {
                out.model = options.model.trim();
            }
            if (options.temperature != null) {
                out.temperature = options.temperature;
            }
            if (!String.isBlank(options.endpointUrl)) {
                out.endpointUrl = normalizePromptRunnerEndpoint(options.endpointUrl.trim());
            }
        }

        return out;
    }

    private static String resolveEndpoint(EffectiveSettings settings) {
        if (!String.isBlank(settings.endpointUrl)) {
            return settings.endpointUrl;
        }
        String namedCredential = settings.namedCredential;
        String apiPath = settings.apiPath;
        if (!apiPath.startsWith('/')) {
            apiPath = '/' + apiPath;
        }
        return 'callout:' + namedCredential + apiPath;
    }

    private static String normalizePromptRunnerPath(String apiPath) {
        if (String.isBlank(apiPath)) {
            return apiPath;
        }
        String trimmed = apiPath.trim();
        if (Test.isRunningTest() && disableAskNormalizationForTests) {
            return trimmed;
        }
        String lower = trimmed.toLowerCase();
        if (lower.contains('/sf-repo-ai/ask')) {
            return trimmed.replace('/sf-repo-ai/ask', '/sf-repo-ai/feature-explain');
        }
        return trimmed;
    }

    private static String normalizePromptRunnerEndpoint(String endpointUrl) {
        if (String.isBlank(endpointUrl)) {
            return endpointUrl;
        }
        String trimmed = endpointUrl.trim();
        if (Test.isRunningTest() && disableAskNormalizationForTests) {
            return trimmed;
        }
        String lower = trimmed.toLowerCase();
        if (lower.contains('/sf-repo-ai/ask')) {
            return trimmed.replace('/sf-repo-ai/ask', '/sf-repo-ai/feature-explain');
        }
        return trimmed;
    }

    private static String extractAnswer(String rawJson) {
        if (String.isBlank(rawJson)) {
            return '';
        }
        Object parsed = JSON.deserializeUntyped(rawJson);
        if (!(parsed instanceof Map<String, Object>)) {
            return rawJson;
        }
        Map<String, Object> m = (Map<String, Object>) parsed;
        if (hasText(m.get('final_answer'))) {
            return String.valueOf(m.get('final_answer'));
        }
        if (hasText(m.get('answer'))) {
            return String.valueOf(m.get('answer'));
        }
        if (hasText(m.get('response'))) {
            return String.valueOf(m.get('response'));
        }
        if (hasText(m.get('output_text'))) {
            return String.valueOf(m.get('output_text'));
        }
        Object choicesObj = m.get('choices');
        if (choicesObj instanceof List<Object>) {
            List<Object> choices = (List<Object>) choicesObj;
            if (!choices.isEmpty() && choices[0] instanceof Map<String, Object>) {
                Map<String, Object> c0 = (Map<String, Object>) choices[0];
                Object msgObj = c0.get('message');
                if (msgObj instanceof Map<String, Object>) {
                    Object content = ((Map<String, Object>) msgObj).get('content');
                    if (hasText(content)) {
                        return String.valueOf(content);
                    }
                }
                if (hasText(c0.get('text'))) {
                    return String.valueOf(c0.get('text'));
                }
            }
        }
        return rawJson;
    }

    private static Boolean hasText(Object value) {
        return value != null && !String.isBlank(String.valueOf(value));
    }
}