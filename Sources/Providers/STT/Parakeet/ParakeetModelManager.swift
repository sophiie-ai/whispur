import FluidAudio
import Foundation
import os

private let logger = Logger(subsystem: "ai.sophiie.whispur", category: "Parakeet")

/// Downloads, deletes and warms the Parakeet model, and publishes where each
/// of those stands for Settings.
@MainActor
final class ParakeetModelManager: ObservableObject, ParakeetModelDownloading {
    static let shared = ParakeetModelManager()

    enum DownloadState: Equatable {
        case notDownloaded
        /// `fraction` covers the download only, 0...1. `isPreparing` is the
        /// tail where macOS compiles the model for the Neural Engine.
        case downloading(fraction: Double, isPreparing: Bool)
        case failed(String)
        case installed(bytesOnDisk: Int64)
        /// An automatic download held back on a metered or Low Data Mode
        /// network. Partial files stay and resume.
        case waitingForNetwork
    }

    enum LoadState: Equatable {
        case unloaded
        case loading
        case loaded(ParakeetEngine.LoadReport)
        case failed(String)
    }

    @Published private(set) var downloadState: DownloadState = .notDownloaded
    @Published private(set) var loadState: LoadState = .unloaded
    /// The running download was started automatically, not by the user.
    private(set) var isAutomaticDownload = false

    let spec: ParakeetModelSpec
    private let modelsDirectory: URL
    private let engine: ParakeetEngine
    private var downloadTask: Task<Void, Never>?
    /// Bumped per download so a cancelled attempt finishing late can't
    /// overwrite the state of the one that replaced it.
    private var downloadGeneration = 0
    private var warmTask: Task<Void, Never>?
    private var downloadPriority: TaskPriority?
    /// Warm-ups and downloads held back while a dictation runs.
    private var hold = ParakeetDictationHold()
    private var resumeTask: Task<Void, Never>?
    /// How long the pipeline has to stay idle before held work resumes, so
    /// back-to-back dictations don't restart the download between each one.
    var resumeDelay: Duration = .seconds(2)
    /// Runs after a download finishes, so the app can warm the model when
    /// Parakeet is the selected provider.
    var onInstalled: (() -> Void)?
    /// Runs when the user cancels the download or deletes the model.
    var onUserStopped: (() -> Void)?

    init(
        spec: ParakeetModelSpec = .current,
        modelsDirectory: URL = ParakeetModelLocation.modelsDirectory,
        engine: ParakeetEngine = .shared
    ) {
        self.spec = spec
        self.modelsDirectory = modelsDirectory
        self.engine = engine
        refresh()
    }

    var isInstalled: Bool {
        if case .installed = downloadState { return true }
        return false
    }

    var isDownloading: Bool {
        if case .downloading = downloadState { return true }
        return false
    }

    /// Re-reads the disk. Leaves a running download alone.
    func refresh() {
        guard !isDownloading else { return }
        if ParakeetModelLocation.isInstalled(spec, in: modelsDirectory) {
            downloadState = .installed(bytesOnDisk: ParakeetModelLocation.bytesOnDisk(spec, in: modelsDirectory))
        } else if case .failed = downloadState {
            // Keep the error on screen until the user retries.
        } else if downloadState == .waitingForNetwork {
            // Still waiting; the network monitor resumes it.
        } else {
            downloadState = .notDownloaded
        }
    }

    #if DEBUG
    /// A fixed download state for renders in tests.
    func setDownloadStateForRendering(_ state: DownloadState) {
        downloadState = state
    }
    #endif

    /// Starts the download. Files already on disk (a finished file from a
    /// cancelled attempt, say) are checked against their Hugging Face
    /// checksums and kept; partial files resume.
    ///
    /// - Parameters:
    ///   - priority: The download task's priority. Automatic downloads run
    ///     at `.utility` so they never compete with dictation.
    ///   - automatic: Started by Whispur rather than the user. Only
    ///     automatic downloads pause on a metered network.
    func download(priority: TaskPriority? = nil, automatic: Bool = false) {
        guard !isDownloading else { return }
        if ParakeetModelLocation.isInstalled(spec, in: modelsDirectory) {
            if downloadState == .waitingForNetwork { downloadState = .notDownloaded }
            refresh()
            return
        }
        isAutomaticDownload = automatic
        downloadPriority = priority
        downloadState = .downloading(fraction: 0, isPreparing: false)
        if hold.isDictationActive {
            hold.holdDownload(.init(priority: priority, automatic: automatic, fraction: 0, isPreparing: false))
            logger.notice("Download held until the dictation finishes")
            return
        }
        runDownload(priority: priority, fraction: 0, isPreparing: false)
    }

