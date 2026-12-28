import XCTest
@testable import Whispur

/// In-memory stand-in for the Keychain so tests never touch real items.
final class InMemorySecretStore: SecretStore {
    var values: [KeychainKey: String] = [:]
    var failsWrites = false
    /// Stored keys whose value can't be read, like a denied access prompt.
    var unreadable: Set<KeychainKey> = []

    func get(_ key: KeychainKey) -> String? { unreadable.contains(key) ? nil : values[key] }

    func exists(_ key: KeychainKey) -> Bool { values[key] != nil }

    func set(_ key: KeychainKey, value: String) -> Bool {
        guard !failsWrites else { return false }
        values[key] = value
        return true
    }

    func delete(_ key: KeychainKey) -> Bool {
        values[key] = nil
        return true
    }
}

final class ProviderSetupTests: XCTestCase {

    // MARK: - Masking

    func testMaskShowsOnlyLastFourCharacters() {
        XCTAssertEqual(KeyMasking.masked("sk-proj-1234567890abcd"), "••••••••abcd")
        XCTAssertEqual(KeyMasking.masked("  gsk_abcdefghijklWXYZ \n"), "••••••••WXYZ")
    }

    func testMaskHidesShortValuesEntirely() {
        XCTAssertEqual(KeyMasking.masked("short-key"), "••••••••")
        XCTAssertEqual(KeyMasking.masked(""), "••••••••")
    }

    // MARK: - Commit rules

    func testCommittableValueTrimsAndSkipsEmptyOrUnchanged() {
        XCTAssertEqual(KeyEntryCommitPolicy.committableValue(draft: "  abc  ", stored: nil), "abc")
        XCTAssertNil(KeyEntryCommitPolicy.committableValue(draft: "   ", stored: nil))
        XCTAssertNil(KeyEntryCommitPolicy.committableValue(draft: "abc", stored: "abc"))
        XCTAssertEqual(KeyEntryCommitPolicy.committableValue(draft: "abd", stored: "abc"), "abd")
    }

    func testPasteDetectionIgnoresTyping() {
        XCTAssertFalse(KeyEntryCommitPolicy.isLikelyPaste(previous: "sk-", current: "sk-a"))
        XCTAssertFalse(KeyEntryCommitPolicy.isLikelyPaste(previous: "sk-abcdef", current: "sk-abcde"))
        XCTAssertTrue(KeyEntryCommitPolicy.isLikelyPaste(previous: "", current: "sk-1234567890"))
    }

    // MARK: - Status

    func testStatusDerivation() {
        XCTAssertEqual(ProviderSetupStatus.derive(requiredKeys: [], has: { _ in false }), .ready)
        XCTAssertEqual(ProviderSetupStatus.derive(requiredKeys: [.groqAPIKey], has: { _ in false }), .needsKey)
        XCTAssertEqual(ProviderSetupStatus.derive(requiredKeys: [.groqAPIKey], has: { _ in true }), .ready)
        XCTAssertEqual(
            ProviderSetupStatus.derive(requiredKeys: [.awsBedrockAPIKey, .awsRegion], has: { $0 == .awsBedrockAPIKey }),
            .needsRegion
        )
        XCTAssertEqual(
            ProviderSetupStatus.derive(requiredKeys: [.awsBedrockAPIKey, .awsRegion], has: { $0 == .awsRegion }),
            .needsKey
        )
    }

    func testReadinessNamesWhatIsMissing() {
        let incomplete = SettingsReadiness.derive(
            microphoneGranted: false,
            accessibilityGranted: true,
            speechProviderName: "Deepgram",
            speechStatus: .needsKey,
            cleanupEnabled: true,
            cleanupProviderName: "Groq",
            cleanupStatus: .ready
        )
        XCTAssertEqual(incomplete.tone, .incomplete)
        XCTAssertEqual(incomplete.headline, "Setup incomplete")
        XCTAssertEqual(incomplete.detail, "Needs microphone access and Deepgram key.")

        let readyWithoutCleanup = SettingsReadiness.derive(
            microphoneGranted: true,
            accessibilityGranted: true,
            speechProviderName: "Apple (on-device)",
            speechStatus: .ready,
            cleanupEnabled: true,
            cleanupProviderName: "Anthropic Claude",
            cleanupStatus: .needsKey
        )
        XCTAssertEqual(readyWithoutCleanup.tone, .ready)
        XCTAssertEqual(readyWithoutCleanup.detail, "Cleanup is off until Anthropic Claude has a key.")

        XCTAssertEqual(SettingsReadiness.listPhrase(["a", "b", "c"]), "a, b, and c")
    }

