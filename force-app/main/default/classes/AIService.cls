// Design rules (class/method size, complexity) intentionally suppressed: single LWC controller.
@SuppressWarnings('PMD.ExcessiveClassLength, PMD.CognitiveComplexity, PMD.NcssTypeCount, PMD.ExcessivePublicCount, PMD.ExcessiveParameterList, PMD.NcssMethodCount, PMD.AvoidDeeplyNestedIfStmts, PMD.CyclomaticComplexity, PMD.StdCyclomaticComplexity')
public with sharing class AIService {

    public class AIException extends Exception {}

    public static final String CLAUDE = 'Claude';
    public static final String OPENAI = 'OpenAI';
    public static final String GEMINI = 'Gemini';

    private static final String CLAUDE_URL = 'https://api.anthropic.com/v1/messages';
    private static final String OPENAI_URL = 'https://api.openai.com/v1/chat/completions';
    // private static final String GEMINI_URL = 'https://generativelanguage.googleapis.com/v1beta/interactions';
    private static final String GEMINI_URL = 'https://generativelanguage.googleapis.com/v1beta/models/';
    
    private static final String CLAUDE_DEFAULT_MODEL = 'claude-sonnet-5-5';
    private static final String OPENAI_DEFAULT_MODEL = 'gpt-4o';   // popup ma badli shakay
    private static final String GEMINI_DEFAULT_MODEL = 'gemini-3.1-flash-lite';   // popup ma badli shakay
    private static final Integer DEFAULT_MAX_TOKENS = 6000;
    private static final Integer TIMEOUT_MS = 120000;

    // Chalu provider (khali hoy to Claude)
    public static String activeProvider(MTC_Setting__c s) {
        if(s == null){ return ''; }
        String provider = '';
        if(OPENAI.equalsIgnoreCase(s.Provider__c)){
             provider = OPENAI;
        } else if (CLAUDE.equalsIgnoreCase(s.Provider__c)){ 
            provider = CLAUDE;
        } else if (GEMINI.equalsIgnoreCase(s.Provider__c) ){ 
            provider = GEMINI;
        }
        return provider;
        // return (s != null && OPENAI.equalsIgnoreCase(s.Provider__c)) ? OPENAI : CLAUDE;
    }

    public static Boolean isConfigured() {
        MTC_Setting__c s = MTC_Setting__c.getOrgDefaults();

        if (s == null) {
            return false;
        }

        return String.isNotBlank(s.AI_API_Key__c);
    }

    public static String generate(String systemPrompt, String userPrompt) {

        if (String.isBlank(userPrompt)) {
            throw new AIException('Prompt is empty.');
        }

        // Key na hoy to API call j nahi (popup LWC ma pehla j aave che, aa server-side guard)
        if (!isConfigured()) {
            throw new AIException('AI_KEY_MISSING');
        }

        MTC_Setting__c s = MTC_Setting__c.getOrgDefaults();

        String provider = '';
        switch on activeProvider(s) {
            when 'OpenAI' {
                provider = callOpenAI(s, systemPrompt, userPrompt);
            } when 'Claude'  {
                provider = callClaude(s, systemPrompt, userPrompt);
            } when 'Gemini'  {
                provider = callGemini(s, systemPrompt, userPrompt);
            } when else {
                provider = '';
            }
        }
        return provider;
        // return activeProvider(s) == OPENAI
        //     ? callOpenAI(s, systemPrompt, userPrompt)
        //     : callClaude(s, systemPrompt, userPrompt);
    }

    private static Integer maxTokens() {
        return DEFAULT_MAX_TOKENS;
        // (s.AI_Model__c == null || s.AI_Model__c < 1)
        //     ? DEFAULT_MAX_TOKENS
        //     : s.AI_Model__c.intValue();
    }

    // ---------------- Claude ----------------
    private static String callClaude(MTC_Setting__c s, String systemPrompt, String userPrompt) {

        Map<String, Object> body = new Map<String, Object>{
            'model' => String.isBlank(s.AI_Model__c) ? CLAUDE_DEFAULT_MODEL : s.AI_Model__c.trim(),
            'max_tokens' => maxTokens(),
            'messages' => new List<Object>{
                new Map<String, Object>{ 'role' => 'user', 'content' => userPrompt }
            }
        };

        if (String.isNotBlank(systemPrompt)) {
            body.put('system', systemPrompt);
        }

        HttpRequest req = new HttpRequest();
        req.setEndpoint(CLAUDE_URL);
        req.setMethod('POST');
        req.setTimeout(TIMEOUT_MS);
        req.setHeader('content-type', 'application/json');
        req.setHeader('x-api-key', s.AI_API_Key__c.trim());
        req.setHeader('anthropic-version', '2023-06-01');
        req.setBody(JSON.serialize(body));

        HttpResponse res = send(req, 'Claude');
        Map<String, Object> data = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());

        String text = '';

        if (data.get('content') instanceof List<Object>) {
            for (Object blockRaw : (List<Object>) data.get('content')) {
                Map<String, Object> block = (Map<String, Object>) blockRaw;

                if ('text'.equals(String.valueOf(block.get('type'))) && block.get('text') != null) {
                    text += String.valueOf(block.get('text'));
                }
            }
        }

        if ('max_tokens'.equals(String.valueOf(data.get('stop_reason')))) {
            throw new AIException('AI response was cut off (max tokens). Increase Max Tokens or use a smaller class.');
        }

        return requireText(text);
    }

    // ---------------- ChatGPT (OpenAI) ----------------
    // OpenAI key customer potani AI Settings (MTC_Setting__c) ma save kare chhe; endpoint fix chhe
    // ane Remote Site thi j allowed chhe. (Lambe gaale: provider dith Named Credential.)
    @SuppressWarnings('PMD.ApexSuggestUsingNamedCred')
    private static String callOpenAI(MTC_Setting__c s, String systemPrompt, String userPrompt) {

        List<Object> messages = new List<Object>();

        if (String.isNotBlank(systemPrompt)) {
            messages.add(new Map<String, Object>{ 'role' => 'system', 'content' => systemPrompt });
        }

        messages.add(new Map<String, Object>{ 'role' => 'user', 'content' => userPrompt });

        Map<String, Object> body = new Map<String, Object>{
            'model' => String.isBlank(s.AI_Model__c) ? OPENAI_DEFAULT_MODEL : s.AI_Model__c.trim(),
            'messages' => messages,
            // Navi models mate; juni models ma 'max_tokens' joiye
            'max_completion_tokens' => maxTokens()
        };

        HttpRequest req = new HttpRequest();
        req.setEndpoint(OPENAI_URL);
        req.setMethod('POST');
        req.setTimeout(TIMEOUT_MS);
        req.setHeader('Content-Type', 'application/json');
        req.setHeader('Authorization', 'Bearer ' + s.AI_API_Key__c.trim());
        req.setBody(JSON.serialize(body));

        HttpResponse res = send(req, 'OpenAI');
        Map<String, Object> data = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());

        String text = '';
        List<Object> choices = data.get('choices') instanceof List<Object>
            ? (List<Object>) data.get('choices')
            : new List<Object>();

        if (!choices.isEmpty()) {
            Map<String, Object> first = (Map<String, Object>) choices[0];
            Object msgRaw = first.get('message');

            if (msgRaw instanceof Map<String, Object> && ((Map<String, Object>) msgRaw).get('content') != null) {
                text = String.valueOf(((Map<String, Object>) msgRaw).get('content'));
            }

            if ('length'.equals(String.valueOf(first.get('finish_reason')))) {
                throw new AIException('AI response was cut off (max tokens). Increase Max Tokens or use a smaller class.');
            }
        }

        return requireText(text);
    }

    // ---------------- Gemini (Google) ----------------
    private static String callGemini(MTC_Setting__c s, String systemPrompt, String userPrompt) {

        String model = String.isBlank(s.AI_Model__c) ? GEMINI_DEFAULT_MODEL : s.AI_Model__c.trim();
        // The model name goes into the URL path, so only allow safe characters
        if (!Pattern.matches('[a-zA-Z0-9.\\-]+', model)) {
            throw new AIException('Invalid Gemini model name: ' + model);
        }

        // Gemini has no 'system' role: the system prompt goes in a separate field
        List<Object> contents = new List<Object>{
            new Map<String, Object>{
                'role'  => 'user',
                'parts' => new List<Object>{ new Map<String, Object>{ 'text' => userPrompt } }
            }
        };

        Map<String, Object> body = new Map<String, Object>{
            'contents' => contents,
            // Gemini's name for max tokens is 'maxOutputTokens', inside generationConfig
            'generationConfig' => new Map<String, Object>{ 'maxOutputTokens' => maxTokens() }
        };

        if (String.isNotBlank(systemPrompt)) {
            body.put('systemInstruction', new Map<String, Object>{
                'parts' => new List<Object>{ new Map<String, Object>{ 'text' => systemPrompt } }
            });
        }

        HttpRequest req = new HttpRequest();
        req.setEndpoint(GEMINI_URL + model + ':generateContent');
        req.setMethod('POST');
        req.setTimeout(TIMEOUT_MS);
        req.setHeader('Content-Type', 'application/json');
        // Send the key as a header, not as ?key= in the URL, so it doesn't end up in debug logs
        req.setHeader('x-goog-api-key', s.AI_API_Key__c.trim());
        req.setBody(JSON.serialize(body));

        HttpResponse res = send(req, 'Gemini');
        Map<String, Object> data = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());

        List<Object> candidates = data.get('candidates') instanceof List<Object>
            ? (List<Object>) data.get('candidates')
            : new List<Object>();

        // If the prompt itself was blocked, there are no candidates
        if (candidates.isEmpty()) {
            Object fb = data.get('promptFeedback');
            if (fb instanceof Map<String, Object> && ((Map<String, Object>) fb).get('blockReason') != null) {
                throw new AIException('Gemini blocked the prompt: '
                    + String.valueOf(((Map<String, Object>) fb).get('blockReason')));
            }
            return requireText('');
        }

        Map<String, Object> first = (Map<String, Object>) candidates[0];
        String finishReason = String.valueOf(first.get('finishReason'));

        String text = '';
        Object contentRaw = first.get('content');
        if (contentRaw instanceof Map<String, Object>) {
            Object partsRaw = ((Map<String, Object>) contentRaw).get('parts');
            if (partsRaw instanceof List<Object>) {
                for (Object p : (List<Object>) partsRaw) {
                    if (!(p instanceof Map<String, Object>)){ continue; }
                    Map<String, Object> part = (Map<String, Object>) p;
                    // Skip "thinking" parts and keep only the answer text
                    if (part.get('thought') instanceof Boolean && (Boolean) part.get('thought')){ continue; }
                    if (part.get('text') != null){ text += String.valueOf(part.get('text')); }
                }
            }
        }

        if ('MAX_TOKENS'.equals(finishReason)) {
            throw new AIException('AI response was cut off (max tokens). Increase Max Tokens or use a smaller class.');
        }
        if ('SAFETY'.equals(finishReason) || 'PROHIBITED_CONTENT'.equals(finishReason) || 'RECITATION'.equals(finishReason)) {
            throw new AIException('Gemini stopped the response: ' + finishReason);
        }

        return requireText(text);
    }

    // ---------------- common ----------------
    private static HttpResponse send(HttpRequest req, String provider) {

        HttpResponse res;

        try {
            res = new Http().send(req);
        } catch (System.CalloutException e) {
            throw new AIException(provider + ' request failed: ' + e.getMessage());
        }

        if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
            throw new AIException(describeError(provider, res.getStatusCode(), res.getBody()));
        }

        return res;
    }

    private static String requireText(String text) {

        if (String.isBlank(text)) {
            throw new AIException('AI returned an empty response.');
        }

        return text;
    }

    private static String describeError(String provider, Integer status, String responseBody) {

        String message = responseBody;

        try {
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(responseBody);

            if (parsed.get('error') instanceof Map<String, Object>) {
                Object m = ((Map<String, Object>) parsed.get('error')).get('message');

                if (m != null) {
                    message = String.valueOf(m);
                }
            }
        } catch (Exception e) {
            // JSON na hoy (HTML / plain text error): raw body j message tarike
            message = responseBody;
        }

        if (status == 401) {
            return provider + ' API key invalid (401). ' + message;
        }

        return provider + ' API error ' + status + ': ' + message;
    }
}