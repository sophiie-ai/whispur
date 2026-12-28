import AVFoundation
import AudioToolbox
import Combine
import CoreAudio
import Foundation
import os

private let logger = Logger(subsystem: "ai.sophiie.whispur", category: "AudioRecorder")

/// Records microphone input to a temporary file using `AVAudioEngine`.
///
/// The engine writes buffers in the input node's native format. The pipeline
/// normalizes that file to 16 kHz mono WAV before sending it to STT.
///
/// Starting the engine takes ~100 ms on a built-in mic and much longer on
/// Bluetooth or a selected non-default device, so it runs on `controlQueue`
/// instead of the main thread. Start, stop and cleanup are serialized on
/// that queue: a stop that arrives while the engine is still starting waits
/// for the start, then stops it. That serialization is what the unchecked
/// Sendable relies on.
final class AudioRecorder: ObservableObject, @unchecked Sendable {
    @Published var audioLevel: Float = 0

    var isRecording: Bool { recordingFlag.withLock { $0 } }

    /// Fires once when the first non-silent buffer arrives.
    var onRecordingReady: (() -> Void)?

    /// Fires on the main thread, at most once per recording, when the live
    /// mic check (`MicHealthMonitor`) finds the audio broken.
    var onMicHealthIssue: ((MicHealthIssue) -> Void)?

    /// The current recording uses the Mac's built-in microphone. Set when
    /// the engine starts.
    var currentInputIsBuiltIn: Bool { inputIsBuiltIn.withLock { $0 } }

    /// Receives every captured buffer on the audio thread, for streaming.
    /// Set it before `startRecording` and clear it after `stopRecording`.
    ///
    /// A recording started with `holdingAudioUntilHandler` keeps the buffers
    /// that arrive while this is nil; setting a handler replays them to it
    /// first, in order, so a stream opened late still hears the first word.
    ///
    /// The replay runs outside the lock the audio tap takes, so incoming
    /// audio never waits for the backlog: buffers that arrive meanwhile join
    /// the held ones, and the handler goes live only once nothing is held.
    var onAudioBuffer: ((AVAudioPCMBuffer) -> Void)? {
        get { audioRoute.withLockUnchecked { $0.handler } }
        set {
            guard let newValue else {
                audioRoute.withLockUnchecked { $0.handler = nil }
                return
            }
            while true {
                let backlog: [AVAudioPCMBuffer] = audioRoute.withLockUnchecked { route in
                    let held = route.held
                    route.held.removeAll()
                    if held.isEmpty {
                        route.holding = false
                        route.handler = newValue
                    }
                    return held
                }
                if backlog.isEmpty { return }
                for buffer in backlog { newValue(buffer) }
            }
        }
    }

    /// Drops audio kept for a late `onAudioBuffer` that is not coming (the
    /// recording is not streamed).
    func dropHeldAudio() {
        audioRoute.withLockUnchecked { route in
            route.held.removeAll()
            route.holding = false
        }
    }

    private var audioEngine: AVAudioEngine?
    private var audioFile: AVAudioFile?
    private var tempFileURL: URL?
    private let fileQueue = DispatchQueue(label: "ai.sophiie.whispur.audio-file", qos: .userInitiated)
    private let controlQueue = DispatchQueue(label: "ai.sophiie.whispur.audio-control", qos: .userInteractive)
    private let recordingFlag = OSAllocatedUnfairLock(initialState: false)
    /// Counts stop and discard requests when they are made, not when they
    /// run on `controlQueue`. A start given a `startTicket` refuses to open
    /// the microphone if any stop was requested since, so a stop that
    /// reached the queue before its start still wins.
    private let stopRequests = OSAllocatedUnfairLock(initialState: 0)

    /// Test seam: replaces the `AVAudioEngine` start and returns the file it
    /// "recorded" to, so start/stop ordering is testable without a microphone.
    var startEngineForTesting: (() throws -> URL)?

