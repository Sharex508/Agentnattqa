import { LightningElement, track } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getEnvironmentContext from '@salesforce/apex/AgentFeatureController.getEnvironmentContext';
import getUiFeatureCatalog from '@salesforce/apex/AgentFeatureController.getUiFeatureCatalog';
import getUiFeatures from '@salesforce/apex/AgentFeatureController.getUiFeatures';
import getUiFeature from '@salesforce/apex/AgentFeatureController.getUiFeature';
import createUiFeature from '@salesforce/apex/AgentFeatureController.createUiFeature';
import updateUiFeature from '@salesforce/apex/AgentFeatureController.updateUiFeature';
import getUiFeatureRuns from '@salesforce/apex/AgentFeatureController.getUiFeatureRuns';
import getUiFeatureRun from '@salesforce/apex/AgentFeatureController.getUiFeatureRun';
import getUiFeatureRunArtifacts from '@salesforce/apex/AgentFeatureController.getUiFeatureRunArtifacts';
import runUiFeature from '@salesforce/apex/AgentFeatureController.runUiFeature';

const LOGIN_MODE_OPTIONS = [
    { label: 'CLI Access Token', value: 'cli_access_token' },
    { label: 'Manual', value: 'manual' },
    { label: 'SSO', value: 'sso' },
    { label: 'Storage State', value: 'storage_state' }
];

const STEP_ACTION_OPTIONS = [
    { label: 'Open Page', value: 'goto' },
    { label: 'Click', value: 'click' },
    { label: 'Fill', value: 'fill' },
    { label: 'Press Key', value: 'press' },
    { label: 'Select Option', value: 'select' },
    { label: 'Wait', value: 'wait_for' },
    { label: 'Expect Visible', value: 'expect_visible' },
    { label: 'Expect Text', value: 'expect_text' },
    { label: 'Screenshot', value: 'screenshot' }
];

const FALLBACK_STEPS = JSON.stringify(
    [
        { name: 'Open record', action: 'goto', url: '/lightning/page/home' },
        { name: 'Wait for page', action: 'expect_visible', selector: 'body' }
    ],
    null,
    2
);

export default class UiFeatureConsole extends LightningElement {
    pollTimer;

    @track environmentContext;
    @track catalogList = [];
    @track featureList = [];
    @track runList = [];
    @track artifacts;
    @track liveRun;
    @track isLoading = false;
    @track isRunning = false;
    @track selectedCatalogKey = '';
    @track selectedFeatureId = '';

    @track featureName = '';
    @track featureDescription = '';
    @track targetOrgAlias = '';
    @track metadataProjectDir = '';
    @track appName = '';
    @track pageContext = '';
    @track startUrl = '';
    @track loginMode = 'cli_access_token';
    @track tagsText = '';
    @track expectedOutcomesText = '';
    @track stepsJsonText = FALLBACK_STEPS;
    @track notes = '';
    @track stepDrafts = [];
    @track removedStepRows = [];

    @track runBaseUrl = '';
    @track runHeadless = true;
    @track runRecordVideo = true;
    @track runRecordTrace = true;
    @track runTimeoutMs = 15000;
    @track showAdvanced = false;
    baselineStepsJson = '[]';

    connectedCallback() {
        this.initialize();
    }

    disconnectedCallback() {
        this.stopPolling();
    }

    async initialize() {
        try {
            this.environmentContext = await getEnvironmentContext();
            await this.refreshAll();
        } catch (error) {
            this.handleError('Environment load failed', error);
        }
    }

    async refreshAll() {
        await Promise.all([this.loadCatalog(), this.handleRefreshFeatures()]);
        if (!this.selectedCatalogKey && this.catalogList.length) {
            this.selectedCatalogKey = this.catalogList[0].feature_key;
            this.applySelectedCatalogDefaults();
        }
    }

    get loginModeOptions() {
        return LOGIN_MODE_OPTIONS;
    }

    get stepActionOptions() {
        return STEP_ACTION_OPTIONS;
    }

