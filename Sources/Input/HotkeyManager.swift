import Cocoa
import Combine
import Foundation
import os

private let logger = Logger(subsystem: "ai.sophiie.whispur", category: "HotkeyManager")
private let trackedModifierKeyCodes: Set<UInt16> = [
    54, 55,       // Right Cmd, Left Cmd
    56, 60,       // Left Shift, Right Shift
    58, 61,       // Left Option, Right Option
    59, 62,       // Left Control, Right Control
    63,           // Fn / Globe key
]

/// Global hotkey detection using CGEventTap with NSEvent monitor fallback.
@MainActor
final class HotkeyManager {

    enum Event: Sendable {
        case holdActivated
        case holdDeactivated
        case toggleActivated
        case toggleDeactivated
        case cancelRequested
    }

    nonisolated(unsafe) var onEvent: ((Event) -> Void)?
    /// Starts and discards the microphone capture that covers a bare
    /// modifier's wait before it counts as a hold (see `EarlyCapture`).
    /// Delivered on the same thread as `onEvent`, and before the events of
    /// the same key event, so a begin always precedes the hold it feeds.
    nonisolated(unsafe) var onEarlyCapture: ((EarlyCapture.Signal) -> Void)?
    /// The hold-to-talk shortcut. nil when the user removed it: no key
    /// starts a hold recording, and the hands-free shortcut still works.
    nonisolated(unsafe) var holdBinding: ShortcutBinding? = .fnKey
    nonisolated(unsafe) var toggleBinding: ShortcutBinding? = nil {
        didSet {
            stateLock.withLock { state in
                state.doublePress.reset()
                state.doublePressDown = false
            }
        }
    }
    /// The "Tap or hold" shortcut: one key that talks while held and locks
    /// a hands-free recording when tapped. When set, AppState clears
    /// `holdBinding` and `toggleBinding`, so this is the only shortcut.
    nonisolated(unsafe) var tapOrHoldBinding: ShortcutBinding? = nil {
        didSet {
            guard oldValue != tapOrHoldBinding else { return }
            cancelTapOrHoldTimer()
            let signal = stateLock.withLock { state -> EarlyCapture.Signal? in
                state.tapOrHold.reset()
                return state.tapOrHoldCapture.waitEnded(startedRecording: false)
            }
            emitEarlyCapture([signal])
        }
    }
    nonisolated(unsafe) var cancelWatchEnabled = false

    /// What happens on the keyboard while the "Use raw" toast is up.
    enum UseRawKey: Sendable {
        /// ⌥⌘Z: swap the paste for the raw transcript.
        case useRaw
        /// Any other key: the user kept typing, so the offer ends.
        case otherKey
    }

    /// Z on a US keyboard.
    nonisolated static let usZKeyCode: UInt16 = 6
    /// The Z in ⌥⌘Z: the key that types Z on the current layout, set each
    /// time the watch is armed. Only ours while the toast is up.
    nonisolated(unsafe) var useRawKeyCode: UInt16 = HotkeyManager.usZKeyCode
    /// Armed while the "Use raw" toast is up. ⌥⌘Z is then consumed.
    nonisolated(unsafe) var useRawWatchEnabled = false
    nonisolated(unsafe) var onUseRawKey: ((UseRawKey) -> Void)?

    /// The Settings master switch. While false, no shortcut starts or stops
    /// dictation (Esc-to-cancel still works). Turning it off drops any
    /// in-flight hold or toggle state so nothing fires when it comes back.
    nonisolated(unsafe) var isEnabled = true {
        didSet {
            guard oldValue != isEnabled, !isEnabled else { return }
            holdArmTimer?.cancel()
            holdArmTimer = nil
            let signals = stateLock.withLock { state -> [EarlyCapture.Signal?] in
                state.holdActive = false
                state.holdArming = false
                state.holdSuppressed = false
                state.toggleActive = false
                state.doublePress.reset()
                state.doublePressDown = false
                state.tapOrHold.reset()
                return Self.endEarlyCaptures(&state)
            }
            cancelTapOrHoldTimer()
            emitEarlyCapture(signals)
        }
    }

    /// Tap or hold: how long a bare-modifier press waits before the
    /// recording starts. A chord key inside it (Fn+Delete, Fn+arrow)
    /// cancels silently, with no overlay or sound. Kept well under the 0.33 s
    /// hold arm so a tap's first word isn't lost; a chord key that arrives
    /// later still cancels, up to `tapOrHoldThreshold`, it just flashes the
    /// overlay first.
    nonisolated(unsafe) var tapOrHoldVetoWindow: TimeInterval = 0.15

    /// Tap or hold: a release sooner than this after the press is a tap
    /// (lock hands-free); later is a hold (push-to-talk, stop on release).
    /// Deliberate taps land around 80-150 ms; 0.3 s leaves margin for a slow
    /// tap without making a short hold lock by accident. Matches Hex.
    nonisolated(unsafe) var tapOrHoldThreshold: TimeInterval = 0.3

    /// Delay before a bare-modifier hold binding (e.g. Fn alone) activates.
    /// Short taps within this window are ignored so macOS can handle its own
    /// Fn behaviors (emoji picker, dictation) without racing our overlay.
    /// Chorded bindings with an explicit keyCode activate immediately.
    ///
    /// The window also has to cover reaching for the second key of an Fn
    /// chord (Fn+arrow, Fn+Delete): a chord key pressed inside it cancels
    /// the arm. 0.18 s caught those chords and was raised to 0.33 s for
    /// that reason. It is the only wait before the overlay shows; nothing
    /// else on the start path waits on the recorder. The microphone does not
    /// wait for it: an early capture starts at key-down (`onEarlyCapture`),
    /// so the words said inside the window are kept.
    nonisolated(unsafe) var holdArmThreshold: TimeInterval = 0.33

