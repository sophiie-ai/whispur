import Foundation
import Security

/// Keys for values stored in the macOS Keychain.
enum KeychainKey: String, CaseIterable {
    case openaiAPIKey = "openai-api-key"
    /// Optional. Lets OpenAI cleanup use a different key than speech.
    case openaiCleanupAPIKey = "openai-cleanup-api-key"
    case anthropicAPIKey = "anthropic-api-key"
    case groqAPIKey = "groq-api-key"
    case cerebrasAPIKey = "cerebras-api-key"
    case deepgramAPIKey = "deepgram-api-key"
    case elevenlabsAPIKey = "elevenlabs-api-key"
    case mistralAPIKey = "mistral-api-key"
    case metaAPIKey = "meta-api-key"
    case awsBedrockAPIKey = "aws-bedrock-api-key"
    case awsRegion = "aws-region"

    var displayName: String {
        switch self {
        case .openaiAPIKey: "OpenAI API Key"
        case .openaiCleanupAPIKey: "OpenAI Cleanup API Key"
        case .anthropicAPIKey: "Anthropic API Key"
        case .groqAPIKey: "Groq API Key"
        case .cerebrasAPIKey: "Cerebras API Key"
        case .deepgramAPIKey: "Deepgram API Key"
        case .elevenlabsAPIKey: "ElevenLabs API Key"
        case .mistralAPIKey: "Mistral API Key"
        case .metaAPIKey: "Meta API Key"
        case .awsBedrockAPIKey: "Bedrock API Key"
        case .awsRegion: "AWS Region"
        }
    }

    /// The shared key used when this one isn't saved. A saved key that can't
    /// be read never falls back: the shared key belongs to another service.
    var fallback: KeychainKey? {
        self == .openaiCleanupAPIKey ? .openaiAPIKey : nil
    }
}

/// Manages secure storage of API keys in the macOS Keychain.
final class KeychainManager {
    static let shared = KeychainManager()

    private let service = "ai.sophiie.whispur"

    private init() {}

    // MARK: - CRUD

    func get(_ key: KeychainKey) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// Whether an item is stored, without asking for its secret, so this
    /// never prompts for access. Only "not found" counts as missing.
    func exists(_ key: KeychainKey) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) != errSecItemNotFound
    }

    /// Updates the stored item, or adds one when there is none, so a failed
    /// save keeps the old value.
    @discardableResult
    func set(_ key: KeychainKey, value: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked,
        ]

        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
        }
        return status == errSecSuccess
    }

    @discardableResult
    func delete(_ key: KeychainKey) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
        ]

        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

extension SecretStore {
    func has(_ key: KeychainKey) -> Bool {
        get(key) != nil
    }

    /// The secret to use for `key`: its own, or its fallback's when `key` is
    /// confirmed missing. `nil` when `key` is stored but can't be read.
    func secretInUse(_ key: KeychainKey) -> String? {
        if let own = get(key) { return own }
        guard let fallback = key.fallback, !exists(key) else { return nil }
        return get(fallback)
    }

    /// Check if all required keys for a provider are configured.
    func hasKeysFor(stt provider: STTProviderID) -> Bool {
        provider.keychainKeys.allSatisfy { secretInUse($0) != nil }
    }

    func hasKeysFor(llm provider: LLMProviderID) -> Bool {
        provider.keychainKeys.allSatisfy { secretInUse($0) != nil }
    }
}