    func testUserFacingStringsHaveNoEmDashes() {
        let readiness = SettingsReadiness.derive(
            microphoneGranted: false, accessibilityGranted: false,
            speechProviderName: "X", speechStatus: .needsRegion,
            cleanupEnabled: true,
            cleanupProviderName: "Y", cleanupStatus: .needsKey
        )
        var strings = [readiness.headline, readiness.detail]
        strings += SettingsTab.allCases.flatMap { [$0.title, $0.summary] }
        strings += STTProviderID.allCases.map(\.setupDescriptor.note)
        strings += LLMProviderID.allCases.map(\.setupDescriptor.note)
        strings += KeychainKey.allCases.map(\.placeholder)
        for string in strings {
            XCTAssertFalse(string.contains("\u{2014}"), "Em dash in: \(string)")
        }
    }

    // MARK: - Credentials

    @MainActor
    func testCredentialsSaveMaskRemoveAndNotify() {
        let store = InMemorySecretStore()
        let credentials = ProviderCredentials(store: store)
        var changes = 0
        credentials.onChange = { changes += 1 }

        XCTAssertFalse(credentials.has(.openaiAPIKey))
        XCTAssertTrue(credentials.save(.openaiAPIKey, draft: " sk-proj-1234567890wxyz "))
        XCTAssertEqual(store.values[.openaiAPIKey], "sk-proj-1234567890wxyz")
        XCTAssertEqual(credentials.displayValue(.openaiAPIKey), "••••••••wxyz")
        XCTAssertEqual(changes, 1)

        XCTAssertFalse(credentials.save(.openaiAPIKey, draft: "sk-proj-1234567890wxyz"), "Unchanged value must not rewrite")
        XCTAssertEqual(changes, 1)

        credentials.remove(.openaiAPIKey)
        XCTAssertNil(store.values[.openaiAPIKey])
        XCTAssertFalse(credentials.has(.openaiAPIKey))
        XCTAssertEqual(changes, 2)
    }

    @MainActor
    func testRegionIsShownPlainAndFailedWritesReportFalse() {
        let store = InMemorySecretStore()
        let credentials = ProviderCredentials(store: store)
        XCTAssertTrue(credentials.save(.awsRegion, draft: "us-west-2"))
        XCTAssertEqual(credentials.displayValue(.awsRegion), "us-west-2")

        store.failsWrites = true
        XCTAssertFalse(credentials.save(.groqAPIKey, draft: "gsk_1234567890abcd"))
        XCTAssertFalse(credentials.has(.groqAPIKey))
    }

    // MARK: - OpenAI cleanup key

    private static let speechKey = "sk-speech-0000000000aaaa"
    private static let cleanupKey = "sk-cleanup-000000000bbbb"

    /// Which key each side of the registry uses, for every mix of saved keys.
    @MainActor
    func testRegistryUsesTheCleanupKeyThenTheSharedOne() throws {
        let rows: [(speech: String?, cleanup: String?, usedForCleanup: String?)] = [
            (Self.speechKey, Self.cleanupKey, Self.cleanupKey),
            (Self.speechKey, nil, Self.speechKey),
            (nil, Self.cleanupKey, Self.cleanupKey),
            (nil, nil, nil),
        ]
        let requestLog = ProviderRequestLog(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("requests-\(UUID().uuidString).json"))
        for row in rows {
            let store = InMemorySecretStore()
            store.values[.openaiAPIKey] = row.speech
            store.values[.openaiCleanupAPIKey] = row.cleanup
            let registry = ProviderRegistry(keychain: store, httpClient: ProviderHTTPClient(requestLog: requestLog))

            XCTAssertEqual(Self.apiKey(of: registry.makeLLMProvider(for: .openai)), row.usedForCleanup)
            XCTAssertEqual(Self.apiKey(of: registry.makeSTTProvider(for: .openai)), row.speech, "Speech only uses the shared key")
            XCTAssertEqual(store.hasKeysFor(llm: .openai), row.usedForCleanup != nil)
            XCTAssertEqual(store.hasKeysFor(stt: .openai), row.speech != nil)
        }
    }

