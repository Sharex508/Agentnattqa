import { LightningElement, api, track, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import runFeature from '@salesforce/apex/AgentFeatureController.runFeature';
import getEnvironmentContext from '@salesforce/apex/AgentFeatureController.getEnvironmentContext';
import getBitbucketConnectStatus from '@salesforce/apex/AgentFeatureController.getBitbucketConnectStatus';
import startBitbucketConnect from '@salesforce/apex/AgentFeatureController.startBitbucketConnect';
import initializeRepo from '@salesforce/apex/AgentFeatureController.initializeRepo';
import getActiveRepoContext from '@salesforce/apex/AgentFeatureController.getActiveRepoContext';
import getEnvironmentSetupStatus from '@salesforce/apex/AgentFeatureController.getEnvironmentSetupStatus';
import startEnvironmentSetup from '@salesforce/apex/AgentFeatureController.startEnvironmentSetup';
import developmentAnalyze from '@salesforce/apex/AgentFeatureController.developmentAnalyze';
import developmentPlan from '@salesforce/apex/AgentFeatureController.developmentPlan';
import developmentRun from '@salesforce/apex/AgentFeatureController.developmentRun';
import developmentDeploy from '@salesforce/apex/AgentFeatureController.developmentDeploy';
import describeUploadedFiles from '@salesforce/apex/AgentFeatureController.describeUploadedFiles';
import getPromptsForObject from '@salesforce/apex/PromptCatalogController.getPromptsForObject';
import runPromptWithOptions from '@salesforce/apex/PromptRunnerService.runWithOptions';

const FEATURE_DEFINITIONS = {
    SEARCH: {
        key: 'SEARCH',
        label: 'Repo Search',
        description: 'Ask the repo assistant where metadata, Apex, fields, or integrations are used.',
        backendFeature: 'SEARCH',
        apiPath: '/sf-repo-ai/ask',
        mode: 'NORMAL',
        composerLabel: 'Ask a repo question',
        composerPlaceholder: 'Where is AccountTeamMember share sync used?',
        composerHint: 'Use this for deterministic repo search and evidence-backed answers.',
        runButtonLabel: 'Ask'
    },
    DEBUG_ANALYZE: {
        key: 'DEBUG_ANALYZE',
        label: 'Debug Analysis',
        description: 'Send issue symptoms together with recent debug-log context.',
        backendFeature: 'SEARCH',
        apiPath: '/sf-repo-ai/debug-analyze',
        mode: 'DEBUG_LOGS',
        composerLabel: 'Describe the issue',
        composerPlaceholder: 'CPU time limit exceeded when saving Opportunity...',
        composerHint: 'This routes through the debug path and includes recent Apex logs.',
        runButtonLabel: 'Analyze'
    },
    TEST_SCRIPT: {
        key: 'TEST_SCRIPT',
        label: 'Test Script Generation',
        description: 'Upload a document or video reference and generate positive, negative, and regression scenarios from the described feature flow.',
        backendFeature: 'TEST_SCRIPT',
        apiPath: '/sf-repo-ai/user-story-analyze',
        mode: 'NORMAL',
        composerLabel: 'Describe the feature or paste supporting notes',
        composerPlaceholder: 'Optional notes about the feature, setup, or anything the uploaded file does not capture clearly.',
        composerHint: 'Attach a document or video reference. Text-based files are summarized into the request now; rich documents and video are attached as metadata for the next ingestion phase.',
        runButtonLabel: 'Generate'
    },
    DEVELOPMENT: {
        key: 'DEVELOPMENT',
        label: 'Development',
        description: 'Analyze the story, prepare a plan, apply changes, and deploy through one guided approval flow.',
        backendFeature: 'DEVELOPMENT',
        apiPath: '/sf-repo-ai/development/analyze',
        mode: 'NORMAL',
        composerLabel: 'Paste the user story',
        composerPlaceholder: 'As a sales user, I want prompt rules to evaluate account and opportunity context...',
        composerHint: 'Development runs through analyze, plan, develop, and deploy as staged approvals in the same thread.',
        runButtonLabel: 'Analyze'
    },
    FEATURE_EXPLAIN: {
        key: 'FEATURE_EXPLAIN',
        label: 'Feature Explain',
        description: 'Explain the current feature using record context and evidence.',
        backendFeature: 'FEATURE_EXPLAIN',
        apiPath: '/sf-repo-ai/feature-explain',
        mode: 'NORMAL',
        composerLabel: 'What needs explanation?',
        composerPlaceholder: 'Explain the direct sales process logic on this record.',
        composerHint: 'Use this to understand how an existing automation or component works.',
        runButtonLabel: 'Explain'
    },
    PROMPT_RUN: {
        key: 'PROMPT_RUN',
        label: 'Prompt Run',
        description: 'Execute a stored Prompt__c record directly from the same workbench.',
        apiPath: 'PromptRunnerService Apex execution',
        composerHint: 'Choose the prompt on the left, confirm the target record, and run it here.',
        runButtonLabel: 'Run Prompt'
    },
    UI_AUTOMATION: {
        key: 'UI_AUTOMATION',
        label: 'UI Automation',
        description: 'Save repeatable Salesforce UI features, replay them through Playwright, and inspect evidence from the same console.',
        apiPath: '/sf-repo-ai/ui-features/*',
        composerHint: 'Use this mode to manage saved UI features and replay them with browser automation.',
        runButtonLabel: 'Open'
    }
};

const REPO_PROVIDER_OPTIONS = [
    { label: 'Bitbucket', value: 'bitbucket' }
];

const MODEL_OPTIONS = [
    { label: 'GPT OSS 20B', value: 'gpt-oss:20b' },
    { label: 'GPT-5.1 Codex', value: 'gpt-5.1-codex' },
    { label: 'GPT-5.4 mini', value: 'gpt-5.4-mini' },
    { label: 'GPT 4.1', value: 'gpt-4.1' },
    { label: 'Custom', value: 'CUSTOM' }
];

const TEST_SCRIPT_ACCEPTED_FORMATS = [
    '.txt',
    '.text',
    '.log',
    '.md',
    '.csv',
    '.json',
    '.xml',
    '.yaml',
    '.yml',
    '.pdf',
    '.doc',
    '.docx',
    '.mp4',
    '.mov',
    '.m4v',
    '.webm'
];

export default class AgentFeatureConsole extends LightningElement {
    @api recordId;
    @api objectApiName;

    @track selectedFeature = 'SEARCH';
    @track selectedModel = 'gpt-oss:20b';
    @track customModelName = '';
    @track endpointUrl = '';
    @track showEndpointOverride = false;
    @track userInput = '';
    @track selectedPromptId;
    @track contextRecordIdOverride = '';
    @track isRunning = false;
    @track messages = [];
    @track promptOptions = [];
    @track uploadedAttachments = [];
    @track environmentContext;
    @track repoProvider = 'bitbucket';
    @track repoCloneUrl = '';
    @track repoBranch = '';
    @track repoProjectName = '';
    @track projectNamespace = '';
    @track repoConnectStatus;
    @track activeRepoContext;
    @track repoActionRunning = false;
    @track environmentSetupStatus;
    @track environmentSetupRunId = '';
    @track setupStartNgrok = true;
    @track themeMode = 'light';

    promptDetailsById = {};
    messageCounter = 0;
    setupPollHandle;

    connectedCallback() {
        this.restoreState();
        this.refreshRepoSetupState();
        this.ensureSetupPolling();
    }

    disconnectedCallback() {
        this.stopSetupPolling();
    }

    @wire(getEnvironmentContext)
    wiredEnvironmentContext({ error, data }) {
        if (data) {
            this.environmentContext = data;
        } else if (error) {
            this.environmentContext = null;
        }
    }

    @wire(getPromptsForObject, { objectApiName: '$objectApiName', contextRecordId: '$recordId' })
    wiredPrompts({ error, data }) {
        if (data) {
            this.promptDetailsById = {};
            this.promptOptions = data.map((promptRecord) => ({
                label: this.buildPromptOptionLabel(promptRecord),
                value: promptRecord.Id
            }));
            data.forEach((promptRecord) => {
                this.promptDetailsById[promptRecord.Id] = promptRecord;
            });
            if (!this.selectedPromptId && this.promptOptions.length === 1) {
                this.selectedPromptId = this.promptOptions[0].value;
            }
            if (this.recordId && this.promptDetailsById[this.recordId]) {
                this.selectedPromptId = this.recordId;
            }
            this.persistState();
        } else if (error) {
            this.appendAssistantError('Prompt catalog load failed', this.normalizeError(error));
        }
    }

    get featureOptions() {
        return Object.values(FEATURE_DEFINITIONS).map((definition) => ({
            label: definition.label,
            value: definition.key
        }));
    }

    get modelOptions() {
        if (this.selectedFeature === 'SEARCH') {
            return MODEL_OPTIONS;
        }
        return MODEL_OPTIONS.filter((option) => option.value !== 'gpt-oss:20b');
    }

    get shellClass() {
        return this.themeMode === 'dark' ? 'workbench-shell theme-dark' : 'workbench-shell';
    }

    get isDarkMode() {
        return this.themeMode === 'dark';
    }

    get repoProviderOptions() {
        return REPO_PROVIDER_OPTIONS;
    }

    get currentFeatureDefinition() {
        return FEATURE_DEFINITIONS[this.selectedFeature] || FEATURE_DEFINITIONS.SEARCH;
    }

    get selectedFeatureLabel() {
        return this.currentFeatureDefinition.label;
    }

    get selectedFeatureDescription() {
        return this.currentFeatureDefinition.description;
    }

    get orgNameLabel() {
        return this.environmentContext?.orgName || 'Loading org';
    }

    get orgDomainLabel() {
        return this.environmentContext?.orgDomainUrl || 'Loading domain';
    }

    get effectiveEndpointBaseLabel() {
        const overrideBase = (this.endpointUrl || '').trim();
        if (overrideBase) {
            return this.isPromptRunFeature ? overrideBase : this.normalizeBaseUrl(overrideBase);
        }
        return this.environmentContext?.endpointBase || 'Loading endpoint base';
    }

    get effectiveEndpointSourceLabel() {
        if ((this.endpointUrl || '').trim()) {
            return 'Advanced override';
        }
        return this.environmentContext?.endpointSource || 'Loading endpoint source';
    }

    get sessionContextLabel() {
        const objectName = this.displayObjectApiName;
        const recordValue = this.recordId || 'Global session';
        return objectName + ' | ' + recordValue;
    }

    get repoConnectionStatusLabel() {
        return this.repoConnectStatus?.status || 'Unknown';
    }

    get repoConnectionMessageLabel() {
        return this.repoConnectStatus?.message || 'Connection status not loaded yet.';
    }

    get repoActiveNameLabel() {
        return this.activeRepoContext?.source?.name || 'No active repo';
    }

    get repoActiveValidationLabel() {
        return this.activeRepoContext?.source?.validationStatus || 'Unknown';
    }

    get repoActiveIndexLabel() {
        return this.activeRepoContext?.source?.lastIndexStatus || 'Unknown';
    }

    get repoActiveBranchLabel() {
        return this.activeRepoContext?.source?.branch || 'Default branch';
    }

    get effectiveProjectNamespace() {
        return this.normalizeProjectNamespace(this.projectNamespace || this.repoProjectName || this.repoCloneUrl || 'default');
    }

    get projectNamespaceLabel() {
        return this.environmentSetupStatus?.projectNamespace || this.effectiveProjectNamespace;
    }

    get environmentBackendLabel() {
        return this.environmentSetupStatus?.backendInstance || 'Unknown backend';
    }

    get environmentRunStateLabel() {
        return this.environmentSetupStatus?.runExists ? 'Active or historical run found' : 'No run found for this namespace';
    }

    get repoSetupBusyLabel() {
        return this.repoActionRunning ? 'Working' : 'Ready';
    }

    get environmentSetupStatusLabel() {
        return this.environmentSetupStatus?.status || 'Not started';
    }

    get environmentSetupMessageLabel() {
        return this.environmentSetupStatus?.message || 'Start setup to clone the repo, install dependencies, build indexes, build the dependency graph, validate API health, and start ngrok.';
    }

    get environmentSetupRunLabel() {
        return this.environmentSetupStatus?.runId || this.environmentSetupRunId || 'No setup run';
    }

    get environmentSetupCurrentStepLabel() {
        return this.environmentSetupStatus?.currentStep || 'Idle';
    }

    get environmentSetupHealthUrlLabel() {
        return this.environmentSetupStatus?.healthUrl || 'Pending';
    }

    get environmentSetupNgrokLabel() {
        return this.environmentSetupStatus?.ngrokPublicUrl || 'Pending';
    }

    get environmentSetupMissingInputsLabel() {
        const values = this.environmentSetupStatus?.missingInputs || [];
        return values.length ? values.join(', ') : 'None';
    }

    get environmentSetupNextActions() {
        return this.environmentSetupStatus?.nextActions || [];
    }

    get showEnvironmentSetupNextActions() {
        return this.environmentSetupNextActions.length > 0;
    }

    get environmentSetupSteps() {
        return (this.environmentSetupStatus?.steps || []).map((step) => ({
            ...step,
            key: step.key || step.label,
            statusClass: this.computeSetupStepClass(step.status)
        }));
    }

    get hasEnvironmentSetupSteps() {
        return this.environmentSetupSteps.length > 0;
    }

    get environmentSetupLogs() {
        return this.environmentSetupStatus?.logLines || [];
    }

    get hasEnvironmentSetupLogs() {
        return this.environmentSetupLogs.length > 0;
    }

    get isEnvironmentSetupWaiting() {
        return this.environmentSetupStatus?.status === 'WAITING_INPUT';
    }

    get hasEnvironmentSetupRun() {
        return Boolean(this.environmentSetupStatus?.runId || this.environmentSetupRunId);
    }

    get startSetupButtonLabel() {
        return this.hasEnvironmentSetupRun ? 'Restart Setup' : 'Start Setup';
    }

    get showBitbucketConnectAction() {
        return this.repoProvider === 'bitbucket';
    }

    get hasBitbucketLoginUrl() {
        return Boolean(this.repoConnectStatus?.loginUrl);
    }

    get isRepoActionDisabled() {
        return this.repoActionRunning;
    }

    get composerLabel() {
        return this.currentFeatureDefinition.composerLabel;
    }

    get composerPlaceholder() {
        return this.currentFeatureDefinition.composerPlaceholder;
    }

    get composerHint() {
        return this.currentFeatureDefinition.composerHint;
    }

    get runButtonLabel() {
        return this.currentFeatureDefinition.runButtonLabel || 'Run';
    }

    get effectiveModelLabel() {
        return this.effectiveModelName || 'Model required';
    }

    get runtimeBackendLabel() {
        if (this.isPromptRunFeature) {
            return 'PromptRunnerService.runWithOptions';
        }
        return this.currentFeatureDefinition.backendFeature || 'Automatic';
    }

    get runtimeModeLabel() {
        if (this.isPromptRunFeature) {
            return 'PROMPT_EXECUTION';
        }
        return this.currentFeatureDefinition.mode || 'NORMAL';
    }

    get modelSummaryCopy() {
        return 'This is the exact model and backend handler the console will use for the selected feature.';
    }

    get selectedApiPath() {
        return this.currentFeatureDefinition.apiPath || 'Automatic routing';
    }

    get resolvedEndpointBase() {
        const overrideBase = (this.endpointUrl || '').trim();
        if (overrideBase) {
            return this.normalizeBaseUrl(overrideBase);
        }
        const environmentBase = (this.environmentContext?.endpointBase || '').trim();
        if (environmentBase.startsWith('http')) {
            return this.normalizeBaseUrl(environmentBase);
        }
        return '';
    }

    get resolvedEndpointValue() {
        const baseUrl = this.resolvedEndpointBase;
        const route = this.selectedApiPath;
        if (!baseUrl) {
            return route;
        }
        if (this.isPromptRunFeature) {
            return baseUrl;
        }
        return baseUrl + route;
    }

    get resolvedEndpointHref() {
        if (!this.resolvedEndpointBase) {
            return null;
        }
        return this.resolvedEndpointValue;
    }

    get hasResolvedEndpointHref() {
        return Boolean(this.resolvedEndpointHref);
    }

    get endpointDisplayLabel() {
        return this.isPromptRunFeature ? 'Execution Path' : 'Backend Route';
    }

    get endpointDisplayCopy() {
        if (this.isPromptRunFeature) {
            return 'Prompt runs use Salesforce Apex directly. A base URL override is optional only when you want to send the prompt runner to a custom external endpoint.';
        }
        return 'This route is selected automatically from the chosen feature. Users do not need to remember endpoint URLs.';
    }

    get endpointOverrideLabel() {
        return this.isPromptRunFeature ? 'Endpoint Override' : 'Base URL Override';
    }

    get endpointOverridePlaceholder() {
        return this.isPromptRunFeature
            ? 'Optional direct endpoint override'
            : 'Optional base URL like https://your-ngrok-url';
    }

    get showCustomModelInput() {
        return this.selectedModel === 'CUSTOM';
    }

    get effectiveModelName() {
        if (this.showCustomModelInput) {
            return this.customModelName ? this.customModelName.trim() : '';
        }
        return this.selectedModel;
    }

    get isPromptRunFeature() {
        return this.selectedFeature === 'PROMPT_RUN';
    }

    get isDevelopmentFeature() {
        return this.selectedFeature === 'DEVELOPMENT';
    }

    get isTestScriptFeature() {
        return this.selectedFeature === 'TEST_SCRIPT';
    }

    get isUiAutomationFeature() {
        return this.selectedFeature === 'UI_AUTOMATION';
    }

    get acceptedTestScriptFormats() {
        return TEST_SCRIPT_ACCEPTED_FORMATS;
    }

    get hasUploadedAttachments() {
        return this.uploadedAttachments.length > 0;
    }

    get isPromptDefinitionPage() {
        return this.objectApiName === 'Prompt__c' || Boolean(this.recordId && this.promptDetailsById[this.recordId]);
    }

    get defaultPromptContextId() {
        return this.isPromptDefinitionPage ? '' : (this.recordId || '');
    }

    get effectivePromptContextId() {
        return (this.contextRecordIdOverride || '').trim() || this.defaultPromptContextId;
    }

    get showPromptTargetInput() {
        return this.isPromptRunFeature;
    }

    get promptTargetPlaceholder() {
        return this.defaultPromptContextId
            ? 'Leave blank to use the current record or enter another record Id'
            : 'Enter the business record Id to run against';
    }

    get promptTargetHelpText() {
        return this.defaultPromptContextId
            ? 'Current page record is used by default. You can override it here.'
            : 'Console mode requires a target business record for prompt execution.';
    }

    get hasMessages() {
        return this.messages.length > 0;
    }

    get isRunDisabled() {
        if (this.isRunning || !this.effectiveModelName) {
            return true;
        }
        if (this.isPromptRunFeature) {
            return !(this.selectedPromptId && this.effectivePromptContextId);
        }
        if (this.isUiAutomationFeature) {
            return true;
        }
        if (this.isTestScriptFeature) {
            return !((this.userInput && this.userInput.trim().length > 0) || this.uploadedAttachments.length > 0);
        }
        return !(this.userInput && this.userInput.trim().length > 0);
    }

    get displayRecordId() {
        return this.recordId || 'Not on a record page';
    }

    get displayObjectApiName() {
        return this.objectApiName || 'Unknown';
    }

    get promptCountLabel() {
        return String(this.promptOptions.length);
    }

    get runStateLabel() {
        return this.isRunning ? 'Running' : 'Ready';
    }

    get storageKey() {
        return ['agentFeatureConsole', this.recordId || 'global', this.objectApiName || 'unknown'].join(':');
    }

    async refreshRepoSetupState(showToastOnFailure = false) {
        try {
            const [connectStatus, activeRepo, setupStatus] = await Promise.all([
                getBitbucketConnectStatus(),
                getActiveRepoContext(),
                getEnvironmentSetupStatus({
                    runId: this.environmentSetupRunId || null,
                    projectNamespace: this.effectiveProjectNamespace
                })
            ]);
            this.repoConnectStatus = connectStatus;
            this.activeRepoContext = activeRepo;
            this.environmentSetupStatus = setupStatus;
            this.environmentSetupRunId = setupStatus?.runId || this.environmentSetupRunId;
            this.ensureSetupPolling();
            this.persistState();
        } catch (error) {
            if (showToastOnFailure) {
                this.dispatchEvent(new ShowToastEvent({
                    title: 'Repo setup refresh failed',
                    message: this.normalizeError(error),
                    variant: 'error'
                }));
            }
        }
    }

    handleRepoProviderChange(event) {
        this.repoProvider = event.detail.value || 'bitbucket';
        this.persistState();
    }

    handleRepoCloneUrlChange(event) {
        this.repoCloneUrl = (event.detail.value || '').trim();
        this.persistState();
    }

    handleRepoBranchChange(event) {
        this.repoBranch = (event.detail.value || '').trim();
        this.persistState();
    }

    handleRepoProjectNameChange(event) {
        this.repoProjectName = (event.detail.value || '').trim();
        if (!this.projectNamespace) {
            this.projectNamespace = this.normalizeProjectNamespace(this.repoProjectName);
        }
        this.persistState();
    }

    handleProjectNamespaceChange(event) {
        this.projectNamespace = this.normalizeProjectNamespace(event.detail.value || '');
        this.persistState();
    }

    async handleRefreshRepoSetup() {
        this.repoActionRunning = true;
        try {
            await this.refreshRepoSetupState(true);
            this.dispatchEvent(new ShowToastEvent({
                title: 'Repository setup refreshed',
                message: 'Bitbucket connection and active repo status were refreshed.',
                variant: 'success'
            }));
        } finally {
            this.repoActionRunning = false;
            this.persistState();
        }
    }

    async handleStartBitbucketConnect() {
        this.repoActionRunning = true;
        try {
            const result = await startBitbucketConnect();
            this.repoConnectStatus = result;
            if (result.loginUrl && typeof window !== 'undefined') {
                window.open(result.loginUrl, '_blank');
            }
            this.appendMessage(this.buildRepoSetupAssistantMessage({
                title: 'Bitbucket Connect',
                text: result.message || 'Bitbucket connect flow initialized.',
                warnings: result.loginUrl ? ['Login URL opened in a new tab.'] : [],
                nextActions: result.loginUrl ? ['Complete the Bitbucket sign-in flow, then refresh repository setup status.'] : []
            }));
        } catch (error) {
            this.appendAssistantError('Bitbucket connect failed', this.normalizeError(error));
        } finally {
            this.repoActionRunning = false;
            this.persistState();
        }
    }

    handleSetupNgrokToggle(event) {
        this.setupStartNgrok = Boolean(event.target.checked);
        this.persistState();
    }

    async handleStartEnvironmentSetup() {
        this.repoActionRunning = true;
        try {
            const result = await startEnvironmentSetup({
                provider: this.repoProvider,
                cloneUrl: this.repoCloneUrl,
                branch: this.repoBranch,
                repoName: this.repoProjectName,
                projectNamespace: this.effectiveProjectNamespace,
                startNgrok: this.setupStartNgrok,
                runId: null
            });
            this.environmentSetupStatus = result;
            this.environmentSetupRunId = result?.runId || '';
            this.ensureSetupPolling();
            this.appendMessage(this.buildRepoSetupAssistantMessage({
                title: 'Environment Setup',
                text: result.message,
                warnings: result.missingInputs && result.missingInputs.length ? ['Missing inputs: ' + result.missingInputs.join(', ')] : [],
                nextActions: result.nextActions || []
            }));
            await this.refreshRepoSetupState(false);
        } catch (error) {
            this.appendAssistantError('Environment setup failed to start', this.normalizeError(error));
        } finally {
            this.repoActionRunning = false;
            this.persistState();
        }
    }

    async handleContinueEnvironmentSetup() {
        if (!this.environmentSetupRunId) {
            return this.handleStartEnvironmentSetup();
        }
        this.repoActionRunning = true;
        try {
            const result = await startEnvironmentSetup({
                provider: this.repoProvider,
                cloneUrl: this.repoCloneUrl,
                branch: this.repoBranch,
                repoName: this.repoProjectName,
                projectNamespace: this.effectiveProjectNamespace,
                startNgrok: this.setupStartNgrok,
                runId: this.environmentSetupRunId
            });
            this.environmentSetupStatus = result;
            this.ensureSetupPolling();
            this.appendMessage(this.buildRepoSetupAssistantMessage({
                title: 'Environment Setup Continued',
                text: result.message,
                warnings: result.missingInputs && result.missingInputs.length ? ['Missing inputs: ' + result.missingInputs.join(', ')] : [],
                nextActions: result.nextActions || []
            }));
            await this.refreshRepoSetupState(false);
        } catch (error) {
            this.appendAssistantError('Environment setup continuation failed', this.normalizeError(error));
        } finally {
            this.repoActionRunning = false;
            this.persistState();
        }
    }

    async handleInitializeRepo() {
        this.repoActionRunning = true;
        try {
            const result = await initializeRepo({
                provider: this.repoProvider,
                cloneUrl: this.repoCloneUrl,
                branch: this.repoBranch,
                repoName: this.repoProjectName
            });
            if (result.defaultBranch && !this.repoBranch) {
                this.repoBranch = result.defaultBranch;
            }
            if (result.defaultName && !this.repoProjectName) {
                this.repoProjectName = result.defaultName;
            }
            this.appendMessage(this.buildRepoInitializeAssistantMessage(result));
            await this.refreshRepoSetupState(false);
        } catch (error) {
            this.appendAssistantError('Repository initialization failed', this.normalizeError(error));
        } finally {
            this.repoActionRunning = false;
            this.persistState();
        }
    }

    handleFeatureChange(event) {
        this.selectedFeature = event.detail.value;
        this.enforceFeatureModelPolicy();
        this.persistState();
    }

    handleModelSelectionChange(event) {
        this.selectedModel = event.detail.value;
        this.enforceFeatureModelPolicy();
        this.persistState();
    }

    handleThemeToggle(event) {
        this.themeMode = event.target.checked ? 'dark' : 'light';
        this.persistState();
    }

    handleCustomModelChange(event) {
        this.customModelName = event.detail.value || '';
        this.persistState();
    }

    enforceFeatureModelPolicy() {
        if (this.selectedFeature === 'SEARCH') {
            return;
        }
        if (this.selectedModel === 'gpt-oss:20b') {
            this.selectedModel = 'gpt-5.1-codex';
        }
    }

    handleEndpointChange(event) {
        this.endpointUrl = (event.detail.value || '').trim();
        this.persistState();
    }

    handleEndpointOverrideToggle(event) {
        this.showEndpointOverride = Boolean(event.target.checked);
        if (!this.showEndpointOverride) {
            this.endpointUrl = '';
        }
        this.persistState();
    }

    async handleCopyEndpoint() {
        const value = this.resolvedEndpointValue;
        try {
            if (typeof navigator === 'undefined' || !navigator.clipboard) {
                throw new Error('Clipboard API unavailable');
            }
            await navigator.clipboard.writeText(value);
            this.dispatchEvent(new ShowToastEvent({
                title: 'Copied',
                message: 'Endpoint copied to clipboard.',
                variant: 'success'
            }));
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Copy failed',
                message: 'Unable to copy the endpoint automatically.',
                variant: 'error'
            }));
        }
    }

    handleInputChange(event) {
        this.userInput = event.detail.value || '';
        this.persistState();
    }

    handleInputKeyDown(event) {
        if (this.isPromptRunFeature) {
            return;
        }
        if (event.key !== 'Enter' || event.shiftKey) {
            return;
        }
        event.preventDefault();
        if (this.isRunDisabled || this.isRunning) {
            return;
        }
        this.handleRun();
    }

    handlePromptChange(event) {
        this.selectedPromptId = event.detail.value;
        this.persistState();
    }

    async handleTestScriptUploadFinished(event) {
        const uploaded = event.detail?.files || [];
        const documentIds = uploaded
            .map((file) => file.documentId)
            .filter((value) => Boolean(value));
        if (!documentIds.length) {
            return;
        }

        try {
            const described = await describeUploadedFiles({ contentDocumentIds: documentIds });
            const byId = new Map(this.uploadedAttachments.map((attachment) => [attachment.documentId, attachment]));
            (described || []).forEach((attachment) => {
                byId.set(attachment.documentId, {
                    ...attachment,
                    key: attachment.documentId,
                    metadataLabel: [attachment.fileType, attachment.fileExtension].filter(Boolean).join(' · '),
                    metadataNote: attachment.metadataOnly
                        ? 'Metadata only in the current build. Full document/video ingestion will be handled by the backend capture flow.'
                        : 'Text summary extracted and included in the request.'
                });
            });
            this.uploadedAttachments = Array.from(byId.values());
            this.persistState();
        } catch (error) {
            this.appendAssistantError('Attachment load failed', this.normalizeError(error));
        }
    }

    handleRemoveAttachment(event) {
        const documentId = event.currentTarget.dataset.documentId;
        if (!documentId) {
            return;
        }
        this.uploadedAttachments = this.uploadedAttachments.filter((attachment) => attachment.documentId !== documentId);
        this.persistState();
    }

    handleContextRecordChange(event) {
        this.contextRecordIdOverride = (event.detail.value || '').trim();
        this.persistState();
    }

    buildPromptOptionLabel(promptRecord) {
        const objectName = promptRecord?.Object_Name__c;
        return objectName ? `${promptRecord.Name} (${objectName})` : promptRecord.Name;
    }

    handleClearSession() {
        this.messages = [];
        this.userInput = '';
        this.uploadedAttachments = [];
        this.messageCounter = 0;
        this.persistState();
    }

    async handleApprovalAction(event) {
        const messageId = event.currentTarget.dataset.messageId;
        const targetMessage = this.messages.find((message) => message.id === messageId);
        if (!targetMessage || !targetMessage.requiresApproval || targetMessage.approvalComplete || !targetMessage.actionName) {
            return;
        }

        this.messages = this.messages.map((message) => (
            message.id === messageId
                ? this.decorateMessage({ ...message, actionConsumed: true })
                : message
        ));
        this.isRunning = true;
        this.persistState();

        try {
            this.appendMessage({
                role: 'user',
                title: 'Development Approval',
                text: targetMessage.actionLabel + (targetMessage.workItemId ? ' for ' + targetMessage.workItemId : '')
            });

            let result;
            if (targetMessage.actionName === 'DEVELOPMENT_PLAN') {
                result = await developmentPlan({
                    workItemId: targetMessage.workItemId,
                    endpointUrl: this.endpointUrl,
                    modelName: this.effectiveModelName
                });
            } else if (targetMessage.actionName === 'DEVELOPMENT_RUN') {
                result = await developmentRun({
                    workItemId: targetMessage.workItemId,
                    endpointUrl: this.endpointUrl,
                    modelName: this.effectiveModelName
                });
            } else if (targetMessage.actionName === 'DEVELOPMENT_DEPLOY') {
                result = await developmentDeploy({
                    workItemId: targetMessage.workItemId,
                    endpointUrl: this.endpointUrl,
                    modelName: this.effectiveModelName
                });
            } else {
                return;
            }

            this.appendMessage(this.buildDevelopmentAssistantMessage(result));
        } catch (error) {
            this.messages = this.messages.map((message) => (
                message.id === messageId
                    ? this.decorateMessage({ ...message, actionConsumed: false })
                    : message
            ));
            this.appendAssistantError('Development action failed', this.normalizeError(error));
        } finally {
            this.isRunning = false;
            this.persistState();
        }
    }

    async handleRun() {
        const submittedInput = this.buildRequestText();
        const userMessage = this.buildUserMessage();
        this.appendMessage(userMessage);
        this.isRunning = true;
        this.persistState();

        try {
            if (this.isPromptRunFeature) {
                const result = await runPromptWithOptions({
                    promptId: this.selectedPromptId,
                    contextRecordId: this.effectivePromptContextId,
                    endpointUrl: this.endpointUrl,
                    modelName: this.effectiveModelName
                });
                this.appendMessage(this.buildPromptRunAssistantMessage(result));
            } else if (this.isDevelopmentFeature) {
                const result = await developmentAnalyze({
                    story: submittedInput,
                    endpointUrl: this.endpointUrl,
                    modelName: this.effectiveModelName
                });
                this.appendMessage(this.buildDevelopmentAssistantMessage(result));
            } else {
                const definition = this.currentFeatureDefinition;
                const result = await runFeature({
                    feature: definition.backendFeature,
                    userInput: submittedInput,
                    mode: definition.mode,
                    endpointUrl: this.endpointUrl,
                    modelName: this.effectiveModelName,
                    contextRecordId: this.recordId,
                    objectApiName: this.objectApiName
                });
                this.appendMessage(this.buildAssistantFeatureMessage(result));
            }
            if (!this.isPromptRunFeature) {
                this.userInput = '';
            }
        } catch (error) {
            this.appendAssistantError(this.selectedFeatureLabel + ' failed', this.normalizeError(error));
        } finally {
            this.isRunning = false;
            this.persistState();
        }
    }

    buildRequestText() {
        const freeformText = (this.userInput || '').trim();
        if (!this.isTestScriptFeature) {
            return freeformText;
        }

        const sections = [];
        sections.push(freeformText || 'Use the attached material as the primary source to generate Salesforce test scenarios, regression coverage, and edge cases.');
        if (this.uploadedAttachments.length > 0) {
            const attachmentLines = this.uploadedAttachments.map((attachment) => {
                let line = `- ${attachment.name || attachment.documentId}`;
                if (attachment.metadataLabel) {
                    line += ` [${attachment.metadataLabel}]`;
                }
                return line;
            });
            sections.push('ATTACHMENTS:\n' + attachmentLines.join('\n'));

            const summaries = this.uploadedAttachments
                .filter((attachment) => attachment.contentSummary)
                .map((attachment) => `${attachment.name}\n${attachment.contentSummary}`);
            if (summaries.length > 0) {
                sections.push('ATTACHMENT EXTRACTS:\n' + summaries.join('\n\n---\n\n'));
            }

            const metadataOnly = this.uploadedAttachments
                .filter((attachment) => attachment.metadataOnly)
                .map((attachment) => attachment.name || attachment.documentId);
            if (metadataOnly.length > 0) {
                sections.push('FILES REQUIRING BACKEND INGESTION FOR FULL CONTENT EXTRACTION:\n- ' + metadataOnly.join('\n- '));
            }
        }
        return sections.join('\n\n');
    }

    buildUserMessage() {
        if (this.isPromptRunFeature) {
            const promptLabel = this.promptOptions.find((option) => option.value === this.selectedPromptId)?.label || 'Selected prompt';
            return {
                role: 'user',
                title: promptLabel,
                text: 'Run this prompt against ' + this.effectivePromptContextId
            };
        }
        if (this.isTestScriptFeature) {
            const attachmentSummary = this.uploadedAttachments.length
                ? ' | Attachments: ' + this.uploadedAttachments.map((attachment) => attachment.name).join(', ')
                : '';
            return {
                role: 'user',
                title: this.selectedFeatureLabel,
                text: (this.userInput || '').trim() || 'Generate scenarios from the attached material.' + attachmentSummary
            };
        }
        return {
            role: 'user',
            title: this.selectedFeatureLabel,
            text: this.userInput
        };
    }

    buildAssistantFeatureMessage(result) {
        const warningList = result.warnings || [];
        const componentList = (result.components || []).map((component, index) => ({
            key: component.path || component.name || String(index),
            label: [component.kind, component.name, component.path].filter(Boolean).join(' | ')
        }));
        return this.decorateMessage({
            role: 'assistant',
            title: this.selectedFeatureLabel,
            text: result.responseText || result.rawResponse || 'No response returned.',
            model: result.model,
            endpointUsed: result.endpointUsed,
            capturedAt: result.capturedAt,
            logCount: result.logCount,
            warnings: warningList,
            components: componentList,
            showWarnings: warningList.length > 0,
            showComponents: componentList.length > 0,
            showMetadata: true,
            requiresApproval: result.requiresApproval,
            approvalStage: result.approvalStage,
            approvalMessage: result.approvalMessage,
            approvalSteps: result.approvalSteps || [],
            currentApprovalIndex: 0,
            approvalComplete: false
        });
    }

    buildDevelopmentAssistantMessage(result) {
        const warningList = result.warnings || [];
        const componentList = (result.components || []).map((component, index) => ({
            key: component.path || component.name || String(index),
            label: [component.kind, component.name, component.path].filter(Boolean).join(' | '),
            url: component.url,
            description: component.description
        }));
        const linkList = (result.links || []).map((link, index) => ({
            key: link.url || link.label || String(index),
            label: link.label || 'Open',
            url: link.url,
            category: link.category,
            description: link.description
        }));
        const nextActions = result.nextActions || [];
        const approvalIndex = this.approvalIndexFromStage(result.approvalStage);
        const approvalComplete = result.approvalStage === 'DEPLOYED' || !result.requiresApproval;
        return this.decorateMessage({
            role: 'assistant',
            title: 'Development',
            text: result.responseText || 'Development step completed.',
            model: result.model,
            status: result.status,
            workItemId: result.workItemId,
            executionId: result.executionId,
            endpointUsed: result.endpointUsed,
            capturedAt: result.capturedAt,
            logCount: result.logCount,
            warnings: warningList,
            nextActions,
            links: linkList,
            components: componentList,
            showWarnings: warningList.length > 0,
            showNextActions: nextActions.length > 0,
            showLinks: linkList.length > 0,
            showComponents: componentList.length > 0,
            showMetadata: true,
            requiresApproval: result.requiresApproval,
            approvalStage: result.approvalStage,
            approvalMessage: result.approvalMessage,
            approvalSteps: result.approvalSteps || [],
            currentApprovalIndex: approvalIndex,
            approvalComplete,
            actionName: result.actionName,
            actionLabel: result.actionLabel,
            actionConsumed: false
        });
    }

    buildPromptRunAssistantMessage(result) {
        const warningList = result.warnings || [];
        return this.decorateMessage({
            role: 'assistant',
            title: 'Prompt Run',
            text: result.responseText || 'Prompt execution completed.',
            warnings: warningList,
            runId: result.runId,
            stepCount: result.stepCount,
            latencyMs: result.latencyMs,
            showWarnings: warningList.length > 0,
            showRunSummary: true,
            requiresApproval: false,
            approvalSteps: []
        });
    }

    buildRepoSetupAssistantMessage({ title, text, warnings = [], nextActions = [] }) {
        return this.decorateMessage({
            role: 'assistant',
            title,
            text,
            warnings,
            showWarnings: warnings.length > 0,
            components: nextActions.map((action, index) => ({
                key: 'next-' + index,
                label: action
            })),
            showComponents: nextActions.length > 0,
            requiresApproval: false,
            approvalSteps: []
        });
    }

    buildRepoInitializeAssistantMessage(result) {
        const warnings = (result.missingInputs || []).length
            ? ['Missing inputs: ' + result.missingInputs.join(', ')]
            : [];
        return this.buildRepoSetupAssistantMessage({
            title: 'Repository Setup',
            text: result.message || 'Repository setup updated.',
            warnings,
            nextActions: result.nextActions || []
        });
    }

    appendAssistantError(title, message) {
        this.appendMessage({
            role: 'assistant',
            title,
            text: message,
            isError: true,
            requiresApproval: false,
            approvalSteps: []
        });
    }

    appendMessage(message) {
        this.messageCounter += 1;
        const normalized = this.decorateMessage({
            ...message,
            id: message.id || 'msg-' + this.messageCounter
        });
        this.messages = [...this.messages, normalized];
        this.persistState();
    }

    decorateMessage(message) {
        const normalized = {
            ...message,
            roleLabel: message.role === 'user' ? 'You' : 'Agent',
            articleClass: message.role === 'user' ? 'message-row user-row' : 'message-row assistant-row',
            bubbleClass: message.role === 'user'
                ? 'message-bubble user-bubble'
                : 'message-bubble assistant-bubble' + (message.isError ? ' error-bubble' : '')
        };

        if (normalized.requiresApproval && normalized.approvalSteps && normalized.approvalSteps.length > 0) {
            normalized.showApprovalCard = true;
            normalized.currentApprovalIndex = normalized.currentApprovalIndex || 0;
            normalized.approvalStepDetails = normalized.approvalSteps.map((stepLabel, index) => {
                let statusLabel = 'Pending';
                let badgeClass = 'approval-badge approval-badge-pending';
                if (normalized.approvalComplete || index < normalized.currentApprovalIndex) {
                    statusLabel = 'Approved';
                    badgeClass = 'approval-badge approval-badge-approved';
                } else if (index === normalized.currentApprovalIndex) {
                    statusLabel = normalized.approvalComplete ? 'Approved' : 'Current';
                    badgeClass = normalized.approvalComplete
                        ? 'approval-badge approval-badge-approved'
                        : 'approval-badge approval-badge-current';
                }
                return {
                    key: normalized.id + '-approval-' + index,
                    label: stepLabel + ' · ' + statusLabel,
                    badgeClass
                };
            });
            normalized.approvalStageLabel = normalized.approvalComplete
                ? 'All approvals captured.'
                : 'Waiting for ' + normalized.approvalSteps[normalized.currentApprovalIndex] + '.';
            normalized.approvalActionLabel = normalized.actionLabel || (
                normalized.approvalComplete
                    ? 'Approved'
                    : 'Approve ' + normalized.approvalSteps[normalized.currentApprovalIndex]
            );
            normalized.canApprove = !normalized.approvalComplete && !normalized.actionConsumed && Boolean(normalized.actionName || normalized.actionLabel);
        } else {
            normalized.showApprovalCard = false;
            normalized.approvalStepDetails = [];
            normalized.approvalStageLabel = null;
            normalized.approvalActionLabel = null;
            normalized.canApprove = false;
        }
        return normalized;
    }

    approvalIndexFromStage(stage) {
        switch (stage) {
            case 'IMPLEMENTATION_REVIEW':
                return 1;
            case 'DEPLOYMENT_REVIEW':
            case 'DEPLOYED':
                return 2;
            default:
                return 0;
        }
    }

    restoreState() {
        try {
            if (typeof window === 'undefined' || !window.localStorage) {
                return;
            }
            const raw = window.localStorage.getItem(this.storageKey);
            if (!raw) {
                return;
            }
            const saved = JSON.parse(raw);
            this.selectedFeature = saved.selectedFeature || this.selectedFeature;
            this.selectedModel = saved.selectedModel || this.selectedModel;
            this.customModelName = saved.customModelName || '';
            this.endpointUrl = saved.endpointUrl || '';
            this.showEndpointOverride = Boolean(saved.showEndpointOverride);
            this.userInput = saved.userInput || '';
            this.selectedPromptId = saved.selectedPromptId;
            this.contextRecordIdOverride = saved.contextRecordIdOverride || '';
            this.uploadedAttachments = (saved.uploadedAttachments || []).map((attachment) => ({
                ...attachment,
                key: attachment.documentId || attachment.key,
                metadataLabel: attachment.metadataLabel || [attachment.fileType, attachment.fileExtension].filter(Boolean).join(' · ')
            }));
            this.repoProvider = saved.repoProvider || this.repoProvider;
            this.repoCloneUrl = saved.repoCloneUrl || '';
            this.repoBranch = saved.repoBranch || '';
            this.repoProjectName = saved.repoProjectName || '';
            this.projectNamespace = saved.projectNamespace || '';
            this.environmentSetupRunId = saved.environmentSetupRunId || '';
            this.setupStartNgrok = saved.setupStartNgrok !== false;
            this.themeMode = saved.themeMode || 'light';
            this.messageCounter = saved.messageCounter || 0;
            this.messages = (saved.messages || []).map((message) => this.decorateMessage(message));
            this.enforceFeatureModelPolicy();
        } catch (error) {
            this.messages = [];
            this.messageCounter = 0;
        }
    }

    persistState() {
        try {
            if (typeof window === 'undefined' || !window.localStorage) {
                return;
            }
            const payload = {
                selectedFeature: this.selectedFeature,
                selectedModel: this.selectedModel,
                customModelName: this.customModelName,
                endpointUrl: this.endpointUrl,
                showEndpointOverride: this.showEndpointOverride,
                userInput: this.userInput,
                selectedPromptId: this.selectedPromptId,
                contextRecordIdOverride: this.contextRecordIdOverride,
                uploadedAttachments: this.uploadedAttachments,
                repoProvider: this.repoProvider,
                repoCloneUrl: this.repoCloneUrl,
                repoBranch: this.repoBranch,
                repoProjectName: this.repoProjectName,
                projectNamespace: this.projectNamespace,
                environmentSetupRunId: this.environmentSetupRunId,
                setupStartNgrok: this.setupStartNgrok,
                themeMode: this.themeMode,
                messageCounter: this.messageCounter,
                messages: this.messages
            };
            window.localStorage.setItem(this.storageKey, JSON.stringify(payload));
        } catch (error) {
            // Ignore persistence failures in the browser runtime.
        }
    }

    normalizeBaseUrl(value) {
        let normalized = value.trim();
        const routeIndex = normalized.toLowerCase().indexOf('/sf-repo-ai/');
        if (routeIndex > -1) {
            normalized = normalized.substring(0, routeIndex);
        }
        return normalized.endsWith('/') ? normalized.slice(0, -1) : normalized;
    }

    normalizeProjectNamespace(value) {
        return (value || '')
            .trim()
            .toLowerCase()
            .replace(/[^a-z0-9._-]+/g, '-')
            .replace(/^-+|-+$/g, '') || 'default';
    }

    normalizeError(error) {
        if (!error) {
            return 'Unknown error';
        }
        if (Array.isArray(error.body)) {
            return error.body.map((entry) => entry.message).join(', ');
        }
        if (error.body && typeof error.body.message === 'string') {
            return error.body.message;
        }
        return error.message || JSON.stringify(error);
    }

    ensureSetupPolling() {
        const status = this.environmentSetupStatus?.status;
        if (status === 'IN_PROGRESS') {
            if (this.setupPollHandle) {
                return;
            }
            this.setupPollHandle = window.setInterval(() => {
                this.refreshRepoSetupState(false);
            }, 4000);
            return;
        }
        this.stopSetupPolling();
    }

    stopSetupPolling() {
        if (this.setupPollHandle) {
            window.clearInterval(this.setupPollHandle);
            this.setupPollHandle = null;
        }
    }

    computeSetupStepClass(status) {
        const normalized = (status || 'PENDING').toLowerCase();
        return 'approval-badge ' + (normalized === 'succeeded' ? 'approval-badge-approved'
            : normalized === 'in_progress' ? 'approval-badge-current'
                : normalized === 'failed' ? 'setup-badge-failed'
                    : normalized === 'waiting_input' ? 'setup-badge-waiting'
                        : 'approval-badge-pending');
    }
}
