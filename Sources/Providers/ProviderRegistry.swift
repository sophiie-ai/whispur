import Foundation

/// Factory that creates provider instances from their IDs.
///
/// The registry reads API keys from the Keychain and instantiates
/// the appropriate provider. Returns nil if required keys are missing.
final class ProviderRegistry {
    private let keychain: SecretStore
    private let httpClient: ProviderHTTPClient

    init(
        keychain: SecretStore = KeychainManager.shared,
        httpClient: ProviderHTTPClient
    ) {
        self.keychain = keychain
        self.httpClient = httpClient
    }

    // MARK: - STT

    func makeSTTProvider(for id: STTProviderID) -> (any STTProvider)? {
        switch id {
        case .openai:
            guard let key = keychain.get(.openaiAPIKey) else { return nil }
            return OpenAISTT(
                apiKey: key,
                httpClient: httpClient,
                baseURL: Self.baseURLOverride(forKey: "openaiSTTBaseURL") ?? OpenAISTT.defaultBaseURL,
                model: Self.sttModel(for: id) ?? OpenAISTT.defaultModel
            )
        case .groqWhisper:
            guard let key = keychain.get(.groqAPIKey) else { return nil }
            return GroqWhisperSTT(
                apiKey: key,
                httpClient: httpClient,
                model: Self.sttModel(for: id) ?? GroqWhisperSTT.defaultModel
            )
        case .deepgram:
            guard let key = keychain.get(.deepgramAPIKey) else { return nil }
            return DeepgramSTT(
                apiKey: key,
                httpClient: httpClient,
                baseURL: Self.baseURLOverride(forKey: DeepgramSTT.baseURLStorageKey) ?? DeepgramSTT.defaultBaseURL,
                model: Self.sttModel(for: id) ?? DeepgramSTT.defaultModel
            )
        case .elevenlabs:
            guard let key = keychain.get(.elevenlabsAPIKey) else { return nil }
            return ElevenLabsSTT(
                apiKey: key,
                httpClient: httpClient,
                model: Self.sttModel(for: id) ?? ElevenLabsSTT.defaultModel
            )
        case .mistral:
            guard let key = keychain.get(.mistralAPIKey) else { return nil }
            return MistralSTT(
                apiKey: key,
                httpClient: httpClient,
                model: Self.sttModel(for: id) ?? MistralSTT.defaultModel
            )
        case .metaMuse:
            guard let key = keychain.get(.metaAPIKey) else { return nil }
            return MetaMuseSTT(apiKey: key, httpClient: httpClient)
        case .apple:
            return AppleSTT()
        case .parakeet:
            return ParakeetSTT()
        }
    }

    /// The selected provider's live-streaming side, when it has one.
    func makeStreamingProvider(for id: STTProviderID) -> (any STTStreamingProvider)? {
        guard id.supportsStreaming else { return nil }
        return makeSTTProvider(for: id) as? any STTStreamingProvider
    }

    /// Returns provider IDs that have their API keys configured.
    func availableSTTProviders() -> [STTProviderID] {
        STTProviderID.allCases.filter { keychain.hasKeysFor(stt: $0) }
    }

    // MARK: - LLM

    func makeLLMProvider(for id: LLMProviderID) -> (any LLMProvider)? {
        switch id {
        case .openai:
            guard let key = keychain.secretInUse(.openaiCleanupAPIKey) else { return nil }
            let baseURL = Self.baseURLOverride(forKey: "openaiLLMBaseURL")
            return OpenAILLM(
                apiKey: key,
                httpClient: httpClient,
                baseURL: baseURL ?? "https://api.openai.com/v1",
                model: Self.modelOverride(for: id)
            )
        case .anthropic:
            guard let key = keychain.get(.anthropicAPIKey) else { return nil }
            return AnthropicLLM(apiKey: key, httpClient: httpClient, model: Self.modelOverride(for: id))
        case .groq:
            guard let key = keychain.get(.groqAPIKey) else { return nil }
            return GroqLLM(apiKey: key, httpClient: httpClient, model: Self.modelOverride(for: id))
        case .cerebras:
            guard let key = keychain.get(.cerebrasAPIKey) else { return nil }
            return CerebrasLLM(apiKey: key, httpClient: httpClient, model: Self.modelOverride(for: id))
        case .bedrock:
            guard let key = keychain.get(.awsBedrockAPIKey),
                  let region = keychain.get(.awsRegion)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !region.isEmpty
            else { return nil }
            return BedrockLLM(apiKey: key, region: region, httpClient: httpClient, modelID: Self.modelOverride(for: id))
        }
    }

    /// Returns provider IDs that have their API keys configured.
    func availableLLMProviders() -> [LLMProviderID] {
        LLMProviderID.allCases.filter { keychain.hasKeysFor(llm: $0) }
    }

    /// Reads a custom base URL from UserDefaults. Trims whitespace and a
    /// trailing slash so callers can append `/chat/completions`, `/listen` etc.
    static func baseURLOverride(forKey key: String) -> String? {
        guard let raw = UserDefaults.standard.string(forKey: key) else { return nil }
        return normalizedBaseURL(raw)
    }

    /// An http(s) base URL without whitespace or a trailing slash, or `nil`
    /// when the value can't be used.
    static func normalizedBaseURL(_ raw: String) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http"
        else { return nil }
        if trimmed.hasSuffix("/") { trimmed.removeLast() }
        return trimmed
    }

    /// The user's custom model for an LLM provider, or its default.
    static func modelOverride(for id: LLMProviderID) -> String {
        textOverride(forKey: id.customModelStorageKey) ?? id.defaultModel
    }

    /// The user's model choice for a speech provider, or its default.
    /// `nil` for providers without a model picker, unless the user typed a
    /// custom model.
    static func sttModel(for id: STTProviderID) -> String? {
        guard let key = id.modelStorageKey ?? id.customModelStorageKey else { return id.defaultModel }
        return textOverride(forKey: key) ?? id.defaultModel
    }

    private static func textOverride(forKey key: String) -> String? {
        guard let raw = UserDefaults.standard.string(forKey: key) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
