import AppKit
import SwiftUI
import XCTest
@testable import Whispur

/// Renders the Settings window to PNG for visual review. Skipped unless
/// `WHISPUR_RENDER_SETTINGS` is set (pass `TEST_RUNNER_WHISPUR_RENDER_SETTINGS=1`
/// to xcodebuild). Output goes to `WHISPUR_RENDER_DIR`, default
/// /tmp/whispur-settings-build/render.
///
/// Uses scratch history, stats, keys and page selection, so nothing from the
/// real app state is read for the rendered data or written back.
@MainActor
final class SettingsRenderTests: XCTestCase {
    private static let size = CGSize(width: 1000, height: 760)
    /// Tall enough to show every section of the scrolling pages.
    private static let tallSize = CGSize(width: 1000, height: 1900)
    /// Scrolling pages that also get a tall render.
    private static let tallTabs: [SettingsTab] = [.providers, .preferences, .getStarted, .styles]

    func testRenderSettingsPages() throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["WHISPUR_RENDER_SETTINGS"] != nil, "Set WHISPUR_RENDER_SETTINGS to render Settings")
        let dir = URL(fileURLWithPath: env["WHISPUR_RENDER_DIR"] ?? "/tmp/whispur-settings-build/render")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("whispur-render-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let vocabularyDefaults = try XCTUnwrap(UserDefaults(suiteName: "ai.sophiie.whispur.render.vocabulary"))
        vocabularyDefaults.removePersistentDomain(forName: "ai.sophiie.whispur.render.vocabulary")
        defer { vocabularyDefaults.removePersistentDomain(forName: "ai.sophiie.whispur.render.vocabulary") }
        let appState = try Self.makeAppState(in: scratch, vocabularyDefaults: vocabularyDefaults)
        let secrets = InMemorySecretStore()
        for key in KeychainKey.allCases {
            secrets.values[key] = key == .awsRegion ? "us-east-1" : "sk-render-0000000000abcd"
        }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ai.sophiie.whispur.render"))
        defer { defaults.removePersistentDomain(forName: "ai.sophiie.whispur.render") }

        // Select the longest sample device so the Input device row shows its
        // worst case. The preference lives in the standard defaults, so put
        // the real value back afterwards.
        let inputKey = "preferredAudioInputUID"
        let savedInput = UserDefaults.standard.object(forKey: inputKey)
        defer {
            if let savedInput { UserDefaults.standard.set(savedInput, forKey: inputKey) } else { UserDefaults.standard.removeObject(forKey: inputKey) }
        }
        appState.preferredAudioInputUID = Self.sampleInputDevices[1].uid
        // Show "Languages I speak" with two languages chosen; same save and
        // restore as above.
        let languagesKey = AppState.spokenLanguagesKey
        let savedLanguages = UserDefaults.standard.object(forKey: languagesKey)
        defer {
            if let savedLanguages { UserDefaults.standard.set(savedLanguages, forKey: languagesKey) } else { UserDefaults.standard.removeObject(forKey: languagesKey) }
        }
        appState.sttLanguageSelection = STTLanguageSelection(codes: ["en-US", "es-MX"])
        let devices = Self.sampleInputDevices

        let ready = SettingsView.PermissionsOverride(microphone: true, accessibility: true)
        let missing = SettingsView.PermissionsOverride(microphone: true, accessibility: false)

        for scheme in [ColorScheme.light, .dark] {
            let suffix = scheme == .dark ? "dark" : "light"
            for tab in SettingsTab.visible {
                defaults.set(tab.rawValue, forKey: SettingsView.selectedTabKey)
                let view = SettingsView(appState: appState, secretStore: secrets, permissionsOverride: ready, defaults: defaults)
                    .environment(\.listInputDevices) { devices }
                try render(view, scheme: scheme, to: dir.appendingPathComponent("\(tab.rawValue)-\(suffix).png"))
                if Self.tallTabs.contains(tab) {
                    try render(view, scheme: scheme, size: Self.tallSize, to: dir.appendingPathComponent("\(tab.rawValue)-full-\(suffix).png"))
                }
            }
            if let failed = appState.historyStore.items.first(where: { appState.historyStore.canRetry($0) }) {
                defaults.set(SettingsTab.activity.rawValue, forKey: SettingsView.selectedTabKey)
                appState.retrier.setStateForRendering(running: [failed.id], toast: "Copied to clipboard")
                let retrying = SettingsView(appState: appState, secretStore: secrets, permissionsOverride: ready, defaults: defaults)
                try render(retrying, scheme: scheme, to: dir.appendingPathComponent("activity-retrying-\(suffix).png"))
                appState.retrier.setStateForRendering(running: [], toast: nil)
            }
            // Activity with a dictation expanded (Mark as wrong, Used raw,
            // one already marked), and the Mark as wrong sheet.
            let succeeded = appState.historyStore.items.filter { !$0.isFailed && $0.failure == nil }
            if let open = succeeded.first {
                let activity = ActivitySettingsView(
                    historyStore: appState.historyStore,
                    retrier: appState.retrier,
                    evalCases: appState.evalCases,
                    addToVocabulary: { _, _ in },
                    initiallyExpanded: open.id,
                    onRetry: { _ in }
                )
                .background(SophiieTheme.Palette.surfaceWarm)
                try render(activity, scheme: scheme, size: CGSize(width: 1000, height: 1400), to: dir.appendingPathComponent("activity-expanded-\(suffix).png"))
                let sheet = MarkAsWrongSheet(item: open, onSave: { _, _ in }, onCancel: {})
                try render(sheet, scheme: scheme, size: CGSize(width: 520, height: 600), to: dir.appendingPathComponent("activity-mark-wrong-sheet-\(suffix).png"))
            }
            // Add to vocabulary, prefilled from the raw vs cleaned difference:
            // a clear-cut spelling, and an ordinary word.
            for (name, raw, cleaned) in Self.vocabularySheetSamples {
                let item = PipelineResult(
                    rawTranscript: raw, cleanedText: cleaned, sttProvider: .deepgram,
                    llmProvider: .anthropic, llmModel: "claude-haiku", timestamp: Date()
                )
                let sheet = AddToVocabularySheet(item: item, onSave: { _, _ in }, onCancel: {})
                try render(sheet, scheme: scheme, size: CGSize(width: 520, height: 560), to: dir.appendingPathComponent("activity-add-vocabulary-\(name)-\(suffix).png"))
            }
            // A dictionary row adding a spelling.
            if let term = appState.vocabulary.terms.first(where: { $0.text == "Whispur" }) {
                let row = TermRow(
                    term: term, isCommonWord: CommonWords.isCommon, onRemove: {}, onAddAlias: { _ in true },
                    onRemoveAlias: { _ in }, onAlwaysReplace: { _ in }, startsAdding: true
                )
                .padding(.horizontal, 16)
                .background(SophiieTheme.Palette.surface)
                try render(row, scheme: scheme, size: CGSize(width: 700, height: 130), to: dir.appendingPathComponent("dictionary-row-adding-\(suffix).png"))
            }
            // A term just added: asks how it's misheard, with suggestions.
            let added = VocabularyTerm(text: "Candiie", source: .manual, addedAt: Date())
            let newRow = TermRow(
                term: added, isCommonWord: CommonWords.isCommon, suggestions: appState.vocabulary.suggestedAliases(for: added),
                onRemove: {}, onAddAlias: { _ in true }, onRemoveAlias: { _ in }, onAlwaysReplace: { _ in }, startsAdding: true
            )
            .padding(.horizontal, 16)
            .background(SophiieTheme.Palette.surface)
            try render(newRow, scheme: scheme, size: CGSize(width: 700, height: 130), to: dir.appendingPathComponent("dictionary-row-new-term-\(suffix).png"))
            // Insights before any dictation was counted.
            let emptyStats = DictationStats(fileURL: scratch.appendingPathComponent("empty-stats-\(suffix).json"))
            let emptyInsights = InsightsSettingsView(stats: emptyStats, learnsFromEdits: false)
                .background(SophiieTheme.Palette.surfaceWarm)
            try render(emptyInsights, scheme: scheme, size: CGSize(width: 768, height: 900), to: dir.appendingPathComponent("insights-empty-\(suffix).png"))
            defaults.set(SettingsTab.insights.rawValue, forKey: SettingsView.selectedTabKey)
            let insights = SettingsView(appState: appState, secretStore: secrets, permissionsOverride: ready, defaults: defaults)
            try render(insights, scheme: scheme, size: CGSize(width: 1000, height: 1000), to: dir.appendingPathComponent("insights-full-\(suffix).png"))
            defaults.set(SettingsTab.dictation.rawValue, forKey: SettingsView.selectedTabKey)
            let needsSetup = SettingsView(appState: appState, secretStore: secrets, permissionsOverride: missing, defaults: defaults)
            try render(needsSetup, scheme: scheme, to: dir.appendingPathComponent("dictation-needs-setup-\(suffix).png"))
            // Just after onboarding: the Next steps card, all but the dictation done.
            try withNextSteps(NextSteps.Baseline(dictationCount: appState.stats.totalDictations, offersCleanupKey: true), appState: appState) {
                let fresh = SettingsView(appState: appState, secretStore: secrets, permissionsOverride: ready, defaults: defaults)
                try render(fresh, scheme: scheme, to: dir.appendingPathComponent("dictation-next-steps-\(suffix).png"))
            }
        }
    }

    /// The OpenAI cleanup panel with its own key, sharing the speech key,
    /// with neither, and with its own key saved but unreadable.
    func testRenderOpenAICleanupKey() throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["WHISPUR_RENDER_SETTINGS"] != nil, "Set WHISPUR_RENDER_SETTINGS to render Settings")
        let dir = URL(fileURLWithPath: env["WHISPUR_RENDER_DIR"] ?? "/tmp/whispur-settings-build/render")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let states: [(name: String, keys: [KeychainKey: String])] = [
            ("own", [.openaiAPIKey: "sk-render-0000000000abcd", .openaiCleanupAPIKey: "sk-render-0000000000wxyz"]),
            ("shared", [.openaiAPIKey: "sk-render-0000000000abcd"]),
            ("none", [:]),
            ("unreadable", [.openaiAPIKey: "sk-render-0000000000abcd", .openaiCleanupAPIKey: "sk-render-0000000000wxyz"]),
        ]
        for scheme in [ColorScheme.light, .dark] {
            for state in states {
                let secrets = InMemorySecretStore()
                secrets.values = state.keys
                if state.name == "unreadable" { secrets.unreadable = [.openaiCleanupAPIKey] }
                try render(
                    CleanupPanelPreview(credentials: ProviderCredentials(store: secrets)),
                    scheme: scheme,
                    size: CGSize(width: 700, height: 290),
                    to: dir.appendingPathComponent("openai-cleanup-key-\(state.name)-\(scheme == .dark ? "dark" : "light").png")
                )
            }
        }
    }

    private struct CleanupPanelPreview: View {
        let credentials: ProviderCredentials
        @FocusState private var focus: String?

        var body: some View {
            SettingsCard {
                ProviderSetupPanel(
                    descriptor: LLMProviderID.openai.setupDescriptor,
                    style: .row(isExpanded: true),
                    activeNote: nil,
                    credentials: credentials,
                    tester: ProviderKeyTester(requestLog: nil),
                    focus: $focus,
                    isAdvancedOpen: .constant(false)
                )
            }
            .padding(16)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(SophiieTheme.Palette.surfaceWarm)
        }
    }

    /// Runs `body` with a Next steps baseline, then puts the real one back.
    private func withNextSteps(_ baseline: NextSteps.Baseline, appState: AppState, _ body: () throws -> Void) rethrows {
        let keys = [NextSteps.baselineKey, NextSteps.dismissedKey]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        let savedBaseline = appState.nextStepsBaseline
        let savedDismissed = appState.nextStepsDismissed
        defer {
            // Reset through AppState too: writing UserDefaults directly
            // doesn't reach its @AppStorage before the next render.
            appState.setNextStepsBaseline(savedBaseline)
            appState.setNextStepsDismissed(savedDismissed)
            for (key, value) in zip(keys, saved) {
                if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            }
        }
        appState.setNextStepsBaseline(baseline)
        appState.setNextStepsDismissed(false)
        try body()
    }

    // MARK: - Fixtures

    static let sampleInputDevices: [AudioDevice] = [
        AudioDevice(id: 1, name: "MacBook Pro Microphone", uid: "render-builtin"),
        AudioDevice(id: 2, name: "MacBook Pro Microphone (Built-in) — Studio Display Camera Array", uid: "render-long"),
        AudioDevice(id: 3, name: "AirPods Pro", uid: "render-airpods"),
    ]

    static let sampleHistory: [(daysAgo: Int, text: String)] = [
        (0, "Can we push the design review to Thursday afternoon so everyone can see the new onboarding flow first?"),
        (0, "Sounds good, ship it."),
        (1, "Remind me to send the updated invoice template to the plumbing team before Friday."),
        (1, "The settings window should open on the dictation page by default instead of setup."),
        (2, "Let's walk through the quarterly roadmap after standup and then split the work into smaller tickets."),
        (3, "Thanks for the quick turnaround on the quote."),
    ]

    static let sampleRequests: [(provider: String, kind: ProviderRequestKind, url: String, status: Int?)] = [
        ("deepgram", .stt, "https://api.deepgram.com/v1/listen", 200),
        ("anthropic", .llm, "https://api.anthropic.com/v1/messages", 200),
        ("deepgram", .stt, "https://api.deepgram.com/v1/listen", 200),
        ("anthropic", .llm, "https://api.anthropic.com/v1/messages", 429),
        ("deepgram", .stt, "https://api.deepgram.com/v1/listen", 200),
        ("groqWhisper", .stt, ProviderHTTPClient.scriptGuardMethod, nil),
    ]

    static let vocabularySheetSamples: [(name: String, raw: String, cleaned: String)] = [
        ("clear", "um can you push the wispur build tonight", "Can you push the Whispur build tonight?"),
        ("ordinary", "ask sophie to call the plumber back", "Ask Sophiie to call the plumber back."),
    ]

    /// "Heard as" spellings on some sample terms: clear-cut ones, ordinary
    /// words, and one term set to always replace.
    static let sampleAliases: [String: (aliases: [String], always: Bool)] = [
        "ElevenLabs": (["eleven labs"], false),
        "Sophiie": (["Sophie", "Sofie"], false),
        "kubectl": (["cube cuddle", "kube control"], true),
        "Whispur": (["Whisper", "Wispur"], false),
    ]

    static let sampleTerms: [(text: String, learnedFrom: String?)] = [
        ("Brisbane CBD", nil),
        ("ElevenLabs", "eleven labs"),
        ("TanStack Router", nil),
        ("PlanetScale", nil),
        ("kubectl", "cube cuddle"),
        ("SwiftUI", nil),
        ("Sophiie", "Sophie"),
        ("Whispur", nil),
    ]

    static let sampleInsightTexts = [
        "Ask Sophiie to send the Kubernetes rollout notes to the plumbing team.",
        "Can Sophiie move the standup to ten tomorrow?",
        "The Kubernetes cluster is fine, Sophiie just needs the new invoice template.",
        "Thanks, ship it.",
    ]
    static let sampleInsightApps = ["com.apple.Safari", "com.apple.Safari", "com.apple.mail", "com.apple.Notes", "com.apple.Safari"]

    /// Most days of the last month, mostly mid-morning, mostly in Safari.
    static func seedInsights(_ stats: DictationStats, now: Date) {
        let calendar = Calendar.current
        var index = 0
        for daysAgo in (0 ..< 30).reversed() where daysAgo % 4 != 3 {
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: now) else { continue }
            for _ in 0 ..< (1 + daysAgo % 3) {
                let hour = index % 3 == 0 ? 15 : 10
                let at = calendar.date(bySettingHour: hour, minute: 5, second: 0, of: day) ?? day
                let text = sampleInsightTexts[index % sampleInsightTexts.count]
                stats.record(wordCount: text.whitespaceWordCount, text: text, appBundleID: sampleInsightApps[index % sampleInsightApps.count], at: at)
                index += 1
            }
        }
        for word in ["Sophie", "Sophie", "Sophie", "Wispur"] {
            stats.recordCorrection(word)
        }
    }

    static func makeAppState(in scratch: URL, vocabularyDefaults: UserDefaults) throws -> AppState {
        let now = Date()
        // Seed the old plain list so the migration path runs, then add the
        // learned terms on top.
        vocabularyDefaults.set(
            sampleTerms.filter { $0.learnedFrom == nil }.reversed().map(\.text).joined(separator: "\n"),
            forKey: VocabularyStore.legacyKey
        )
        let vocabulary = VocabularyStore(defaults: vocabularyDefaults)
        vocabularyDefaults.removeObject(forKey: StyleStore.key)
        let styles = StyleStore(defaults: vocabularyDefaults, hasCustomPrompt: false)
        styles.setOverride(bundleID: "com.apple.Safari", name: "Safari", style: .formal)
        styles.setOverride(bundleID: "com.apple.TextEdit", name: "TextEdit", style: .verbatim)
        for (index, term) in sampleTerms.enumerated().reversed() {
            guard let original = term.learnedFrom else { continue }
            vocabulary.add(term.text, source: .learned(original: original), at: now.addingTimeInterval(Double(-index) * 86_400))
        }
        for term in vocabulary.terms {
            guard let sample = sampleAliases[term.text] else { continue }
            for alias in sample.aliases { vocabulary.addAlias(alias, to: term.id) }
            vocabulary.setAlwaysReplace(sample.always, for: term.id)
        }
        var items = sampleHistory.map { entry in
            PipelineResult(
                rawTranscript: entry.text.lowercased(),
                cleanedText: entry.text,
                sttProvider: .deepgram,
                llmProvider: .anthropic,
                llmModel: "claude-haiku",
                timestamp: Calendar.current.date(byAdding: .day, value: -entry.daysAgo, to: now) ?? now
            )
        }
        // The newest one went through "Use raw", with a raw transcript that
        // reads like real speech.
        items[0].rawTranscript = "um can we push the design review to thursday afternoon so everyone can see the new onboarding flow first"
        items[0].usedRawAt = now
        // Extra badges so the expanded footer shows its widest case.
        items[0].sttFallbackFrom = .mistral
        items[0].style = .codeAware
        // One marked as wrong already.
        let evalCases = MyEvalCaseStore(fileURL: scratch.appendingPathComponent("MyEvalCases.jsonl"))
        evalCases.append(MyEvalCase(
            id: MyEvalCase.makeID(dictationID: items[2].id, at: now),
            input: items[2].rawTranscript, expected: items[2].cleanedText, vocabulary: [], tags: [.other]
        ))
        let historyURL = scratch.appendingPathComponent("history.json")
        try JSONEncoder().encode(items).write(to: historyURL)
        // One failed dictation with its recording kept, one whose recording
        // expired, and one that was retried.
        let renderHistory = PipelineHistoryStore(fileURL: historyURL)
        let wav = scratch.appendingPathComponent("failed.wav")
        try Data(repeating: 0, count: 64).write(to: wav)
        renderHistory.recordFailure(
            error: "Groq Whisper error (503): Service unavailable.",
            wavURL: nil,
            sttProvider: .groqWhisper, llmProvider: .groq, appBundleID: "com.apple.mail", style: .formal,
            at: now.addingTimeInterval(-2 * 86_400)
        )
        let retried = renderHistory.recordFailure(
            error: "Groq Whisper transcription timed out.",
            wavURL: nil,
            sttProvider: .groqWhisper, llmProvider: .groq, appBundleID: nil, style: nil,
            at: now.addingTimeInterval(-3600)
        )
        renderHistory.markRetried(retried.id, rawTranscript: "hola que tal", text: "Hola, ¿qué tal?", llmModel: "openai/gpt-oss-20b", style: .standard)
        renderHistory.recordFailure(
            error: "Groq Whisper transcription timed out.",
            wavURL: wav,
            sttProvider: .groqWhisper, llmProvider: .groq, appBundleID: "com.tinyspeck.slackmacgap", style: .casual,
            at: now.addingTimeInterval(-120)
        )

        let statsURL = scratch.appendingPathComponent("stats.json")
        let stats = #"{"totalWords":18240,"dailyWords":{},"totalDictations":1284}"#
        try Data(stats.utf8).write(to: statsURL)
        // A fixed word list, so the render doesn't depend on what this Mac's
        // spelling checker has learned.
        let renderStats = DictationStats(fileURL: statsURL) { !["Sophiie", "Kubernetes", "standup"].contains($0) }
        seedInsights(renderStats, now: now)

        let requestLog = ProviderRequestLog(fileURL: scratch.appendingPathComponent("provider-requests.json"))
        for (index, entry) in sampleRequests.enumerated() {
            if entry.url == ProviderHTTPClient.scriptGuardMethod {
                requestLog.record(ProviderRequestLogEntry(
                    id: UUID(),
                    timestamp: now.addingTimeInterval(Double(index - sampleRequests.count) * 90),
                    providerID: entry.provider,
                    kind: entry.kind,
                    endpointURL: "Transcript in an unexpected script, re-ran per language",
                    httpMethod: ProviderHTTPClient.scriptGuardMethod,
                    statusCode: nil,
                    durationMS: 0,
                    requestSummary: "Language check: the transcript used arabic letters (6 of 6), which none of your languages use.",
                    responseBodyPreview: "Hola, qué tal.",
                    errorMessage: nil
                ))
                continue
            }
            requestLog.record(ProviderRequestLogEntry(
                id: UUID(),
                timestamp: now.addingTimeInterval(Double(index - sampleRequests.count) * 90),
                providerID: entry.provider,
                kind: entry.kind,
                endpointURL: entry.url,
                httpMethod: "POST",
                statusCode: entry.status,
                durationMS: 300 + index * 70,
                requestSummary: "POST \(entry.url)\n\nHeaders:\nAuthorization: <redacted>",
                responseBodyPreview: entry.status == 200 ? #"{"text":"Sounds good, ship it."}"# : #"{"error":"rate limited"}"#,
                errorMessage: entry.status == 200 ? nil : "Rate limited. Try again shortly."
            ))
        }

        return AppState(
            historyStore: renderHistory,
            stats: renderStats,
            providerRequestLog: requestLog,
            vocabulary: vocabulary,
            styles: styles,
            evalCases: evalCases,
            startsServices: false
        )
    }

    // MARK: - Rendering

    private func render<V: View>(_ view: V, scheme: ColorScheme, size: CGSize = SettingsRenderTests.size, to url: URL) throws {
        try Self.renderPNG(view, scheme: scheme, size: size, to: url)
    }

    /// Draws `view` at `size` in `scheme` and writes a 2x PNG to `url`.
    static func renderPNG<V: View>(_ view: V, scheme: ColorScheme, size: CGSize, to url: URL) throws {
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let rect = CGRect(origin: .zero, size: size)
        let host = NSHostingView(rootView: view
            .environment(\.colorScheme, scheme)
            .frame(width: size.width, height: size.height))
        host.frame = rect
        host.appearance = appearance

        let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        host.layoutSubtreeIfNeeded()

        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * 2),
            pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        rep.size = size
        // Resolve dynamic colours against the requested appearance while drawing.
        appearance?.performAsCurrentDrawingAppearance {
            host.cacheDisplay(in: rect, to: rep)
        }
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try data.write(to: url)
    }
}