    /// Where tap buffers go besides the file. Locked because the handler is
    /// set on the main thread and called on the audio thread, and a replay
    /// must not let a newer buffer overtake the held ones.
    private struct AudioRoute {
        var handler: ((AVAudioPCMBuffer) -> Void)?
        var holding = false
        var held: [AVAudioPCMBuffer] = []
    }
    private let audioRoute = OSAllocatedUnfairLock(uncheckedState: AudioRoute())
    /// Enough for the few seconds an early capture can wait for a stream.
    private static let maxHeldBuffers = 128

    /// What the running engine has delivered since it started.
    enum FirstAudio {
        /// No buffers at all.
        case none
        /// Buffers, but every sample is zero: a muted mic, some virtual
        /// devices, or a Bluetooth headset still switching profile.
        case silent
        case heard
    }
    /// Locked because the audio thread writes it and the pipeline reads it.
    private let firstAudioState = OSAllocatedUnfairLock(initialState: FirstAudio.none)
    var firstAudio: FirstAudio { firstAudioState.withLock { $0 } }

    private var smoothedLevel: Float = 0
    /// Level updates are throttled to ~30 Hz on the main thread; the tap
    /// callback runs at ~47 Hz so publishing every sample is wasteful.
    private var lastLevelPublishTime: CFAbsoluteTime = 0

    private var metricSampleRate: Double = 0
    private var metricChannelCount: Int = 0
    private var metricDeviceName: String?
    private var metricTotalFrames: Int64 = 0
    private var bufferMetrics: [BufferMetric] = []
    private var metricInputIsBluetooth: Bool?
    private var metricStartedAfterDeviceUnavailable = false
    private var metricRestartedWithoutAudio = false
    /// Fed on the audio thread; read once the tap is removed, like
    /// `bufferMetrics`.
    private var micHealth = MicHealthMonitor()
    private var micHealthReported = false
    private let inputIsBuiltIn = OSAllocatedUnfairLock(initialState: false)
    /// When the last engine start failed because the input device was
    /// unavailable (CoreAudio '!dev', e.g. a Bluetooth headset switching
    /// profile). The next start soon after is noted as a retry of it, for
    /// diagnostics. Whispur does not retry by itself.
    private var lastDeviceUnavailableStart: TimeInterval?
    static let deviceUnavailableRetryWindow: TimeInterval = 60
    /// `kAudioHardwareBadDeviceError`, '!dev'.
    static let deviceUnavailableErrorCode = 560_227_702

    static func requestMicrophoneAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    static var hasMicrophoneAccess: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    /// Set once the input path has been touched, by a warm-up or a real
    /// start. Only read and written on `controlQueue`.
    private var inputPathWarmed = false

    /// Loads the input side of the audio stack once, so the first recording
    /// after the microphone is granted doesn't pay for it: the audio
    /// frameworks and the device's HAL plug-in, the input node for the
    /// current device, its format, and the engine's render resources.
    ///
    /// The engine is prepared, never started, so the input device doesn't
    /// run, nothing is recorded and macOS shows no microphone-in-use
    /// indicator. Runs on `controlQueue`, so a real start that arrives
    /// meanwhile waits for it rather than racing it. No-op without
    /// microphone access, after the first call, and once a recording has
    /// run.
    func warmUpInputPath() {
        guard startEngineForTesting == nil else { return }
        controlQueue.async { [self] in
            guard !inputPathWarmed, !isRecording else { return }
            inputPathWarmed = true
            guard Self.hasMicrophoneAccess, AVCaptureDevice.default(for: .audio) != nil else { return }
            let started = ProcessInfo.processInfo.systemUptime
            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            applyPreferredInputDevice(to: inputNode)
            let format = inputNode.outputFormat(forBus: 0)
            engine.prepare()
            engine.reset()
            let elapsed = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
            logger.notice("Input path warmed in \(elapsed, privacy: .public) ms without starting the engine. sampleRate=\(format.sampleRate, privacy: .public)")
        }
    }

    /// Take one when a start is decided, before it is scheduled; pass it to
    /// `startRecording` so a stop requested in between cancels the start.
    func startTicket() -> Int {
        stopRequests.withLock { $0 }
    }