    get catalogOptions() {
        return this.catalogList.map((item) => ({
            label: item.name,
            value: item.feature_key
        }));
    }

    get selectedCatalog() {
        return this.catalogList.find((item) => item.feature_key === this.selectedCatalogKey) || null;
    }

    get filteredFeatureList() {
        if (!this.selectedCatalogKey) {
            return this.featureList;
        }
        return this.featureList.filter((item) => item.feature_key === this.selectedCatalogKey);
    }

    get selectedOrOnlyFeatureId() {
        if (this.selectedFeatureId) {
            return this.selectedFeatureId;
        }
        if (this.filteredFeatureList.length === 1) {
            return this.filteredFeatureList[0].feature_id;
        }
        return null;
    }

    resolveRunnableFeatureId(preferredId) {
        if (preferredId) {
            return preferredId;
        }
        if (this.selectedFeatureId) {
            return this.selectedFeatureId;
        }
        if (this.filteredFeatureList.length === 1) {
            return this.filteredFeatureList[0].feature_id;
        }
        if (this.selectedCatalog?.latest_feature_id) {
            return this.selectedCatalog.latest_feature_id;
        }
        const byName = this.featureList.find((item) => {
            const sameFamily = !this.selectedCatalogKey || item.feature_key === this.selectedCatalogKey;
            const sameName = (item.name || '').trim() === (this.featureName || '').trim();
            return sameFamily && sameName;
        });
        return byName?.feature_id || null;
    }

    get hasFeatures() {
        return this.filteredFeatureList.length > 0;
    }

    get hasRuns() {
        return this.runList.length > 0;
    }

    get hasSelectedFeature() {
        return Boolean(this.selectedFeatureId);
    }

    get selectedFeatureName() {
        const selected = this.featureList.find((item) => item.feature_id === this.selectedFeatureId);
        return selected?.name || this.featureName || '';
    }

    get screenshotArtifacts() {
        return this.artifacts?.screenshots || [];
    }

    get hasScreenshots() {
        return this.screenshotArtifacts.length > 0;
    }

    get environmentOrgLabel() {
        return this.environmentContext?.orgName || 'Current org';
    }

    get environmentDomainLabel() {
        return this.environmentContext?.orgDomainUrl || 'Unknown domain';
    }

    get saveButtonLabel() {
        return this.selectedFeatureId ? 'Save New Version' : 'Save Feature';
    }

    get secondaryButtonLabel() {
        return this.selectedFeatureId ? 'Back to New Feature' : 'Reset Form';
    }

    get endpointBase() {
        const candidate = (this.environmentContext?.endpointBase || '').trim();
        return candidate.startsWith('http') ? candidate.replace(/\/$/, '') : '';
    }

    get hasLiveProgress() {
        return Boolean(this.liveRun);
    }

    get liveRunStatus() {
        return this.liveRun?.status || 'Idle';
    }

    get liveCurrentStep() {
        return this.liveRun?.result?.current_step || this.liveRun?.step_results?.[this.liveRun.step_results.length - 1]?.step_name || 'Waiting';
    }

    get liveStepResults() {
        return this.liveRun?.step_results || [];
    }

    get liveRecordRefs() {
        return this.liveRun?.result?.record_refs || [];
    }

    get hasLiveRecordRefs() {
        return this.liveRecordRefs.length > 0;
    }

    get artifactHelpText() {
        return 'Artifacts are backend evidence files served through the current endpoint so Salesforce can open screenshots, trace, and video from the same run.';
    }

    get executedStepRows() {
        return this.liveStepResults.map((step) => {
            const detail = step?.result?.url || step?.selector || step?.expected_text || '';
            return {
                key: `${step.step_index}-${step.step_name}`,
                name: step.step_name,
                status: step.status,
                detail
            };
        });
    }

    get noFeaturesMessage() {
        if (this.selectedCatalog?.name) {
            return `No saved ${this.selectedCatalog.name} features yet.`;
        }
        return 'No saved UI features yet.';
    }