    /// A saved cleanup key that can't be read must not hand the shared key
    /// to the cleanup service.
    @MainActor
    func testUnreadableCleanupKeyNeverFallsBackToTheSharedKey() throws {
        let store = InMemorySecretStore()
        store.values = [.openaiAPIKey: Self.speechKey, .openaiCleanupAPIKey: Self.cleanupKey]
        store.unreadable = [.openaiCleanupAPIKey]
        let requestLog = ProviderRequestLog(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("requests-\(UUID().uuidString).json"))
        let registry = ProviderRegistry(keychain: store, httpClient: ProviderHTTPClient(requestLog: requestLog))
        XCTAssertNil(registry.makeLLMProvider(for: .openai))
        XCTAssertFalse(store.hasKeysFor(llm: .openai))
        XCTAssertEqual(Self.apiKey(of: registry.makeSTTProvider(for: .openai)), Self.speechKey, "Speech is unaffected")

        let credentials = ProviderCredentials(store: store)
        let check = try XCTUnwrap(ProviderKeyCheck.forCleanup(.openai))
        XCTAssertNil(ProviderKeyTester.secret(for: check, credentials: credentials))
        XCTAssertEqual(credentials.status(for: LLMProviderID.openai.setupDescriptor.keys), .needsKey)
        XCTAssertEqual(credentials.status(for: STTProviderID.openai.setupDescriptor.keys), .ready)
        let note = try XCTUnwrap(credentials.sourceNote(for: .openaiCleanupAPIKey))
        XCTAssertFalse(note.contains("Using the key shared"), note)

        // Removing it confirms it's missing, so the shared key applies again.
        credentials.remove(.openaiCleanupAPIKey)
        XCTAssertEqual(credentials.keyInUse(.openaiCleanupAPIKey), .openaiAPIKey)
        XCTAssertEqual(Self.apiKey(of: registry.makeLLMProvider(for: .openai)), Self.speechKey)
    }

    private static func apiKey(of provider: Any?) -> String? {
        provider.flatMap { Mirror(reflecting: $0).descendant("apiKey") as? String }
    }

    @MainActor
    func testCleanupKeyChangesNeverTouchTheSharedKey() {
        let store = InMemorySecretStore()
        store.values[.openaiAPIKey] = Self.speechKey
        let credentials = ProviderCredentials(store: store)
        let cleanupKeys = LLMProviderID.openai.setupDescriptor.keys
        XCTAssertEqual(cleanupKeys, [.openaiCleanupAPIKey], "The cleanup panel only edits the cleanup key")

        XCTAssertEqual(credentials.status(for: cleanupKeys), .ready)
        XCTAssertEqual(credentials.keyInUse(.openaiCleanupAPIKey), .openaiAPIKey)
        XCTAssertEqual(credentials.sourceNote(for: .openaiCleanupAPIKey)?.contains("••••••••aaaa"), true)

        XCTAssertTrue(credentials.save(.openaiCleanupAPIKey, draft: Self.cleanupKey))
        XCTAssertEqual(credentials.keyInUse(.openaiCleanupAPIKey), .openaiCleanupAPIKey)
        XCTAssertEqual(store.values[.openaiAPIKey], Self.speechKey)

        credentials.remove(.openaiCleanupAPIKey)
        XCTAssertEqual(credentials.keyInUse(.openaiCleanupAPIKey), .openaiAPIKey)
        XCTAssertEqual(store.values, [.openaiAPIKey: Self.speechKey])
    }

    @MainActor
    func testFailedReplaceKeepsTheOldKeyAndSettingsMatchTheStore() {
        let store = InMemorySecretStore()
        store.values = [.openaiAPIKey: Self.speechKey, .openaiCleanupAPIKey: Self.cleanupKey]
        let credentials = ProviderCredentials(store: store)
        XCTAssertEqual(credentials.displayValue(.openaiCleanupAPIKey), "••••••••bbbb")

        store.failsWrites = true
        XCTAssertFalse(credentials.save(.openaiCleanupAPIKey, draft: "sk-cleanup-000000000cccc"))
        XCTAssertEqual(store.secretInUse(.openaiCleanupAPIKey), Self.cleanupKey)
        XCTAssertEqual(credentials.displayValue(.openaiCleanupAPIKey), "••••••••bbbb")

        // Had the item gone missing meanwhile, Settings must not show it.
        store.values[.openaiCleanupAPIKey] = nil
        XCTAssertFalse(credentials.save(.openaiCleanupAPIKey, draft: "sk-cleanup-000000000cccc"))
        XCTAssertEqual(credentials.keyInUse(.openaiCleanupAPIKey), .openaiAPIKey)
    }

