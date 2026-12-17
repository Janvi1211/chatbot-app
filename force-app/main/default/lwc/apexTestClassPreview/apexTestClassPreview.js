import { LightningElement, api } from 'lwc';
import getClassPreview from '@salesforce/apex/AITestGeneratorController.getClassPreview';

export default class ApexTestClassPreview extends LightningElement {
    @api className;
    @api coveredBy = '';

    isLoading = true;
    message = '';
    sourceLines = [];
    tests = [];

    selectedTest = '';
    rawSource = '';
    rawCovered = [];
    rawUncovered = [];
    coveragePercent = null;

    connectedCallback() {        
        this.loadPreview();
    }

    async loadPreview() {
        this.isLoading = true;
        this.message = '';

        try {
            const data = await getClassPreview({
                className: this.className,
                coveredBy: this.coveredBy || ''
            });

            this.rawSource = data.body;
            this.rawCovered = data.coveredLines || [];
            this.rawUncovered = data.uncoveredLines || [];
            const totalExecutable = this.rawCovered.length + this.rawUncovered.length;
            // this.coveragePercent = (this.rawCovered.length + this.rawUncovered.length) > 0
            //     ? this.calcPercent(this.rawCovered.length, this.rawUncovered.length)
            //     : null;

            this.sourceLines = this.buildLines(
                data.body,
                data.coveredLines,
                data.uncoveredLines
            );

            const nameKey = (this.className || '').toLowerCase();

            const withPercent = (data.tests || []).map(test => {
                const hasData = test.hasCoverageData === true;
                const coveredLines = test.coveredSourceLines || [];
                const coveredCount = new Set(coveredLines).size;
                const lower = (test.name || '').toLowerCase();
                const percent =  hasData && totalExecutable > 0 ? Math.min(100, Math.round((coveredCount * 100) / totalExecutable)) : -1;

                return {
                    name: test.name,
                    hasCoverageData: hasData,
                    coveredSourceLines: coveredLines,
                    percent: percent,
                    isNameMatch: lower === nameKey + '_mtest' || lower === nameKey + '_test' || lower === nameKey + 'test',
                    lines: this.buildLines(test.body, [], [])
                };
            });
            
            // Highest % pehla; barabar hoy to name match pehla, pachhi alphabetical
            withPercent.sort((a, b) => {
                if (b.percent !== a.percent) {
                    return b.percent - a.percent;
                }
                if (a.isNameMatch !== b.isNameMatch) {
                    return a.isNameMatch ? -1 : 1;
                }
                return a.name.localeCompare(b.name);
            });
            withPercent.forEach((item, index) => {
                if(index == 0) this.coveragePercent = item.percent;
            });
            this.tests = withPercent;
            console.log('this.tests-->', this.tests);

            this.message = data.message || '';
        } catch (error) {
            this.message = error?.body?.message || error?.message || 'Unable to load preview.';
        } finally {
            this.isLoading = false;
        }
    }

    buildLines(body, coveredLines, uncoveredLines) {
        const covered = new Set(coveredLines || []);
        const uncovered = new Set(uncoveredLines || []);

        return (body || '').split('\n').map((text, index) => {
            const number = index + 1;
            let cssClass = 'code-line';

            if (covered.has(number)) {
                cssClass += ' line-covered';
            } else if (uncovered.has(number)) {
                cssClass += ' line-uncovered';
            }

            return { number, text: text.replace(/\r$/, '') || ' ', cssClass };
        });
    }

    get hasTests() {
        return this.tests.length > 0;
    }

    handleClosePreview() {
        this.dispatchEvent(new CustomEvent('close'));
    }

    get hasMultipleTests() { return this.tests.length > 1; }
    get testOptions() {
        return [
            { label: 'All Test Classes', value: '' },
            ...this.tests.map(t => ({ label: t.name, value: t.name }))
        ];
    }

    get visibleTests() {
        return this.selectedTest
            ? this.tests.filter(t => t.name === this.selectedTest)
            : this.tests;
    }

    handleTestChange(event) {
        this.selectedTest = event.detail.value;

        const picked = this.tests.find(t => t.name === this.selectedTest);

        // All test classes: aggregate
        if (!picked) {
            this.sourceLines = this.buildLines(this.rawSource, this.rawCovered, this.rawUncovered);
            this.message = '';
            this.coveragePercent = (this.rawCovered.length + this.rawUncovered.length) > 0
                ? this.calcPercent(this.rawCovered.length, this.rawUncovered.length)
                : null;
            return;
        }

        // Per-test data nathi: color ane % banne na batavo
        if (!picked.hasCoverageData) {
            this.sourceLines = this.buildLines(this.rawSource, [], []);
            this.coveragePercent = null;
            this.message = 'No per-test coverage data for ' + picked.name +
                '. Run this test class first (or see message above).';
            return;
        }

        this.message = '';

        const coveredSet = new Set(picked.coveredSourceLines);
        const allExecutable = new Set([...this.rawCovered, ...this.rawUncovered]);
        const uncovered = [...allExecutable].filter(n => !coveredSet.has(n));

        this.coveragePercent = this.calcPercent(coveredSet.size, uncovered.length);

        this.sourceLines = this.buildLines(
            this.rawSource,
            picked.coveredSourceLines,
            uncovered
        );
    }

    calcPercent(coveredCount, uncoveredCount) {
        const total = coveredCount + uncoveredCount;
        return total > 0 ? Math.round((coveredCount * 100) / total) : 0;
    }

    get hasPercent() {
        return this.coveragePercent !== null;
    }

    get percentLabel() {
        return this.coveragePercent + '%';
    }
}