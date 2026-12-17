import { LightningElement, api } from 'lwc';
import saveAiSetup from '@salesforce/apex/AITestGeneratorController.saveAiSetup';
import checkAiConnection from '@salesforce/apex/AITestGeneratorController.checkAiConnection';

export default class AiConfigurationSetup extends LightningElement {
    @api reason = '';              // popup ma batavva no message
    @api remoteSiteMissing = false; // true hoy to key skip, fakt Remote Site check
    @api initialProvider = 'Gemini';
    // Saved key no fakt chhello bhag ("••••abcd"): aakhi key browser ma kyarey nathi aavti
    @api keyHint = '';
    @api initialModel = '';
    // Gear (settings) button thi khule tyare 'settings', AI Generate thi khule tyare 'setup'
    @api mode = 'setup';
    // Custom Setting ma key pehla thi save chhe ke nahi
    @api hasKey = false;

    provider = 'Gemini';
    apiKey = '';
    showKey = false;
    model = '';
    isSaving = false;
    errorMessage = '';
    statusMessage = '';
    needsRemoteSite = false;

    providerOptions = [
        { label: 'Gemini (Google Gemini)', value: 'Gemini' },
        { label: 'Claude (Anthropic)', value: 'Claude' },
        { label: 'ChatGPT (OpenAI)', value: 'OpenAI' }
    ];

    connectedCallback() {
        this.provider = this.initialProvider || 'Gemini';
        this.model = this.initialModel || '';
        // Saved key browser ma nathi aavti: input khali, placeholder ma hint
        this.apiKey = '';
        this.showKey = false;
        this.errorMessage = this.reason || '';
        this.needsRemoteSite = this.remoteSiteMissing === true;
    }

    // ---------- Mode ----------
    get isSettings() {
        return this.mode === 'settings';
    }
    get title() {
        return this.isSettings ? 'AI Settings' : 'Set up AI provider';
    }
    get saveLabel() {
        return this.isSettings ? 'Save' : 'Save & Continue';
    }

    // Settings ma same platform + key pehla thi save hoy to key khali chhodi shakay
    // (admin nathi etle key na aavi hoy tyare kaam aave)
    get keyOptional() {
        return this.isSettings && this.hasKey && this.provider === this.initialProvider;
    }

    get keyRequired() {
        return !this.keyOptional;
    }

    get keyPlaceholder() {
        return this.keyOptional
            ? `Saved key ${this.keyHint || ''} – leave blank to keep it`.replace('  ', ' ')
            : '';
    }

    // ---------- Eye button ----------
    get keyInputType() {
        return this.showKey ? 'text' : 'password';
    }
    get keyToggleIcon() {
        return this.showKey ? 'utility:hide' : 'utility:preview';
    }
    get keyToggleLabel() {
        return this.showKey ? 'Hide API key' : 'Show API key';
    }
    toggleKeyVisibility() {
        this.showKey = !this.showKey;
    }

    get keyLabel() {
        let  label = ''
        switch (this.provider) {
            case 'OpenAI':
                label = 'OpenAI API Key';
                break;
            case 'Claude':
                label = 'Claude API Key';
                break;
            case 'Gemini':
                label = 'Gemini API Key';
                break;       
            default:
                break;
        }
        return label;
    }

    get modelPlaceholder() {
        let  placeholder = ''
        switch (this.provider) {
            case 'OpenAI':
                placeholder = 'e.g. gpt-4o';
                break;
            case 'Claude':
                placeholder = 'e.g. claude-sonnet-5-5';
                break;
            case 'Gemini':
                placeholder = 'e.g gemini-flash-lite-latest';
                break;       
            default:
                break;
        }
        return placeholder;
    }

    get showKeyFields() {
        return !this.needsRemoteSite;
    }

    handleProviderChange(event) {
        this.provider = event.detail.value;
        this.errorMessage = '';
        this.showKey = false;

        // Pacho same platform hoy to saved model; key hamesha khali (saved key server par j rahe)
        const samePlatform = this.provider === this.initialProvider;
        this.apiKey = '';
        this.model = samePlatform ? (this.initialModel || '') : '';
    }

    handleKeyChange(event) {
        this.apiKey = event.detail.value;
    }

    handleModelChange(event) {
        this.model = event.detail.value;
    }

    async handleSave() {
        if (this.keyRequired && (!this.apiKey || !this.apiKey.trim())) {
            this.errorMessage = 'API key is required.';
            return;
        }

        this.isSaving = true;
        this.errorMessage = '';
        this.statusMessage = 'Saving...';

        try {
            // 1. Custom Setting save (DML)
            // Khali key + same platform = Apex juni key j rakhe (saveAiSetup ma logic)
            await saveAiSetup({
                provider: this.provider,
                apiKey: this.apiKey,
                model: this.model
            });

            // Key memory ma thi saaf
            this.apiKey = '';
            this.showKey = false;

            // 2. Remote Site check (alag Apex call: DML pachhi callout ek j transaction ma nathi chalatu)
            this.statusMessage = 'Checking connection...';
            const connection = await this.checkConnection();

            if (!connection.ready) {
                // Key save thai gai che; fakt Remote Site banavvi baki che
                this.needsRemoteSite = true;
                this.errorMessage = connection.message;
                return;
            }

            this.dispatchEvent(new CustomEvent('saved', { detail: { provider: this.provider, model: this.model } }));
        } catch (error) {
            this.errorMessage = error?.body?.message || error?.message || 'Unable to save.';
        } finally {
            this.isSaving = false;
            this.statusMessage = '';
        }
    }

    // Remote Site Setting che ke nahi (Apex GET; "Unauthorized endpoint" = missing)
    async checkConnection() {
        const state = await checkAiConnection({ provider: this.provider });

        if (state.ready) {
            return { ready: true };
        }

        return {
            ready: false,
            message: 'Remote Site Setting is missing. Setup > Remote Site Settings > New: ' + `Name "${state.siteName}", URL "${state.siteUrl}", Active.`
        };
    }

    // Remote Site manual banavya pachhi
    async handleRecheck() {
        this.isSaving = true;
        this.errorMessage = '';
        this.statusMessage = 'Checking connection...';

        try {
            const connection = await this.checkConnection();

            if (!connection.ready) {
                this.errorMessage = connection.message;
                return;
            }

            // Key pehla j save thai gai chhe: pharithi save nahi, sidhu aagal
            this.needsRemoteSite = false;
            this.dispatchEvent(new CustomEvent('saved', { detail: { provider: this.provider, model: this.model } }));
        } catch (error) {
            this.errorMessage = error?.body?.message || error?.message || 'Check failed.';
        } finally {
            this.isSaving = false;
            this.statusMessage = '';
        }
    }

    handleCancel() {
        this.dispatchEvent(new CustomEvent('cancel'));
    }
}