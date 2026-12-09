import AppKit
import SwiftUI

/// Activity: the saved dictations, newest first, each expandable to the
/// cleaned and raw transcript. Failed dictations offer Retry and Delete.
struct ActivitySettingsView: View {
    @ObservedObject var historyStore: PipelineHistoryStore
    @ObservedObject var retrier: FailedDictationRetrier
    @ObservedObject var evalCases: MyEvalCaseStore
    /// The dictionary terms to save with a marked case.
    var vocabulary: () -> [String] = { [] }
    /// Adds a "heard as" spelling to a dictionary term (creating the term).
    /// Nil hides "Add to vocabulary".
    var addToVocabulary: ((_ term: String, _ heardAs: String) -> Void)?
    /// Opens this entry expanded (renders).
    var initiallyExpanded: UUID?
    let onRetry: (UUID) -> Void

    @State private var markingItem: PipelineResult?
    @State private var vocabularyItem: PipelineResult?

    var body: some View {
        SettingsPage {
            PageHeader(
                SettingsTab.activity.title,
                pill: historyStore.items.isEmpty ? nil : "\(historyStore.items.count) saved",
                subtitle: SettingsTab.activity.summary
            ) {
                if !historyStore.items.isEmpty {
                    Button("Clear History") { historyStore.clear() }
                        .buttonStyle(.sophiieSecondary)
                }
            }

            if historyStore.items.isEmpty {
                SettingsCard {
                    SettingsRow(
                        icon: "waveform.slash",
                        title: "No activity yet",
                        subtitle: "Run a dictation and Whispur keeps the recent cleaned and raw transcripts here."
                    )
                }
            } else {
                SettingsSection("Recent dictations", footer: "Whispur keeps your most recent dictations on this Mac. When one fails or looks wrong, its recording is kept on this Mac for 24 hours so you can replay or retry it, then deleted. Other recordings are never kept.") {
                    SettingsCard {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(historyStore.items.enumerated()), id: \.element.id) { index, item in
                                if index > 0 { CardDivider(leadingInset: 0) }
                                if item.isFailed {
                                    FailedActivityEntry(
                                        item: item,
                                        diagnostics: historyStore.diagnostics.item(item.id),
                                        audioURL: historyStore.keptAudioURL(for: item),
                                        canRetry: historyStore.canRetry(item),
                                        isRetrying: retrier.isRunning(item.id),
                                        onRetry: { onRetry(item.id) },
                                        onDelete: { retrier.delete(item.id) }
                                    )
                                } else {
                                    ActivityEntry(
                                        item: item,
                                        diagnostics: historyStore.diagnostics.item(item.id),
                                        keptAudioURL: historyStore.keptAudioURL(for: item),
                                        isRetrying: retrier.isRunning(item.id),
                                        onRetry: { onRetry(item.id) },
                                        isMarkedWrong: evalCases.isMarked(item.id),
                                        startsExpanded: item.id == initiallyExpanded,
                                        onMarkWrong: { markingItem = item },
                                        onAddToVocabulary: addToVocabulary == nil ? nil : { vocabularyItem = item }
                                    )
                                }
                            }
                        }
                    }
                }
                evalCasesFooter
            }
        }
        .sheet(item: $markingItem) { item in
            MarkAsWrongSheet(
                item: item,
                onSave: { expected, tags in
                    let saved = evalCases.append(MyEvalCase(
                        id: MyEvalCase.makeID(dictationID: item.id, at: Date()),
                        input: item.rawTranscript,
                        expected: expected,
                        vocabulary: vocabulary(),
                        tags: tags
                    ))
                    if saved { markingItem = nil }
                },
                onCancel: { markingItem = nil }
            )
        }
        .sheet(item: $vocabularyItem) { item in
            AddToVocabularySheet(
                item: item,
                onSave: { term, heardAs in
                    addToVocabulary?(term, heardAs)
                    vocabularyItem = nil
                },
                onCancel: { vocabularyItem = nil }
            )
        }
    }

    /// Where marked dictations go, and a way to find the file.
    private var evalCasesFooter: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "checklist")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(SophiieTheme.Palette.muted)
                .accessibilityHidden(true)
            Text(evalCasesSummary)
                .font(.system(size: 11.5))
                .foregroundStyle(evalCases.lastError == nil ? SophiieTheme.Palette.muted : SophiieTheme.Palette.danger)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            TextAction(title: "Reveal file", systemImage: "folder") { evalCases.reveal() }
                .help(evalCases.fileURL.path)
        }
        .padding(.horizontal, 4)
    }

    private var evalCasesSummary: String {
        if let error = evalCases.lastError { return "Couldn't save the case: \(error)" }
        switch evalCases.count {
        case 0: return "Dictations you mark as wrong become private test cases in MyEvalCases.jsonl, on this Mac only."
        case 1: return "1 dictation marked as wrong, saved in MyEvalCases.jsonl on this Mac only."
        default: return "\(evalCases.count) dictations marked as wrong, saved in MyEvalCases.jsonl on this Mac only."
        }
    }
}