    /// Starts (or resumes) the download task. The bar starts at `fraction`
    /// so a resume never moves it back.
    private func runDownload(priority: TaskPriority?, fraction: Double, isPreparing: Bool) {
        downloadGeneration += 1
        let generation = downloadGeneration
        let spec = spec
        let modelsDirectory = modelsDirectory
        let target = ParakeetModelLocation.directory(for: spec, in: modelsDirectory)
        let progress = DownloadProgressTracker(fraction: fraction, isPreparing: isPreparing)
        let onProgress: ProgressHandler = { [weak self] update in
            let (fraction, isPreparing) = progress.record(update)
            Task { @MainActor in
                guard let self, self.downloadGeneration == generation, self.isDownloading else { return }
                self.downloadState = .downloading(fraction: fraction, isPreparing: isPreparing)
            }
        }
        downloadTask = Task(priority: priority) { [weak self] in
            do {
                try FileManager.default.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
                try await AsrModels.download(to: target, version: spec.version, progressHandler: onProgress)
                try Task.checkCancellation()
                guard let self, self.downloadGeneration == generation else { return }
                self.downloadTask = nil
                self.isAutomaticDownload = false
                self.downloadState = .notDownloaded
                self.refresh()
                logger.info("Downloaded \(spec.displayName, privacy: .public)")
                if self.isInstalled { self.onInstalled?() }
            } catch {
                guard let self, self.downloadGeneration == generation else { return }
                self.downloadTask = nil
                self.isAutomaticDownload = false
                if error is CancellationError || Task.isCancelled || (error as? URLError)?.code == .cancelled {
                    self.downloadState = .notDownloaded
                    self.refresh()
                } else {
                    logger.error("Download failed: \(error.localizedDescription, privacy: .public)")
                    self.downloadState = .failed(Self.describe(error))
                }
            }
        }
    }

    /// The user's Cancel.
    func cancelDownload() {
        stopDownload()
        onUserStopped?()
    }

    /// Cancels an automatic download without counting as the user's Cancel.
    func cancelAutomaticDownload() {
        stopDownload()
    }

    /// Stops an automatic download, or holds back one that hasn't started,
    /// until the network is unmetered. A download the user started keeps
    /// going.
    func pauseForNetwork() {
        guard !isInstalled else { return }
        if isDownloading {
            guard isAutomaticDownload else { return }
            stopDownload()
        }
        downloadState = .waitingForNetwork
    }

    private func stopDownload() {
        downloadGeneration += 1
        downloadTask?.cancel()
        downloadTask = nil
        hold.dropDownload()
        isAutomaticDownload = false
        downloadState = .notDownloaded
        refresh()
    }

    /// Removes the model from disk and memory.
    func delete() async {
        stopDownload()
        onUserStopped?()
        warmTask?.cancel()
        warmTask = nil
        hold.dropWarm()
        await engine.unload()
        loadState = .unloaded
        do {
            let directory = ParakeetModelLocation.directory(for: spec, in: modelsDirectory)
            if FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.removeItem(at: directory)
            }
        } catch {
            logger.error("Delete failed: \(error.localizedDescription, privacy: .public)")
            downloadState = .failed("Couldn't delete the model: \(error.localizedDescription)")
            return
        }
        downloadState = .notDownloaded
        refresh()
    }

    /// Loads the model in the background so the first dictation doesn't pay
    /// for it. No-op when it isn't downloaded or is already loaded. Asked
    /// for while a dictation runs, it waits for the dictation to finish.
    func warm() {
        guard isInstalled, warmTask == nil else { return }
        if case .loaded = loadState { return }
        if hold.isDictationActive {
            hold.holdWarm()
            logger.notice("Warm-up deferred until the dictation finishes")
            StartLatencyTrace.mark("Parakeet warm-up deferred")
            return
        }
        loadState = .loading
        let spec = spec
        let directory = modelsDirectory
        let engine = engine
        warmTask = Task(priority: .utility) { [weak self] in
            do {
                let report = try await engine.load(spec, from: directory, priority: .utility)
                await MainActor.run {
                    guard let self else { return }
                    self.warmTask = nil
                    self.loadState = report.map { .loaded($0) } ?? .unloaded
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
                    self.warmTask = nil
                    self.loadState = Task.isCancelled ? .unloaded : .failed(error.localizedDescription)
                }
            }
        }
    }

    /// Frees the model's memory (the user picked another provider).
    func unload() {
        warmTask?.cancel()
        warmTask = nil
        hold.dropWarm()
        loadState = .unloaded
        let engine = engine
        Task { await engine.unload() }
    }

    /// A dictation started (`active`) or the pipeline went back to idle.
    ///
    /// A running download stops when a dictation starts; partial files stay
    /// and it resumes, from the same point on the bar, once the pipeline has
    /// been idle for `resumeDelay`. A warm-up asked for meanwhile starts then
    /// too. Neither counts as the user stopping anything.
    func dictationChanged(active: Bool) {
        guard hold.setDictationActive(active) else { return }
        resumeTask?.cancel()
        resumeTask = nil
        if active {
            guard downloadTask != nil, case let .downloading(fraction, isPreparing) = downloadState else { return }
            downloadGeneration += 1
            downloadTask?.cancel()
            downloadTask = nil
            hold.holdDownload(.init(priority: downloadPriority, automatic: isAutomaticDownload, fraction: fraction, isPreparing: isPreparing))
            logger.notice("Download paused while dictating")
            StartLatencyTrace.mark("Parakeet download paused")
            return
        }
        guard hold.hasHeldWork else { return }
        let delay = resumeDelay
        resumeTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.resumeTask = nil
            self.resumeHeldWork()
        }
    }

    private func resumeHeldWork() {
        for work in hold.takeResumable() {
            switch work {
            case let .download(held):
                // A cancel, delete or network wait in the meantime drops the
                // held download, so this one is still wanted.
                guard isDownloading, downloadTask == nil else { continue }
                logger.notice("Download resumed after the dictation")
                runDownload(priority: held.priority, fraction: held.fraction, isPreparing: held.isPreparing)
            case .warm:
                logger.notice("Starting the deferred warm-up")
                warm()
            }
        }
    }

    static func describe(_ error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost:
                return "You're offline. Connect to the internet and try again."
            case .timedOut:
                return "The download timed out. Try again."
            default:
                break
            }
        }
        return "The download failed: \(error.localizedDescription)"
    }
}

