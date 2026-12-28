import XCTest
@testable import Whispur

final class STTProviderTests: XCTestCase {

    // MARK: - OpenAI request shape

    func testGPTTranscribeSendsKeywordsAndLanguages() {
        let fields = OpenAISTT.formFields(
            model: "gpt-transcribe",
            language: .single(code: "fr-FR"),
            vocabulary: ["Whispur", "  Kubernetes ", ""]
        )
        XCTAssertEqual(fields, [
            MultipartFormField(name: "model", value: "gpt-transcribe"),
            MultipartFormField(name: "languages[]", value: "fr"),
            MultipartFormField(name: "keywords[]", value: "Whispur"),
            MultipartFormField(name: "keywords[]", value: "Kubernetes"),
        ])
        XCTAssertFalse(fields.contains { $0.name == "language" || $0.name == "prompt" || $0.name == "response_format" })
    }

    func testGPTTranscribeAutoLanguageSendsNoLanguageHint() {
        let fields = OpenAISTT.formFields(model: "gpt-transcribe", language: .auto, vocabulary: [])
        XCTAssertEqual(fields, [MultipartFormField(name: "model", value: "gpt-transcribe")])
    }

    func testOlderModelsKeepLanguageAndPrompt() {
        for model in ["whisper-1", "gpt-4o-transcribe", "my-gateway-model"] {
            let fields = OpenAISTT.formFields(model: model, language: .single(code: "en-US"), vocabulary: ["Whispur", "Sophiie"])
            XCTAssertEqual(fields, [
                MultipartFormField(name: "model", value: model),
                MultipartFormField(name: "language", value: "en"),
                MultipartFormField(name: "prompt", value: "Whispur, Sophiie"),
            ], model)
        }
    }

    func testKeywordsDropCharactersThatFailTheRequest() {
        let keywords = OpenAISTT.keywords(from: ["<b>Acme</b>", "two\nlines", "\r\n"] + (0 ..< 80).map { "term\($0)" })
        XCTAssertEqual(keywords.first, "bAcme/b")
        XCTAssertEqual(keywords[1], "twolines")
        XCTAssertEqual(keywords.count, OpenAISTT.maxKeywords)
        XCTAssertFalse(keywords.contains { $0.contains("<") || $0.contains(">") || $0.contains("\n") })
    }

