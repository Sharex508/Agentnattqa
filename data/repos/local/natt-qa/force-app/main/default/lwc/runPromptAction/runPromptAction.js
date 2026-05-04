import { LightningElement, api, wire, track } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import getPromptsForObject from '@salesforce/apex/PromptCatalogController.getPromptsForObject';
import runPromptWithOptions from '@salesforce/apex/PromptRunnerService.runWithOptions';

export default class RunPromptAction extends LightningElement {
    @api recordId;
    @api objectApiName;

    @track promptOptions = [];
    promptDetailsById = {};
    @track selectedPromptId;
    @track contextRecordIdOverride;
    @track endpointUrlOverride;
    @track modelName = 'gpt-oss:20b';
    @track isRunning = false;
    @track errorMessage;
    @track responseText;
    @track warnings = [];
    @track runId;
    @track stepCount;
    @track latencyMs;

    @wire(getPromptsForObject, { objectApiName: '$objectApiName', contextRecordId: '$recordId' })
    wiredPrompts({ error, data }) {
        if (data) {
            this.promptDetailsById = {};
            this.promptOptions = data.map((p) => ({ label: p.Name, value: p.Id }));
            data.forEach((p) => {
                this.promptDetailsById[p.Id] = p;
            });
            if (!this.selectedPromptId && this.promptOptions.length === 1) {
                this.selectedPromptId = this.promptOptions[0].value;
            }
            // In quick actions, objectApiName may be undefined. If current recordId is itself a Prompt Id,
            // treat this as Prompt context page.
            if (this.recordId && this.promptDetailsById[this.recordId]) {
                this.selectedPromptId = this.recordId;
            }
            this.errorMessage = undefined;
        } else if (error) {
            this.errorMessage = this.normalizeError(error);
        }
    }

    get isPromptContextPage() {
        return this.objectApiName === 'Prompt__c' || Boolean(this.recordId && this.promptDetailsById[this.recordId]);
    }

    get effectiveContextRecordId() {
        return this.isPromptContextPage ? this.contextRecordIdOverride : this.recordId;
    }

    get canRun() {
        return Boolean(this.effectiveContextRecordId && this.selectedPromptId) && !this.isRunning;
    }

    get isRunDisabled() {
        return !this.canRun;
    }

    get hasResponse() {
        return Boolean(this.responseText || this.errorMessage);
    }

    get runUrl() {
        return this.runId ? `/${this.runId}` : null;
    }

    handlePromptChange(event) {
        this.selectedPromptId = event.detail.value;
        if (this.isPromptContextPage && !this.contextRecordIdOverride) {
            this.errorMessage = 'Enter a target record Id (for example an Account Id) to run this prompt.';
        } else {
            this.errorMessage = undefined;
        }
    }

    handleContextRecordChange(event) {
        this.contextRecordIdOverride = event.detail.value ? event.detail.value.trim() : null;
        if (this.contextRecordIdOverride) {
            this.errorMessage = undefined;
        }
    }

    handleEndpointChange(event) {
        this.endpointUrlOverride = event.detail.value ? event.detail.value.trim() : null;
    }

    handleModelChange(event) {
        this.modelName = event.detail.value ? event.detail.value.trim() : null;
    }

    async handleRun() {
        this.isRunning = true;
        this.errorMessage = undefined;
        this.responseText = undefined;
        this.warnings = [];
        this.runId = undefined;
        this.stepCount = undefined;
        this.latencyMs = undefined;

        try {
            const result = await runPromptWithOptions({
                promptId: this.selectedPromptId,
                contextRecordId: this.effectiveContextRecordId,
                endpointUrl: this.endpointUrlOverride,
                modelName: this.modelName
            });
            this.runId = result.runId;
            this.responseText = result.responseText;
            this.warnings = result.warnings || [];
            this.stepCount = result.stepCount;
            this.latencyMs = result.latencyMs;
        } catch (e) {
            this.errorMessage = this.normalizeError(e);
            this.stepCount = undefined;
            this.latencyMs = undefined;
        } finally {
            this.isRunning = false;
        }
    }

    handleClose() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    normalizeError(error) {
        if (!error) return 'Unknown error';
        if (Array.isArray(error.body)) {
            return error.body.map((e) => e.message).join(', ');
        }
        if (error.body && typeof error.body.message === 'string') {
            return error.body.message;
        }
        return error.message || JSON.stringify(error);
    }
}