/// Turns FluidAudio's progress callbacks into one bar that only moves
/// forward. Its download step loads each Core ML bundle in turn and every
/// load reports its own 0...1 run, so the raw fraction jumps back.
final class DownloadProgressTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var highest: Double
    private var preparing: Bool

    /// A resumed download starts where the paused one stood.
    init(fraction: Double = 0, isPreparing: Bool = false) {
        highest = fraction
        preparing = isPreparing
    }

    func record(_ progress: DownloadProgress) -> (fraction: Double, isPreparing: Bool) {
        lock.lock()
        defer { lock.unlock() }
        switch progress.phase {
        case .listing:
            break
        case .downloading:
            // The download is the first half of each run; the rest compiles.
            highest = max(highest, min(progress.fractionCompleted / 0.5, 1))
        case .compiling:
            highest = 1
            preparing = true
        }
        return (highest, preparing)
    }
}

/// Parakeet's background work around a dictation.
///
/// A dictation is the one thing that has to feel instant, and on a fresh Mac
/// both the model's first load (macOS compiling it for the Neural Engine)
/// and its download compete with it for CPU, disk and network. So neither
/// starts while a dictation runs: a warm-up asked for meanwhile waits, a
/// running download stops (partial files stay), and both pick up once the
/// pipeline is idle again. A load already under way keeps going: Core ML
/// can't pause one, and a transcription that needs the model shares it.
struct ParakeetDictationHold: Equatable {
    struct HeldDownload: Equatable {
        var priority: TaskPriority?
        var automatic: Bool
        /// Where the bar stood, so the resume starts there.
        var fraction: Double
        var isPreparing: Bool
    }

    enum Work: Equatable {
        case download(HeldDownload)
        case warm
    }

    private(set) var isDictationActive = false
    private(set) var warmPending = false
    private(set) var heldDownload: HeldDownload?

    var hasHeldWork: Bool { warmPending || heldDownload != nil }

    /// - Returns: false when nothing changed.
    mutating func setDictationActive(_ active: Bool) -> Bool {
        guard active != isDictationActive else { return false }
        isDictationActive = active
        return true
    }

    mutating func holdWarm() { warmPending = true }
    mutating func dropWarm() { warmPending = false }
    mutating func holdDownload(_ download: HeldDownload) { heldDownload = download }
    mutating func dropDownload() { heldDownload = nil }

    /// The held work, download first, cleared. Nothing while a dictation
    /// runs: a resume that lost the race with the next dictation waits for
    /// that one to finish too.
    mutating func takeResumable() -> [Work] {
        guard !isDictationActive else { return [] }
        var work: [Work] = []
        if let heldDownload { work.append(.download(heldDownload)) }
        if warmPending { work.append(.warm) }
        heldDownload = nil
        warmPending = false
        return work
    }
}