    get selectedCatalogSavedCountLabel() {
        const count = Number(this.selectedCatalog?.saved_feature_count || 0);
        return `${count} saved feature${count === 1 ? '' : 's'}`;
    }

    get advancedButtonLabel() {
        return this.showAdvanced ? 'Hide Advanced' : 'Show Advanced';
    }

    get hasRemovedSteps() {
        return this.removedStepRows.length > 0;
    }

    get editableSteps() {
        return this.stepDrafts.map((step, index) => ({
            ...step,
            uiKey: step.uiKey || `step-${index}`,
            uiIndex: index + 1,
            zeroIndex: index,
            changeLabel: this.computeStepChangeLabel(index, step)
        }));
    }

    handleInputChange(event) {
        const { name, value, checked, type } = event.target;
        this[name] = type === 'toggle' ? checked : value;
        if (name === 'stepsJsonText') {
            try {
                const parsed = JSON.parse(value || '[]');
                if (Array.isArray(parsed)) {
                    this.setStepDrafts(parsed, false);
                }
            } catch (error) {
                // Keep raw text while user edits invalid JSON in advanced mode.
            }
        }
    }

    handleCatalogChange(event) {
        this.selectedCatalogKey = event.detail.value;
        this.selectedFeatureId = '';
        this.runList = [];
        this.artifacts = null;
        this.liveRun = null;
        if (this.filteredFeatureList.length === 1) {
            const onlyFeatureId = this.filteredFeatureList[0].feature_id;
            this.selectedFeatureId = onlyFeatureId;
            this.loadFeature(onlyFeatureId);
            return;
        }
        this.applySelectedCatalogDefaults();
    }

    async loadCatalog() {
        const raw = await getUiFeatureCatalog();
        const payload = JSON.parse(raw);
        this.catalogList = payload.items || [];
    }

    applySelectedCatalogDefaults() {
        const template = this.selectedCatalog;
        if (!template) {
            this.setStepDrafts(JSON.parse(FALLBACK_STEPS), false);
            return;
        }
        if (!this.featureName) {
            this.featureName = template.name;
        }
        if (!this.featureDescription) {
            this.featureDescription = template.description || '';
        }
        if (!this.tagsText) {
            this.tagsText = (template.default_tags || []).join(', ');
        }
        if (!this.stepDrafts.length) {
            this.setStepDrafts(template.default_steps || [], false);
        }
    }

    resetEditor() {
        this.stopPolling();
        this.selectedFeatureId = '';
        this.featureName = '';
        this.featureDescription = '';
        this.targetOrgAlias = '';
        this.metadataProjectDir = '';
        this.appName = '';
        this.pageContext = '';
        this.startUrl = '';
        this.loginMode = 'cli_access_token';
        this.tagsText = '';
        this.expectedOutcomesText = '';
        this.stepsJsonText = FALLBACK_STEPS;
        this.baselineStepsJson = '[]';
        this.notes = '';
        this.stepDrafts = [];
        this.removedStepRows = [];
        this.runBaseUrl = '';
        this.runHeadless = true;
        this.runRecordVideo = true;
        this.runRecordTrace = true;
        this.runTimeoutMs = 15000;
        this.runList = [];
        this.artifacts = null;
        this.liveRun = null;
        this.applySelectedCatalogDefaults();
    }

    handleResetEditor() {
        this.resetEditor();
    }

    handleToggleAdvanced() {
        this.showAdvanced = !this.showAdvanced;
    }

    setStepDrafts(steps, markAsBaseline) {
        const normalized = (Array.isArray(steps) ? steps : []).map((step, index) => this.normalizeStep(step, index));
        this.stepDrafts = normalized;
        this.stepsJsonText = JSON.stringify(this.serializeSteps(normalized), null, 2);
        if (markAsBaseline) {
            this.baselineStepsJson = JSON.stringify(this.serializeSteps(normalized));
        }
        this.refreshRemovedSteps();
    }