    @MainActor
    func testCleanupOnlyKeyLeavesSpeechNeedingAKey() {
        let store = InMemorySecretStore()
        store.values[.openaiCleanupAPIKey] = Self.cleanupKey
        let credentials = ProviderCredentials(store: store)
        XCTAssertEqual(credentials.status(for: LLMProviderID.openai.setupDescriptor.keys), .ready)
        XCTAssertEqual(credentials.status(for: STTProviderID.openai.setupDescriptor.keys), .needsKey)
    }

    /// "Test Key" for cleanup sends the key cleanup would use.
    @MainActor
    func testCleanupKeyCheckSendsTheKeyInUse() throws {
        let check = try XCTUnwrap(ProviderKeyCheck.forCleanup(.openai))
        let store = InMemorySecretStore()
        store.values[.openaiAPIKey] = Self.speechKey
        let credentials = ProviderCredentials(store: store)
        XCTAssertEqual(ProviderKeyTester.secret(for: check, credentials: credentials), Self.speechKey)
        credentials.save(.openaiCleanupAPIKey, draft: Self.cleanupKey)
        XCTAssertEqual(ProviderKeyTester.secret(for: check, credentials: credentials), Self.cleanupKey)
    }

    @MainActor
    func testKeyChangesClearOnlyTheResultsThatMayUseThem() {
        let results: [String: ProviderKeyTestState] = [
            "stt.openai": .passed("ok"), "llm.openai": .passed("ok"), "llm.groq": .passed("ok"),
        ]
        let shared = ProviderKeyTester(requestLog: nil, results: results)
        shared.invalidate(key: .openaiAPIKey)
        XCTAssertEqual(Set(shared.results.keys), ["llm.groq"], "Cleanup may have tested the shared key")

        let cleanup = ProviderKeyTester(requestLog: nil, results: results)
        cleanup.invalidate(key: .openaiCleanupAPIKey)
        XCTAssertEqual(Set(cleanup.results.keys), ["stt.openai", "llm.groq"])
    }

    // MARK: - Key checks

    func testKeyChecksAreReadOnlyGets() {
        let checks = STTProviderID.allCases.compactMap(ProviderKeyCheck.forSpeech)
            + LLMProviderID.allCases.compactMap(ProviderKeyCheck.forCleanup)
        XCTAssertEqual(checks.count, 10, "Apple and Bedrock have no key check")
        for check in checks {
            let request = check.makeRequest(secret: "secret", baseURLOverride: { _ in nil })
            XCTAssertEqual(request?.httpMethod, "GET", check.providerID)
            XCTAssertNil(request?.httpBody, check.providerID)
        }
        XCTAssertNil(ProviderKeyCheck.forSpeech(.apple))
        XCTAssertNil(ProviderKeyCheck.forCleanup(.bedrock))
    }

    func testKeyCheckEndpointsAndAuthHeaders() throws {
        let anthropic = try XCTUnwrap(ProviderKeyCheck.forCleanup(.anthropic)?.makeRequest(secret: "k", baseURLOverride: { _ in nil }))
        XCTAssertEqual(anthropic.url?.absoluteString, "https://api.anthropic.com/v1/models?limit=1")
        XCTAssertEqual(anthropic.value(forHTTPHeaderField: "x-api-key"), "k")
        XCTAssertNotNil(anthropic.value(forHTTPHeaderField: "anthropic-version"))

        let deepgram = try XCTUnwrap(ProviderKeyCheck.forSpeech(.deepgram)?.makeRequest(secret: "k", baseURLOverride: { _ in nil }))
        XCTAssertEqual(deepgram.url?.absoluteString, "https://api.deepgram.com/v1/projects")
        XCTAssertEqual(deepgram.value(forHTTPHeaderField: "Authorization"), "Token k")

        let elevenLabs = try XCTUnwrap(ProviderKeyCheck.forSpeech(.elevenlabs)?.makeRequest(secret: "k", baseURLOverride: { _ in nil }))
        XCTAssertEqual(elevenLabs.url?.absoluteString, "https://api.elevenlabs.io/v1/user")
        XCTAssertEqual(elevenLabs.value(forHTTPHeaderField: "xi-api-key"), "k")

        let groq = try XCTUnwrap(ProviderKeyCheck.forSpeech(.groqWhisper)?.makeRequest(secret: "k", baseURLOverride: { _ in nil }))
        XCTAssertEqual(groq.url?.absoluteString, "https://api.groq.com/openai/v1/models")
        XCTAssertEqual(groq.value(forHTTPHeaderField: "Authorization"), "Bearer k")

        let cerebras = try XCTUnwrap(ProviderKeyCheck.forCleanup(.cerebras)?.makeRequest(secret: "k", baseURLOverride: { _ in nil }))
        XCTAssertEqual(cerebras.url?.absoluteString, "https://api.cerebras.ai/v1/models")
        XCTAssertEqual(cerebras.value(forHTTPHeaderField: "Authorization"), "Bearer k")

        let mistral = try XCTUnwrap(ProviderKeyCheck.forSpeech(.mistral)?.makeRequest(secret: "k", baseURLOverride: { _ in nil }))
        XCTAssertEqual(mistral.url?.absoluteString, "https://api.mistral.ai/v1/models")
        XCTAssertEqual(mistral.value(forHTTPHeaderField: "Authorization"), "Bearer k")

        let meta = try XCTUnwrap(ProviderKeyCheck.forSpeech(.metaMuse)?.makeRequest(secret: "k", baseURLOverride: { _ in nil }))
        XCTAssertEqual(meta.url?.absoluteString, "https://api.meta.ai/v1/models")
        XCTAssertEqual(meta.value(forHTTPHeaderField: "Authorization"), "Bearer k")
    }