    /// Maximum gap between the release of the first clean tap and the second
    /// press for a double-press toggle binding (e.g. "Fn twice") to fire.
    nonisolated(unsafe) var doublePressWindow: TimeInterval = 0.4

    @Published private(set) var isAccessibilityGranted = false
    /// The CGEvent tap is listening (Accessibility granted and honoured).
    @Published private(set) var isEventTapInstalled = false
    /// Accessibility is granted but the tap kept failing: a relaunch is the fix.
    @Published private(set) var needsRestartForAccessibility = false
    /// The installed tap has delivered at least one key event. A tap that
    /// macOS created can still never fire (a stale grant, another app's
    /// tap ahead of ours), so only this proves the shortcut is heard.
    /// Cleared whenever the tap is torn down.
    @Published private(set) var hasSeenTapEvent = false
    @Published private(set) var isMonitoring = false
    @Published private(set) var eventCount = 0
    @Published private(set) var lastEventDescription = ""

    // Tracked key state — protected by `stateLock` so concurrent reads from the
    // CGEvent tap callback and NSEvent monitors can't tear the sets.
    private struct SharedState {
        var pressedModifierKeyCodes: Set<UInt16> = []
        var pressedKeyCodes: Set<UInt16> = []
        var holdActive = false
        var holdArming = false
        // Set when a chord key was pressed during a bare-modifier arm window,
        // signalling the modifier is being used as a chord (e.g. Fn+Delete).
        // Blocks re-arming until the modifier is fully released.
        var holdSuppressed = false
        var toggleActive = false
        // Double-press toggle bindings (e.g. Fn twice). `doublePressDown`
        // tracks the binding's modifier edge; `toggleSessionActive` says
        // whether a single press should stop a running toggle session. The
        // manager sets it when it emits start/stop, and AppState re-syncs it
        // from ShortcutSessionController after every event so Stop button,
        // Esc and manual starts are reflected too.
        var doublePress = DoublePressDetector(window: 0.4, maxTapDuration: 0.33)
        var doublePressDown = false
        var toggleSessionActive = false
        /// The current tap has delivered a key event (see `hasSeenTapEvent`).
        var tapEventSeen = false
        // Tap or hold. `tapOrHoldDown` tracks the binding's edge.
        var tapOrHold = TapOrHoldDetector(vetoWindow: 0.15, holdThreshold: 0.3)
        var tapOrHoldDown = false
        // The captures covering the hold arm and the tap-or-hold veto window.
        var holdCapture = EarlyCapture()
        var tapOrHoldCapture = EarlyCapture()
    }
    private let stateLock = OSAllocatedUnfairLock<SharedState>(initialState: SharedState())

    private nonisolated(unsafe) var eventTap: CFMachPort?
    private nonisolated(unsafe) var runLoopSource: CFRunLoopSource?
    private nonisolated(unsafe) var holdArmTimer: DispatchWorkItem?
    private nonisolated(unsafe) var tapOrHoldTimer: DispatchWorkItem?
    private var localFlagsMonitor: Any?
    private var localKeyDownMonitor: Any?
    private var localKeyUpMonitor: Any?
    /// Dedicated ESC watcher that runs in parallel with the CGEvent tap.
    /// Some focused-input contexts (secure input, certain IMEs, other taps
    /// ahead of ours) can swallow keyDown events before our tap sees them.
    /// Global monitors can't *consume* events, but they reliably *observe*,
    /// so they let us still fire cancel even when the tap path misses.
    private var globalEscMonitor: Any?
    private var accessibilityTimer: Timer?
    /// The slow check that keeps running after setup (see `AccessibilityHealthCheck`).
    private var healthTimer: Timer?
    /// Fast retry after a failed tap install, and the failures so far.
    private var tapRetryTimer: Timer?
    private var tapInstallFailures = 0
    private var firstTapInstallFailure: Date?
    /// Set by `start`, so a recheck never installs a listener in an instance
    /// that was never started (renders and tests).
    private var started = false

    // MARK: - Lifecycle

    func start() {
        started = true
        checkAccessibilityAndInstall()
        scheduleAccessibilityPollIfNeeded()
        scheduleHealthCheck()
        installGlobalEscMonitor()
    }

