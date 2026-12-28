import AVFoundation
import XCTest
@testable import Whispur

/// A recording whose engine runs but delivers no audio must not stay on
/// "Preparing": the engine is restarted once, then the dictation fails.
@MainActor
final class FirstAudioTimeoutTests: XCTestCase {
    private var scratch: URL!
    private var history: PipelineHistoryStore!

    override func setUpWithError() throws {
        scratch = try DiagnosticsTestSupport.makeScratch("first-audio")
        history = PipelineHistoryStore(fileURL: scratch.appendingPathComponent("history.json"))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: scratch)
    }

    /// The fake engine's starts. `onStart` runs on the recorder's queue with
    /// the start's number, from 1.
    private final class Engine: @unchecked Sendable {
        private let lock = NSLock()
        private var urls: [URL] = []
        var onStart: (Int) throws -> Void = { _ in }

        var starts: Int { lock.withLock { urls.count } }
        var files: [URL] { lock.withLock { urls } }
        func add(_ url: URL) -> Int { lock.withLock { urls.append(url); return urls.count } }
    }

    private func make(timeout: Duration = .milliseconds(60)) -> (DictationPipeline, AudioRecorder, Engine) {
        let recorder = AudioRecorder()
        let engine = Engine()
        let dir = scratch!
        recorder.startEngineForTesting = {
            let url = dir.appendingPathComponent(UUID().uuidString).appendingPathExtension("caf")
            FileManager.default.createFile(atPath: url.path, contents: Data())
            try engine.onStart(engine.add(url))
            return url
        }
        let client = ProviderHTTPClient(
            session: URLSession(configuration: .ephemeral),
            requestLog: ProviderRequestLog(fileURL: scratch.appendingPathComponent("requests.json"))
        )
        let pipeline = DictationPipeline(
            recorder: recorder,
            registry: ProviderRegistry(httpClient: client),
            historyStore: history,
            httpClient: client
        )
        pipeline.assumeMicrophoneStatusForTesting(.authorized)
        pipeline.soundVolume = 0
        pipeline.muteSystemAudioWhileRecording = false
        pipeline.firstAudioTimeout = timeout
        return (pipeline, recorder, engine)
    }

    private func buffer(_ sample: Float) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512)!
        buffer.frameLength = 512
        for frame in 0..<512 { buffer.floatChannelData![0][frame] = sample }
        return buffer
    }

    private func wait(_ what: String, line: UInt = #line, until condition: () -> Bool) async {
        await DiagnosticsTestSupport.settle(until: condition)
        XCTAssertTrue(condition(), what, line: line)
    }

    /// Several timeouts, for checking that nothing more happens.
    private func waitOutTheTimeout(_ recorder: AudioRecorder) async {
        try? await Task.sleep(for: .milliseconds(300))
        recorder.waitForPendingWorkForTesting()
        for _ in 0..<10 { await Task.yield() }
    }

    private func assertMicrophoneClosed(_ recorder: AudioRecorder, _ engine: Engine, line: UInt = #line) {
        recorder.waitForPendingWorkForTesting()
        XCTAssertFalse(recorder.isRecording, "the microphone is closed", line: line)
        for url in engine.files {
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "no recording is left behind", line: line)
        }
    }

    // MARK: - No buffers

    func testNoAudioRestartsTheEngineAndRecovers() async {
        let (pipeline, recorder, engine) = make(timeout: .milliseconds(200))
        pipeline.startRecording(triggerMode: .toggle)
        await wait("the engine is restarted") { engine.starts == 2 && recorder.isRecording }
        XCTAssertEqual(pipeline.phase, .starting)
        XCTAssertEqual(pipeline.activeTriggerMode, .toggle, "the same shortcut still stops it")

        recorder.receiveBufferForTesting(buffer(0.1))
        await wait("the dictation goes live") { pipeline.phase == .recording }
        try? await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(pipeline.phase, .recording)
        XCTAssertEqual(engine.starts, 2)
        XCTAssertEqual(recorder.stopRecording()?.metrics.restartedWithoutAudio, true, "noted for diagnostics")
        pipeline.cancel()
    }

    func testStillNoAudioFailsAndTheNextStartWorks() async {
        let (pipeline, recorder, engine) = make()
        pipeline.startRecording(triggerMode: .toggle)
        await wait("it ends with an error") { pipeline.phase == .error(DictationPipeline.noAudioMessage) }
        XCTAssertEqual(engine.starts, 2, "restarted once only")
        assertMicrophoneClosed(recorder, engine)
        XCTAssertEqual(history.diagnostics.items.first?.errorMessage, DictationPipeline.noAudioMessage)

        pipeline.firstAudioTimeout = .seconds(10)
        XCTAssertTrue(pipeline.canStartRecording)
        pipeline.startRecording(triggerMode: .hold)
        await wait("the next press records") { recorder.isRecording }
        recorder.receiveBufferForTesting(buffer(0.1))
        await wait("the next press goes live") { pipeline.phase == .recording }
        XCTAssertEqual(recorder.stopRecording()?.metrics.restartedWithoutAudio, false)
        pipeline.cancel()
    }

    func testAFailedRestartEndsInTheError() async {
        let (pipeline, recorder, engine) = make()
        engine.onStart = { if $0 == 2 { throw AudioError.noInputDevice } }
        pipeline.startRecording(triggerMode: .hold)
        await wait("it ends with an error") { pipeline.phase == .error(DictationPipeline.noAudioMessage) }
        recorder.waitForPendingWorkForTesting()
        XCTAssertFalse(recorder.isRecording)
    }

    // MARK: - Slow or silent inputs

    func testASlowStartIsLeftAlone() async {
        let (pipeline, recorder, engine) = make(timeout: .milliseconds(400))
        pipeline.startRecording(triggerMode: .hold)
        await wait("the engine runs") { recorder.isRecording }
        try? await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(pipeline.phase, .starting)
        recorder.receiveBufferForTesting(buffer(0.1))
        await wait("it goes live") { pipeline.phase == .recording }
        try? await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(engine.starts, 1)
        XCTAssertEqual(pipeline.phase, .recording)
        pipeline.cancel()
    }

    /// Audio that arrives between the decision and the restart wins.
    func testARestartIsSkippedOnceAudioArrived() async throws {
        let (_, recorder, engine) = make()
        try await recorder.startRecording()
        recorder.receiveBufferForTesting(buffer(0))
        try await recorder.restartIfNoAudio(ticket: recorder.startTicket())
        XCTAssertEqual(engine.starts, 1)
        recorder.discardRecording()
        assertMicrophoneClosed(recorder, engine)
    }

    func testSilentBuffersGoLiveWithoutARestart() async {
        let (pipeline, recorder, engine) = make(timeout: .milliseconds(200))
        pipeline.startRecording(triggerMode: .toggle)
        await wait("the engine runs") { recorder.isRecording }
        recorder.receiveBufferForTesting(buffer(0))
        XCTAssertEqual(pipeline.phase, .starting, "silence alone isn't the first audio")
        await wait("it goes live after the timeout") { pipeline.phase == .recording }
        try? await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(engine.starts, 1, "a muted mic is never restarted")
        XCTAssertEqual(pipeline.phase, .recording)
        pipeline.cancel()
        assertMicrophoneClosed(recorder, engine)
    }

    // MARK: - Stopping during the recovery

    /// Stops while the second engine start is in flight. The stop waits for
    /// that start (as for any start), so something else has to let it go.
    private func stopDuringRestart(_ stop: (DictationPipeline) -> Void) async -> (DictationPipeline, AudioRecorder, Engine) {
        let (pipeline, recorder, engine) = make()
        let proceed = DispatchSemaphore(value: 0)
        engine.onStart = { if $0 == 2 { proceed.wait() } }
        pipeline.startRecording(triggerMode: .hold)
        await wait("the restart is in flight") { engine.starts == 2 }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { proceed.signal() }
        stop(pipeline)
        XCTAssertFalse(recorder.isRecording)
        await waitOutTheTimeout(recorder)
        return (pipeline, recorder, engine)
    }

    func testCancelDuringTheRestartWins() async {
        let (pipeline, recorder, engine) = await stopDuringRestart { $0.cancel() }
        XCTAssertEqual(pipeline.phase, .idle)
        XCTAssertEqual(engine.starts, 2)
        assertMicrophoneClosed(recorder, engine)
    }

    func testReleaseDuringTheRestartWins() async {
        let (pipeline, recorder, engine) = await stopDuringRestart { $0.stopAndProcess() }
        XCTAssertNotEqual(pipeline.phase, .error(DictationPipeline.noAudioMessage))
        XCTAssertFalse(pipeline.canStopRecording)
        XCTAssertEqual(engine.starts, 2)
        assertMicrophoneClosed(recorder, engine)
    }

    /// The stop is requested after the decision to restart but before the
    /// restart runs, and a new recording may already have started.
    func testAStopBeforeTheRestartRunsKeepsItFromHappening() async throws {
        let (_, recorder, engine) = make()
        try await recorder.startRecording()
        let ticket = recorder.startTicket()
        recorder.discardRecording()
        try await recorder.startRecording()
        do {
            try await recorder.restartIfNoAudio(ticket: ticket)
            XCTFail("the restart must be refused")
        } catch AudioError.startCancelled {}
        XCTAssertEqual(engine.starts, 2, "the new recording's engine is untouched")
        recorder.discardRecording()
        assertMicrophoneClosed(recorder, engine)
    }

    /// "Use built-in mic" starts a new recording with its own timeout.
    func testRestartRecordingGetsItsOwnTimeout() async {
        let (pipeline, recorder, engine) = make(timeout: .milliseconds(300))
        pipeline.startRecording(triggerMode: .toggle)
        await wait("the engine runs") { recorder.isRecording }
        pipeline.restartRecording()
        await wait("the new recording runs") { engine.starts == 2 && recorder.isRecording }
        recorder.receiveBufferForTesting(buffer(0.1))
        await wait("it goes live") { pipeline.phase == .recording }
        try? await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(engine.starts, 2)
        XCTAssertEqual(pipeline.phase, .recording)
        pipeline.cancel()
    }

    // MARK: - Early capture

    func testAnAdoptedEarlyCaptureRecovers() async {
        let (pipeline, recorder, engine) = make(timeout: .milliseconds(200))
        pipeline.beginEarlyCapture()
        await wait("the early capture runs") { recorder.isRecording }
        pipeline.startRecording(triggerMode: .hold)
        XCTAssertEqual(pipeline.phase, .starting)
        await wait("the engine is restarted") { engine.starts == 2 && recorder.isRecording }
        recorder.receiveBufferForTesting(buffer(0.1))
        await wait("it goes live") { pipeline.phase == .recording }
        pipeline.cancel()
        assertMicrophoneClosed(recorder, engine)
    }

    func testADiscardedEarlyCaptureIsNotRestarted() async {
        let (pipeline, recorder, engine) = make(timeout: .milliseconds(200))
        pipeline.beginEarlyCapture()
        await wait("the early capture runs") { recorder.isRecording }
        pipeline.discardEarlyCapture()
        await waitOutTheTimeout(recorder)
        XCTAssertEqual(engine.starts, 1)
        XCTAssertEqual(pipeline.phase, .idle)
        assertMicrophoneClosed(recorder, engine)
    }

    /// An early capture holds its audio for a stream opened later. That
    /// carries over a restart, and so does a stream already listening.
    func testARestartKeepsTheAudioRoute() async throws {
        let (_, recorder, _) = make()
        try await recorder.startRecording(holdingAudioUntilHandler: true)
        try await recorder.restartIfNoAudio(ticket: recorder.startTicket())
        recorder.receiveBufferForTesting(buffer(0.1))
        var received = 0
        recorder.onAudioBuffer = { _ in received += 1 }
        XCTAssertEqual(received, 1, "the held audio is replayed")
        _ = recorder.stopRecording()

        try await recorder.startRecording()
        try await recorder.restartIfNoAudio(ticket: recorder.startTicket())
        recorder.receiveBufferForTesting(buffer(0.1))
        XCTAssertEqual(received, 2, "the stream keeps listening")
        recorder.onAudioBuffer = nil
        recorder.discardRecording()
    }
}