private struct ActivityEntry: View {
    let item: PipelineResult
    let diagnostics: DictationDiagnostics?
    /// The recording of an anomalous dictation, while it is kept.
    let keptAudioURL: URL?
    let isRetrying: Bool
    let onRetry: () -> Void
    let isMarkedWrong: Bool
    let onMarkWrong: () -> Void
    let onAddToVocabulary: (() -> Void)?

    @State private var isExpanded: Bool
    @State private var copied = false

    init(
        item: PipelineResult,
        diagnostics: DictationDiagnostics?,
        keptAudioURL: URL? = nil,
        isRetrying: Bool = false,
        onRetry: @escaping () -> Void = {},
        isMarkedWrong: Bool,
        startsExpanded: Bool,
        onMarkWrong: @escaping () -> Void,
        onAddToVocabulary: (() -> Void)?
    ) {
        self.item = item
        self.diagnostics = diagnostics
        self.keptAudioURL = keptAudioURL
        self.isRetrying = isRetrying
        self.onRetry = onRetry
        self.isMarkedWrong = isMarkedWrong
        self.onMarkWrong = onMarkWrong
        self.onAddToVocabulary = onAddToVocabulary
        _isExpanded = State(initialValue: startsExpanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withSophiieAnimation { isExpanded.toggle() }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        // After "Use raw" the app holds the raw transcript.
                        Text(headline)
                            .font(.system(size: 13))
                            .foregroundStyle(item.isNoSpeech ? SophiieTheme.Palette.muted : SophiieTheme.Palette.ink)
                            .lineLimit(isExpanded ? nil : 2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 8) {
                            Text(item.timestamp.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 11.5))
                                .foregroundStyle(SophiieTheme.Palette.muted)
                            if let anomaly = item.anomaly {
                                PreferenceBadge(title: "Looks wrong", tone: .warning)
                                    .help(anomaly.summary)
                            }
                        }
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(SophiieTheme.Palette.muted)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .contextMenu {
                if !item.isNoSpeech {
                    Button("Copy Text", action: copyText)
                    Button("Mark as Wrong…", action: onMarkWrong)
                    if let onAddToVocabulary {
                        Button("Add to Vocabulary…", action: onAddToVocabulary)
                    }
                }
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 10) {
                    // A no-speech entry has no text to show or mark.
                    if !item.isNoSpeech {
                        transcriptBlock(item.isCleanupOff ? "Pasted" : "Cleaned", item.cleanedText)
                        transcriptBlock("Raw", item.rawTranscript)
                        // One row when it fits; otherwise the badges wrap and
                        // the actions take their own line, so nothing spills
                        // past the card's edge.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                footerBadges
                                Spacer(minLength: 8)
                                footerActions
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                FlowLayout(spacing: 8) {
                                    footerBadges
                                }
                                HStack(spacing: 8) {
                                    Spacer(minLength: 0)
                                    footerActions
                                }
                            }
                        }
                    }
                    if let anomaly = item.anomaly {
                        anomalyRow(anomaly)
                    }
                    if let diagnostics {
                        DictationDiagnosticsLine(diagnostics: diagnostics)
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.vertical, 12)
    }

    /// Which engines handled the dictation and what happened to it.
    @ViewBuilder
    private var footerBadges: some View {
        PreferenceBadge(title: item.sttProvider.displayName, tone: .neutral)
        if let from = item.sttFallbackFrom {
            PreferenceBadge(title: "Filled in for \(from.displayName)", tone: .neutral)
                .help(item.sttFallbackOffline == true
                    ? "\(from.displayName) couldn't be reached, so \(item.sttProvider.displayName) transcribed this one on this Mac and cleanup was skipped. Transcribe again to send it to \(from.displayName)."
                    : "\(from.displayName)'s model wasn't downloaded yet, so \(item.sttProvider.displayName) transcribed this one.")
        }
        if item.isCleanupOff {
            PreferenceBadge(title: "Cleanup off", tone: .neutral)
                .help("Clean up with AI was off: Whispur pasted what the speech engine heard, with spoken edits and text fixes applied.")
        } else {
            PreferenceBadge(title: item.llmProvider.displayName, tone: .neutral)
            if let llmModel = item.llmModel {
                PreferenceBadge(title: llmModel, tone: .neutral)
            }
        }
        if let style = item.style {
            PreferenceBadge(title: "\(style.title) style", tone: .neutral)
        }
        if item.failure?.retriedAt != nil {
            PreferenceBadge(title: "Retried", tone: .good)
        }
        if item.usedRawAt != nil {
            PreferenceBadge(title: "Used raw", tone: .neutral)
        }
    }

    @ViewBuilder
    private var footerActions: some View {
        TextAction(title: copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc", action: copyText)
            .fixedSize()
            .help("Copy the text Whispur pasted for this dictation")
        if let onAddToVocabulary {
            TextAction(title: "Add word", systemImage: "character.book.closed", action: onAddToVocabulary)
                .fixedSize()
                .help("Add to vocabulary: teach Whispur a word it misheard in this dictation")
        }
        if isMarkedWrong {
            Label("Marked as wrong", systemImage: "checkmark")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SophiieTheme.Palette.muted)
                .fixedSize()
        } else {
            TextAction(title: "Mark as wrong", systemImage: "flag", action: onMarkWrong)
                .fixedSize()
                .help("Save this dictation as a private test case for the cleanup prompt")
        }
    }

    /// The pasted text (the raw transcript after "Use raw"), or the reason
    /// for a no-speech entry, which pasted nothing.
    private var headline: String {
        if item.isNoSpeech, let anomaly = item.anomaly { return anomaly.summary }
        return item.usedRawAt == nil ? item.cleanedText : item.rawTranscript
    }

    private func copyText() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(headline, forType: .string)
        copied = true
    }

    /// Why the dictation looks wrong, and Play / Transcribe again while its
    /// recording is kept.
    private func anomalyRow(_ anomaly: DictationAnomalyMark) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(SophiieTheme.Palette.muted)
                .accessibilityHidden(true)
            Text(keptAudioURL == nil
                ? "\(anomaly.summary). Recording no longer kept."
                : "\(anomaly.summary). The recording stays on this Mac for 24 hours.")
                .font(.system(size: 11.5))
                .foregroundStyle(SophiieTheme.Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let keptAudioURL {
                TextAction(title: "Play", systemImage: "play.fill") { KeptRecordingPlayer.play(keptAudioURL) }
                    .fixedSize()
                    .help("Play the kept recording")
                if isRetrying {
                    ProgressView().controlSize(.small).accessibilityLabel("Transcribing again")
                } else {
                    TextAction(title: "Transcribe again", systemImage: "arrow.clockwise", action: onRetry)
                        .fixedSize()
                        .help("Transcribe the kept recording again and copy the text")
                }
            }
        }
    }

    private func transcriptBlock(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(SophiieTheme.Typography.captionStrong)
                .foregroundStyle(SophiieTheme.Palette.muted)
            Text(text)
                .font(SophiieTheme.Typography.mono)
                .foregroundStyle(SophiieTheme.Palette.inkSecondary)
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SophiieTheme.Palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: SophiieTheme.Radius.small, style: .continuous))
        }
    }
}