    private func scheduleHealthCheck() {
        guard healthTimer == nil else { return }
        healthTimer = Timer.scheduledTimer(withTimeInterval: AccessibilityHealthCheck.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkHealth() }
        }
    }

    /// Notices a revoked grant or a tap macOS switched off, which the
    /// grant poll (stopped once the tap is in) and app activation miss.
    private func checkHealth() {
        guard started else { return }
        let trusted = AXIsProcessTrusted()
        var action = AccessibilityHealthCheck.action(
            trusted: trusted,
            tapExists: eventTap != nil,
            tapEnabled: eventTap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false,
            reenableTried: false
        )
        if action == .reenable, let tap = eventTap {
            logger.info("Health check: event tap was disabled — re-enabling")
            CGEvent.tapEnable(tap: tap, enable: true)
            action = AccessibilityHealthCheck.action(
                trusted: trusted,
                tapExists: true,
                tapEnabled: CGEvent.tapIsEnabled(tap: tap),
                reenableTried: true
            )
        }
        switch action {
        case .none, .reenable:
            return
        case .reinstall:
            logger.error("Health check: event tap stayed disabled — reinstalling")
            teardownEventTap()
            checkAccessibilityAndInstall()
            scheduleAccessibilityPollIfNeeded()
        case .install, .tearDown:
            checkAccessibilityAndInstall()
            scheduleAccessibilityPollIfNeeded()
        }
    }

    /// Poll for Accessibility permission changes only until it's granted and
    /// the CGEvent tap is installed. Once the tap is up this timer stops and
    /// the slower health check (`checkHealth`) watches for it going away.
    private func scheduleAccessibilityPollIfNeeded() {
        guard accessibilityTimer == nil else { return }
        guard eventTap == nil else { return }

        accessibilityTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.checkAccessibilityAndInstall()
                if self.eventTap != nil {
                    self.accessibilityTimer?.invalidate()
                    self.accessibilityTimer = nil
                }
            }
        }
    }

    func stop() {
        started = false
        accessibilityTimer?.invalidate()
        accessibilityTimer = nil
        healthTimer?.invalidate()
        healthTimer = nil
        tapRetryTimer?.invalidate()
        tapRetryTimer = nil
        teardownEventTap()
        teardownLocalMonitors()
        teardownGlobalEscMonitor()
        holdArmTimer?.cancel()
        holdArmTimer = nil
        let signals = stateLock.withLock { state -> [EarlyCapture.Signal?] in
            state.pressedModifierKeyCodes.removeAll()
            state.pressedKeyCodes.removeAll()
            state.holdActive = false
            state.holdArming = false
            state.holdSuppressed = false
            state.toggleActive = false
            state.doublePress.reset()
            state.doublePressDown = false
            state.toggleSessionActive = false
            state.tapOrHold.reset()
            state.tapOrHoldDown = false
            return Self.endEarlyCaptures(&state)
        }
        cancelTapOrHoldTimer()
        emitEarlyCapture(signals)
        isMonitoring = false
    }

    /// Tell the manager whether a toggle session is running, so a single
    /// press of a double-press binding stops it instead of starting a tap.
    nonisolated func setToggleSessionActive(_ active: Bool) {
        stateLock.withLock { state in
            state.toggleSessionActive = active
        }
    }

    /// Tell the manager whether any recording session is running, so the
    /// tap-or-hold key stops a recording however it started, and forgets a
    /// lock when the session ends elsewhere (Esc, Stop, an error).
    nonisolated func setShortcutSessionActive(_ active: Bool) {
        let cancelTimer = stateLock.withLock { state -> Bool in
            state.tapOrHold.setSessionActive(active)
            return !state.tapOrHold.isArming
        }
        if cancelTimer { cancelTapOrHoldTimer() }
    }

    /// Re-reads the Accessibility grant now instead of on the next poll, and
    /// installs the event tap once it is granted. No-op before `start`.
    func recheckAccessibility() {
        guard started else { return }
        checkAccessibilityAndInstall()
        if eventTap != nil {
            accessibilityTimer?.invalidate()
            accessibilityTimer = nil
        }
    }

    /// Re-arms the grant poll so a grant made in System Settings is picked
    /// up quickly.
    func watchForAccessibilityGrant() {
        scheduleAccessibilityPollIfNeeded()
    }

    // MARK: - Setup

    private func checkAccessibilityAndInstall() {
        let trusted = AXIsProcessTrusted()

        if trusted && eventTap == nil {
            if installEventTap() {
                teardownLocalMonitors()
                resetTapFailures()
            } else {
                // Keep the fallback monitors: without them a failed tap
                // leaves no shortcut at all.
                if localFlagsMonitor == nil { installLocalMonitors() }
                tapInstallFailures += 1
                if firstTapInstallFailure == nil { firstTapInstallFailure = Date() }
            }
        } else if !trusted {
            resetTapFailures()
            // A revoked grant leaves a tap that no longer hears anything:
            // drop it so the status reads off, and fall back to the monitors.
            if eventTap != nil {
                logger.info("Accessibility revoked — removing the event tap")
                teardownEventTap()
            }
            if localFlagsMonitor == nil { installLocalMonitors() }
        }

        let tapInstalled = eventTap != nil
        let restart = AccessibilityRestartPolicy.needsRestart(
            trusted: trusted,
            tapInstalled: tapInstalled,
            failedAttempts: tapInstallFailures,
            firstFailure: firstTapInstallFailure,
            now: Date()
        )
        // Tap state first, so anyone reacting to the grant sees whether the
        // tap took in the same pass.
        if isEventTapInstalled != tapInstalled { isEventTapInstalled = tapInstalled }
        if needsRestartForAccessibility != restart { needsRestartForAccessibility = restart }
        if isAccessibilityGranted != trusted { isAccessibilityGranted = trusted }

        if AccessibilityRestartPolicy.shouldRetrySoon(trusted: trusted, tapInstalled: tapInstalled, needsRestart: restart) {
            scheduleTapRetry()
        }
    }

    private func resetTapFailures() {
        tapInstallFailures = 0
        firstTapInstallFailure = nil
        tapRetryTimer?.invalidate()
        tapRetryTimer = nil
    }

    /// A failed install right after a grant often succeeds a moment later;
    /// retry quickly until the restart policy gives up on it.
    private func scheduleTapRetry() {
        guard tapRetryTimer == nil else { return }
        tapRetryTimer = Timer.scheduledTimer(withTimeInterval: AccessibilityRestartPolicy.retryInterval, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.tapRetryTimer = nil
                self.recheckAccessibility()
            }
        }
    }

    /// The combined Accessibility state, deduplicated and delivered after
    /// each check has finished updating.
    var accessibilityStatusPublisher: AnyPublisher<AccessibilityStatus, Never> {
        Publishers.CombineLatest3($isAccessibilityGranted, $isEventTapInstalled, $needsRestartForAccessibility)
            .map { AccessibilityStatus.resolve(trusted: $0, tapInstalled: $1, needsRestart: $2) }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .eraseToAnyPublisher()
    }

    var accessibilityStatus: AccessibilityStatus {
        AccessibilityStatus.resolve(
            trusted: isAccessibilityGranted,
            tapInstalled: isEventTapInstalled,
            needsRestart: needsRestartForAccessibility
        )
    }

    #if DEBUG
    /// A fixed Accessibility state for renders in tests.
    func setAccessibilityForRendering(_ status: AccessibilityStatus, tapHeardEvent: Bool = true) {
        isAccessibilityGranted = status.isGranted
        isEventTapInstalled = status == .on
        needsRestartForAccessibility = status == .needsRestart
        hasSeenTapEvent = status == .on && tapHeardEvent
    }
    #endif

    // MARK: - CGEventTap (primary)

    @discardableResult
    private func installEventTap() -> Bool {
        let eventMask: CGEventMask = (
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue)
        )

        let unmanagedSelf = Unmanaged.passUnretained(self)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { _, type, event, userInfo -> Unmanaged<CGEvent>? in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userInfo).takeUnretainedValue()
                return manager.handleEventTap(type: type, event: event)
            },
            userInfo: unmanagedSelf.toOpaque()
        ) else {
            logger.error("CGEvent.tapCreate failed — Accessibility granted but tap creation failed")
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        self.isMonitoring = true

        logger.info("CGEventTap installed — monitoring for \(self.holdBinding?.displayName ?? "no hold shortcut")")
        return true
    }

    private func teardownEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        isEventTapInstalled = false
        stateLock.withLock { $0.tapEventSeen = false }
        hasSeenTapEvent = false
    }

    // MARK: - NSEvent Monitors (fallback when CGEventTap unavailable)

    private func installLocalMonitors() {
        // Global monitors detect events from ALL apps (but can't consume them)
        // This is what we need for a menu bar app that's never focused
        localFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            _ = self?.handleFlagsChanged(event)
        }
        localKeyDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            _ = self?.handleKeyDown(event)
        }
        localKeyUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyUp) { [weak self] event in
            self?.handleKeyUp(event)
        }
        isMonitoring = true
        logger.info("Global NSEvent monitors installed (fallback — no Accessibility)")
    }

    private func teardownLocalMonitors() {
        if let m = localFlagsMonitor { NSEvent.removeMonitor(m); localFlagsMonitor = nil }
        if let m = localKeyDownMonitor { NSEvent.removeMonitor(m); localKeyDownMonitor = nil }
        if let m = localKeyUpMonitor { NSEvent.removeMonitor(m); localKeyUpMonitor = nil }
    }

    // MARK: - Global ESC watcher (parallel to CGEvent tap)

    private func installGlobalEscMonitor() {
        guard globalEscMonitor == nil else { return }
        globalEscMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return }
            guard let self, self.cancelWatchEnabled else { return }
            logger.info("ESC observed by global monitor — firing cancel")
            self.onEvent?(.cancelRequested)
        }
    }

    private func teardownGlobalEscMonitor() {
        if let m = globalEscMonitor {
            NSEvent.removeMonitor(m)
            globalEscMonitor = nil
        }
    }

    // MARK: - CGEventTap Handler

    private nonisolated func handleEventTap(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Re-enable the tap if macOS disabled it
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            // While the tap was off (secure input such as a password dialog,
            // or a slow callback) key-up events may have been dropped. Resync
            // from the real hardware state so a released hold key stops the
            // recording now instead of on its next press.
            logger.info("Event tap re-enabled after \(type == .tapDisabledByTimeout ? "timeout" : "user input") — resyncing key state")
            resyncKeyState(
                flags: CGEventSource.flagsState(.combinedSessionState).rawValue,
                keyIsDown: { CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0)) }
            )
            return Unmanaged.passUnretained(event)

        case .flagsChanged, .keyDown, .keyUp:
            noteTapEvent()
            guard let nsEvent = NSEvent(cgEvent: event) else {
                return Unmanaged.passUnretained(event)
            }

            let shouldConsume: Bool
            switch type {
            case .flagsChanged:
                shouldConsume = handleFlagsChanged(nsEvent)
            case .keyDown:
                shouldConsume = handleKeyDown(nsEvent)
            case .keyUp:
                handleKeyUp(nsEvent)
                shouldConsume = false
            default:
                shouldConsume = false
            }

            return shouldConsume ? nil : Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    /// Records the tap's first key event; later ones cost one lock.
    private nonisolated func noteTapEvent() {
        let first = stateLock.withLock { state -> Bool in
            defer { state.tapEventSeen = true }
            return !state.tapEventSeen
        }
        guard first else { return }
        Task { @MainActor [weak self] in
            guard let self, self.eventTap != nil else { return }
            self.hasSeenTapEvent = true
        }
    }

    // MARK: - Event Handlers (shared between tap and local monitors)

    /// Handle modifier key changes. Returns true if the event should be consumed.
    @discardableResult
    private nonisolated func handleFlagsChanged(_ event: NSEvent) -> Bool {
        // Prefer the CGEvent's raw flags: they carry the device-dependent
        // left/right bits. NSEvent's raw value keeps them too, as a fallback.
        let flags = event.cgEvent?.flags.rawValue ?? UInt64(event.modifierFlags.rawValue)
        logger.info("flagsChanged: keyCode=\(event.keyCode) flags=\(flags)")
        return handleModifierChange(keyCode: event.keyCode, flags: flags)
    }

    /// A modifier key went down or up. `flags` is the event's raw modifier
    /// state (CGEventFlags / NSEvent.ModifierFlags raw value). The pressed
    /// set is recomputed from it on every event rather than toggled, so a
    /// dropped key-up heals on the next flagsChanged instead of inverting
    /// that key's state for good. Internal so tests can drive it directly.
    @discardableResult
    nonisolated func handleModifierChange(keyCode: UInt16, flags: UInt64) -> Bool {
        let isKnown = trackedModifierKeyCodes.contains(keyCode)

        DispatchQueue.main.async {
            self.eventCount += 1
            self.lastEventDescription = "flags keyCode=\(keyCode)"
        }

        let (changed, isPressed) = stateLock.withLock { state -> (Bool, Bool) in
            let next = Self.pressedModifierKeyCodes(
                fromRawFlags: flags,
                previous: state.pressedModifierKeyCodes,
                changedKeyCode: keyCode
            )
            let changed = next != state.pressedModifierKeyCodes
            state.pressedModifierKeyCodes = next
            return (changed, next.contains(keyCode))
        }

        // An untracked key (e.g. Caps Lock) still resyncs the set above, but
        // only drives the bindings when that resync actually changed something.
        guard isKnown || changed else { return false }
        if isKnown {
            logger.info("Modifier \(isPressed ? "pressed" : "released"): keyCode=\(keyCode)")
        } else {
            logger.info("Modifier state resynced from flags on keyCode=\(keyCode)")
        }

        // Any modifier other than the double-press binding's own resets
        // double-press tracking (Fn+Cmd is a chord, not a tap).
        let otherModifier = toggleBinding.map { binding in
            binding.isDoublePress && !Self.keyCodes(for: binding.modifiers).contains(keyCode)
        } ?? false
        // A different modifier going down while the tap-or-hold key is held
        // makes it a chord (Fn+Command), never a tap or a hold.
        let tapOrHoldChord = isPressed && tapOrHoldBinding.map { binding in
            !Self.keyCodes(for: binding.modifiers).contains(keyCode)
        } == true
        evaluateBindings(interruptDoublePress: otherModifier, tapOrHoldChord: tapOrHoldChord)
        return false
    }

    /// Rebuild key state from the real hardware state after a window in
    /// which events may have been dropped (event tap disabled by timeout or
    /// secure input), then re-evaluate the bindings so a hold whose key is no
    /// longer down is released. `keyIsDown` prunes stale non-modifier keys.
    nonisolated func resyncKeyState(flags: UInt64, keyIsDown: (UInt16) -> Bool) {
        let changed = stateLock.withLock { state -> Bool in
            let modifiers = Self.pressedModifierKeyCodes(
                fromRawFlags: flags,
                previous: state.pressedModifierKeyCodes,
                changedKeyCode: nil
            )
            let keys = state.pressedKeyCodes.filter(keyIsDown)
            let changed = modifiers != state.pressedModifierKeyCodes || keys != state.pressedKeyCodes
            state.pressedModifierKeyCodes = modifiers
            state.pressedKeyCodes = keys
            return changed
        }
        if changed {
            logger.info("Key state resync corrected stale state")
        }
        evaluateBindings(releasesUnobserved: true)
    }

    private nonisolated func handleKeyDown(_ event: NSEvent) -> Bool {
        handleKeyDown(keyCode: event.keyCode, modifiers: event.modifierFlags)
    }

    /// Whether a key-down is the "Use raw" shortcut: exactly ⌥⌘Z.
    nonisolated static func isUseRawShortcut(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags,
        zKeyCode: UInt16 = usZKeyCode
    ) -> Bool {
        keyCode == zKeyCode
            && modifiers.intersection([.command, .option, .shift, .control]) == [.command, .option]
    }

    /// Key codes above the keyboard's typing range (0-127) are system key
    /// events, not keys the user typed: recent Apple keyboards send one
    /// (179) for the Fn/Globe key itself. They never make a chord, and never
    /// end a double press between its two taps.
    nonisolated static func isSystemKeyEvent(_ keyCode: UInt16) -> Bool {
        keyCode > 127
    }

    @discardableResult
    nonisolated func handleKeyDown(keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []) -> Bool {
        if Self.isSystemKeyEvent(keyCode) {
            logger.info("System key event ignored by shortcuts: keyCode=\(keyCode)")
            return false
        }
        let resetsDoublePress = stateLock.withLock { state -> Bool in
            _ = state.pressedKeyCodes.insert(keyCode)
            return state.doublePress.isAwaitingSecondPress(at: ProcessInfo.processInfo.systemUptime)
        }
        if resetsDoublePress, toggleBinding?.isDoublePress == true {
            logger.info("Double press reset by a key press between taps: keyCode=\(keyCode)")
        }
        if useRawWatchEnabled {
            if Self.isUseRawShortcut(keyCode: keyCode, modifiers: modifiers, zKeyCode: useRawKeyCode) {
                onUseRawKey?(.useRaw)
                return true
            }
            onUseRawKey?(.otherKey)
        }
        // Escape while recording → cancel (consume the event so the focused app doesn't see it).
        if keyCode == 53 {
            logger.info("ESC keyDown via tap — cancelWatchEnabled=\(self.cancelWatchEnabled)")
            if cancelWatchEnabled {
                onEvent?(.cancelRequested)
                return true
            }
        }
        // Bare-modifier hold (e.g. Fn alone): if another key is pressed while
        // the modifier is held, treat it as a chord (e.g. Fn+Delete) and veto
        // both the pending arm and any re-arm until the modifier is released.
        if let holdBinding, holdBinding.keyCode == nil {
            let (cancelledArm, signal) = stateLock.withLock { state -> (Bool, EarlyCapture.Signal?) in
                guard Self.bindingIsActive(holdBinding, state: state) else { return (false, nil) }
                let wasArming = state.holdArming
                state.holdArming = false
                state.holdSuppressed = true
                return (wasArming, wasArming ? state.holdCapture.waitEnded(startedRecording: false) : nil)
            }
            if cancelledArm {
                holdArmTimer?.cancel()
                holdArmTimer = nil
                logger.info("Hold arm cancelled — chord key pressed (keyCode=\(keyCode))")
            }
            emitEarlyCapture([signal])
        }
        // Tap or hold: any key other than the binding's own is a chord.
        let tapOrHoldChord = tapOrHoldBinding.map { $0.keyCode != keyCode } ?? false
        // Any regular key (Fn+Delete, typing between taps) resets double-press tracking.
        evaluateBindings(interruptDoublePress: true, tapOrHoldChord: tapOrHoldChord)
        return false
    }

    private nonisolated func handleKeyUp(_ event: NSEvent) {
        handleKeyUp(keyCode: event.keyCode)
    }

    nonisolated func handleKeyUp(keyCode: UInt16) {
        if Self.isSystemKeyEvent(keyCode) { return }
        stateLock.withLock { state in
            _ = state.pressedKeyCodes.remove(keyCode)
        }
        evaluateBindings()
    }

    // MARK: - Binding Evaluation

    /// Check all bindings against current key state and fire events.
    /// - Parameters:
    ///   - tapOrHoldChord: another key or modifier went down this event.
    ///   - releasesUnobserved: the state comes from a resync, so a key found
    ///     up was released at an unknown time.
    private nonisolated func evaluateBindings(
        interruptDoublePress: Bool = false,
        tapOrHoldChord: Bool = false,
        releasesUnobserved: Bool = false
    ) {
        guard isEnabled else { return }
        evaluateTapOrHold(chord: tapOrHoldChord, releasesUnobserved: releasesUnobserved)
        let holdBinding = self.holdBinding
        let useThreshold = holdBinding.map { $0.keyCode == nil } == true && holdArmThreshold > 0
        let toggleBinding = self.toggleBinding
        let now = ProcessInfo.processInfo.systemUptime

        enum HoldAction { case none, arm, cancelArm }

        let (transitions, holdAction, captureSignal) = stateLock.withLock { state -> ([Event], HoldAction, EarlyCapture.Signal?) in
            var events: [Event] = []
            var action: HoldAction = .none

            // Double-press toggle binding: edge-driven, evaluated before hold
            // so a press it acts on can veto the hold arm in the same pass.
            if let toggleBinding, toggleBinding.isDoublePress {
                state.doublePress.window = doublePressWindow
                state.doublePress.maxTapDuration = holdArmThreshold
                if interruptDoublePress {
                    state.doublePress.interrupt()
                }

                let modifiers = Self.currentModifiers(state: state)
                let isDown = modifiers.isSuperset(of: toggleBinding.modifiers)
                if isDown && !state.doublePressDown {
                    state.doublePressDown = true
                    if modifiers != toggleBinding.modifiers {
                        // Pressed while another modifier is held: a chord, never a tap.
                        state.doublePress.interrupt()
                    } else {
                        let pressAction = state.doublePress.press(at: now, sessionActive: state.toggleSessionActive)
                        switch pressAction {
                        case .none:
                            break
                        case .start:
                            // Start on the second press itself (snappy) and
                            // emit the release edge right away so the
                            // controller arms its stop. The physical release
                            // is ignored, and hold is suppressed for this
                            // press so keeping it down never also starts a
                            // push-to-talk recording.
                            state.toggleSessionActive = true
                            events.append(.toggleActivated)
                            events.append(.toggleDeactivated)
                        case .stop:
                            // One press stops, on press (not after the hold
                            // threshold). Hold is suppressed for this press so
                            // it cannot start a new recording after the stop.
                            state.toggleSessionActive = false
                            events.append(.toggleActivated)
                        case .swallow:
                            break
                        }
                        if pressAction != .none {
                            state.holdSuppressed = true
                            if state.holdArming {
                                state.holdArming = false
                                action = .cancelArm
                            }
                        }
                    }
                } else if !isDown && state.doublePressDown {
                    state.doublePressDown = false
                    state.doublePress.release(at: now)
                }
            }

            let holdNowMatches = holdBinding.map { Self.bindingIsActive($0, state: state) } ?? false
            let toggleNowActive = toggleBinding.map { binding in
                !binding.isDoublePress && Self.bindingIsActive(binding, state: state)
            } ?? false

            if useThreshold {
                if holdNowMatches {
                    if !state.holdActive && !state.holdArming && !state.holdSuppressed {
                        state.holdArming = true
                        action = .arm
                    }
                } else {
                    if state.holdArming {
                        state.holdArming = false
                        action = .cancelArm
                    }
                    if state.holdActive {
                        state.holdActive = false
                        events.append(.holdDeactivated)
                    }
                    // Modifier fully released — clear suppression so the next
                    // clean press can arm again.
                    state.holdSuppressed = false
                }
            } else {
                if holdNowMatches && !state.holdActive {
                    state.holdActive = true
                    events.append(.holdActivated)
                } else if !holdNowMatches && state.holdActive {
                    state.holdActive = false
                    events.append(.holdDeactivated)
                }
            }

            if toggleNowActive && !state.toggleActive {
                state.toggleActive = true
                events.append(.toggleActivated)
            }
            if !toggleNowActive && state.toggleActive {
                state.toggleActive = false
                events.append(.toggleDeactivated)
            }

            let signal: EarlyCapture.Signal?
            switch action {
            case .arm: signal = state.holdCapture.waitStarted()
            case .cancelArm: signal = state.holdCapture.waitEnded(startedRecording: false)
            case .none: signal = nil
            }
            return (events, action, signal)
        }

        emitEarlyCapture([captureSignal])
        switch holdAction {
        case .arm:
            StartLatencyTrace.begin("hold key down")
            scheduleHoldArmTimer()
        case .cancelArm:
            holdArmTimer?.cancel()
            holdArmTimer = nil
        case .none:
            break
        }

        for event in transitions {
            switch event {
            case .holdActivated:
                // Chorded holds activate on press, with no arm threshold.
                StartLatencyTrace.begin("hold shortcut down")
                logger.info("Hold activated")
            case .holdDeactivated: logger.info("Hold deactivated")
            case .toggleActivated:
                StartLatencyTrace.begin("toggle shortcut down")
                logger.info("Toggle activated")
            default: break
            }
            onEvent?(event)
        }
    }

    // MARK: - Tap or hold

    private nonisolated func evaluateTapOrHold(chord: Bool, releasesUnobserved: Bool) {
        guard let binding = tapOrHoldBinding else { return }
        let veto = binding.keyCode == nil ? max(tapOrHoldVetoWindow, 0) : 0
        let threshold = tapOrHoldThreshold
        let now = ProcessInfo.processInfo.systemUptime

        let (actions, pressed, generation, arming, signal) = stateLock.withLock {
            state -> ([TapOrHoldDetector.Action], Bool, Int, Bool, EarlyCapture.Signal?) in
            state.tapOrHold.vetoWindow = veto
            state.tapOrHold.holdThreshold = threshold
            var actions: [TapOrHoldDetector.Action] = []
            var pressed = false
            let isDown = Self.bindingIsActive(binding, state: state)
            if isDown && !state.tapOrHoldDown {
                state.tapOrHoldDown = true
                pressed = true
                actions.append(state.tapOrHold.press(at: now))
                // A bare modifier pressed on top of another modifier is a chord.
                if binding.keyCode == nil && Self.currentModifiers(state: state) != binding.modifiers {
                    actions.append(state.tapOrHold.chord(at: now))
                }
            } else if isDown && chord {
                actions.append(state.tapOrHold.chord(at: now))
            } else if !isDown && state.tapOrHoldDown {
                state.tapOrHoldDown = false
                actions.append(releasesUnobserved ? state.tapOrHold.releaseUnobserved() : state.tapOrHold.release(at: now))
            }
            let signal = Self.settleTapOrHoldCapture(&state, actions: actions)
            return (actions, pressed, state.tapOrHold.generation, state.tapOrHold.isArming, signal)
        }

        emitEarlyCapture([signal])
        if !arming {
            cancelTapOrHoldTimer()
        } else if pressed {
            StartLatencyTrace.begin("tap-or-hold key down")
            scheduleTapOrHoldTimer(generation: generation, after: veto)
        }
        emitTapOrHold(actions)
    }

    private nonisolated func scheduleTapOrHoldTimer(generation: Int, after delay: TimeInterval) {
        tapOrHoldTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.tapOrHoldTimer = nil
            guard self.isEnabled, let binding = self.tapOrHoldBinding else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let (action, signal) = self.stateLock.withLock { state -> (TapOrHoldDetector.Action, EarlyCapture.Signal?) in
                // A release already handled by an edge leaves nothing to do.
                guard Self.bindingIsActive(binding, state: state) else { return (.none, nil) }
                let action = state.tapOrHold.vetoElapsed(generation: generation, at: now)
                return (action, Self.settleTapOrHoldCapture(&state, actions: [action]))
            }
            if action == .startHolding { StartLatencyTrace.mark("tap-or-hold armed") }
            self.emitEarlyCapture([signal])
            self.emitTapOrHold([action])
        }
        tapOrHoldTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private nonisolated func cancelTapOrHoldTimer() {
        tapOrHoldTimer?.cancel()
        tapOrHoldTimer = nil
    }

    /// Map detector actions onto the events ShortcutSessionController
    /// already understands: a hold starts as `holdActivated`; locking (or
    /// starting locked) is a toggle press plus release, which switches the
    /// session to hands-free and arms its stop; a locked stop is a toggle
    /// press.
    private nonisolated func emitTapOrHold(_ actions: [TapOrHoldDetector.Action]) {
        for action in actions {
            let events: [Event]
            switch action {
            case .none: events = []
            case .startHolding: events = [.holdActivated]
            case .startLocked, .lock: events = [.toggleActivated, .toggleDeactivated]
            case .stopHold: events = [.holdDeactivated]
            case .stopLocked: events = [.toggleActivated]
            case .cancel: events = [.cancelRequested]
            }
            if action != .none {
                logger.info("Tap or hold: \(String(describing: action))")
            }
            for event in events {
                onEvent?(event)
            }
        }
    }

    // MARK: - Early capture

    /// Opens the tap-or-hold capture when a press starts the veto wait and
    /// resolves it when the wait ends: kept if the detector started a
    /// recording, discarded if it ended any other way (chord, unobserved
    /// release). A press that stops a locked recording never opens one.
    private nonisolated static func settleTapOrHoldCapture(
        _ state: inout SharedState,
        actions: [TapOrHoldDetector.Action]
    ) -> EarlyCapture.Signal? {
        if case .arming = state.tapOrHold.phase {
            return state.tapOrHoldCapture.waitStarted()
        }
        let started = actions.contains(.startHolding) || actions.contains(.startLocked)
        return state.tapOrHoldCapture.waitEnded(startedRecording: started)
    }

    /// Discards both captures (shortcuts switched off or monitoring stopped).
    private nonisolated static func endEarlyCaptures(_ state: inout SharedState) -> [EarlyCapture.Signal?] {
        [
            state.holdCapture.waitEnded(startedRecording: false),
            state.tapOrHoldCapture.waitEnded(startedRecording: false),
        ]
    }

    private nonisolated func emitEarlyCapture(_ signals: [EarlyCapture.Signal?]) {
        for signal in signals.compactMap({ $0 }) {
            logger.info("Early capture: \(String(describing: signal))")
            onEarlyCapture?(signal)
        }
    }

    // MARK: - Hold arm

    /// Schedule a deferred activation for bare-modifier holds so brief taps
    /// don't trigger recording (and don't conflict with macOS Fn behaviors).
    private nonisolated func scheduleHoldArmTimer() {
        holdArmTimer?.cancel()

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.holdArmTimer = nil

            let (shouldFire, signal) = self.stateLock.withLock { state -> (Bool, EarlyCapture.Signal?) in
                guard self.isEnabled, state.holdArming else { return (false, nil) }
                state.holdArming = false
                // Re-check that the binding is still held when the timer fires.
                guard let holdBinding = self.holdBinding,
                      Self.bindingIsActive(holdBinding, state: state) else {
                    return (false, state.holdCapture.waitEnded(startedRecording: false))
                }
                state.holdActive = true
                // A tap that became a hold can never be part of a double press.
                state.doublePress.interrupt()
                return (true, state.holdCapture.waitEnded(startedRecording: true))
            }
            self.emitEarlyCapture([signal])

            if shouldFire {
                StartLatencyTrace.mark("hold armed")
                logger.info("Hold activated (after threshold)")
                self.onEvent?(.holdActivated)
            }
        }

        holdArmTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + holdArmThreshold, execute: work)
    }

    /// Check if a binding matches the supplied pressed-key snapshot. Pure;
    /// expected to be called from inside `stateLock.withLock`.
    private nonisolated static func bindingIsActive(_ binding: ShortcutBinding, state: SharedState) -> Bool {
        let activeModifiers = currentModifiers(state: state)
        guard activeModifiers.isSuperset(of: binding.modifiers) else {
            return false
        }

        if binding.keyCode == nil {
            return true
        }

        if let keyCode = binding.keyCode {
            // A modifier key (Right Option) only ever arrives as
            // flagsChanged, so it lives in the held-modifier set, never in
            // the keyDown set.
            if trackedModifierKeyCodes.contains(keyCode) {
                return state.pressedModifierKeyCodes.contains(keyCode)
            }
            return state.pressedKeyCodes.contains(keyCode)
        }

        return false
    }

    /// One modifier family: its device-independent flag plus, per physical
    /// key, the device-dependent bit (IOKit/IOLLEvent.h NX_DEVICE*KEYMASK).
    private struct ModifierFamily {
        let flag: UInt64
        let keys: [(mask: UInt64, keyCode: UInt16)]
    }

    private nonisolated static let modifierFamilies: [ModifierFamily] = [
        // NX_SECONDARYFNMASK; Fn has no left/right device bits.
        ModifierFamily(flag: 0x0080_0000, keys: [(0, 63)]),
        // NX_COMMANDMASK — NX_DEVICELCMDKEYMASK / NX_DEVICERCMDKEYMASK
        ModifierFamily(flag: 0x0010_0000, keys: [(0x08, 55), (0x10, 54)]),
        // NX_SHIFTMASK — NX_DEVICELSHIFTKEYMASK / NX_DEVICERSHIFTKEYMASK
        ModifierFamily(flag: 0x0002_0000, keys: [(0x02, 56), (0x04, 60)]),
        // NX_ALTERNATEMASK — NX_DEVICELALTKEYMASK / NX_DEVICERALTKEYMASK
        ModifierFamily(flag: 0x0008_0000, keys: [(0x20, 58), (0x40, 61)]),
        // NX_CONTROLMASK — NX_DEVICELCTLKEYMASK / NX_DEVICERCTLKEYMASK
        ModifierFamily(flag: 0x0004_0000, keys: [(0x01, 59), (0x2000, 62)]),
    ]

    /// The set of held modifier key codes implied by raw event flags. Pure.
    ///
    /// The device-independent flag says whether a family is held at all and
    /// is authoritative; the device bits say which side. Synthetic events
    /// (remappers, automation) can set the family flag without device bits —
    /// then the previously known side is kept, else the changed key, else
    /// the left key, so the family still reads as held.
    nonisolated static func pressedModifierKeyCodes(
        fromRawFlags flags: UInt64,
        previous: Set<UInt16>,
        changedKeyCode: UInt16?
    ) -> Set<UInt16> {
        var pressed: Set<UInt16> = []
        for family in modifierFamilies where flags & family.flag != 0 {
            let codes = family.keys.map(\.keyCode)
            if family.keys.count == 1 {
                pressed.insert(codes[0])
                continue
            }
            let bySide = family.keys.filter { flags & $0.mask != 0 }.map(\.keyCode)
            if !bySide.isEmpty {
                pressed.formUnion(bySide)
            } else if !previous.isDisjoint(with: codes) {
                pressed.formUnion(previous.intersection(codes))
            } else if let changedKeyCode, codes.contains(changedKeyCode) {
                pressed.insert(changedKeyCode)
            } else {
                pressed.insert(codes[0])
            }
        }
        return pressed
    }

    /// Physical key codes that produce the given modifiers.
    private nonisolated static func keyCodes(for modifiers: ShortcutModifiers) -> Set<UInt16> {
        var codes: Set<UInt16> = []
        if modifiers.contains(.function) { codes.insert(63) }
        if modifiers.contains(.command) { codes.formUnion([54, 55]) }
        if modifiers.contains(.shift) { codes.formUnion([56, 60]) }
        if modifiers.contains(.option) { codes.formUnion([58, 61]) }
        if modifiers.contains(.control) { codes.formUnion([59, 62]) }
        return codes
    }

    private nonisolated static func currentModifiers(state: SharedState) -> ShortcutModifiers {
        var mods = ShortcutModifiers()
        let codes = state.pressedModifierKeyCodes
        if codes.contains(63) { mods.insert(.function) }
        if codes.contains(55) || codes.contains(54) { mods.insert(.command) }
        if codes.contains(56) || codes.contains(60) { mods.insert(.shift) }
        if codes.contains(58) || codes.contains(61) { mods.insert(.option) }
        if codes.contains(59) || codes.contains(62) { mods.insert(.control) }
        return mods
    }
}