    func testOpenAIKeyCheckFollowsTheSectionBaseURLOverride() throws {
        let overrides = ["openaiSTTBaseURL": "https://gateway.example.com/v1", "openaiLLMBaseURL": "https://llm.example.com/v1"]
        let stt = try XCTUnwrap(ProviderKeyCheck.forSpeech(.openai)?.makeRequest(secret: "k", baseURLOverride: { overrides[$0] }))
        XCTAssertEqual(stt.url?.absoluteString, "https://gateway.example.com/v1/models")
        let llm = try XCTUnwrap(ProviderKeyCheck.forCleanup(.openai)?.makeRequest(secret: "k", baseURLOverride: { overrides[$0] }))
        XCTAssertEqual(llm.url?.absoluteString, "https://llm.example.com/v1/models")
        let fallback = try XCTUnwrap(ProviderKeyCheck.forCleanup(.openai)?.makeRequest(secret: "k", baseURLOverride: { _ in nil }))
        XCTAssertEqual(fallback.url?.absoluteString, "https://api.openai.com/v1/models")
    }

    func testDeepgramKeyCheckIsUnavailableWithACustomBaseURL() throws {
        let deepgram = try XCTUnwrap(ProviderKeyCheck.forSpeech(.deepgram))
        XCTAssertNil(deepgram.makeRequest(secret: "k", baseURLOverride: { _ in "https://speech.example.com/v1" }))

        XCTAssertTrue(deepgram.isAvailable(customBaseURL: nil))
        XCTAssertTrue(deepgram.isAvailable(customBaseURL: "  "))
        XCTAssertFalse(deepgram.isAvailable(customBaseURL: "https://speech.example.com/v1"))
        XCTAssertFalse(deepgram.isAvailable(customBaseURL: "speech.example.com/v1"), "A mistyped URL still means the key isn't Deepgram's")

        let openai = try XCTUnwrap(ProviderKeyCheck.forSpeech(.openai))
        XCTAssertTrue(openai.isAvailable(customBaseURL: "https://speech.example.com/v1"), "Only Deepgram's check depends on its base URL")
    }

    func testKeyCheckOutcomeUsesProviderMessage() {
        XCTAssertEqual(ProviderKeyCheck.outcome(statusCode: 200, providerMessage: nil, providerName: "Groq"), .passed("Groq accepted this key."))
        XCTAssertEqual(
            ProviderKeyCheck.outcome(statusCode: 401, providerMessage: "Invalid API Key", providerName: "Groq"),
            .failed("HTTP 401: Invalid API Key")
        )
        XCTAssertEqual(
            ProviderKeyCheck.outcome(statusCode: 403, providerMessage: "  ", providerName: "Groq"),
            .failed("HTTP 403: The provider rejected this key.")
        )
    }

    func testBaseURLNormalizationMatchesRegistry() {
        XCTAssertEqual(ProviderRegistry.normalizedBaseURL(" https://x.example.com/v1/ "), "https://x.example.com/v1")
        XCTAssertNil(ProviderRegistry.normalizedBaseURL("ftp://x.example.com"))
        XCTAssertNil(ProviderRegistry.normalizedBaseURL("   "))
    }
}