/// A dictation that produced no text: the error, and Retry / Delete while
/// its recording is still kept.
struct FailedActivityEntry: View {
    let item: PipelineResult
    var diagnostics: DictationDiagnostics?
    /// The kept recording, for Play.
    var audioURL: URL?
    let canRetry: Bool
    let isRetrying: Bool
    let onRetry: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    PreferenceBadge(title: "Failed", tone: .critical)
                    Text(item.timestamp.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 11.5))
                        .foregroundStyle(SophiieTheme.Palette.muted)
                }
                Text(item.failure?.error ?? "The dictation failed.")
                    .font(.system(size: 13))
                    .foregroundStyle(SophiieTheme.Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(SophiieTheme.Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if let diagnostics {
                    DictationDiagnosticsLine(diagnostics: diagnostics)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                if isRetrying {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Retrying")
                    Text("Retrying")
                        .font(.system(size: 12))
                        .foregroundStyle(SophiieTheme.Palette.muted)
                } else {
                    if let audioURL {
                        Button("Play") { KeptRecordingPlayer.play(audioURL) }
                            .buttonStyle(.sophiieSecondary)
                            .help("Play the kept recording")
                    }
                    if canRetry {
                        Button("Retry", action: onRetry)
                            .buttonStyle(.sophiiePrimary)
                            .help("Transcribe the kept recording again and copy the text")
                    }
                    Button("Delete", action: onDelete)
                        .buttonStyle(.sophiieSecondary)
                        .help("Delete this entry and its recording")
                }
            }
            .fixedSize()
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain)
    }

    private var detail: String {
        var parts = [item.sttProviderSummary]
        if let style = item.style { parts.append("\(style.title) style") }
        if !canRetry {
            parts.append("Recording no longer kept")
        } else {
            parts.append("Retry copies the text to the clipboard")
        }
        return parts.joined(separator: " · ")
    }
}

/// Plays a kept recording (failed or anomalous dictation), one at a time.
@MainActor
enum KeptRecordingPlayer {
    private static var sound: NSSound?

    static func play(_ url: URL) {
        sound?.stop()
        sound = NSSound(contentsOf: url, byReference: true)
        sound?.play()
    }
}

/// "Copied to clipboard" after a retry, at the bottom of the Settings window.
struct RetryToast: View {
    @ObservedObject var retrier: FailedDictationRetrier

    var body: some View {
        if let toast = retrier.toast {
            Label(toast, systemImage: "checkmark.circle.fill")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(SophiieTheme.Palette.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(SophiieTheme.Palette.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(SophiieTheme.Palette.border, lineWidth: 1))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                .padding(.bottom, 20)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}
