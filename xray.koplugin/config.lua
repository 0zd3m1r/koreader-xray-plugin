-- X-Ray API Configuration

return {
    -- Google Gemini API Key
    -- API key almak için: https://makersuite.google.com/app/apikey
    gemini_api_key = "AIzaSy----",  -- Buraya API keyinizi yazın: "AIzaSyXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX"
    
    -- Gemini Model Seçimi
    -- "gemini-3.1-flash-lite"
    -- "gemini-3-flash-preview"
    -- "gemini-3.1-pro-preview"
    -- "gemini-2.5-flash"
    -- "gemini-2.5-pro"
    gemini_model = "gemini-3.1-flash-lite",
    
    -- ChatGPT API Key 
    -- API key almak için: https://platform.openai.com/api-keys
    chatgpt_api_key = "sk-XXXX",  -- Buraya API keyinizi yazın: "sk-XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX"
    -- OpenAI uyumlu özel endpoint (opsiyonel)
    -- Örn: "https://your-host/v1/chat/completions"
    chatgpt_endpoint = "https://api.openai.com/v1/chat/completions",
    chatgpt_model = "gpt-4o-mini",
    chatgpt_thinking_mode = "omit", -- "omit", "enabled" veya "disabled"
    chatgpt_reasoning_effort = "high", -- "high" veya "max"
    
    -- Varsayılan AI Sağlayıcı
    default_provider = "gemini",
    
    -- Ayarlar
    settings = {
        auto_fetch_on_open = false,  -- Kitap açılınca otomatik veri çeksin mi?
        auto_metadata_on_open = true,
        auto_metadata_silent = true,
        context_char_limit = 500,
        cache_duration_days = -1,    -- Cache süresiz geçerli! 
        max_characters = 20,         -- Maksimum kaç karakter gösterilsin?
    }
}
