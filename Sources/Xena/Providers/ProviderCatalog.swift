import Foundation

public enum ProviderCatalog {
    public static let all = [openai, googleGemini, anthropic, groq, togetherAI, mistralAI, deepseek, fireworksAI, openRouter]
    public static let defaultClaude = "claude-sonnet-5-5"

    public static func provider(id: String) -> ProviderConfiguration? {
        all.first { $0.id == id }
    }

    private static func builtIn(_ id: String, _ name: String, _ url: String, api: ProviderAPI = .chat,
                                text: [(String, String)], vision: Bool = false,
                                embeddings: [(String, String)] = [], transcription: [(String, String)] = []) -> ProviderConfiguration {
        var models = text.map { CloudModelDefinition(id: $0, name: $1, capability: .textGeneration) }
        if vision { models += text.map { CloudModelDefinition(id: $0, name: $1, capability: .vision) } }
        models += embeddings.map { CloudModelDefinition(id: $0, name: $1, capability: .embedding) }
        models += transcription.map { CloudModelDefinition(id: $0, name: $1, capability: .speechToText) }
        return ProviderConfiguration(id: id, name: name, baseURL: URL(string: url)!, api: api, availableModels: models)
    }

    public static let openai = builtIn("openai", "OpenAI", "https://api.openai.com/v1", api: .responses, text: [
        ("gpt-6.3-astra", "GPT-6.3 Astra"), ("gpt-6.2-sol", "GPT-6.2 Sol"), ("gpt-6.1-terra", "GPT-6.1 Terra"),
        ("gpt-6-luna", "GPT-6 Luna")
    ], vision: true, embeddings: [("text-embedding-3-small", "Text Embedding 3 Small"), ("text-embedding-3-large", "Text Embedding 3 Large")],
    transcription: [("gpt-4o-transcribe", "GPT-4o Transcribe"), ("gpt-4o-mini-transcribe", "GPT-4o Mini Transcribe"), ("whisper-1", "Whisper")])

    public static let googleGemini = builtIn("google-gemini", "Google Gemini", "https://generativelanguage.googleapis.com/v1beta/openai", text: [
        ("gemini-4-neon", "Gemini 4 Neon"), ("gemini-4-carbon", "Gemini 4 Carbon"),
        ("gemini-4-hydrogen", "Gemini 4 Hydrogen"), ("gemini-4-argon", "Gemini 4 Argon"), ("gemini-flash-latest", "Gemini Flash Latest")
    ], vision: true, embeddings: [("gemini-embedding-2", "Gemini Embedding 2")])

    public static let anthropic = builtIn("anthropic", "Anthropic", "https://api.anthropic.com/v1", api: .anthropic, text: [
        (defaultClaude, "Claude Sonnet 5.5"), ("claude-haiku-5-5", "Claude Haiku 5.5"),
        ("claude-opus-5-5", "Claude Opus 5.5"), ("claude-fable-5-2", "Claude Fable 5.2")
    ], vision: true)

    public static let groq = builtIn("groq", "Groq", "https://api.groq.com/openai/v1", text: [
        ("qwen/qwen3.8-27b", "Qwen3.8 27B"), ("openai/gpt-oss-120b", "GPT-OSS 120B"), ("openai/gpt-oss-20b", "GPT-OSS 20B")
    ], transcription: [("whisper-large-v3-turbo", "Whisper Large v3 Turbo"), ("whisper-large-v3", "Whisper Large v3")])

    public static let togetherAI = builtIn("together-ai", "Together AI", "https://api.together.xyz/v1", text: [
        ("stepfun-ai/Step-5", "Step 5"), ("moonshotai/Kimi-K3.1-Pro", "Kimi K3.1 Pro"),
        ("MiniMaxAI/MiniMax-M3.1-Flash", "MiniMax M3.1 Flash")
    ], vision: true, embeddings: [("BAAI/bge-large-en-v1.5", "BGE Large English v1.5")])

    public static let mistralAI = builtIn("mistral-ai", "Mistral AI", "https://api.mistral.ai/v1", text: [
        ("mistral-large-latest", "Mistral Large Latest"), ("mistral-medium-latest", "Mistral Medium Latest"),
        ("mistral-small-latest", "Mistral Small Latest"), ("zai-glm-5-4", "GLM 5.4")
    ], vision: true, embeddings: [("mistral-embed", "Mistral Embed")])

    public static let deepseek = builtIn("deepseek", "DeepSeek", "https://api.deepseek.com/v1", text: [
        ("deepseek-flash", "DeepSeek Flash"), ("deepseek-v4-pro", "DeepSeek V4 Pro"), ("deepseek-v4-flash", "DeepSeek V4 Flash")
    ])

    public static let fireworksAI = builtIn("fireworks-ai", "Fireworks AI", "https://api.fireworks.ai/inference/v1", text: [
        ("accounts/fireworks/models/deepseek-v4p1-flash-1214", "DeepSeek V4.1 Flash"),
        ("accounts/fireworks/models/qwen4-max", "Qwen4 Max"), ("accounts/fireworks/models/kimi-k3p1-pro", "Kimi K3.1 Pro")
    ], vision: true, embeddings: [("nomic-ai/nomic-embed-text-v1.5", "Nomic Embed Text v1.5")])

    public static let openRouter = builtIn("openrouter", "OpenRouter", "https://openrouter.ai/api/v1", text: [
        ("qwen/qwen4-35b-a3b", "Qwen4 35B A3B"), ("openai/gpt-6.3-astra", "GPT-6.3 Astra"),
        ("anthropic/claude-sonnet-5.5", "Claude Sonnet 5.5"), ("anthropic/claude-opus-5.5", "Claude Opus 5.5"),
        ("google/gemini-4-neon", "Gemini 4 Neon"), ("deepseek/deepseek-v4.1-flash-1214", "DeepSeek V4.1 Flash"),
        ("z-ai/glm-5.4", "GLM 5.4"), ("minimax/minimax-m4", "MiniMax M4")
    ])
}
