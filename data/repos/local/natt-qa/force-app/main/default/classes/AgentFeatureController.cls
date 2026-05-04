public with sharing class AgentFeatureController {
    private static final String DEFAULT_CONFIG_DEV_NAME = 'Default';
    private static final String DEFAULT_MODEL = 'gpt-oss:20b';
    private static final String DEFAULT_NC = 'NC_GPT_OSS';
    private static final String MODE_DEBUG = 'DEBUG_LOGS';
    private static final String FEATURE_SEARCH = 'SEARCH';
    private static final String FEATURE_DEVELOPMENT = 'DEVELOPMENT';
    private static final String FEATURE_USER_STORY = 'USER_STORY';
    private static final String FEATURE_TEST_SCRIPT = 'TEST_SCRIPT';
    private static final String FEATURE_EXPLAIN = 'FEATURE_EXPLAIN';
    private static final List<String> DEVELOPMENT_APPROVAL_STEPS = new List<String>{
        'Plan Review',
        'Implementation Approval',
        'Deployment Approval'
    };

    public class ComponentRef {
        @AuraEnabled public String kind;
        @AuraEnabled public String name;
        @AuraEnabled public String path;
        @AuraEnabled public String url;
        @AuraEnabled public String description;
    }

    public class LinkRef {
        @AuraEnabled public String label;
        @AuraEnabled public String url;
        @AuraEnabled public String category;
        @AuraEnabled public String description;
    }

    public class AttachmentRef {
        @AuraEnabled public String documentId;
        @AuraEnabled public String name;
        @AuraEnabled public String fileType;
        @AuraEnabled public String fileExtension;
        @AuraEnabled public String previewUrl;
        @AuraEnabled public String contentSummary;
        @AuraEnabled public Boolean metadataOnly;
    }

    public class FeatureResponse {
        @AuraEnabled public String feature;
        @AuraEnabled public String mode;
        @AuraEnabled public String model;
        @AuraEnabled public String status;
        @AuraEnabled public String workItemId;
        @AuraEnabled public String executionId;
        @AuraEnabled public String endpointUsed;
        @AuraEnabled public String capturedAt;
        @AuraEnabled public Integer logCount;
        @AuraEnabled public String initialAnalysis;
        @AuraEnabled public String responseText;
        @AuraEnabled public String rawResponse;
        @AuraEnabled public List<ComponentRef> components;
        @AuraEnabled public List<LinkRef> links;
        @AuraEnabled public List<String> warnings;
        @AuraEnabled public List<String> nextActions;
        @AuraEnabled public Boolean requiresApproval;
        @AuraEnabled public String approvalStage;
        @AuraEnabled public String approvalMessage;
        @AuraEnabled public List<String> approvalSteps;
        @AuraEnabled public String actionName;
        @AuraEnabled public String actionLabel;
    }

    public class EnvironmentContext {
        @AuraEnabled public String orgId;
        @AuraEnabled public String orgName;
        @AuraEnabled public String orgDomainUrl;
        @AuraEnabled public String endpointBase;
        @AuraEnabled public String endpointSource;
        @AuraEnabled public String namedCredential;
    }

    public class RepoSourceInfo {
        @AuraEnabled public String sourceId;
        @AuraEnabled public String provider;
        @AuraEnabled public String name;
        @AuraEnabled public String cloneUrl;
        @AuraEnabled public String branch;
        @AuraEnabled public String localPath;
        @AuraEnabled public Boolean isActive;
        @AuraEnabled public String metadataRoot;
        @AuraEnabled public String validationStatus;
        @AuraEnabled public String validationError;
        @AuraEnabled public String lastSyncStatus;
        @AuraEnabled public String lastSyncError;
        @AuraEnabled public String lastIndexStatus;
        @AuraEnabled public String lastIndexError;
        @AuraEnabled public Integer docsCount;
        @AuraEnabled public Integer objectsCount;
        @AuraEnabled public Integer fieldsCount;
        @AuraEnabled public Integer classesCount;
        @AuraEnabled public Integer triggersCount;
        @AuraEnabled public Integer flowsCount;
    }

    public class RepoConnectStatus {
        @AuraEnabled public String provider;
        @AuraEnabled public Boolean connected;
        @AuraEnabled public String status;
        @AuraEnabled public String authMode;
        @AuraEnabled public String loginUrl;
        @AuraEnabled public String message;
        @AuraEnabled public Boolean hasClientConfig;
    }

    public class RepoInitializeResult {
        @AuraEnabled public String status;
        @AuraEnabled public String provider;
        @AuraEnabled public Boolean connected;
        @AuraEnabled public List<String> missingInputs;
        @AuraEnabled public String message;
        @AuraEnabled public String defaultBranch;
        @AuraEnabled public String defaultName;
        @AuraEnabled public List<String> nextActions;
        @AuraEnabled public RepoSourceInfo source;
    }

    public class ActiveRepoContext {
        @AuraEnabled public String activeRepoPath;
        @AuraEnabled public RepoSourceInfo source;
    }

    public class SetupStep {
        @AuraEnabled public String key;
        @AuraEnabled public String label;
        @AuraEnabled public String status;
        @AuraEnabled public String message;
        @AuraEnabled public String updatedTs;
        @AuraEnabled public String startedTs;
        @AuraEnabled public String finishedTs;
        @AuraEnabled public Map<String, Object> details;
    }

    public class EnvironmentSetupStatus {
        @AuraEnabled public String runId;
        @AuraEnabled public String projectNamespace;
        @AuraEnabled public String status;
        @AuraEnabled public String message;
        @AuraEnabled public String provider;
        @AuraEnabled public String cloneUrl;
        @AuraEnabled public String branch;
        @AuraEnabled public String name;
        @AuraEnabled public Boolean startNgrok;
        @AuraEnabled public String currentStep;
        @AuraEnabled public Boolean backendReachable;
        @AuraEnabled public Boolean runExists;
        @AuraEnabled public String backendInstance;
        @AuraEnabled public Boolean requiresUserInput;
        @AuraEnabled public List<String> missingInputs;
        @AuraEnabled public List<String> nextActions;
        @AuraEnabled public String activeRepoPath;
        @AuraEnabled public String healthUrl;
        @AuraEnabled public String ngrokPublicUrl;
        @AuraEnabled public List<SetupStep> steps;
        @AuraEnabled public List<String> logLines;
        @AuraEnabled public String createdTs;
        @AuraEnabled public String updatedTs;
    }

    private class Settings {
        String endpointUrl;
        String namedCredential;
        String model;
    }

    @AuraEnabled
    public static FeatureResponse runFeature(
        String feature,
        String userInput,
        String mode,
        String endpointUrl,
        String modelName,
        Id contextRecordId,
        String objectApiName
    ) {
        if (String.isBlank(userInput)) {
            throw new AuraHandledException('Input is required.');
        }

        String normalizedFeature = normalizeFeature(feature);
        String normalizedMode = String.isBlank(mode) ? 'NORMAL' : mode.trim().toUpperCase();
        Settings settings = resolveSettings(endpointUrl, modelName);
        String path = resolveApiPath(normalizedFeature, normalizedMode);
        String endpoint = resolveEndpoint(settings, path);

        DateTime capturedAt = System.now();
        List<Map<String, Object>> logsPayload = new List<Map<String, Object>>();
        if (normalizedMode == MODE_DEBUG) {
            logsPayload = fetchRecentLogs(capturedAt.addMinutes(-30), capturedAt, 20);
        }

        Map<String, Object> payload = buildPayload(
            normalizedFeature,
            normalizedMode,
            userInput,
            settings.model,
            logsPayload,
            capturedAt,
            contextRecordId,
            objectApiName
        );

        HttpRequest req = new HttpRequest();
        req.setMethod('POST');
        req.setEndpoint(endpoint);
        req.setHeader('Content-Type', 'application/json');
        req.setTimeout(120000);
        req.setBody(JSON.serialize(payload));

        Http http = new Http();
        HttpResponse res = http.send(req);
        if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
            throw new AuraHandledException('API call failed: HTTP ' + res.getStatusCode() + ' - ' + res.getBody());
        }

        FeatureResponse out = parseResponse(res.getBody());
        out.feature = normalizedFeature;
        out.mode = normalizedMode;
        out.model = String.isBlank(out.model) ? settings.model : out.model;
        out.endpointUsed = endpoint;
        out.capturedAt = String.valueOf(capturedAt);
        out.logCount = logsPayload.size();
        if (out.warnings == null) {
            out.warnings = new List<String>();
        }
        out.warnings.add('Endpoint used: ' + endpoint);
        if (normalizedMode == MODE_DEBUG) {
            out.warnings.add('Debug logs captured: ' + logsPayload.size());
        }
        applyApprovalMetadata(out, normalizedFeature);
        return out;
    }

    @AuraEnabled(cacheable=true)
    public static EnvironmentContext getEnvironmentContext() {
        Settings settings = resolveSettings(null, null);
        EnvironmentContext context = new EnvironmentContext();
        context.orgId = UserInfo.getOrganizationId();
        context.orgDomainUrl = Url.getOrgDomainUrl().toExternalForm();
        Organization orgRow = [SELECT Name FROM Organization LIMIT 1];
        context.orgName = orgRow.Name;
        context.namedCredential = settings.namedCredential;
        context.endpointBase = !String.isBlank(settings.endpointUrl) ? extractEndpointBase(settings.endpointUrl) : 'callout:' + settings.namedCredential;
        context.endpointSource = !String.isBlank(settings.endpointUrl) ? 'PromptRunner_Config__mdt direct endpoint' : 'PromptRunner_Config__mdt named credential';
        return context;
    }

    @AuraEnabled
    public static RepoConnectStatus getBitbucketConnectStatus() {
        return parseRepoConnectStatus(sendBackendRequest('GET', '/sf-repo-ai/repos/connect/bitbucket/status', null));
    }

    @AuraEnabled
    public static RepoConnectStatus startBitbucketConnect() {
        return parseRepoConnectStatus(sendBackendRequest('POST', '/sf-repo-ai/repos/connect/bitbucket/start', new Map<String, Object>()));
    }

    @AuraEnabled
    public static RepoInitializeResult initializeRepo(String provider, String cloneUrl, String branch, String repoName) {
        Map<String, Object> payload = new Map<String, Object>{
            'provider' => String.isBlank(provider) ? 'bitbucket' : provider.trim().toLowerCase(),
            'clone_url' => String.isBlank(cloneUrl) ? null : cloneUrl.trim(),
            'branch' => String.isBlank(branch) ? null : branch.trim(),
            'name' => String.isBlank(repoName) ? null : repoName.trim(),
            'active' => true,
            'sync_enabled' => true,
            'sync_interval_minutes' => 1440
        };
        return parseRepoInitializeResult(sendBackendRequest('POST', '/sf-repo-ai/repos/initialize', payload));
    }

    @AuraEnabled
    public static ActiveRepoContext getActiveRepoContext() {
        return parseActiveRepoContext(sendBackendRequest('GET', '/sf-repo-ai/repos/active', null));
    }

    @AuraEnabled(cacheable=true)
    public static List<AttachmentRef> describeUploadedFiles(List<String> contentDocumentIds) {
        List<AttachmentRef> out = new List<AttachmentRef>();
        Set<Id> documentIds = new Set<Id>();
        if (contentDocumentIds != null) {
            for (String rawId : contentDocumentIds) {
                if (String.isBlank(rawId)) {
                    continue;
                }
                try {
                    documentIds.add((Id) rawId.trim());
                } catch (Exception ex) {
                    continue;
                }
            }
        }
        if (documentIds.isEmpty()) {
            return out;
        }

        String orgBaseUrl = Url.getOrgDomainUrl().toExternalForm();
        for (ContentVersion versionRow : [
            SELECT ContentDocumentId, Title, FileType, FileExtension, ContentSize, VersionData
            FROM ContentVersion
            WHERE IsLatest = true AND ContentDocumentId IN :documentIds
            ORDER BY LastModifiedDate DESC
        ]) {
            AttachmentRef attachment = new AttachmentRef();
            attachment.documentId = String.valueOf(versionRow.ContentDocumentId);
            attachment.name = versionRow.Title;
            if (!String.isBlank(versionRow.FileExtension)) {
                attachment.name += '.' + versionRow.FileExtension.toLowerCase();
            }
            attachment.fileType = versionRow.FileType;
            attachment.fileExtension = versionRow.FileExtension;
            attachment.previewUrl = orgBaseUrl + '/lightning/r/ContentDocument/' + versionRow.ContentDocumentId + '/view';
            attachment.contentSummary = extractAttachmentSummary(versionRow);
            attachment.metadataOnly = String.isBlank(attachment.contentSummary);
            out.add(attachment);
        }
        return out;
    }

    @AuraEnabled
    public static EnvironmentSetupStatus getEnvironmentSetupStatus(String runId, String projectNamespace) {
        String path;
        if (!String.isBlank(projectNamespace)) {
            path = '/sf-repo-ai/projects/' + EncodingUtil.urlEncode(projectNamespace.trim(), 'UTF-8') + '/setup/status';
        } else {
            path = '/sf-repo-ai/setup/status';
        }
        List<String> queryParts = new List<String>();
        if (!String.isBlank(runId)) {
            queryParts.add('run_id=' + EncodingUtil.urlEncode(runId, 'UTF-8'));
        }
        if (String.isBlank(projectNamespace) == false) {
            queryParts.add('project_namespace=' + EncodingUtil.urlEncode(projectNamespace.trim(), 'UTF-8'));
        }
        if (!queryParts.isEmpty()) {
            path += '?' + String.join(queryParts, '&');
        }
        return parseEnvironmentSetupStatus(sendBackendRequest('GET', path, null));
    }

    @AuraEnabled
    public static EnvironmentSetupStatus startEnvironmentSetup(String provider, String cloneUrl, String branch, String repoName, Boolean startNgrok, String runId, String projectNamespace) {
        Map<String, Object> payload = new Map<String, Object>{
            'provider' => String.isBlank(provider) ? 'bitbucket' : provider.trim().toLowerCase(),
            'clone_url' => String.isBlank(cloneUrl) ? null : cloneUrl.trim(),
            'branch' => String.isBlank(branch) ? null : branch.trim(),
            'name' => String.isBlank(repoName) ? null : repoName.trim(),
            'project_namespace' => String.isBlank(projectNamespace) ? null : projectNamespace.trim(),
            'start_ngrok' => startNgrok == null ? true : startNgrok
        };
        if (!String.isBlank(runId)) {
            payload.put('run_id', runId);
        }
        String path = String.isBlank(projectNamespace)
            ? '/sf-repo-ai/setup/start'
            : '/sf-repo-ai/projects/' + EncodingUtil.urlEncode(projectNamespace.trim(), 'UTF-8') + '/setup/start';
        return parseEnvironmentSetupStatus(sendBackendRequest('POST', path, payload));
    }

    @AuraEnabled
    public static FeatureResponse developmentAnalyze(String story, String endpointUrl, String modelName) {
        if (String.isBlank(story)) {
            throw new AuraHandledException('Input is required.');
        }
        Settings settings = resolveSettings(endpointUrl, modelName);
        String endpoint = resolveEndpoint(settings, '/sf-repo-ai/development/analyze');
        DateTime capturedAt = System.now();
        HttpResponse res = sendAbsoluteRequest('POST', endpoint, new Map<String, Object>{
            'story' => story.trim(),
            'model' => settings.model,
            'k' => 8,
            'hybrid' => true
        });
        return parseDevelopmentAnalyzeResponse(res, endpoint, settings.model, capturedAt);
    }

    @AuraEnabled
    public static FeatureResponse developmentPlan(String workItemId, String endpointUrl, String modelName) {
        if (String.isBlank(workItemId)) {
            throw new AuraHandledException('workItemId is required.');
        }
        Settings settings = resolveSettings(endpointUrl, modelName);
        String endpoint = resolveEndpoint(settings, '/sf-repo-ai/development/plan');
        DateTime capturedAt = System.now();
        HttpResponse res = sendAbsoluteRequest('POST', endpoint, new Map<String, Object>{
            'work_item_id' => workItemId.trim(),
            'model' => settings.model,
            'k' => 8,
            'hybrid' => true
        });
        return parseDevelopmentPlanResponse(res, endpoint, settings.model, capturedAt);
    }

    @AuraEnabled
    public static FeatureResponse developmentRun(String workItemId, String endpointUrl, String modelName) {
        if (String.isBlank(workItemId)) {
            throw new AuraHandledException('workItemId is required.');
        }
        Settings settings = resolveSettings(endpointUrl, modelName);
        String endpoint = resolveEndpoint(settings, '/sf-repo-ai/development/run');
        DateTime capturedAt = System.now();
        HttpResponse res = sendAbsoluteRequest('POST', endpoint, new Map<String, Object>{
            'work_item_id' => workItemId.trim(),
            'model' => settings.model,
            'run_local_validation' => true,
            'run_org_validation' => false
        });
        return parseDevelopmentRunResponse(res, endpoint, settings.model, capturedAt);
    }

    @AuraEnabled
    public static FeatureResponse developmentDeploy(String workItemId, String endpointUrl, String modelName) {
        if (String.isBlank(workItemId)) {
            throw new AuraHandledException('workItemId is required.');
        }
        Settings settings = resolveSettings(endpointUrl, modelName);
        String endpoint = resolveEndpoint(settings, '/sf-repo-ai/development/deploy');
        DateTime capturedAt = System.now();
        HttpResponse res = sendAbsoluteRequest('POST', endpoint, new Map<String, Object>{
            'work_item_id' => workItemId.trim()
        });
        return parseDevelopmentDeployResponse(res, endpoint, settings.model, capturedAt);
    }

    @AuraEnabled(cacheable=true)
    public static String getUiFeatureCatalog() {
        return sendBackendRequest('GET', '/sf-repo-ai/ui-features/catalog', null).getBody();
    }

    @AuraEnabled(cacheable=true)
    public static String getUiFeatures() {
        return sendBackendRequest('GET', '/sf-repo-ai/ui-features', null).getBody();
    }

    @AuraEnabled(cacheable=true)
    public static String getUiFeature(String featureId) {
        String safeFeatureId = requireText(featureId, 'featureId');
        return sendBackendRequest('GET', '/sf-repo-ai/ui-features/' + EncodingUtil.urlEncode(safeFeatureId, 'UTF-8'), null).getBody();
    }

    @AuraEnabled
    public static String createUiFeature(String requestJson) {
        requireText(requestJson, 'requestJson');
        return sendBackendRequest('POST', '/sf-repo-ai/ui-features', JSON.deserializeUntyped(requestJson)).getBody();
    }

    @AuraEnabled
    public static String updateUiFeature(String featureId, String requestJson) {
        String safeFeatureId = requireText(featureId, 'featureId');
        requireText(requestJson, 'requestJson');
        return sendBackendRequest(
            'PUT',
            '/sf-repo-ai/ui-features/' + EncodingUtil.urlEncode(safeFeatureId, 'UTF-8'),
            JSON.deserializeUntyped(requestJson)
        ).getBody();
    }

    @AuraEnabled(cacheable=true)
    public static String getUiFeatureRuns(String featureId) {
        String path = String.isBlank(featureId)
            ? '/sf-repo-ai/ui-feature-runs'
            : '/sf-repo-ai/ui-features/' + EncodingUtil.urlEncode(featureId.trim(), 'UTF-8') + '/runs';
        return sendBackendRequest('GET', path, null).getBody();
    }

    @AuraEnabled(cacheable=true)
    public static String getUiFeatureRun(String featureId, String runId) {
        String safeRunId = requireText(runId, 'runId');
        String path = String.isBlank(featureId)
            ? '/sf-repo-ai/ui-feature-runs/' + EncodingUtil.urlEncode(safeRunId, 'UTF-8')
            : '/sf-repo-ai/ui-features/' + EncodingUtil.urlEncode(featureId.trim(), 'UTF-8') + '/runs/' + EncodingUtil.urlEncode(safeRunId, 'UTF-8');
        return sendBackendRequest(
            'GET',
            path,
            null
        ).getBody();
    }

    @AuraEnabled(cacheable=true)
    public static String getUiFeatureRunArtifacts(String featureId, String runId) {
        String safeRunId = requireText(runId, 'runId');
        String path = String.isBlank(featureId)
            ? '/sf-repo-ai/ui-feature-runs/' + EncodingUtil.urlEncode(safeRunId, 'UTF-8') + '/artifacts'
            : '/sf-repo-ai/ui-features/' + EncodingUtil.urlEncode(featureId.trim(), 'UTF-8') + '/runs/' + EncodingUtil.urlEncode(safeRunId, 'UTF-8') + '/artifacts';
        return sendBackendRequest(
            'GET',
            path,
            null
        ).getBody();
    }

    @AuraEnabled
    public static String runUiFeature(String featureId, String requestJson) {
        String safeFeatureId = requireText(featureId, 'featureId');
        Object payload = String.isBlank(requestJson) ? new Map<String, Object>() : JSON.deserializeUntyped(requestJson);
        return sendBackendRequest(
            'POST',
            '/sf-repo-ai/ui-features/' + EncodingUtil.urlEncode(safeFeatureId, 'UTF-8') + '/run',
            payload
        ).getBody();
    }

    private static HttpResponse sendBackendRequest(String method, String path, Object payload) {
        Settings settings = resolveSettings(null, null);
        String endpoint = resolveEndpoint(settings, path);
        return sendAbsoluteRequest(method, endpoint, payload);
    }

    private static HttpResponse sendAbsoluteRequest(String method, String endpoint, Object payload) {
        HttpRequest req = new HttpRequest();
        req.setMethod(method);
        req.setEndpoint(endpoint);
        req.setHeader('Content-Type', 'application/json');
        req.setTimeout(120000);
        if (payload != null && method != 'GET') {
            req.setBody(JSON.serialize(payload));
        }

        HttpResponse res = (new Http()).send(req);
        if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
            throw new AuraHandledException('Repo API call failed: HTTP ' + res.getStatusCode() + ' - ' + res.getBody());
        }
        return res;
    }

    private static RepoConnectStatus parseRepoConnectStatus(HttpResponse res) {
        Map<String, Object> data = parseResponseMap(res);
        RepoConnectStatus out = new RepoConnectStatus();
        out.provider = pickMapString(data, 'provider');
        out.connected = pickMapBoolean(data, 'connected');
        out.status = pickMapString(data, 'status');
        out.authMode = pickMapString(data, 'auth_mode', 'authMode');
        out.loginUrl = pickMapString(data, 'login_url', 'loginUrl');
        out.message = pickMapString(data, 'message');
        out.hasClientConfig = pickMapBoolean(data, 'has_client_config', 'hasClientConfig');
        return out;
    }

    private static RepoInitializeResult parseRepoInitializeResult(HttpResponse res) {
        Map<String, Object> data = parseResponseMap(res);
        RepoInitializeResult out = new RepoInitializeResult();
        out.status = pickMapString(data, 'status');
        out.provider = pickMapString(data, 'provider');
        out.connected = pickMapBoolean(data, 'connected');
        out.missingInputs = pickStringList(data.get('missing_inputs'));
        out.message = pickMapString(data, 'message');
        Map<String, Object> defaults = data.containsKey('defaults') && data.get('defaults') instanceof Map<String, Object>
            ? (Map<String, Object>) data.get('defaults')
            : new Map<String, Object>();
        out.defaultBranch = pickMapString(defaults, 'branch');
        out.defaultName = pickMapString(defaults, 'name');
        out.nextActions = pickStringList(data.get('next_actions'));
        if (data.containsKey('source') && data.get('source') instanceof Map<String, Object>) {
            out.source = parseRepoSourceInfo((Map<String, Object>) data.get('source'));
        }
        return out;
    }

    private static ActiveRepoContext parseActiveRepoContext(HttpResponse res) {
        Map<String, Object> data = parseResponseMap(res);
        ActiveRepoContext out = new ActiveRepoContext();
        out.activeRepoPath = pickMapString(data, 'active_repo_path', 'activeRepoPath');
        if (data.containsKey('source') && data.get('source') instanceof Map<String, Object>) {
            out.source = parseRepoSourceInfo((Map<String, Object>) data.get('source'));
        }
        return out;
    }

    private static EnvironmentSetupStatus parseEnvironmentSetupStatus(HttpResponse res) {
        Map<String, Object> data = parseResponseMap(res);
        EnvironmentSetupStatus out = new EnvironmentSetupStatus();
        out.runId = pickMapString(data, 'run_id', 'runId');
        out.projectNamespace = pickMapString(data, 'project_namespace', 'projectNamespace');
        out.status = pickMapString(data, 'status');
        out.message = pickMapString(data, 'message');
        out.provider = pickMapString(data, 'provider');
        out.cloneUrl = pickMapString(data, 'clone_url', 'cloneUrl');
        out.branch = pickMapString(data, 'branch');
        out.name = pickMapString(data, 'name');
        out.startNgrok = pickMapBoolean(data, 'start_ngrok', 'startNgrok');
        out.currentStep = pickMapString(data, 'current_step', 'currentStep');
        out.backendReachable = pickMapBoolean(data, 'backend_reachable', 'backendReachable');
        out.runExists = pickMapBoolean(data, 'run_exists', 'runExists');
        out.backendInstance = pickMapString(data, 'backend_instance', 'backendInstance');
        out.requiresUserInput = pickMapBoolean(data, 'requires_user_input', 'requiresUserInput');
        out.missingInputs = pickStringList(data.get('missing_inputs'));
        out.nextActions = pickStringList(data.get('next_actions'));
        out.activeRepoPath = pickMapString(data, 'active_repo_path', 'activeRepoPath');
        out.healthUrl = pickMapString(data, 'health_url', 'healthUrl');
        out.ngrokPublicUrl = pickMapString(data, 'ngrok_public_url', 'ngrokPublicUrl');
        out.createdTs = pickMapString(data, 'created_ts', 'createdTs');
        out.updatedTs = pickMapString(data, 'updated_ts', 'updatedTs');
        out.steps = new List<SetupStep>();
        if (data.containsKey('steps') && data.get('steps') instanceof List<Object>) {
            for (Object entry : (List<Object>) data.get('steps')) {
                if (!(entry instanceof Map<String, Object>)) {
                    continue;
                }
                Map<String, Object> stepData = (Map<String, Object>) entry;
                SetupStep step = new SetupStep();
                step.key = pickMapString(stepData, 'key');
                step.label = pickMapString(stepData, 'label');
                step.status = pickMapString(stepData, 'status');
                step.message = pickMapString(stepData, 'message');
                step.updatedTs = pickMapString(stepData, 'updated_ts', 'updatedTs');
                step.startedTs = pickMapString(stepData, 'started_ts', 'startedTs');
                step.finishedTs = pickMapString(stepData, 'finished_ts', 'finishedTs');
                step.details = stepData.containsKey('details') && stepData.get('details') instanceof Map<String, Object>
                    ? (Map<String, Object>) stepData.get('details')
                    : null;
                out.steps.add(step);
            }
        }
        out.logLines = new List<String>();
        if (data.containsKey('logs') && data.get('logs') instanceof List<Object>) {
            for (Object entry : (List<Object>) data.get('logs')) {
                if (entry instanceof Map<String, Object>) {
                    Map<String, Object> logData = (Map<String, Object>) entry;
                    out.logLines.add(pickMapString(logData, 'ts') + ' ' + pickMapString(logData, 'message'));
                } else if (entry != null) {
                    out.logLines.add(String.valueOf(entry));
                }
            }
        }
        return out;
    }

    private static FeatureResponse newFeatureResponse(String endpoint, String fallbackModel, DateTime capturedAt) {
        FeatureResponse out = new FeatureResponse();
        out.feature = FEATURE_DEVELOPMENT;
        out.mode = 'NORMAL';
        out.model = fallbackModel;
        out.endpointUsed = endpoint;
        out.capturedAt = String.valueOf(capturedAt);
        out.logCount = 0;
        out.components = new List<ComponentRef>();
        out.links = new List<LinkRef>();
        out.warnings = new List<String>();
        out.nextActions = new List<String>();
        out.approvalSteps = new List<String>();
        return out;
    }

    private static FeatureResponse parseDevelopmentAnalyzeResponse(HttpResponse res, String endpoint, String fallbackModel, DateTime capturedAt) {
        Map<String, Object> data = parseResponseMap(res);
        FeatureResponse out = newFeatureResponse(endpoint, fallbackModel, capturedAt);
        Map<String, Object> workItem = getChildMap(data, 'work_item', 'workItem');
        Map<String, Object> analysis = getChildMap(workItem, 'analysis');
        String baseUrl = endpointBaseForLinks(endpoint);
        out.status = pickMapString(workItem, 'status');
        out.workItemId = pickMapString(workItem, 'work_item_id', 'workItemId');
        out.model = pickMapString(workItem, 'llm_model', 'llmModel');
        if (String.isBlank(out.model)) {
            out.model = fallbackModel;
        }
        out.initialAnalysis = pickMapString(analysis, 'initial_analysis', 'initialAnalysis');
        out.responseText = pickMapString(analysis, 'final_answer', 'finalAnswer');
        if (String.isBlank(out.responseText)) {
            out.responseText = out.initialAnalysis;
        }
        out.components = buildRepoComponents(workItem.get('impacted_components'), out.workItemId, baseUrl);
        out.nextActions = pickStringList(data.get('next_actions'));
        out.requiresApproval = true;
        out.approvalSteps = cloneApprovalSteps();
        out.approvalStage = 'PLAN_REVIEW';
        out.approvalMessage = 'Review the impacted components and analysis, then prepare the implementation plan.';
        out.actionName = 'DEVELOPMENT_PLAN';
        out.actionLabel = 'Prepare Plan';
        out.warnings.add('Endpoint used: ' + endpoint);
        return out;
    }

    private static FeatureResponse parseDevelopmentPlanResponse(HttpResponse res, String endpoint, String fallbackModel, DateTime capturedAt) {
        Map<String, Object> data = parseResponseMap(res);
        FeatureResponse out = newFeatureResponse(endpoint, fallbackModel, capturedAt);
        Map<String, Object> workItem = getChildMap(data, 'work_item', 'workItem');
        Map<String, Object> generation = getChildMap(data, 'generation');
        String baseUrl = endpointBaseForLinks(endpoint);
        out.status = pickMapString(generation, 'status');
        out.workItemId = pickMapString(workItem, 'work_item_id', 'workItemId');
        out.executionId = pickMapString(generation, 'execution_id', 'executionId');
        out.model = pickMapString(generation, 'model');
        if (String.isBlank(out.model)) {
            out.model = fallbackModel;
        }
        out.responseText = pickMapString(generation, 'generation_summary', 'generationSummary');
        if (String.isBlank(out.responseText)) {
            Map<String, Object> plan = getChildMap(generation, 'plan');
            out.responseText = pickMapString(plan, 'summary');
        }
        out.components = buildPlannedComponents(generation, out.workItemId, baseUrl);
        out.links = buildArtifactLinks(generation, out.workItemId, baseUrl);
        out.nextActions = pickStringList(data.get('next_actions'));
        out.requiresApproval = true;
        out.approvalSteps = cloneApprovalSteps();
        out.approvalStage = 'IMPLEMENTATION_REVIEW';
        out.approvalMessage = 'Review the plan and approve it before writing changes.';
        out.actionName = 'DEVELOPMENT_RUN';
        out.actionLabel = 'Approve and Develop';
        appendValidationWarnings(out.warnings, getChildMap(generation, 'validation'));
        out.warnings.add('Endpoint used: ' + endpoint);
        return out;
    }

    private static FeatureResponse parseDevelopmentRunResponse(HttpResponse res, String endpoint, String fallbackModel, DateTime capturedAt) {
        Map<String, Object> data = parseResponseMap(res);
        FeatureResponse out = newFeatureResponse(endpoint, fallbackModel, capturedAt);
        Map<String, Object> workItem = getChildMap(data, 'work_item', 'workItem');
        Map<String, Object> generation = getChildMap(data, 'generation');
        String baseUrl = endpointBaseForLinks(endpoint);
        out.status = pickMapString(generation, 'status');
        out.workItemId = pickMapString(workItem, 'work_item_id', 'workItemId');
        out.executionId = pickMapString(generation, 'execution_id', 'executionId');
        out.model = pickMapString(generation, 'model');
        if (String.isBlank(out.model)) {
            out.model = fallbackModel;
        }
        out.responseText = pickMapString(generation, 'generation_summary', 'generationSummary');
        out.components = buildRepoComponents(generation.get('changed_components'), out.workItemId, baseUrl);
        out.links = buildArtifactLinks(generation, out.workItemId, baseUrl);
        out.nextActions = pickStringList(data.get('next_actions'));
        out.requiresApproval = true;
        out.approvalSteps = cloneApprovalSteps();
        out.approvalStage = 'DEPLOYMENT_REVIEW';
        out.approvalMessage = 'Review the generated files and approve deployment when ready.';
        out.actionName = 'DEVELOPMENT_DEPLOY';
        out.actionLabel = 'Approve and Deploy';
        appendValidationWarnings(out.warnings, getChildMap(generation, 'validation'));
        out.warnings.add('Endpoint used: ' + endpoint);
        return out;
    }

    private static FeatureResponse parseDevelopmentDeployResponse(HttpResponse res, String endpoint, String fallbackModel, DateTime capturedAt) {
        Map<String, Object> data = parseResponseMap(res);
        FeatureResponse out = newFeatureResponse(endpoint, fallbackModel, capturedAt);
        Map<String, Object> workItem = getChildMap(data, 'work_item', 'workItem');
        Map<String, Object> deployment = getChildMap(data, 'deployment');
        String baseUrl = endpointBaseForLinks(endpoint);
        out.status = pickMapString(deployment, 'status');
        out.workItemId = pickMapString(workItem, 'work_item_id', 'workItemId');
        out.executionId = pickMapString(deployment, 'execution_id', 'executionId');
        out.model = fallbackModel;
        out.responseText = buildDeploymentSummary(deployment);
        out.components = buildRepoComponents(workItem.get('changed_components'), out.workItemId, baseUrl);
        out.nextActions = pickStringList(data.get('next_actions'));
        out.requiresApproval = false;
        out.approvalSteps = cloneApprovalSteps();
        out.approvalStage = 'DEPLOYED';
        out.approvalMessage = 'Deployment finished for the approved changes.';
        out.actionName = null;
        out.actionLabel = null;
        out.warnings.add('Endpoint used: ' + endpoint);
        String stderr = pickMapString(deployment, 'stderr');
        if (!String.isBlank(stderr)) {
            out.warnings.add(stderr);
        }
        return out;
    }

    private static List<String> cloneApprovalSteps() {
        List<String> out = new List<String>();
        out.addAll(DEVELOPMENT_APPROVAL_STEPS);
        return out;
    }

    private static Map<String, Object> getChildMap(Map<String, Object> parent, String keyOne) {
        return getChildMap(parent, new List<String>{keyOne});
    }

    private static Map<String, Object> getChildMap(Map<String, Object> parent, String keyOne, String keyTwo) {
        return getChildMap(parent, new List<String>{keyOne, keyTwo});
    }

    private static Map<String, Object> getChildMap(Map<String, Object> parent, List<String> keys) {
        if (parent == null) {
            return new Map<String, Object>();
        }
        for (String key : keys) {
            if (parent.containsKey(key) && parent.get(key) instanceof Map<String, Object>) {
                return (Map<String, Object>) parent.get(key);
            }
        }
        return new Map<String, Object>();
    }

    private static List<ComponentRef> buildRepoComponents(Object rawComponents, String workItemId, String baseUrl) {
        List<ComponentRef> out = new List<ComponentRef>();
        if (!(rawComponents instanceof List<Object>)) {
            return out;
        }
        Integer index = 0;
        for (Object item : (List<Object>) rawComponents) {
            if (!(item instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> data = (Map<String, Object>) item;
            ComponentRef component = new ComponentRef();
            component.kind = pickMapString(data, 'kind');
            component.name = pickMapString(data, 'name');
            component.path = pickMapString(data, 'path');
            component.description = pickMapString(data, new List<String>{'summary', 'purpose', 'action'});
            if (!String.isBlank(baseUrl) && !String.isBlank(workItemId) && !String.isBlank(component.path)) {
                component.url = buildRepoFileUrl(baseUrl, workItemId, component.path);
            }
            if (!String.isBlank(component.kind) || !String.isBlank(component.name) || !String.isBlank(component.path)) {
                out.add(component);
            }
            index++;
        }
        return out;
    }

    private static List<ComponentRef> buildPlannedComponents(Map<String, Object> generation, String workItemId, String baseUrl) {
        List<ComponentRef> changed = buildRepoComponents(generation.get('changed_components'), workItemId, baseUrl);
        if (!changed.isEmpty()) {
            return changed;
        }
        List<ComponentRef> out = new List<ComponentRef>();
        Map<String, Object> plan = getChildMap(generation, 'plan');
        Object changesRaw = plan.get('changes');
        if (!(changesRaw instanceof List<Object>)) {
            return out;
        }
        for (Object changeObj : (List<Object>) changesRaw) {
            if (!(changeObj instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> change = (Map<String, Object>) changeObj;
            Object filesRaw = change.get('files');
            if (!(filesRaw instanceof List<Object>)) {
                continue;
            }
            for (Object fileObj : (List<Object>) filesRaw) {
                if (!(fileObj instanceof Map<String, Object>)) {
                    continue;
                }
                Map<String, Object> fileData = (Map<String, Object>) fileObj;
                ComponentRef component = new ComponentRef();
                component.kind = pickMapString(change, 'kind');
                component.name = pickMapString(change, 'name');
                component.path = pickMapString(fileData, 'path');
                component.description = pickMapString(fileData, new List<String>{'purpose', 'action'});
                if (!String.isBlank(baseUrl) && !String.isBlank(workItemId) && !String.isBlank(component.path)) {
                    component.url = buildRepoFileUrl(baseUrl, workItemId, component.path);
                }
                out.add(component);
            }
        }
        return out;
    }

    private static List<LinkRef> buildArtifactLinks(Map<String, Object> generation, String workItemId, String baseUrl) {
        List<LinkRef> out = new List<LinkRef>();
        if (String.isBlank(baseUrl) || String.isBlank(workItemId)) {
            return out;
        }
        Map<String, Object> artifacts = getChildMap(generation, 'artifacts');
        for (String key : artifacts.keySet()) {
            String path = String.valueOf(artifacts.get(key));
            if (String.isBlank(path)) {
                continue;
            }
            LinkRef link = new LinkRef();
            link.label = prettifyArtifactLabel(key);
            link.category = 'Artifact';
            link.description = path;
            link.url = buildArtifactFileUrl(baseUrl, workItemId, path);
            out.add(link);
        }
        return out;
    }

    private static void appendValidationWarnings(List<String> warnings, Map<String, Object> validation) {
        if (validation == null || validation.isEmpty()) {
            return;
        }
        String status = pickMapString(validation, 'status');
        if (!String.isBlank(status) && status != 'SKIPPED' && status != 'SUCCEEDED') {
            warnings.add('Validation status: ' + status);
        }
    }

    private static String endpointBaseForLinks(String endpoint) {
        if (String.isBlank(endpoint) || endpoint.startsWith('callout:')) {
            return null;
        }
        return extractEndpointBase(endpoint);
    }

    private static String buildRepoFileUrl(String baseUrl, String workItemId, String path) {
        return baseUrl + '/sf-repo-ai/work-items/' + EncodingUtil.urlEncode(workItemId, 'UTF-8')
            + '/repo-file?path=' + EncodingUtil.urlEncode(path, 'UTF-8');
    }

    private static String buildArtifactFileUrl(String baseUrl, String workItemId, String path) {
        return baseUrl + '/sf-repo-ai/work-items/' + EncodingUtil.urlEncode(workItemId, 'UTF-8')
            + '/artifact-file?path=' + EncodingUtil.urlEncode(path, 'UTF-8');
    }

    private static String prettifyArtifactLabel(String key) {
        if (String.isBlank(key)) {
            return 'Artifact';
        }
        String normalized = key.replace('_path', '').replace('_', ' ').trim();
        if (String.isBlank(normalized)) {
            return 'Artifact';
        }
        return normalized.left(1).toUpperCase() + normalized.substring(1);
    }

    private static String buildDeploymentSummary(Map<String, Object> deployment) {
        String status = pickMapString(deployment, 'status');
        String command = pickMapString(deployment, 'command');
        String stderr = pickMapString(deployment, 'stderr');
        String stdout = pickMapString(deployment, 'stdout');
        if (!String.isBlank(stderr)) {
            return 'Deployment ' + status + '\n' + stderr;
        }
        if (!String.isBlank(stdout)) {
            return 'Deployment ' + status + '\n' + stdout;
        }
        if (!String.isBlank(command)) {
            return 'Deployment ' + status + '\n' + command;
        }
        return 'Deployment ' + status;
    }

    private static RepoSourceInfo parseRepoSourceInfo(Map<String, Object> data) {
        RepoSourceInfo out = new RepoSourceInfo();
        out.sourceId = pickMapString(data, 'source_id', 'sourceId');
        out.provider = pickMapString(data, 'provider');
        out.name = pickMapString(data, 'name');
        out.cloneUrl = pickMapString(data, 'clone_url', 'cloneUrl');
        out.branch = pickMapString(data, 'branch');
        out.localPath = pickMapString(data, 'local_path', 'localPath');
        out.isActive = pickMapBoolean(data, 'is_active', 'isActive');
        out.metadataRoot = pickMapString(data, 'metadata_root', 'metadataRoot');
        out.validationStatus = pickMapString(data, 'validation_status', 'validationStatus');
        out.validationError = pickMapString(data, 'validation_error', 'validationError');
        out.lastSyncStatus = pickMapString(data, 'last_sync_status', 'lastSyncStatus');
        out.lastSyncError = pickMapString(data, 'last_sync_error', 'lastSyncError');
        out.lastIndexStatus = pickMapString(data, 'last_index_status', 'lastIndexStatus');
        out.lastIndexError = pickMapString(data, 'last_index_error', 'lastIndexError');
        out.docsCount = pickMapInteger(data, 'docs_count', 'docsCount');
        out.objectsCount = pickMapInteger(data, 'objects_count', 'objectsCount');
        out.fieldsCount = pickMapInteger(data, 'fields_count', 'fieldsCount');
        out.classesCount = pickMapInteger(data, 'classes_count', 'classesCount');
        out.triggersCount = pickMapInteger(data, 'triggers_count', 'triggersCount');
        out.flowsCount = pickMapInteger(data, 'flows_count', 'flowsCount');
        return out;
    }

    private static Map<String, Object> parseResponseMap(HttpResponse res) {
        if (res == null || String.isBlank(res.getBody())) {
            return new Map<String, Object>();
        }
        Object parsed = JSON.deserializeUntyped(res.getBody());
        return parsed instanceof Map<String, Object> ? (Map<String, Object>) parsed : new Map<String, Object>();
    }

    private static String pickMapString(Map<String, Object> data, String keyOne) {
        return pickMapString(data, new List<String>{keyOne});
    }

    private static String pickMapString(Map<String, Object> data, String keyOne, String keyTwo) {
        return pickMapString(data, new List<String>{keyOne, keyTwo});
    }

    private static String pickMapString(Map<String, Object> data, List<String> keys) {
        if (data == null) {
            return null;
        }
        for (String key : keys) {
            if (data.containsKey(key) && data.get(key) != null) {
                String value = String.valueOf(data.get(key));
                if (!String.isBlank(value)) {
                    return value;
                }
            }
        }
        return null;
    }

    private static Boolean pickMapBoolean(Map<String, Object> data, String keyOne) {
        return pickMapBoolean(data, new List<String>{keyOne});
    }

    private static Boolean pickMapBoolean(Map<String, Object> data, String keyOne, String keyTwo) {
        return pickMapBoolean(data, new List<String>{keyOne, keyTwo});
    }

    private static Boolean pickMapBoolean(Map<String, Object> data, List<String> keys) {
        if (data == null) {
            return false;
        }
        for (String key : keys) {
            if (data.containsKey(key) && data.get(key) != null) {
                Object value = data.get(key);
                if (value instanceof Boolean) {
                    return (Boolean) value;
                }
                String textValue = String.valueOf(value);
                if (!String.isBlank(textValue)) {
                    return textValue.toLowerCase() == 'true';
                }
            }
        }
        return false;
    }

    private static Integer pickMapInteger(Map<String, Object> data, String keyOne, String keyTwo) {
        return pickMapInteger(data, new List<String>{keyOne, keyTwo});
    }

    private static Integer pickMapInteger(Map<String, Object> data, String keyOne) {
        return pickMapInteger(data, new List<String>{keyOne});
    }

    private static Integer pickMapInteger(Map<String, Object> data, List<String> keys) {
        if (data == null) {
            return 0;
        }
        for (String key : keys) {
            if (data.containsKey(key) && data.get(key) != null) {
                Object value = data.get(key);
                if (value instanceof Integer) {
                    return (Integer) value;
                }
                if (value instanceof Long) {
                    return Integer.valueOf(String.valueOf(value));
                }
                if (value instanceof Decimal) {
                    return ((Decimal) value).intValue();
                }
                String textValue = String.valueOf(value);
                if (!String.isBlank(textValue)) {
                    return Integer.valueOf(textValue);
                }
            }
        }
        return 0;
    }

    private static List<String> pickStringList(Object rawValue) {
        List<String> out = new List<String>();
        if (rawValue instanceof List<Object>) {
            for (Object item : (List<Object>) rawValue) {
                if (item != null) {
                    out.add(String.valueOf(item));
                }
            }
        }
        return out;
    }

    private static String normalizeFeature(String feature) {
        String normalized = String.isBlank(feature) ? FEATURE_SEARCH : feature.trim().toUpperCase();
        normalized = normalized.replace('-', '_').replace(' ', '_');
        if (normalized == 'TEST_SCRIPT_GENERATION' || normalized == 'TEST_SCRIPTS') {
            return FEATURE_TEST_SCRIPT;
        }
        if (normalized == 'FEATURE_EXPLAIN') {
            return FEATURE_EXPLAIN;
        }
        if (normalized == 'USER_STORY') {
            return FEATURE_USER_STORY;
        }
        return normalized;
    }

    private static String resolveApiPath(String feature, String mode) {
        if (mode == MODE_DEBUG && feature != FEATURE_USER_STORY && feature != FEATURE_TEST_SCRIPT) {
            return '/sf-repo-ai/debug-analyze';
        }
        if (feature == FEATURE_USER_STORY || feature == FEATURE_TEST_SCRIPT) {
            return '/sf-repo-ai/user-story-analyze';
        }
        if (feature == FEATURE_EXPLAIN) {
            return '/sf-repo-ai/feature-explain';
        }
        return '/sf-repo-ai/ask';
    }

    private static Map<String, Object> buildPayload(
        String feature,
        String mode,
        String userInput,
        String modelName,
        List<Map<String, Object>> logsPayload,
        DateTime capturedAt,
        Id contextRecordId,
        String objectApiName
    ) {
        if (mode == MODE_DEBUG && feature != FEATURE_USER_STORY && feature != FEATURE_TEST_SCRIPT) {
            return new Map<String, Object>{
                'input_text' => userInput,
                'logs' => logsPayload,
                'model' => modelName,
                'k' => 8,
                'hybrid' => true
            };
        }

        if (feature == FEATURE_USER_STORY || feature == FEATURE_TEST_SCRIPT) {
            Map<String, Object> body = new Map<String, Object>{
                'story' => feature == FEATURE_TEST_SCRIPT ? buildTestScriptPrompt(userInput) : userInput,
                'model' => modelName,
                'k' => 8,
                'hybrid' => true,
                'task' => feature == FEATURE_TEST_SCRIPT ? 'test_script_generation' : 'user_story_analysis'
            };
            if (mode == MODE_DEBUG) {
                body.put('logs', logsPayload);
            }
            return body;
        }

        if (feature == FEATURE_EXPLAIN) {
            Map<String, Object> data = new Map<String, Object>{
                'input' => userInput,
                'captured_at' => String.valueOf(capturedAt),
                'logs' => logsPayload
            };
            if (contextRecordId != null) {
                data.put('record_id', String.valueOf(contextRecordId));
            }
            if (!String.isBlank(objectApiName)) {
                data.put('object_api_name', objectApiName);
            }
            return new Map<String, Object>{
                'prompt' => userInput,
                'data' => data,
                'model' => modelName
            };
        }

        Map<String, Object> askBody = new Map<String, Object>{
            'question' => userInput,
            'model' => modelName,
            'use_sfdc' => false,
            'hybrid' => true,
            'k' => 8
        };
        if (contextRecordId != null) {
            askBody.put('record_id', String.valueOf(contextRecordId));
        }
        if (!String.isBlank(objectApiName)) {
            askBody.put('object_api_name', objectApiName);
        }
        return askBody;
    }

    private static String buildTestScriptPrompt(String userInput) {
        return 'Generate Salesforce test scripts, acceptance criteria coverage, negative cases, data setup, and validation steps for this user story:\n\n' + userInput;
    }

    private static String extractAttachmentSummary(ContentVersion versionRow) {
        String extension = String.isBlank(versionRow.FileExtension) ? '' : versionRow.FileExtension.trim().toLowerCase();
        if (!new Set<String>{ 'txt', 'text', 'log', 'md', 'csv', 'json', 'xml', 'yaml', 'yml' }.contains(extension)) {
            return null;
        }

        try {
            String rawText = versionRow.VersionData == null ? null : versionRow.VersionData.toString();
            if (String.isBlank(rawText)) {
                return null;
            }
            String normalized = rawText.replaceAll('\\r\\n?', '\n');
            normalized = normalized.replaceAll('[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]', ' ');
            normalized = normalized.replaceAll('[ \\t]+', ' ');
            normalized = normalized.replaceAll('\\n\\s*\\n+', '\n\n');
            normalized = normalized.trim();
            if (normalized.length() > 4000) {
                normalized = normalized.substring(0, 4000) + '\n...[truncated]';
            }
            return normalized;
        } catch (Exception ex) {
            return null;
        }
    }

    private static FeatureResponse parseResponse(String rawBody) {
        FeatureResponse out = new FeatureResponse();
        out.rawResponse = rawBody;
        out.components = new List<ComponentRef>();
        out.links = new List<LinkRef>();
        out.warnings = new List<String>();
        out.nextActions = new List<String>();
        out.approvalSteps = new List<String>();

        if (String.isBlank(rawBody)) {
            out.responseText = '';
            return out;
        }
        Object parsed = JSON.deserializeUntyped(rawBody);
        if (!(parsed instanceof Map<String, Object>)) {
            out.responseText = rawBody;
            return out;
        }
        Map<String, Object> m = (Map<String, Object>) parsed;
        out.responseText = pickText(m, new List<String>{'final_answer', 'response', 'answer', 'output_text'});
        out.initialAnalysis = pickText(m, new List<String>{'initial_analysis'});
        out.model = pickText(m, new List<String>{'model'});
        if (String.isBlank(out.responseText)) {
            out.responseText = rawBody;
        }

        Object componentsObj = m.get('components');
        if (componentsObj instanceof List<Object>) {
            for (Object cObj : (List<Object>) componentsObj) {
                if (cObj instanceof Map<String, Object>) {
                    Map<String, Object> cMap = (Map<String, Object>) cObj;
                    ComponentRef c = new ComponentRef();
                    c.kind = cMap.containsKey('kind') ? String.valueOf(cMap.get('kind')) : null;
                    c.name = cMap.containsKey('name') ? String.valueOf(cMap.get('name')) : null;
                    c.path = cMap.containsKey('path') ? String.valueOf(cMap.get('path')) : null;
                    out.components.add(c);
                }
            }
        }
        return out;
    }

    private static void applyApprovalMetadata(FeatureResponse response, String feature) {
        response.requiresApproval = feature == FEATURE_USER_STORY || feature == FEATURE_TEST_SCRIPT;
        response.approvalSteps = cloneApprovalSteps();
        if (!response.requiresApproval) {
            response.approvalStage = 'DIRECT_EXECUTION';
            response.approvalMessage = 'This feature runs directly and does not require gated approval in the console.';
            response.actionName = null;
            response.actionLabel = null;
            return;
        }
        response.approvalStage = 'PLAN_READY';
        response.approvalMessage = 'Review the generated output first. Expected gate order is Plan Review, then Implementation Approval, then Deployment Approval.';
        response.actionName = null;
        response.actionLabel = null;
        response.warnings.add('Approval gates expected: Plan Review -> Implementation Approval -> Deployment Approval');
    }

    private static String pickText(Map<String, Object> data, List<String> keys) {
        for (String key : keys) {
            Object v = data.get(key);
            if (v != null) {
                String s = String.valueOf(v);
                if (!String.isBlank(s)) {
                    return s;
                }
            }
        }
        return null;
    }

    private static Settings resolveSettings(String endpointOverride, String modelOverride) {
        Settings s = new Settings();
        s.model = String.isBlank(modelOverride) ? DEFAULT_MODEL : modelOverride.trim();
        s.namedCredential = DEFAULT_NC;

        PromptRunner_Config__mdt cfg = PromptRunner_Config__mdt.getInstance(DEFAULT_CONFIG_DEV_NAME);
        if (cfg != null) {
            if (!String.isBlank(cfg.Model__c)) {
                s.model = cfg.Model__c.trim();
            }
            if (!String.isBlank(cfg.Named_Credential__c)) {
                s.namedCredential = cfg.Named_Credential__c.trim();
            }
            if (cfg.Use_Direct_Endpoint__c && !String.isBlank(cfg.Endpoint_URL__c)) {
                s.endpointUrl = cfg.Endpoint_URL__c.trim();
            }
        }

        if (!String.isBlank(endpointOverride)) {
            s.endpointUrl = endpointOverride.trim();
        }
        if (!String.isBlank(modelOverride)) {
            s.model = modelOverride.trim();
        }
        return s;
    }

    private static String resolveEndpoint(Settings settings, String path) {
        if (!String.isBlank(settings.endpointUrl)) {
            return extractEndpointBase(settings.endpointUrl) + path;
        }
        return 'callout:' + settings.namedCredential + path;
    }

    @TestVisible
    private static String extractEndpointBase(String endpointUrl) {
        if (String.isBlank(endpointUrl)) {
            return endpointUrl;
        }
        String base = endpointUrl.trim();
        Integer idx = base.toLowerCase().indexOf('/sf-repo-ai/');
        if (idx > -1) {
            base = base.substring(0, idx);
        }
        while (base.endsWith('/')) {
            base = base.substring(0, base.length() - 1);
        }
        return base;
    }

    private static String requireText(String value, String fieldName) {
        String text = String.isBlank(value) ? null : value.trim();
        if (String.isBlank(text)) {
            throw new AuraHandledException(fieldName + ' is required.');
        }
        return text;
    }

    private static List<Map<String, Object>> fetchRecentLogs(DateTime fromTs, DateTime toTs, Integer limitSize) {
        List<Map<String, Object>> out = new List<Map<String, Object>>();
        for (ApexLog l : [
            SELECT Id, StartTime, Status, Operation, LogLength, DurationMilliseconds
            FROM ApexLog
            WHERE LogUserId = :UserInfo.getUserId()
            AND StartTime >= :fromTs
            AND StartTime <= :toTs
            ORDER BY StartTime DESC
            LIMIT :limitSize
        ]) {
            out.add(new Map<String, Object>{
                'id' => l.Id,
                'start_time' => String.valueOf(l.StartTime),
                'status' => l.Status,
                'operation' => l.Operation,
                'log_length' => l.LogLength,
                'duration_ms' => l.DurationMilliseconds
            });
        }
        return out;
    }
}