    normalizeStep(step, index) {
        return {
            uiKey: step?.uiKey || `step-${Date.now()}-${index}-${Math.random().toString(36).slice(2, 7)}`,
            name: step?.name || `Step ${index + 1}`,
            action: step?.action || 'goto',
            url: step?.url || '',
            selector: step?.selector || '',
            value: step?.value == null ? '' : String(step.value),
            text: step?.text || '',
            timeout_ms: step?.timeout_ms == null || step?.timeout_ms === '' ? '' : String(step.timeout_ms),
            screenshot_after: Boolean(step?.screenshot_after),
            notes: step?.notes || ''
        };
    }

    serializeSteps(steps = this.stepDrafts) {
        return (steps || []).map((step) => {
            const out = {
                name: (step.name || '').trim(),
                action: (step.action || '').trim()
            };
            if (step.selector) {
                out.selector = step.selector.trim();
            }
            if (step.url) {
                out.url = step.url.trim();
            }
            if (step.value !== '') {
                out.value = step.value;
            }
            if (step.text) {
                out.text = step.text.trim();
            }
            if (step.timeout_ms !== '') {
                out.timeout_ms = Number(step.timeout_ms);
            }
            if (step.screenshot_after) {
                out.screenshot_after = true;
            }
            if (step.notes) {
                out.notes = step.notes.trim();
            }
            return out;
        });
    }

    refreshRemovedSteps() {
        let baseline = [];
        try {
            baseline = JSON.parse(this.baselineStepsJson || '[]');
        } catch (error) {
            baseline = [];
        }
        const current = this.serializeSteps(this.stepDrafts);
        const removed = [];
        baseline.forEach((step, index) => {
            if (!current[index]) {
                removed.push({
                    key: `removed-${index}`,
                    name: step.name || `Step ${index + 1}`
                });
            }
        });
        this.removedStepRows = removed;
    }

    computeStepChangeLabel(index, step) {
        let baseline = [];
        try {
            baseline = JSON.parse(this.baselineStepsJson || '[]');
        } catch (error) {
            baseline = [];
        }
        const currentStep = this.serializeSteps([step])[0];
        const original = baseline[index];
        if (!original) {
            return 'Added';
        }
        if (JSON.stringify(original) !== JSON.stringify(currentStep)) {
            return 'Changed';
        }
        return 'Saved';
    }

    async handleRefreshFeatures() {
        if (!this.endpointBase) {
            this.showToast('Endpoint unavailable', 'The backend endpoint must resolve to a direct URL before UI automation artifacts can be listed.', 'error');
            return;
        }
        this.isLoading = true;
        try {
            const raw = await getUiFeatures();
            const payload = JSON.parse(raw);
            this.featureList = payload.items || [];
            if (this.selectedFeatureId) {
                const match = this.featureList.find((item) => item.feature_id === this.selectedFeatureId);
                if (!match) {
                    this.selectedFeatureId = '';
                    this.runList = [];
                    this.artifacts = null;
                    this.liveRun = null;
                }
            }
            if (!this.selectedFeatureId && this.filteredFeatureList.length === 1) {
                const onlyFeatureId = this.filteredFeatureList[0].feature_id;
                this.selectedFeatureId = onlyFeatureId;
                await this.loadFeature(onlyFeatureId);
            }
        } catch (error) {
            this.handleError('Feature refresh failed', error);
        } finally {
            this.isLoading = false;
        }
    }

    async handleSelectFeature(event) {
        const featureId = event.currentTarget.dataset.id;
        if (!featureId) {
            return;
        }
        this.selectedFeatureId = featureId;
        await this.loadFeature(featureId);
    }