    /// Starts the engine off the main thread and returns once it runs.
    /// `holdingAudioUntilHandler` keeps the audio for an `onAudioBuffer`
    /// set after the start (see that property). With a `ticket`, throws
    /// `AudioError.startCancelled` without touching the microphone if a stop
    /// or discard was requested after the ticket was taken.
    func startRecording(holdingAudioUntilHandler: Bool = false, ticket: Int? = nil) async throws {
        audioLevel = 0
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            controlQueue.async { [self] in
                do {
                    if let ticket, stopRequests.withLock({ $0 }) != ticket {
                        throw AudioError.startCancelled
                    }
                    metricRestartedWithoutAudio = false
                    try startEngine(holdingAudio: holdingAudioUntilHandler)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Replaces an engine that runs but has delivered no buffers with a new
    /// one, for the same recording: a handler set for a stream, or audio
    /// being held for one, carries over. Does nothing if a buffer arrived
    /// by the time this runs, so a slow start is not cut off.
    ///
    /// Take the `ticket` in the same main-thread turn as the decision to
    /// restart. A stop or discard requested after it wins: this throws
    /// `AudioError.startCancelled` and leaves the microphone closed.
    func restartIfNoAudio(ticket: Int) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            controlQueue.async { [self] in
                do {
                    guard stopRequests.withLock({ $0 }) == ticket, isRecording else {
                        throw AudioError.startCancelled
                    }
                    if firstAudio == .none {
                        // Whether the engine still claims to run tells a
                        // stopped engine from one that runs without input.
                        logger.notice(
                            """
                            No audio since the engine started; restarting it. \
                            engineRunning=\(self.audioEngine?.isRunning ?? false, privacy: .public) \
                            bluetooth=\(self.metricInputIsBluetooth ?? false, privacy: .public) \
                            builtIn=\(self.currentInputIsBuiltIn, privacy: .public) \
                            sampleRate=\(self.metricSampleRate, privacy: .public)
                            """
                        )
                        tearDownEngine()
                        metricRestartedWithoutAudio = true
                        try startEngine(holdingAudio: nil)
                    }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Runs on `controlQueue`. A nil `holdingAudio` keeps the audio route
    /// as it is, for a restart within one recording.
    private func startEngine(holdingAudio: Bool?) throws {
        guard !isRecording else { return }
        firstAudioState.withLock { $0 = .none }
        if let startEngineForTesting {
            removeTempFile()
            tempFileURL = try startEngineForTesting()
            metricChannelCount = 0
            metricDeviceName = nil
            metricInputIsBluetooth = nil
            metricStartedAfterDeviceUnavailable = false
            micHealth.reset(sampleRate: 0)
            inputIsBuiltIn.withLock { $0 = false }
            if let holdingAudio { resetAudioRoute(holdingAudio: holdingAudio) }
            recordingFlag.withLock { $0 = true }
            return
        }
        let started = ProcessInfo.processInfo.systemUptime
        guard AVCaptureDevice.default(for: .audio) != nil else {
            throw AudioError.noInputDevice
        }

        removeTempFile()
        inputPathWarmed = true

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        applyPreferredInputDevice(to: inputNode)
        let inputFormat = inputNode.outputFormat(forBus: 0)
        let inputReady = ProcessInfo.processInfo.systemUptime

        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw AudioError.noInputDevice
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("caf")

        let file = try AVAudioFile(forWriting: tempURL, settings: inputFormat.settings)

        smoothedLevel = 0
        lastLevelPublishTime = 0
        audioEngine = engine
        audioFile = file
        tempFileURL = tempURL
        metricSampleRate = inputFormat.sampleRate
        metricChannelCount = Int(inputFormat.channelCount)
        metricDeviceName = Self.currentDeviceName(of: inputNode)
        metricTotalFrames = 0
        bufferMetrics.removeAll(keepingCapacity: true)
        let transport = Self.currentInputTransport(of: inputNode)
        metricInputIsBluetooth = transport.isBluetooth
        inputIsBuiltIn.withLock { $0 = transport.isBuiltIn }
        micHealth.reset(sampleRate: inputFormat.sampleRate)
        micHealthReported = false
        if let holdingAudio { resetAudioRoute(holdingAudio: holdingAudio) }

        // 4096 frames is ~85 ms at 48 kHz. Asking for less does not get
        // first audio sooner: the tap's supported range starts at 100 ms.
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: nil) { [weak self] buffer, _ in
            self?.handleIncomingBuffer(buffer)
        }

        engine.prepare()

        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            audioEngine = nil
            audioFile = nil
            tempFileURL = nil
            if (error as NSError).code == Self.deviceUnavailableErrorCode {
                lastDeviceUnavailableStart = ProcessInfo.processInfo.systemUptime
                logger.notice("Audio engine start failed: the input device is unavailable ('!dev')")
            }
            throw AudioError.recordingFailed("Audio engine failed to start: \(error.localizedDescription)")
        }

        recordingFlag.withLock { $0 = true }
        let now = ProcessInfo.processInfo.systemUptime
        if let failedAt = lastDeviceUnavailableStart {
            metricStartedAfterDeviceUnavailable = now - failedAt <= Self.deviceUnavailableRetryWindow
            lastDeviceUnavailableStart = nil
        } else {
            metricStartedAfterDeviceUnavailable = false
        }
        logger.notice(
            """
            Recording started in \(Int((now - started) * 1000), privacy: .public) ms \
            (input node \(Int((inputReady - started) * 1000), privacy: .public) ms, \
            start \(Int((now - inputReady) * 1000), privacy: .public) ms). \
            sampleRate=\(inputFormat.sampleRate, privacy: .public) channels=\(inputFormat.channelCount, privacy: .public)
            """
        )
    }

    private func resetAudioRoute(holdingAudio: Bool) {
        audioRoute.withLockUnchecked { route in
            route.held.removeAll()
            route.holding = holdingAudio && route.handler == nil
        }
    }

    /// Stops the engine and returns the recording. Waits for a start that
    /// is still in flight, so it never misses an engine that is warming up.
    func stopRecording() -> (url: URL, metrics: RecordingMetrics)? {
        stopRequests.withLock { $0 &+= 1 }
        let result = controlQueue.sync { stopEngine() }
        audioLevel = 0
        return result
    }

    /// Runs on `controlQueue`. Closes the microphone and the file.
    private func tearDownEngine() {
        recordingFlag.withLock { $0 = false }

        // removeTap guarantees no further tap callbacks, so bufferMetrics is
        // safe to read on the calling thread after this returns.
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil

        // Drain any pending async writes before releasing the file handle so
        // the last buffer actually lands on disk.
        fileQueue.sync {
            audioFile = nil
        }
    }

    /// Runs on `controlQueue`.
    private func stopEngine() -> (url: URL, metrics: RecordingMetrics)? {
        guard isRecording else { return nil }

        tearDownEngine()

        let metrics = RecordingMetrics(
            sampleRate: metricSampleRate,
            totalFrames: metricTotalFrames,
            buffers: bufferMetrics,
            channelCount: metricChannelCount,
            inputDeviceName: metricDeviceName,
            micHealth: micHealth.report,
            inputIsBluetooth: metricInputIsBluetooth,
            startedAfterDeviceUnavailable: metricStartedAfterDeviceUnavailable,
            restartedWithoutAudio: metricRestartedWithoutAudio
        )

        smoothedLevel = 0
        lastLevelPublishTime = 0
        dropHeldAudio()

        logger.info("Recording stopped")
        guard let url = tempFileURL else { return nil }
        return (url, metrics)
    }

    func cleanup() {
        controlQueue.sync { removeTempFile() }
    }

    /// Stops the recording and deletes its file without waiting, so a
    /// discarded early capture never blocks the main thread on an engine
    /// that is still starting. Serialized with every other start and stop.
    func discardRecording() {
        stopRequests.withLock { $0 &+= 1 }
        audioLevel = 0
        controlQueue.async { [self] in
            _ = stopEngine()
            removeTempFile()
        }
    }

    /// Waits for every queued start and stop. Tests only.
    func waitForPendingWorkForTesting() {
        controlQueue.sync {}
    }

    /// Delivers a buffer as the audio tap would. Tests only.
    func receiveBufferForTesting(_ buffer: AVAudioPCMBuffer) {
        handleIncomingBuffer(buffer)
    }

    /// Runs on `controlQueue`.
    private func removeTempFile() {
        if let url = tempFileURL {
            try? FileManager.default.removeItem(at: url)
        }
        tempFileURL = nil
        audioFile = nil
    }

    private func applyPreferredInputDevice(to inputNode: AVAudioInputNode) {
        let uid = UserDefaults.standard.string(forKey: "preferredAudioInputUID") ?? ""
        guard !uid.isEmpty,
              var deviceID = AudioDevice.resolveDeviceID(forUID: uid),
              let audioUnit = inputNode.audioUnit
        else { return }

        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &deviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        if status != noErr {
            logger.error("Failed to set preferred input device (uid=\(uid, privacy: .public) status=\(status, privacy: .public))")
        } else {
            logger.info("Using preferred input device uid=\(uid, privacy: .public) id=\(deviceID, privacy: .public)")
        }
    }

    private func handleIncomingBuffer(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0 else { return }

        let (rms, peak) = levels(for: buffer)

        let frameCount = Int(buffer.frameLength)
        metricTotalFrames &+= Int64(frameCount)
        bufferMetrics.append(BufferMetric(frameCount: frameCount, rms: rms, peak: peak))
        checkMicHealth(buffer)

        let firstSound = firstAudioState.withLock { state in
            guard state != .heard else { return false }
            state = rms > 0 ? .heard : .silent
            return state == .heard
        }
        if firstSound {
            DispatchQueue.main.async { [weak self] in
                self?.onRecordingReady?()
            }
        }

        // Hand the buffer off to the writer queue async so the audio tap
        // callback never stalls on disk I/O. `fileQueue` is serial and
        // flushed synchronously in `stopRecording`, so ordering is preserved
        // and no write is lost.
        fileQueue.async { [weak self] in
            guard let self, let audioFile = self.audioFile else { return }
            do {
                try audioFile.write(from: buffer)
            } catch {
                logger.error("Failed to write audio buffer: \(error.localizedDescription, privacy: .public)")
            }
        }

        // Only the hand-off happens under the lock; the handler runs after.
        // The tap is the only caller, so its buffers stay in order.
        let handler: ((AVAudioPCMBuffer) -> Void)? = audioRoute.withLockUnchecked { route in
            if let handler = route.handler { return handler }
            if route.holding, route.held.count < Self.maxHeldBuffers {
                route.held.append(buffer)
            }
            return nil
        }
        handler?(buffer)

        let scaledLevel = min(rms * 12, 1)
        if scaledLevel > smoothedLevel {
            smoothedLevel = (smoothedLevel * 0.25) + (scaledLevel * 0.75)
        } else {
            smoothedLevel = (smoothedLevel * 0.7) + (scaledLevel * 0.3)
        }

        // Throttle UI publishes to ~30 Hz. The tap fires at ~47 Hz; the
        // waveform and level meter can't visually distinguish anything
        // faster, so batching cuts main-thread dispatch overhead.
        let now = CFAbsoluteTimeGetCurrent()
        if now - lastLevelPublishTime >= 1.0 / 30.0 {
            lastLevelPublishTime = now
            let published = smoothedLevel
            DispatchQueue.main.async { [weak self] in
                self?.audioLevel = published
            }
        }
    }

    /// Feeds the live mic check and reports its first flag once.
    private func checkMicHealth(_ buffer: AVAudioPCMBuffer) {
        let frameCount = Int(buffer.frameLength)
        let uptime = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000_000
        let issue: MicHealthIssue?
        if let channelData = buffer.floatChannelData {
            issue = micHealth.process(UnsafeBufferPointer(start: channelData[0], count: frameCount), uptime: uptime)
        } else if let channelData = buffer.int16ChannelData {
            issue = micHealth.process(UnsafeBufferPointer(start: channelData[0], count: frameCount), uptime: uptime)
        } else {
            issue = nil
        }
        guard let issue, !micHealthReported else { return }
        micHealthReported = true
        let report = micHealth.report
        logger.notice("Mic audio looks broken: \(issue.rawValue, privacy: .public) after \(report.flaggedAfterSeconds ?? 0, privacy: .public) s (rate ratio \(report.measuredRateRatio ?? 0, privacy: .public), dropouts \(report.dropoutCount, privacy: .public))")
        DispatchQueue.main.async { [weak self] in
            self?.onMicHealthIssue?(issue)
        }
    }

    /// RMS and peak of the first channel, both 0...1.
    private func levels(for buffer: AVAudioPCMBuffer) -> (rms: Float, peak: Float) {
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return (0, 0) }

        if let channelData = buffer.floatChannelData {
            var sum: Float = 0
            var peak: Float = 0
            for frame in 0..<frameCount {
                let sample = channelData[0][frame]
                sum += sample * sample
                peak = max(peak, abs(sample))
            }
            return (sqrt(sum / Float(frameCount)), peak)
        }

        if let channelData = buffer.int16ChannelData {
            var sum: Float = 0
            var peak: Float = 0
            for frame in 0..<frameCount {
                let sample = Float(channelData[0][frame]) / Float(Int16.max)
                sum += sample * sample
                peak = max(peak, abs(sample))
            }
            return (sqrt(sum / Float(frameCount)), peak)
        }

        return (0, 0)
    }

    /// Whether the input node records from a Bluetooth device or from the
    /// built-in microphone. The system default input often shows up as an
    /// aggregate (`CADefaultDeviceAggregate-…`); then the default input
    /// device behind it decides. Nil Bluetooth when unknown.
    private static func currentInputTransport(of inputNode: AVAudioInputNode) -> (isBluetooth: Bool?, isBuiltIn: Bool) {
        guard let deviceID = currentDeviceID(of: inputNode) else { return (nil, false) }
        var transport = AudioDevice.transportType(of: deviceID)
        if transport == nil || transport == kAudioDeviceTransportTypeAggregate,
           let defaultInput = AudioDevice.defaultInputDeviceID(),
           let behind = AudioDevice.transportType(of: defaultInput) {
            transport = behind
        }
        guard let transport else { return (nil, false) }
        return (AudioDevice.isBluetooth(transport), transport == kAudioDeviceTransportTypeBuiltIn)
    }

    /// The name of the device the input node records from, for diagnostics.
    private static func currentDeviceName(of inputNode: AVAudioInputNode) -> String? {
        currentDeviceID(of: inputNode).flatMap(AudioDevice.name(of:))
    }

    private static func currentDeviceID(of inputNode: AVAudioInputNode) -> AudioDeviceID? {
        guard let audioUnit = inputNode.audioUnit else { return nil }
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioUnitGetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &deviceID,
            &size
        )
        guard status == noErr, deviceID != kAudioObjectUnknown else { return nil }
        return deviceID
    }
}

/// Per-buffer RMS and peak captured during recording.
struct BufferMetric {
    let frameCount: Int
    let rms: Float
    /// The loudest sample in the buffer, 0...1.
    var peak: Float = 0
}

/// Raw voice-activity data collected while recording. Used by the pipeline to
/// decide whether the recording contains enough real speech to send to STT.
struct RecordingMetrics {
    let sampleRate: Double
    let totalFrames: Int64
    let buffers: [BufferMetric]
    /// Input channels, for diagnostics. 0 when unknown.
    var channelCount: Int = 0
    /// The input device's name, for diagnostics.
    var inputDeviceName: String?
    /// What the live mic check found (`MicHealthMonitor`).
    var micHealth = MicHealthReport()
    /// Nil when unknown.
    var inputIsBluetooth: Bool?
    /// The engine started soon after a start failed because the device
    /// was unavailable ('!dev').
    var startedAfterDeviceUnavailable = false
    /// The first engine delivered no audio, so Whispur restarted it.
    var restartedWithoutAudio = false

    var totalDurationSeconds: Double {
        sampleRate > 0 ? Double(totalFrames) / sampleRate : 0
    }
}

enum AudioError: LocalizedError {
    case noInputDevice
    case recordingFailed(String)
    case microphoneNotAuthorized
    case startCancelled

    var errorDescription: String? {
        switch self {
        case .noInputDevice:
            return "No microphone input device is available."
        case .recordingFailed(let message):
            return message
        case .microphoneNotAuthorized:
            return "Microphone access is not authorized."
        case .startCancelled:
            return "The recording was stopped before it started."
        }
    }
}
