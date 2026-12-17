import { LightningElement, track } from 'lwc';

import sfAPIConnection from '@salesforce/apex/AITestGeneratorController.sfAPIConnection';
import getApexClasses from '@salesforce/apex/AITestGeneratorController.getApexClasses';
import getSourceBody from '@salesforce/apex/AITestGeneratorController.getSourceBody';
import startAsyncGeneration from '@salesforce/apex/AITestGeneratorController.startAsyncGeneration';
import checkAsyncGeneration from '@salesforce/apex/AITestGeneratorController.checkAsyncGeneration';
import generateTestClass from '@salesforce/apex/AITestGeneratorController.generateTestClass';
import saveTestClass from '@salesforce/apex/AITestGeneratorController.saveGeneratedTestClass';
import checkCompilationStatus from '@salesforce/apex/AITestGeneratorController.checkCompilationStatus';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

// Must match Apex SetupConstants.TEST_SUFFIX
const TEST_SUFFIX = '_MTest';

export default class AiTestGenerator extends LightningElement {

    isActiveTab = 'single';

    allClasses=[];
    @track filteredOptions=[];
    selectedClass;
    selectedInfo;
    keyword='';
    isLoading=false;

    classBody='';
    showCode=false;

    generatedTestClass = '';
    showGeneratedCode = false;

    // Set when the user leaves the page: polling stops
    isDisconnected = false;

    disconnectedCallback() {
        this.isDisconnected = true;
    }

    async connectedCallback(){
        this.isDisconnected = false;
        this.isLoading=true;
        await sfAPIConnection();
        this.loadClasses();
    }

    
    get getSingleClass(){
        return `slds-grid slds-grid_vertical-align-center tab ${this.isActiveTab === 'single' ? 'active' : ''}`;
    }
    get singleActive(){
        return this.isActiveTab === 'single' ? true : false;
    }

    get getMultiClass(){
        return `slds-grid slds-grid_vertical-align-center tab ${this.isActiveTab === 'multi' ? 'active' : ''}`;
    }
    get multiActive(){
        return this.isActiveTab === 'multi' ? true : false;
    }

    activeTab(event){
        this.isActiveTab = event.currentTarget.dataset.id;
    }

    loadClasses=()=>{
        this.isLoading=true;
        this.allClasses = [];
        this.filteredOptions = [];
        this.selectedClass='';
        this.selectedInfo='';
        this.showCode = false;
        this.classBody = '';
        this.generatedTestClass = '';
        getApexClasses().then(result=>{
            console.log('result-->', result);            
            this.allClasses=result;
            this.buildOptions(result);
        }).catch(error=>{
            this.showToast('Error', error.body.message, 'error');
        }).finally(()=>{
            this.isLoading=false;
        });

    }

    buildOptions(data){
        this.filteredOptions = data.map(item=>{
            return{
                label: item.sourceType === 'Trigger' ? `${item.name} (Trigger)` : item.name,
                value:item.id
            };
        });
    }

    handleSearch(event){
        this.showGeneratedCode = false;
        this.keyword=event.target.value.toLowerCase();
        let filtered=this.allClasses.filter(item=>{
            return item.name.toLowerCase().includes(this.keyword);
        });
        this.buildOptions(filtered);
    }

    handleSelect(event){
        this.showGeneratedCode = false;
        this.selectedClass = event.detail.value;
        this.selectedInfo = this.allClasses.find(item=>{
            return item.id === this.selectedClass;
        });
        
        console.log('this.selectedInfo-->' ,this.selectedInfo);
        console.log('this.selectedClass-->' ,this.selectedClass);
            
        this.getClass();
    }

