import { LightningElement, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

import getApexClasses from '@salesforce/apex/AITestGeneratorController.getApexClasses';
import getClassCoverage from '@salesforce/apex/AITestGeneratorController.getClassCoverage';
import generateOrUpdateTestClasses from '@salesforce/apex/AITestGeneratorController.generateOrUpdateTestClasses';
import startAsyncGeneration from '@salesforce/apex/AITestGeneratorController.startAsyncGeneration';
import checkAsyncGeneration from '@salesforce/apex/AITestGeneratorController.checkAsyncGeneration';
import runSelectedTests from '@salesforce/apex/AITestGeneratorController.runSelectedTests';
import checkCompilation from '@salesforce/apex/AITestGeneratorController.checkCompilation';
import getTestRunStatus from '@salesforce/apex/AITestGeneratorController.getTestRunStatus';
import getCoveringTestClassess from '@salesforce/apex/AITestGeneratorController.getCoveringTestClassess';

import aiGenerateTestClass from '@salesforce/apex/AITestGeneratorController.aiGenerateTestClass';
import saveGeneratedTestClass from '@salesforce/apex/AITestGeneratorController.saveGeneratedTestClass';

import getAiSetup from '@salesforce/apex/AITestGeneratorController.getAiSetup';
import getAiSettingsForEdit from '@salesforce/apex/AITestGeneratorController.getAiSettingsForEdit';
import checkAiConnection from '@salesforce/apex/AITestGeneratorController.checkAiConnection';

import ensureConnected from '@salesforce/apex/MTCConnectionService.ensureConnected';

import { refreshApex } from '@salesforce/apex';

export default class ApexTestClassManager extends LightningElement {
    // Tooling API connection (Named Credential): checked when the home page loads
    connectionReady = true;     // banner shown only after the check
    connectionAuthUrl = '';
    connectionMessage = '';

    classes = [];
    searchKey = '';
    filterValue = 'ALL';
    isLoading = false;
    selectedIds = new Set();
    wiredClassesResult;
    runningIds = new Map();

    // Preview
    isPreviewOpen = false;
    previewClassName = '';
    previewCoveredBy = '';

    // AI 
    isAiSetupOpen = false;
    aiSetupReason = '';
    pendingAiItems = [];
    aiSetupRemoteSite = false;
    aiSetupProvider = 'Gemini';
    aiSetupMode = 'setup';
    aiSetupModel = '';
    aiSetupHasKey = false;
    aiSetupKeyHint = '';

    // AI Generator
    isAIConfimation = false;

    filterOptions = [
        { label: 'All Classes', value: 'ALL' },
        { label: 'Apex Classes Only', value: 'CLASS' },
        { label: 'Apex Triggers Only', value: 'TRIGGER' },
        { label: 'Missing Test Class', value: 'MISSING' },
        { label: 'Coverage Below 75%', value: 'LOW' },
        { label: 'Failed Tests', value: 'FAILED' },
        { label: 'Tests Passed', value: 'PASSED' }
    ];

    // Gear button:
    async handleAiSettings() {
        let setup;

        try {
            // Admin: with settings for editing
            setup = await getAiSettingsForEdit();
        } catch (adminError) {
            try {
                // Not an admin: Provider + Model only
                setup = await getAiSetup();
            } catch (error) {
                this.showToast('AI settings', this.getErrorMessage(error), 'error');
                return;
            }
        }

        this.aiSetupMode = 'settings';
        this.aiSetupProvider = setup?.provider || 'Gemini';
        this.aiSetupModel = setup?.model || '';
        this.aiSetupHasKey = setup?.hasKey === true;
        this.aiSetupKeyHint = setup?.keyHint || '';
        this.aiSetupReason = '';
        this.aiSetupRemoteSite = false;
        this.pendingAiItems = [];
        this.isAiSetupOpen = true;
    }

    // Set when the user leaves the page: every polling loop stops (no more Apex calls in the background)
    isDisconnected = false;

    connectedCallback() {
        this.isDisconnected = false;
        this.checkConnection();
    }

    disconnectedCallback() {
        this.isDisconnected = true;
    }

    /*
     * Zero setup: Apex fixes the Named Credential URL / header and principal.
     * The banner (error text) shows only if something is wrong; there is no Authorize button in session mode.
     */
    async checkConnection() {
        try {
            const state = await ensureConnected();
            this.connectionReady = state?.ready === true;
            this.connectionAuthUrl = state?.authUrl || '';
            this.connectionMessage = this.connectionReady
                ? ''
                : 'Salesforce Tooling API connection could not be prepared. Ask your admin to open this page once.';
        } catch (error) {
            this.connectionReady = false;
            this.connectionAuthUrl = '';
            this.connectionMessage = this.getErrorMessage(error);
        }
    }

    get showConnectionBanner() {
        return !this.connectionReady;
    }

    get hasConnectionAuthUrl() {
        return Boolean(this.connectionAuthUrl);
    }

    handleAuthorize() {
        if (this.connectionAuthUrl) {
            // After OAuth login + "Allow" the user returns to returnUrl (this page)
            window.location.assign(this.connectionAuthUrl);
        }
    }

    @wire(getApexClasses)
    wiredClasses(result) {
        this.wiredClassesResult = result;

        const { data, error } = result;

        if (data) {
            this.classes = data.map((item, index) => ({
                id: item.id || item.Id || item.name || item.Name || String(index),
                name: item.name || item.Name,
                apiVersion: item.apiVersion || item.ApiVersion || '—',
                body: item.body || item.Body || '',
                hasTestClass: Boolean(item.hasTestClass ?? item.HasTestClass ?? false),
                coverage: Number(item.coverage ?? item.Coverage ?? 0),
                executionStatus: item.executionStatus || item.ExecutionStatus || 'Not Run',
                errorMessage: item.errorMessage || item.ErrorMessage || '',
                sourceType: item.sourceType || 'Class',
                isTrigger: item.sourceType === 'Trigger',
                triggerLabel: item.objectName ? `Trigger · ${item.objectName}` : 'Trigger',
                selected: this.selectedIds.has(item.id || item.Id || item.name || item.Name || String(index))
            }));

            // this.loadCoverage();
            this.loadCoverage(this.runningIds.size > 0);
        } else if (error) {
            this.showToast('Error loading Apex classes', this.getErrorMessage(error), 'error');
        }
    }

    stopRunningByNames(names) {
        const nameSet = new Set(names);
        this.setRunning(this.classes.filter(item => nameSet.has(item.name)), false);
    }

    async loadCoverage(silent = false, onlyNames = null) {
        if (!this.classes.length) {
            return;
        }

        if (!silent) {
        this.isLoading = true;
        }
        try {
            const selected = this.getSelectedClasses();
            let className = this.classes.map(item => item.name);
            if(selected.length) className = selected.map(item => item.name);
            if(onlyNames && onlyNames.length) className = onlyNames;

            // 1. Covered-by (separate, works even if coverage fails)
            let coveringMap = {};
            try {
                coveringMap = (await getCoveringTestClassess({ classNames: className })) || {};
            } catch (e) {
                console.error('getCoveringTests error-->', e);
            }
            console.log('coveringMap-->', coveringMap);

            // 2. Coverage %
            let coverageMap = {};
            try {
                coverageMap = (await getClassCoverage({ classNames: className })) || {};
            } catch (e) {
                this.showToast('Coverage unavailable', this.getErrorMessage(e), 'warning');
            }

            console.log('coverageMap-->', coverageMap);

            this.classes = this.classes.map(item => {
                const coverageInfo = coverageMap[item.name];
                const coveredBy = coveringMap[item.name];
                if (coverageInfo === undefined || coverageInfo === null) {
                    return this.decorateRow({
                        ...item,
                        coveredBy: coveredBy ?? item.coveredBy
                    });
                }

                const rawCoverage = typeof coverageInfo === 'number' ? coverageInfo : coverageInfo.coverage ?? coverageInfo.Coverage;

                const coverage = rawCoverage == null ? item.coverage : Number(rawCoverage);

                // Last run Pass / Fail: still shown in the Execution column after a refresh.
                // Keep the current status while Generate / Compile / AI is running or shows its own error.
                let executionStatus = item.executionStatus;
                let errorMessage = coverageInfo.errorMessage || item.errorMessage;
                const lastRun = coverageInfo.lastRunStatus;
                const replaceable = ['Not Run', 'Passed', 'Failed', 'Success'].includes(item.executionStatus);

                if (lastRun && replaceable && !this.runningIds.has(item.id)) {
                    executionStatus = lastRun;
                    errorMessage = lastRun === 'Failed'
                        ? (coverageInfo.lastRunMessage || 'Test failed')
                        : (coverageInfo.errorMessage || '');
                }

                return this.decorateRow({
                    ...item,
                    coverage,
                    executionStatus,
                    coveredBy: coveredBy ?? item.coveredBy,
                    hasTestClass: coverageInfo.hasTestClass ?? coverageInfo.HasTestClass ?? item.hasTestClass,
                    errorMessage
                });
            });

        } catch (error) {
            this.showToast('Coverage unavailable', this.getErrorMessage(error), 'warning');
        }finally {
            if (!silent) {
            this.isLoading = false;
        }
    }
    }

    decorateRow(item) {
        const hasTestClass = Boolean(item.hasTestClass);
        const coverage = Math.max(
            0,
            Math.min(100, Number(item.coverage) || 0)
        );

        let statusClass = 'status-neutral';

        const status = String(item.executionStatus || '').toLowerCase();

        if (status === 'success' || status === 'passed' || status === 'generated') {
            statusClass = 'status-success';
        } else if (status === 'failed' || status === 'error' || status.includes('not created') || Boolean(item.errorMessage)) {
            statusClass = 'status-error';
        } else if (status === 'running' || status === 'queued') {
            statusClass = 'status-running';
        }
        const errorLines = String(item.errorMessage || '')
            .replace(/^ERROR:\s*/, '')
            .split('\n')
            .map(line => line.trim())
            .filter(Boolean);

        const errorPreview = errorLines
            .slice(0, 2)
            .map((text, index) => ({ key: `${item.id}-${index}`, text }));
        return {
            ...item,
            coverageClass:
                coverage >= 75 ? 'progress-fill progress-good' :
                coverage >= 50 ? 'progress-fill progress-medium' :
                'progress-fill progress-low',

            coverageStyle: `width: ${coverage}%`,
            hasTestClass,
            coverage,
            previewTitle: coverage === 0 ? 'No coverage yet. Run the test class first.' : 'Preview',
            disablePreview: coverage === 0,
            testClassLabel: hasTestClass ? 'Exists' : 'Missing',
            actionLabel: hasTestClass ? 'ReGenerate' : 'Generate',
            statusClass,
            errorPreview,
            hasError: errorLines.length > 0,
            hasPopup: errorLines.length > 0,
            moreErrorCount: Math.max(0, errorLines.length - 2),
            // Below 95% OR tests failing: show the button to improve with AI
            showAiButton: coverage < ApexTestClassManager.AI_TARGET || status === 'failed',
            errorFull: errorLines.map((text, i) => ({ key: `${item.id}-full-${i}`, text })),
        };
    }

    sleep(ms) {
        return new Promise(resolve => setTimeout(resolve, ms));
    }
    async waitForCompile(outcome) {
        if (!outcome.pending || !outcome.asyncId) {
            return outcome;
        }

        for (let attempt = 0; attempt < 20 && !this.isDisconnected; attempt++) {
            await this.sleep(2000);
            if (this.isDisconnected) {
                break;
            }

            const status = await checkCompilation({ asyncId: outcome.asyncId });

            if (status.done) {
                return {
                    ...outcome,
                    pending: false,
                    success: status.success,
                    executionStatus: status.success ? 'Generated' : 'Error',
                    errorMessage: status.success ? '' : status.message,
                    message: status.message
                };
            }
        }

        return {
            ...outcome,
            pending: false,
            success: false,
            executionStatus: 'Error',
            errorMessage: 'Compilation timed out.'
        };
    }
    async waitForTests(runOutcomes, stopRows = true) {
        // queue item Id -> source class name
        const idToClass = new Map();

        runOutcomes.forEach(item => {
            if (item.success && item.testRunId) {
                idToClass.set(item.testRunId, item.className);
            }
        });

        if (!idToClass.size) {
            return;
        }

        // Show 'Running' on rows being polled
        this.applyOutcomes(
            [...idToClass.values()].map(className => ({
                className,
                success: true,
                executionStatus: 'Running',
                errorMessage: '',
                message: ''
            }))
        );

        const pending = new Set(idToClass.keys());

        for (let attempt = 0; attempt < 60 && pending.size && !this.isDisconnected; attempt++) {
            await this.sleep(3000);
            if (this.isDisconnected) {
                break;
            }

            const statuses = await getTestRunStatus({
                queueItemIds: [...pending]
            });

            const updates = [];

            statuses.forEach(status => {
                if (!status.done) {
                    return;
                }

                pending.delete(status.id);

                const ok = status.status === 'Completed' && !status.failed;

                updates.push({
                    className: idToClass.get(status.id),
                    success: ok,
                    executionStatus: ok ? 'Passed' : 'Failed',
                    errorMessage: ok ? '' : (status.failureMessage || status.extendedStatus || 'Test failed'),
                    message: ''
                });
            });

            if (updates.length) {
                this.applyOutcomes(updates);
                if (stopRows) this.stopRunningByNames(updates.map(item => item.className));
            }
        }
    }

    get filteredClasses() {
        const search = this.searchKey.trim().toLowerCase();

        return this.classes
            .map(item => {
                const row = this.decorateRow({
                    ...item,
                    selected: this.selectedIds.has(item.id)
                });
                const isRowBusy = this.runningIds.has(item.id);

                return {
                    ...row,
                    isRowBusy,
                    rowBusyText: this.runningIds.get(item.id) || '',
                    previewDisabled:  this.isLoading || row.disablePreview || isRowBusy,
                    runDisabled: this.isLoading || isRowBusy,
                    aiDisabled: this.isLoading || isRowBusy
                };
            })
            .filter(item => {
                if (
                    search &&
                    !item.name?.toLowerCase().includes(search)
                ) {
                    return false;
                }

                switch (this.filterValue) {
                    case 'CLASS':
                        return !item.isTrigger;
                    case 'TRIGGER':
                        return item.isTrigger;
                    case 'MISSING':
                        return !item.hasTestClass;
                    case 'LOW':
                        return item.coverage < 75;
                    case 'FAILED':
                        return ['Failed', 'Error'].includes(
                            item.executionStatus
                        );
                    case 'PASSED':
                        return item.executionStatus === 'Passed';
                    default:
                        return true;
                }
            }).sort((a, b) => {
                const nameA = (a.name || '').toLowerCase();
                const nameB = (b.name || '').toLowerCase();
                // Search match priority
                if (search) {
                    const rank = name => name === search ? 0 : name.startsWith(search) ? 1 : 2;

                    const difference = rank(nameA) - rank(nameB);
                    if (difference !== 0) {
                        return difference;
                    }
                }
                // Otherwise sort by coverage descending
                return Number(b.coverage || 0) - Number(a.coverage || 0);
            });
    }

    get totalClasses() {
        return this.classes.length;
    }

    get testClassesFound() {
        return this.classes.filter(item => item.hasTestClass).length;
    }

    get averageCoverage() {
        if (!this.classes.length) {
            return 0;
        }

        const total = this.classes.reduce(
            (sum, item) => sum + (Number(item.coverage) || 0),
            0
        );

        return Math.round(total / this.classes.length);
    }

    get selectedCount() {
        return this.selectedIds.size;
    }

    get disableActions() {
        if (this.isLoading || this.selectedIds.size === 0) {
            return true;
        }
        // Disable the button if all selected rows are already running
        return this.getSelectedClasses().every(item => this.runningIds.has(item.id));
        // return this.isLoading || this.selectedIds.size === 0;
    }
    setRunning(items, running, label = 'Running...') {
        const next = new Map(this.runningIds);
        items.forEach(item => {
            if (running) {
                next.set(item.id, label);
            } else {
                next.delete(item.id);
            }
        });
        this.runningIds = next;
    }

    get isEmpty() {
        return !this.filteredClasses.length && !this.isLoading;
    }

    get allVisibleSelected() {
        const visible = this.filteredClasses;

        return visible.length > 0 &&
            visible.every(item => this.selectedIds.has(item.id));
    }

    handleSearch(event) {
        this.searchKey = event.target.value || '';
    }

    handleFilter(event) {
        this.filterValue = event.detail.value;
    }

    handleRowSelection(event) {
        const id = event.target.dataset.id;

        if (event.target.checked) {
            this.selectedIds.add(id);
        } else {
            this.selectedIds.delete(id);
        }

        this.selectedIds = new Set(this.selectedIds);
        this.classes = [...this.classes];
    }

    handleSelectAll() {
        this.filteredClasses.forEach(item => {
            this.selectedIds.add(item.id);
        });

        this.selectedIds = new Set(this.selectedIds);
        this.classes = [...this.classes];
    }

    handleDeselectAll() {
        this.selectedIds.clear();
        this.selectedIds = new Set();
        this.classes = [...this.classes];
    }

    handleVisibleSelection(event) {
        const checked = event.target.checked;

        this.filteredClasses.forEach(item => {
            if (checked) {
                this.selectedIds.add(item.id);
            } else {
                this.selectedIds.delete(item.id);
            }
        });

        this.selectedIds = new Set(this.selectedIds);
        this.classes = [...this.classes];
    }

    // Run one class from its row-level button
    async handleRunOne(event) {
        const id = event.currentTarget.dataset.id;

        const item = this.classes.find(row => row.id === id);

        if (item) {
            await this.runClasses([item]);
        }
    }

    // Run selected classes
    async handleRun() {
        const selected = this.getSelectedClasses();

        if (!selected.length) {
            return;
        }

        await this.runClasses(selected);
    }
    // Common flow: Generate/Update -> Compile -> Run -> Coverage
    async runClasses(requested) {
        const selected = (requested || []).filter(item => !this.runningIds.has(item.id));
        if (this.isLoading || !selected.length) {
            return;
        }

        this.setRunning(selected, true);

        try {
            // Step 1: Generate / update test classes (one class = one Apex transaction)
            const generationOutcomes = [];

            for (const item of selected) {
                if (this.isDisconnected) {
                    break;
                }
                try {
                    const single = await generateOrUpdateTestClasses({
                        classNames: [item.name]
                    });
                    const outcomes = Array.isArray(single) ? single : [];
                    
                    for (let i = 0; i < outcomes.length; i++) {
                        outcomes[i] = await this.waitForCompile(outcomes[i]);
                    }

                    // Show an error on the row even if Apex returned nothing
                    if (!outcomes.length) {
                        outcomes.push({
                            className: item.name,
                            success: false,
                            executionStatus: 'Error',
                            errorMessage: 'No result returned.'
                        });
                    }

                    generationOutcomes.push(...outcomes);

                    // Update the row right after each class (live progress)
                    this.applyOutcomes(outcomes);
                } catch (error) {
                    const message = this.getErrorMessage(error);
                    let outcome;

                    if (ApexTestClassManager.isLimitError(message)) {
                        // Large class: synchronous limit hit, retry in a Queueable (async limits)
                        outcome = await this.generateAsync(item.name);
                        outcome = await this.waitForCompile(outcome);
                    } else {
                        outcome = {
                            className: item.name,
                            success: false,
                            executionStatus: 'Error',
                            errorMessage: message
                        };
                    }

                    generationOutcomes.push(outcome);
                    this.applyOutcomes([outcome]);
                }
            }

            console.log('Generation/Update outcomes -->', JSON.stringify(generationOutcomes));

            const outcomeByName = new Map(
                generationOutcomes.map(item => [
                    item.className || item.testClassName || item.name,
                    item
                ])
            );

            // Only classes that generated/updated successfully are run
            const readyClasses = selected.filter(item => {
                const outcome = outcomeByName.get(item.name);
                return outcome && outcome.success === true;
            });

            const failedCount = selected.length - readyClasses.length;
            this.stopRunningByNames(
                selected.filter(item => !readyClasses.includes(item)).map(item => item.name)
            );
            if (!readyClasses.length) {
                this.showToast('Generation/Update failed', 'No test classes were successfully generated or compiled. Check Error / Details.', 'error');

                await this.loadCoverage(true, selected.map(item => item.name));
                return;
            }

            // Step 2: Run tests: all classes in ONE Apex call (Apex makes a single runTestsAsynchronous call)
            let runOutcomes = [];

            try {
                const all = await runSelectedTests({
                    classNames: readyClasses.map(item => item.name)
                });
                runOutcomes = Array.isArray(all) ? all : [];
                this.applyOutcomes(runOutcomes);
            } catch (batchError) {
                // Whole call failed: fall back to one class at a time
                console.error('Batch run failed, running one by one -->', batchError);
                runOutcomes = [];
            }

            const queuedNames = new Set(runOutcomes.map(item => item.className));

            for (const item of readyClasses.filter(c => !queuedNames.has(c.name))) {
                if (this.isDisconnected) {
                    break;
                }
                try {
                    const single = await runSelectedTests({
                        classNames: [item.name]
                    });

                    const outcomes = Array.isArray(single) ? single : [];

                    runOutcomes.push(...outcomes);
                    this.applyOutcomes(outcomes);
                } catch (error) {
                    const failure = {
                        className: item.name,
                        success: false,
                        executionStatus: 'Error',
                        errorMessage: this.getErrorMessage(error)
                    };

                    runOutcomes.push(failure);
                    this.applyOutcomes([failure]);
                }
            }

            console.log(
                'Test execution outcomes -->',
                JSON.stringify(runOutcomes)
            );

            // Stop the loader on rows whose run never started (error)
            this.stopRunningByNames(
                runOutcomes.filter(item => !(item.success && item.testRunId)).map(item => item.className)
            );
            // Step 3: Refresh class information and coverage
            await this.waitForTests(runOutcomes);
            await this.loadCoverage(true, readyClasses.map(item => item.name));

            const runFailures = runOutcomes.filter(
                item => item.success === false
            ).length;

            const totalFailures = failedCount + runFailures;

            this.showToast('Run process submitted', `${readyClasses.length} class(es) submitted for test execution. ` + `${totalFailures} generation/execution error(s).`, totalFailures ? 'warning' : 'success');
        } catch (error) {
            console.error('Run process error -->', error);

            this.showToast('Run failed', this.getErrorMessage(error), 'error');
        } finally {
            this.setRunning(selected, false);
        }
    }

    static isLimitError(message) {
        return /CPU time limit|heap size too large/i.test(message || '');
    }

    // Async generation: enqueue the job, poll until done (max ~3 minutes), returns a generation outcome
    async generateAsync(className) {
        this.setStatus(className, 'Generating', 'Large class: generating in the background...');

        try {
            const jobId = await startAsyncGeneration({ className });

            for (let attempt = 0; attempt < 60 && !this.isDisconnected; attempt++) {
                // eslint-disable-next-line @lwc/lwc/no-async-operation
                await new Promise(resolve => setTimeout(resolve, 3000));
                if (this.isDisconnected) {
                    break;
                }

                const result = await checkAsyncGeneration({ jobId, className, saveResult: true });

                if (result && result.done) {
                    return result;
                }
            }

            return {
                className,
                success: false,
                executionStatus: 'Error',
                errorMessage: 'Background generation is taking too long. Refresh later.'
            };
        } catch (error) {
            return {
                className,
                success: false,
                executionStatus: 'Error',
                errorMessage: this.getErrorMessage(error)
            };
        }
    }

    applyOutcomes(outcomes) {
        const byName = new Map(
            outcomes.map(item => [item.className || item.testClassName || item.name, item])
        );

        this.classes = this.classes.map(item => {
            const outcome = byName.get(item.name);

            if (!outcome) {
                return item;
            }
            let executionStatus =
                outcome.executionStatus ||
                (outcome.success === true
                    ? 'Success'
                    : outcome.success === false
                        ? 'Error'
                        : item.executionStatus);

            let errorMessage = outcome.success === false ? outcome.errorMessage || outcome.message : '';

            if (String(executionStatus).length > 25) {
                errorMessage = errorMessage
                    ? executionStatus + '\n' + errorMessage
                    : executionStatus;
                executionStatus = 'Error';
            }
            return this.decorateRow({
                ...item,
                hasTestClass: outcome.hasTestClass ?? item.hasTestClass,
                executionStatus,
                errorMessage
            });
        });
    }

    getSelectedClasses() {
        return this.classes.filter(
            item => this.selectedIds.has(item.id)
        );
    }

    async handleRefresh() {
        this.isLoading = true;

        try {
            await this.refreshData();
        } catch (error) {
            this.showToast('Refresh failed', this.getErrorMessage(error), 'error');
        } finally {
            this.isLoading = false;
        }
    }

    async refreshData(silent = false) {
        if (this.wiredClassesResult) {
            await refreshApex(this.wiredClassesResult);
        }

        await this.loadCoverage(silent);
    }

    handlePreview(event) {
        const id = event.currentTarget.dataset.id;
        const item = this.classes.find(row => row.id === id);

        if (!item) {
            return;
        }

        this.previewClassName = item.name;
        this.previewCoveredBy = item.coveredBy || '';
        this.isPreviewOpen = true;
    }


    static AI_TARGET = 95;
    static AI_MAX_ATTEMPTS = 3;
    // AI Integration    
    async handleAiSetupSaved(event) {
        console.log('handleAiSetupSaved', this.aiSetupMode);
        
        this.isAiSetupOpen = false;
        this.aiSetupKeyHint = '';

        // Opened from the gear button: save only, no AI generation
        if (this.aiSetupMode === 'settings') {
            this.aiSetupMode = 'setup';
            this.aiSetupProvider = event?.detail?.provider || this.aiSetupProvider;
            this.showToast('AI settings saved', `AI platform: ${this.aiSetupProvider}`, 'success');
            return;
        }

        const items = this.pendingAiItems;
        this.pendingAiItems = [];

        if (items.length) {
            await this.aiGenerateClasses(items);
        }
    }

    currentAIclass = '';
    async handleConformationAiGenerate(event) {
        let classId = event.currentTarget.dataset.id;
        if(!classId) return;
        this.isAIConfimation = true;
        this.currentAIclass = classId;
    }
    async handleAiGenerateOne(event) {
        const item = this.classes.find(row => row.id === event.currentTarget.dataset.id);
        if (item) {
            await this.checkAISetupGenerate([item]);
        }
    }

    async handleAiGenerateSelected() {
        const eligible = this.getSelectedClasses().filter(
            i => i.coverage < ApexTestClassManager.AI_TARGET || i.executionStatus === 'Failed'
        );
        if (eligible.length) {
            await this.checkAISetupGenerate(eligible);
        }
    }

   async checkAISetupGenerate(items) {
        let setup;

        try {
            setup = await getAiSetup();
        } catch (error) {
            this.showToast('AI setup check failed', this.getErrorMessage(error), 'error');
            return;
        }

        this.aiSetupProvider = setup?.provider || 'Gemini';

        // No key: open the popup (key + platform)
        if (!setup || setup.configured !== true) {
            this.isAIConfimation = false;
            this.pendingAiItems = items;
            this.aiSetupReason = '';
            this.aiSetupRemoteSite = false;
            this.aiSetupMode = 'setup';
            this.isAiSetupOpen = true;
            return;
        }

        // Key exists: check the Remote Site
        let connection;

        try {
            connection = await checkAiConnection({ provider: this.aiSetupProvider });
        } catch (error) {
            this.showToast('AI connection check failed', this.getErrorMessage(error), 'error');
            return;
        }

        if (!connection.ready) {
            this.isAIConfimation = false;
            this.pendingAiItems = items;
            this.aiSetupReason =
                'Remote Site Setting is missing. Setup > Remote Site Settings > New: ' +
                `Name "${connection.siteName}", URL "${connection.siteUrl}", Active.`;
            this.aiSetupRemoteSite = true;
            this.aiSetupMode = 'setup';
            this.isAiSetupOpen = true;
            return;
        }

            await this.aiGenerateClasses(items);
        }

    async aiGenerateClasses(requested) {
        // Skip rows already in Run / AI
        const items = (requested || []).filter(item => !this.runningIds.has(item.id));

        // Close the popup right away, no full-page loader
        this.isAIConfimation = false;

        if (this.isLoading || !items.length) {
            return;
        }

        this.setRunning(items, true, 'AI Generating...');

        try {
            // One class after another: avoids callout/time limits and Tooling conflicts
            for (const item of items) {
                if (this.isDisconnected) {
                    break;
                }
                try {
                await this.aiImproveOne(item);
                } catch (error) {
                    this.setStatus(item.name, 'Error', this.getErrorMessage(error));
                } finally {
                    this.setRunning([item], false);
                }
            }
        } finally {
            this.setRunning(items, false);
        }

        this.showToast('AI generation finished', 'Check Execution and Coverage columns.', 'info');
    }

    setStatus(name, executionStatus, errorMessage = '') {
        this.applyOutcomes([{ className: name, success: errorMessage ? false : true, executionStatus, errorMessage }]);
    }

    async aiImproveOne(item) {
        const name = item.name;
        const startCoverage = item.coverage;
        // The existing test class was fully passing before AI: it is the first "best" version
        const startPassed = item.executionStatus === 'Passed';

        // Best fully passing version so far (previous class or an AI attempt): kept when 95% is not reached
        let bestBody = null;
        let bestCoverage = -1;
        let bestLabel = '';
        let deployedIsBest = startPassed;   // is the class currently in the org the best one?
        // Give the AI the failing tests from the first attempt (Apex also sends the last run)
        let feedback = item.executionStatus === 'Failed' && item.errorMessage
            ? 'TEST FAILURES:\n' + item.errorMessage
            : '';
        let previousBody = null;
        let testName = null;
        let reached = false;
        let apiFailed = false;
        let apiErrorMessage = '';

        for (let attempt = 1; attempt <= ApexTestClassManager.AI_MAX_ATTEMPTS && !reached && !this.isDisconnected; attempt++) {
            // 1. AI
            this.setStatus(name, 'AI Generating');
            let ai;
            try {
                ai = await aiGenerateTestClass({ className: name, feedback });
            } catch (e) {
                // The Apex call itself failed: no retry
                apiFailed = true;
                apiErrorMessage = this.getErrorMessage(e);
                break;
            }

            if (!ai.success) {
                // AI platform API error (401 key, 429 rate limit, quota...): retrying does not help
                if (ai.apiError) {
                    apiFailed = true;
                    apiErrorMessage = ai.message || 'AI platform error';
                    break;
                }

                // Bad AI response (e.g. no @IsTest): retry with feedback
                this.setStatus(name, 'Error', ai.message);
                feedback = ai.message;
                continue;
            }

            testName = ai.testClassName;
            if (previousBody === null) {
                previousBody = ai.previousBody || '';

                if (startPassed && previousBody) {
                    bestBody = previousBody;
                    bestCoverage = startCoverage;
                    bestLabel = 'the previous test class';
                }
            }

            // 2. Save/update + compile
            this.setStatus(name, 'Compiling');
            // Save the new AI code (previousBody is only for restoring)
            let saved = await saveGeneratedTestClass({ className: testName, classBody: ai.code, sourceName: name });
            saved = await this.waitForCompile({ ...saved, className: name });

            if (!saved.success) {
                feedback = 'COMPILE ERRORS:\n' + (saved.errorMessage || saved.message);
                this.setStatus(name, 'Error', saved.errorMessage || saved.message);
                continue;
            }

            // 3. Run
            this.setStatus(name, 'Running');
            const runRes = await runSelectedTests({ classNames: [name] });
            await this.waitForTests(runRes, false);

            // 4. Coverage
            await this.loadCoverage(true, [name]);
            const row = this.classes.find(r => r.name === name);
            console.log('row--->', row);

            // The new code is now in the org; remember it if it is the best fully passing version
            deployedIsBest = false;
            if (row && row.executionStatus === 'Passed' && row.coverage > bestCoverage) {
                bestBody = ai.code;
                bestCoverage = row.coverage;
                bestLabel = `AI attempt ${attempt}`;
                deployedIsBest = true;
            }

            if (row && row.coverage >= ApexTestClassManager.AI_TARGET && row.executionStatus === 'Passed') {
                reached = true;
                break;
            }

            // Feedback for the next attempt
            feedback = row && row.executionStatus === 'Failed'
                ? 'TEST FAILURES:\n' + row.errorMessage
                : `Coverage is only ${row ? row.coverage : 0}%. Cover the remaining /*UNCOVERED*/ lines.`;
        }

        // 5. 95% not reached: keep the BEST fully passing version (previous class or an earlier AI attempt)
        const finalRow = this.classes.find(r => r.name === name);

        console.log('reached--->', reached, 'best--->', bestLabel, bestCoverage, 'deployedIsBest--->', deployedIsBest);

        if (reached) {
            return;
        }

        if (bestBody) {
            let ok = true;

            // Another (worse / failing) version is in the org now: put the best one back and run it
            if (!deployedIsBest) {
                ok = await this.restoreAndRun(name, testName, bestBody);
            }

            const row = this.classes.find(r => r.name === name);

            if (ok && row) {
                // Success status: the kept class passes; only an info note about the AI target
                this.setStatus(
                    name,
                    row.executionStatus,
                    `AI could not reach ${ApexTestClassManager.AI_TARGET}%. Kept ${bestLabel} (${row.coverage}% coverage).`
                );
                return;
            }

            this.setStatus(name, 'Error', 'The best test class could not be restored. Run Generate again.');
            return;
        }

        // No fully passing version at all: show why
        if (apiFailed) {
            this.setStatus(name, 'AI Error', apiErrorMessage);
        } else if (finalRow && finalRow.executionStatus === 'Failed') {
            // Keep 'Failed' (AI Generate button stays visible to retry)
            this.setStatus(name, 'Failed', finalRow.errorMessage || 'Test failed');
        } else if (!(finalRow && finalRow.executionStatus === 'Error')) {
            this.setStatus(name, 'Below target', `Coverage ${finalRow ? finalRow.coverage : 0}% after ${ApexTestClassManager.AI_MAX_ATTEMPTS} attempts.`);
        }
    }

    /*
     * Restores the previous test class and RUNS it again: the coverage of the last run belongs to the
     * worse AI version, so without a new run the list would keep showing that (often 0%).
     * Returns true when the restore compiled.
     */
    async restoreAndRun(name, testName, previousBody) {
        this.setStatus(name, 'Compiling', 'Restoring the previous test class...');

        let restored = await saveGeneratedTestClass({ className: testName, classBody: previousBody, sourceName: name });
        restored = await this.waitForCompile({ ...restored, className: name });

        if (!restored.success) {
            return false;
        }

        this.setStatus(name, 'Running', 'Running the restored test class...');
        const runRes = await runSelectedTests({ classNames: [name] });
        await this.waitForTests(runRes, false);
        await this.loadCoverage(true, [name]);
        return true;
    }

    handleCancel() {
        this.isAIConfimation = false;
        this.isPreviewOpen = false;
        this.isAiSetupOpen = false;
        this.aiSetupKeyHint = '';
        this.aiSetupMode = 'setup';
        this.pendingAiItems = [];
    }
    getErrorMessage(error) {
        return error?.body?.message || error?.message || 'An unexpected error occurred.';
    }
    showToast(title, message, variant) {
        this.dispatchEvent(
            new ShowToastEvent({
                title,
                message,
                variant
            })
        );
    }
}