    async loadFeature(featureId) {
        this.isLoading = true;
        try {
            const raw = await getUiFeature({ featureId });
            const feature = JSON.parse(raw);
            this.selectedCatalogKey = feature.feature_key || this.selectedCatalogKey;
            this.featureName = feature.name || '';
            this.featureDescription = feature.description || '';
            this.targetOrgAlias = feature.target_org_alias || '';
            this.metadataProjectDir = feature.metadata_project_dir || '';
            this.appName = feature.app_name || '';
            this.pageContext = feature.page_context || '';
            this.startUrl = feature.start_url || '';
            this.loginMode = feature.login_mode || 'cli_access_token';
            this.tagsText = (feature.tags || []).join(', ');
            this.expectedOutcomesText = (feature.expected_outcomes || []).join('\n');
            this.setStepDrafts(feature.steps || [], true);
            this.notes = feature.notes || '';
            this.runBaseUrl = '';
            await this.loadRuns(featureId);
        } catch (error) {
            this.handleError('Feature load failed', error);
        } finally {
            this.isLoading = false;
        }
    }

    async loadRuns(featureId) {
        const raw = await getUiFeatureRuns({ featureId });
        const payload = JSON.parse(raw);
        this.runList = payload.runs || [];
        if (this.runList.length > 0) {
            this.liveRun = this.runList[0];
            await this.loadArtifacts(featureId, this.runList[0].run_id);
        } else {
            this.liveRun = null;
            this.artifacts = null;
        }
    }

    async loadArtifacts(featureId, runId) {
        const raw = await getUiFeatureRunArtifacts({ featureId, runId });
        const payload = JSON.parse(raw);
        this.artifacts = this.decorateArtifactUrls(payload);
    }

    decorateArtifactUrls(payload) {
        const withBase = (path) => {
            if (!path) {
                return null;
            }
            return `${this.endpointBase.replace(/\/$/, '')}${path}`;
        };
        const screenshots = (payload.screenshots || []).map((item) => ({
            ...item,
            resolvedUrl: withBase(item.url_path)
        }));
        return {
            ...payload,
            videoUrl: withBase(payload.video_url_path),
            traceUrl: withBase(payload.trace_url_path),
            summaryUrl: withBase(payload.summary_url_path),
            screenshots
        };
    }

    async handleSaveFeature() {
        this.isLoading = true;
        try {
            const payload = this.buildFeaturePayload();
            let raw;
            if (this.selectedFeatureId) {
                raw = await updateUiFeature({
                    featureId: this.selectedFeatureId,
                    requestJson: JSON.stringify(payload)
                });
            } else {
                raw = await createUiFeature({ requestJson: JSON.stringify(payload) });
            }
            const feature = JSON.parse(raw);
            this.selectedFeatureId = feature.feature_id;
            await this.loadCatalog();
            await this.handleRefreshFeatures();
            await this.loadFeature(feature.feature_id);
            this.showToast('Saved', 'UI feature saved successfully. Technical component analysis was refreshed.', 'success');
            return feature.feature_id;
        } catch (error) {
            this.handleError('Feature save failed', error);
            return null;
        } finally {
            this.isLoading = false;
        }
    }

    handleAddStep() {
        const next = [...this.stepDrafts, this.normalizeStep({ action: 'click' }, this.stepDrafts.length)];
        this.setStepDrafts(next, false);
    }

    handleStepFieldChange(event) {
        const index = Number(event.target.dataset.index);
        const field = event.target.dataset.field;
        const type = event.target.type;
        const value = type === 'toggle' ? event.target.checked : event.target.value;
        const next = this.stepDrafts.map((step, currentIndex) => (
            currentIndex === index ? { ...step, [field]: value } : step
        ));
        this.setStepDrafts(next, false);
    }

    handleRemoveStep(event) {
        const index = Number(event.currentTarget.dataset.index);
        const next = this.stepDrafts.filter((_, currentIndex) => currentIndex !== index);
        this.setStepDrafts(next, false);
    }

    handleMoveStepUp(event) {
        const index = Number(event.currentTarget.dataset.index);
        if (index <= 0) {
            return;
        }
        const next = [...this.stepDrafts];
        [next[index - 1], next[index]] = [next[index], next[index - 1]];
        this.setStepDrafts(next, false);
    }