    // The list has no Body: load the selected class's Body from the server
    async getClass(){

        if(!this.selectedClass || !this.selectedInfo){
            this.showToast('Warning', 'Please select Apex Class', 'warning');
            return;
        }

        this.isLoading=true;
        try {
            this.classBody = await getSourceBody({ name: this.selectedInfo.name });
            this.showCode=true;
        } catch (error) {
            this.showToast('Error', error?.body?.message || error.message, 'error');
        } finally {
            this.isLoading=false;
        }
    }
    generate(){
        if (!this.selectedClass || !this.selectedInfo) {
            this.showToast('Warning', 'Please select Apex Class', 'warning');
            return;
        }
        this.isLoading=true;
        generateTestClass({
            // Not the wire proxy: a plain object with only the needed fields
            classInfo: {
                name: this.selectedInfo.name,
                body: this.classBody,
                type: this.selectedInfo.sourceType
            }
        })
        .catch(error => {
            const message = error?.body?.message || error?.message || '';

            // Large class: synchronous CPU / heap limit, generate in the background instead
            if (/CPU time limit|heap size too large/i.test(message)) {
                return this.generateAsync(this.selectedInfo.name);
            }
            throw error;
        })
        .then(result=>{
            this.generatedTestClass = result;
            const selectedClass = this.filteredOptions.find(item => item.value === this.selectedClass);

            if (selectedClass) {
                this.generatedTestClassName = selectedClass.label + TEST_SUFFIX;
            }
            this.showGeneratedCode = true;
        }).catch(error=>{
            this.showToast('Error', error.body ? error.body.message : error.message, 'error');
        }).finally(()=>{
            this.isLoading=false;
        });
    }
    // Enqueue the generation job and poll until the body is ready (max ~3 minutes)
    async generateAsync(className) {
        this.showToast('Info', 'Large class: generating in the background...', 'info');
        const jobId = await startAsyncGeneration({ className });

        for (let attempt = 0; attempt < 60 && !this.isDisconnected; attempt++) {
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            await new Promise(resolve => setTimeout(resolve, 3000));
            if (this.isDisconnected) {
                break;
            }

            const result = await checkAsyncGeneration({ jobId, className, saveResult: false });

            if (result && result.done) {
                if (!result.success) {
                    throw new Error(result.errorMessage || 'Background generation failed.');
                }
                return result.body;
            }
        }
        throw new Error('Background generation is taking too long. Try again later.');
    }

    copyGeneratedCode() {
        navigator.clipboard.writeText(this.generatedTestClass);
        this.showToast('Success','Copied Successfully', 'success');
    }
    downloadGeneratedCode() {
        const fileName = this.filteredOptions.find(item => item.value === this.selectedClass).label

        const element = document.createElement('a');
        const file = new Blob(
            [this.generatedTestClass],
            { type: 'text/plain' }
        );
        element.href = URL.createObjectURL(file);
        element.download = fileName + TEST_SUFFIX + '.cls';
        document.body.appendChild(element);
        element.click();
        document.body.removeChild(element);
    }
    saveGenerateTestClass() {
        console.log('this.generatedTestClassName : ',this.generatedTestClassName);
        if ( !this.generatedTestClassName || !this.generatedTestClass ) {
            return;
        }
        if(this.generatedTestClassName.includes('(Trigger)')){
            this.generatedTestClassName = this.generatedTestClassName.replace(' (Trigger)','');
        }
        
        this.isLoading=true;
        // Source name (for the API version): "<Source>_MTest" with the suffix removed
        const sourceName = this.generatedTestClassName.endsWith(TEST_SUFFIX)
            ? this.generatedTestClassName.slice(0, -TEST_SUFFIX.length)
            : null;

        saveTestClass({
            className: this.generatedTestClassName,
            classBody: this.generatedTestClass,
            sourceName: sourceName
        }).then(result=>{
            console.log('Response -->', JSON.stringify(result));
            if (result){
                if (result.pending) {
                    this.showToast('Info', 'Compiling...', 'info');
                    this.pollCompilation(result.asyncId, result.testClassName);
                    return;
                }
                if (result.success) {
                    this.showToast('Success', result.message, 'success');
                } else {
                    this.showToast('Error', result.message, 'error');
                }
            }
        }).catch(error=>{
            console.error('saveTestClass Error -->', error);

            let message = 'Unable to create test class.';
            if (error?.body?.message) {
                message = error.body.message;
            } else if (error?.message) {
                message = error.message;
            } else if (typeof error === 'string') {
                message = error;
            }

            this.showToast('Error', message, 'error');
        }).finally(()=>{
            this.isLoading=false;
        });

    }
    pollCompilation(asyncId, testClassName) {
        if (this.isDisconnected) {
            return;
        }
        checkCompilationStatus({ asyncId }).then(result => {
            if (result.pending) {
                window.setTimeout(() => {
                    this.pollCompilation(asyncId, testClassName);
                }, 2000);
                return;
            }

            if (result.success) {
                this.showToast('Success', `${testClassName}: Test class saved successfully`, 'success');
            } else {
                this.showToast('Error', result.message, 'error');
            }
        }).catch(error => {
            this.showToast('Error', error?.body?.message || error.message, 'error');
        });
    }
    showToast(title,message,variant){
        this.dispatchEvent(
            new ShowToastEvent({ title, message, variant })
        );
    }


}