    func testOpenAITranscriptParsesJSONAndPlainText() {
        XCTAssertEqual(OpenAISTT.parseTranscript(Data(#"{"text":" Hello there. ","languages":["en"]}"#.utf8)), "Hello there.")
        XCTAssertEqual(OpenAISTT.parseTranscript(Data(" plain body \n".utf8)), "plain body")
        XCTAssertEqual(OpenAISTT.parseTranscript(Data(#"{"usage":{}}"#.utf8)), "")
    }

    // MARK: - Models

    func testSpeechModelDefaults() {
        XCTAssertEqual(STTProviderID.openai.defaultModel, "gpt-transcribe")
        XCTAssertEqual(STTProviderID.groqWhisper.defaultModel, "whisper-large-v3")
        XCTAssertTrue(STTProviderID.groqWhisper.modelOptions.contains { $0.id == "whisper-large-v3-turbo" })
        XCTAssertTrue(STTProviderID.openai.modelOptions.contains { $0.id == "whisper-1" })
        XCTAssertEqual(STTProviderID.openai.modelStorageKey, "openaiSTTModel", "Existing custom models must keep working")
        XCTAssertEqual(STTProviderID.openai.displayName, "OpenAI")
    }

    func testSpeechModelStorageKeysAreUnique() {
        let keys = STTProviderID.allCases.flatMap { [$0.modelStorageKey, $0.customModelStorageKey].compactMap { $0 } }
        XCTAssertEqual(keys.count, Set(keys).count)
        for provider in STTProviderID.allCases {
            XCTAssertEqual(provider.modelStorageKey == nil, provider.modelOptions.isEmpty, provider.rawValue)
        }
    }

    func testSpeechModelResolutionFollowsTheDefaultUntilChosen() {
        let defaults = UserDefaults.standard
        for provider in STTProviderID.allCases {
            guard let key = provider.modelStorageKey ?? provider.customModelStorageKey else {
                XCTAssertNil(ProviderRegistry.sttModel(for: provider))
                continue
            }
            let saved = defaults.object(forKey: key)
            defer { defaults.set(saved, forKey: key) }

            defaults.removeObject(forKey: key)
            XCTAssertEqual(ProviderRegistry.sttModel(for: provider), provider.defaultModel)
            defaults.set("   ", forKey: key)
            XCTAssertEqual(ProviderRegistry.sttModel(for: provider), provider.defaultModel)
            defaults.set(" whisper-1 ", forKey: key)
            XCTAssertEqual(ProviderRegistry.sttModel(for: provider), "whisper-1")
        }
    }

    func testModelPickerIsOnlyOfferedWithChoices() {
        XCTAssertEqual(STTProviderID.openai.setupDescriptor.modelPicker?.defaultModel, "gpt-transcribe")
        XCTAssertEqual(STTProviderID.groqWhisper.setupDescriptor.modelPicker?.storageKey, "groqWhisperSTTModel")
        XCTAssertNil(STTProviderID.apple.setupDescriptor.modelPicker)
        XCTAssertNil(STTProviderID.deepgram.setupDescriptor.modelPicker)
    }

    // MARK: - Deepgram

    func testDeepgramRequestIsUnchangedWithoutOverrides() async throws {
        let request = try await deepgramRequest(baseURL: nil, model: nil)
        let url = "https://api.deepgram.com/v1/listen?model=nova-3&smart_format=true&punctuate=true&keyterm=Whispur&language=en-US"
        XCTAssertEqual(request.url?.absoluteString, url)
        let blank = try await deepgramRequest(baseURL: "  ", model: "  ")
        XCTAssertEqual(blank.url?.absoluteString, url)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Token test-key")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "audio/wav")
    }

    func testDeepgramUsesTheCustomBaseURLAndModel() async throws {
        let request = try await deepgramRequest(baseURL: " https://speech.example.com/v1/ ", model: " green-s ")
        XCTAssertEqual(
            request.url?.absoluteString,
            "https://speech.example.com/v1/listen?model=green-s&smart_format=true&punctuate=true&keyterm=Whispur&language=en-US"
        )
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Token test-key")
    }

    func testDeepgramBaseURLFromTheCustomSetting() {
        for blank in [nil, "", "  \n"] {
            XCTAssertEqual(DeepgramSTT.baseURL(custom: blank), DeepgramSTT.defaultBaseURL)
        }
        for text in [
            "https://speech.example.com/v1",
            "https://speech.example.com/v1/listen",
            " https://speech.example.com/v1/listen/ ",
            "https://speech.example.com/v1/listen?model=green-s",
        ] {
            XCTAssertEqual(DeepgramSTT.baseURL(custom: text), "https://speech.example.com/v1", text)
        }
        XCTAssertEqual(DeepgramSTT.baseURL(custom: "https://x.example.com/listen/listen"), "https://x.example.com/listen", "Only one is stripped")
        for text in ["speech.example.com/v1", "ftp://speech.example.com", "https://", "https:/v1", "nonsense"] {
            XCTAssertNil(DeepgramSTT.baseURL(custom: text), text)
        }
    }

    func testBaseURLWarningSaysWhatEachProviderDoes() throws {
        let deepgram = try XCTUnwrap(STTProviderID.deepgram.setupDescriptor.overrides.first)
        let openai = try XCTUnwrap(STTProviderID.openai.setupDescriptor.overrides.first)
        XCTAssertEqual(
            deepgram.warning(for: "speech.example.com/v1"),
            "Not a valid URL, so dictation with Deepgram won't work. It needs to start with https://."
        )
        XCTAssertEqual(openai.warning(for: "speech.example.com/v1"), "Not an http or https URL, so Whispur keeps using the default.")
        for field in [deepgram, openai] {
            XCTAssertNil(field.warning(for: "  "))
            XCTAssertNil(field.warning(for: "https://speech.example.com/v1"))
        }
    }

    func testDeepgramOffersCustomFieldsWithoutAPicker() {
        let descriptor = STTProviderID.deepgram.setupDescriptor
        XCTAssertNil(descriptor.modelPicker)
        XCTAssertEqual(descriptor.overrides.map(\.storageKey), [DeepgramSTT.baseURLStorageKey, STTProviderID.deepgram.customModelStorageKey])
        XCTAssertEqual(descriptor.overrides.map(\.defaultValue), ["https://api.deepgram.com/v1", "nova-3"])
    }

    /// The request the registry's Deepgram provider sends with these
    /// settings. Nothing leaves the Mac: `DeepgramStub` answers it.
    private func deepgramRequest(baseURL: String?, model: String?) async throws -> URLRequest {
        let defaults = UserDefaults.standard
        let settings = [DeepgramSTT.baseURLStorageKey: baseURL, "deepgramSTTModel": model]
        let saved = settings.keys.map { ($0, defaults.object(forKey: $0)) }
        defer { for (key, value) in saved { defaults.set(value, forKey: key) } }
        for (key, value) in settings { defaults.set(value, forKey: key) }

        // Not real audio, so it is uploaded as is.
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("deepgram-\(UUID().uuidString).wav")
        try Data("audio".utf8).write(to: audio)
        defer { try? FileManager.default.removeItem(at: audio) }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DeepgramStub.self]
        let log = await ProviderRequestLog(fileURL: audio.appendingPathExtension("json"))
        defer { try? FileManager.default.removeItem(at: audio.appendingPathExtension("json")) }
        let keys = InMemorySecretStore()
        keys.values[.deepgramAPIKey] = "test-key"
        let registry = ProviderRegistry(
            keychain: keys,
            httpClient: ProviderHTTPClient(session: URLSession(configuration: configuration), requestLog: log)
        )

        DeepgramStub.lastRequest = nil
        let provider = try XCTUnwrap(registry.makeSTTProvider(for: .deepgram))
        let text = try await provider.transcribe(fileURL: audio, language: .single(code: "en-US"), vocabulary: ["Whispur"])
        XCTAssertEqual(text, "Hello there.")
        return try XCTUnwrap(DeepgramStub.lastRequest)
    }

    // MARK: - Mistral

    func testMistralSendsOneContextBiasFieldPerTerm() {
        let fields = MistralSTT.formFields(
            model: "voxtral-mini-transcribe-3",
            language: .single(code: "es-MX"),
            vocabulary: ["Whispur", " ", "Sophiie AI, Brisbane"]
        )
        XCTAssertEqual(fields, [
            MultipartFormField(name: "model", value: "voxtral-mini-transcribe-3"),
            MultipartFormField(name: "language", value: "es"),
            MultipartFormField(name: "context_bias", value: "Whispur"),
            MultipartFormField(name: "context_bias", value: "Sophiie AI, Brisbane"),
        ])
    }

    func testMistralAutoLanguageOmitsLanguageAndCapsTerms() {
        let fields = MistralSTT.formFields(
            model: "voxtral-small-transcribe-3",
            language: .auto,
            vocabulary: (0 ..< 80).map { "term\($0)" }
        )
        XCTAssertFalse(fields.contains { $0.name == "language" })
        XCTAssertEqual(fields.filter { $0.name == "context_bias" }.count, MistralSTT.maxContextTerms)
    }

    func testMistralTranscriptParse() {
        let body = #"{"model":"voxtral-mini-transcribe-3","text":" Ship it Friday. ","language":null,"segments":[]}"#
        XCTAssertEqual(MistralSTT.parseTranscript(Data(body.utf8)), "Ship it Friday.")
        XCTAssertEqual(MistralSTT.parseTranscript(Data("not json".utf8)), "")
    }

    func testMistralProviderWiring() {
        XCTAssertEqual(STTProviderID.mistral.keychainKeys, [.mistralAPIKey])
        XCTAssertEqual(KeychainKey.mistralAPIKey.rawValue, "mistral-api-key")
        XCTAssertEqual(STTProviderID.mistral.defaultModel, MistralSTT.defaultModel)
        XCTAssertEqual(STTProviderID.mistral.modelOptions.map(\.id), ["voxtral-mini-transcribe-3", "voxtral-small-transcribe-3"])
        XCTAssertTrue(STTProviderID.mistral.requiresAPIKey)
    }

    // MARK: - ElevenLabs

    func testScribeV3IsTheDefaultAndV2StaysPickable() {
        XCTAssertEqual(STTProviderID.elevenlabs.defaultModel, "scribe_v3")
        XCTAssertEqual(STTProviderID.elevenlabs.defaultModel, ElevenLabsSTT.defaultModel)
        XCTAssertEqual(STTProviderID.elevenlabs.modelOptions, [
            STTModelOption(id: "scribe_v3", label: "Scribe v3"),
            STTModelOption(id: "scribe_v2", label: "Scribe v2"),
        ])
        XCTAssertEqual(STTProviderID.elevenlabs.modelStorageKey, "elevenlabsSTTModel")
        XCTAssertEqual(STTProviderID.elevenlabs.setupDescriptor.modelPicker?.defaultModel, "scribe_v3")
    }

    func testScribeSendsOneKeytermFieldPerTerm() {
        for model in ["scribe_v3", "scribe_v2"] {
            let fields = ElevenLabsSTT.formFields(
                model: model,
                language: .single(code: "de-DE"),
                vocabulary: ["Whispur", "  Sophiie AI ", ""]
            )
            XCTAssertEqual(fields, [
                MultipartFormField(name: "model_id", value: model),
                MultipartFormField(name: "file_format", value: "pcm_s16le_16"),
                MultipartFormField(name: "language_code", value: "de"),
                MultipartFormField(name: "keyterms", value: "Whispur"),
                MultipartFormField(name: "keyterms", value: "Sophiie AI"),
            ], model)
            XCTAssertFalse(fields.contains { $0.name == "biased_keywords" }, model)
        }
    }

    func testScribeDropsKeytermsTheAPIWouldReject() {
        let tooLong = String(repeating: "a", count: ElevenLabsSTT.maxKeytermCharacters + 1)
        let fitsExactly = String(repeating: "b", count: ElevenLabsSTT.maxKeytermCharacters)
        let vocabulary = [
            "Whispur", tooLong, fitsExactly,
            "one two three four five", "one two three four five six",
            "<b>Acme</b>", "{name}", "[draft]", #"C:\Users"#, "Kubernetes",
        ]
        XCTAssertEqual(ElevenLabsSTT.keyterms(from: vocabulary), ["Whispur", fitsExactly, "one two three four five", "Kubernetes"])
    }

    func testScribeKeytermsCapAfterDroppingInvalidTerms() {
        let terms = ElevenLabsSTT.keyterms(from: ["{bad}"] + (0 ..< 80).map { "term\($0)" })
        XCTAssertEqual(terms.count, ElevenLabsSTT.maxKeyterms)
        XCTAssertEqual(terms.first, "term0")
    }

    // MARK: - Apple engine choice

    func testAppleUsesSpeechAnalyzerOnlyWhenTheModelIsReady() {
        XCTAssertEqual(AppleSpeechEngineChoice.route(localeSupported: true, assets: .installed), .analyzer)
        XCTAssertEqual(AppleSpeechEngineChoice.route(localeSupported: true, assets: .downloadable), .installThenAnalyzer)
        XCTAssertEqual(AppleSpeechEngineChoice.route(localeSupported: true, assets: .downloading), .legacy)
        XCTAssertEqual(AppleSpeechEngineChoice.route(localeSupported: true, assets: .unsupported), .legacy)
        XCTAssertEqual(AppleSpeechEngineChoice.route(localeSupported: false, assets: .installed), .legacy)
    }

    func testAppleTranscriptKeepsTheNewestResultPerRangeInOrder() {
        let joined = AppleSpeechEngineChoice.joinedTranscript([
            (start: 2.5, text: "second par"),
            (start: 0.0, text: "First part,"),
            (start: 2.5, text: " second part. "),
            (start: 5.0, text: "  "),
        ])
        XCTAssertEqual(joined, "First part, second part.")
        XCTAssertEqual(AppleSpeechEngineChoice.joinedTranscript([]), "")
    }
}

/// Records the request and answers with a Deepgram-shaped transcript.
private final class DeepgramStub: URLProtocol {
    nonisolated(unsafe) static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"results":{"channels":[{"alternatives":[{"transcript":"Hello there."}]}]}}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