    handleMoveStepDown(event) {
        const index = Number(event.currentTarget.dataset.index);
        if (index >= this.stepDrafts.length - 1) {
            return;
        }
        const next = [...this.stepDrafts];
        [next[index + 1], next[index]] = [next[index], next[index + 1]];
        this.setStepDrafts(next, false);
    }

    async handleRunFeature() {
        if (!this.endpointBase) {
            this.showToast('Endpoint unavailable', 'The backend endpoint must resolve to a direct URL before UI automation runs can be launched.', 'error');
            return;
        }
        this.isRunning = true;
        try {
            let featureId = this.resolveRunnableFeatureId(null);
            if (!featureId) {
                const savedFeatureId = await this.handleSaveFeature();
                if (!savedFeatureId) {
                    return;
                }
                featureId = this.resolveRunnableFeatureId(savedFeatureId);
            }
            if (!featureId) {
                throw new Error('Could not resolve a saved feature to run. Refresh the feature list once and try again.');
            }
            this.selectedFeatureId = featureId;
            const runPayload = {
                target_org_alias: this.targetOrgAlias || null,
                base_url: this.runBaseUrl || null,
                headless: this.runHeadless,
                record_video: this.runRecordVideo,
                record_trace: this.runRecordTrace,
                timeout_ms: Number(this.runTimeoutMs) || 15000,
                wait_for_completion: false
            };
            const raw = await runUiFeature({
                featureId,
                requestJson: JSON.stringify(runPayload)
            });
            const run = JSON.parse(raw);
            this.liveRun = run;
            await this.loadRuns(featureId);
            this.startPolling(featureId, run.run_id);
            this.showToast('Run Started', 'UI feature execution is in progress. Progress will refresh automatically.', 'success');
        } catch (error) {
            this.handleError('Feature run failed', error);
            this.isRunning = false;
        }
    }

    startPolling(featureId, runId) {
        this.stopPolling();
        this.pollTimer = window.setInterval(async () => {
            try {
                const raw = await getUiFeatureRun({
                    featureId,
                    runId
                });
                const run = JSON.parse(raw);
                this.liveRun = run;
                if (run.status !== 'RUNNING') {
                    this.stopPolling();
                    this.isRunning = false;
                    await this.loadRuns(featureId);
                    await this.loadArtifacts(featureId, runId);
                    this.showToast(
                        'Run Completed',
                        `UI feature run finished with status ${run.status}.`,
                        run.status === 'PASSED' ? 'success' : 'warning'
                    );
                }
            } catch (error) {
                this.stopPolling();
                this.isRunning = false;
                this.handleError('Run polling failed', error);
            }
        }, 2000);
    }

    stopPolling() {
        if (this.pollTimer) {
            window.clearInterval(this.pollTimer);
            this.pollTimer = null;
        }
    }

    buildFeaturePayload() {
        const steps = this.serializeSteps(this.stepDrafts);
        if (!Array.isArray(steps) || !steps.length) {
            throw new Error('Provide at least one UI step.');
        }
        if (!this.featureName) {
            throw new Error('Feature name is required.');
        }
        return {
            feature_key: this.selectedCatalogKey || null,
            name: this.featureName,
            description: this.featureDescription || null,
            target_org_alias: this.targetOrgAlias || null,
            metadata_project_dir: this.metadataProjectDir || null,
            app_name: this.appName || null,
            page_context: this.pageContext || null,
            start_url: this.startUrl || null,
            login_mode: this.loginMode || 'cli_access_token',
            steps,
            expected_outcomes: this.expectedOutcomesText
                ? this.expectedOutcomesText.split('\n').map((item) => item.trim()).filter(Boolean)
                : [],
            tags: this.tagsText
                ? this.tagsText.split(',').map((item) => item.trim()).filter(Boolean)
                : [],
            notes: this.notes || null,
            infer_related_components: true
        };
    }

    handleError(title, error) {
        let message = 'Unknown error';
        if (error?.body?.message) {
            message = error.body.message;
        } else if (error?.message) {
            message = error.message;
        } else if (typeof error === 'string') {
            message = error;
        }
        this.showToast(title, message, 'error');
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
