import Foundation

/// Deepgram speech-to-text provider, or a service with the same `/listen`
/// API behind a custom base URL.
struct DeepgramSTT: STTProvider {
    static let providerID: STTProviderID = .deepgram
    static let defaultBaseURL = "https://api.deepgram.com/v1"
    static let defaultModel = "nova-3"
    /// UserDefaults key for the user's custom base URL.
    static let baseURLStorageKey = "deepgramSTTBaseURL"

    private let apiKey: String
    private let httpClient: ProviderHTTPClient
    /// `nil` when the custom base URL can't be used.
    private let baseURL: String?
    private let model: String
    private let timeoutSeconds: TimeInterval

    init(
        apiKey: String,
        httpClient: ProviderHTTPClient,
        customBaseURL: String? = nil,
        model: String = DeepgramSTT.defaultModel,
        timeoutSeconds: TimeInterval = 30
    ) {
        self.apiKey = apiKey
        self.httpClient = httpClient
        self.baseURL = Self.baseURL(custom: customBaseURL)
        self.model = model
        self.timeoutSeconds = timeoutSeconds
    }

    /// The base URL for the text in the custom base URL setting: Deepgram's
    /// when it's blank, `nil` when it isn't an http(s) URL. Never Deepgram's
    /// for a mistyped URL, since the key and audio are meant for another
    /// service. A pasted `/listen` endpoint works too.
    static func baseURL(custom text: String?) -> String? {
        let text = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return defaultBaseURL }
        guard let normalized = ProviderRegistry.normalizedBaseURL(text),
              var components = URLComponents(string: normalized),
              components.host?.isEmpty == false
        else { return nil }
        components.query = nil
        components.fragment = nil
        if components.path.hasSuffix("/") { components.path.removeLast() }
        if components.path.hasSuffix("/listen") { components.path.removeLast("/listen".count) }
        return components.string
    }

    /// Deepgram language routing. No languages → `language=multi` (nova-3
    /// code-switching). One → that code, for best single-language accuracy.
    /// Several → `language=multi` plus one `language_hint` per language:
    /// `language` takes a single value, and hints bias multi's detection
    /// without restricting it (they apply only with `multi`).
    static func languageQueryItems(for language: STTLanguageSelection) -> [URLQueryItem] {
        switch STTLanguageResolver.deepgram(for: language) {
        case let .single(code):
            return [URLQueryItem(name: "language", value: code)]
        case .multi:
            return [URLQueryItem(name: "language", value: "multi")]
                + language.isoCodes.map { URLQueryItem(name: "language_hint", value: $0) }
        }
    }

    /// No status code, so it is never retried or filled in by Parakeet.
    private static let invalidBaseURL = STTError.apiError(
        provider: .deepgram,
        message: "The custom base URL isn't valid. It needs to start with https://. Fix it in Settings → Providers → Deepgram → Advanced.",
        statusCode: nil
    )

    func transcribe(fileURL: URL, language: STTLanguageSelection, vocabulary: [String]) async throws -> String {
        guard let baseURL, var components = URLComponents(string: "\(baseURL)/listen") else {
            throw Self.invalidBaseURL
        }
        var query: [URLQueryItem] = [
            URLQueryItem(name: "model", value: model),
            URLQueryItem(name: "smart_format", value: "true"),
            URLQueryItem(name: "punctuate", value: "true"),
        ]

        // Nova-3 uses `keyterm` (exact-match phrase biasing). Older models
        // used `keywords` with optional `:boost`. Nova-3 ignores `keywords`,
        // so only send `keyterm` here — kept at a reasonable cap to avoid
        // ballooning the query string.
        let biasedTerms = vocabulary
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(50)
        for term in biasedTerms {
            query.append(URLQueryItem(name: "keyterm", value: term))
        }

        let languageItems = Self.languageQueryItems(for: language)
        query.append(contentsOf: languageItems)
        let languageSummary = languageItems.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: " ")

        components.queryItems = query
        guard let url = components.url else { throw Self.invalidBaseURL }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Token \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = timeoutSeconds
        let audio = try UploadAudio.load(fileURL, for: Self.providerID)
        request.setValue(audio.mimeType, forHTTPHeaderField: "Content-Type")
        request.httpBody = audio.data

        do {
            let response = try await httpClient.send(
                request,
                providerID: Self.providerID.rawValue,
                kind: .stt,
                requestBodySummary: """
                raw \(audio.mimeType) body
                file: \(fileURL.lastPathComponent) (\(audio.data.count) bytes)
                model: \(model)
                smart_format: true
                punctuate: true
                \(languageSummary)
                keyterms: \(biasedTerms.isEmpty ? "-" : biasedTerms.joined(separator: ", "))
                """
            )

            guard (200 ... 299).contains(response.response.statusCode) else {
                throw STTError.apiError(
                    provider: .deepgram,
                    message: response.errorMessage ?? "The provider rejected the transcription request.",
                    statusCode: response.response.statusCode
                )
            }

            let json = try JSONSerialization.jsonObject(with: response.data) as? [String: Any]
            let results = json?["results"] as? [String: Any]
            let channels = results?["channels"] as? [[String: Any]]
            let alternatives = channels?.first?["alternatives"] as? [[String: Any]]
            let transcript = alternatives?.first?["transcript"] as? String ?? ""

            return transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch let error as STTError {
            throw error
        } catch let error as URLError where error.code == .timedOut {
            throw STTError.timeout(provider: .deepgram)
        } catch let error as URLError {
            throw STTError.network(provider: .deepgram, message: ProviderHTTPClient.transportErrorMessage(for: error))
        } catch {
            throw STTError.apiError(
                provider: .deepgram,
                message: ProviderHTTPClient.transportErrorMessage(for: error),
                statusCode: nil
            )
        }
    }
}
