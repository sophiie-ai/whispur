import AppKit
import Carbon.HIToolbox
import Foundation
import os

private let logger = Logger(subsystem: "ai.sophiie.whispur", category: "TextInjector")

/// The clipboard Whispur owes back to the user after its pastes.
///
/// A paste parks the user's clipboard here until the target app has had
/// time to read the transcript. A paste that starts while an earlier restore
/// is still waiting takes that clipboard over instead of snapshotting the
/// earlier transcript, so back-to-back dictations still end with the user's
/// own clipboard. Generic over the stored items so the bookkeeping is
/// testable without a pasteboard.
struct ClipboardRestoreQueue<Items> {
    private struct Pending {
        let generation: Int
        let items: Items
        /// The pasteboard's change count right after Whispur wrote the paste.
        let pasteChangeCount: Int
    }

    private var pending: Pending?
    private var generation = 0

    /// Claims the waiting restore for a new paste. Returns its items when the
    /// clipboard still holds Whispur's earlier paste; nil when nothing is
    /// waiting or something else has written to the clipboard since, in
    /// which case the current clipboard is the user's and is snapshotted.
    mutating func claim(currentChangeCount: Int) -> Items? {
        defer { pending = nil }
        guard let pending, pending.pasteChangeCount == currentChangeCount else { return nil }
        return pending.items
    }

    /// Parks `items` to restore later; the returned generation identifies it.
    mutating func schedule(_ items: Items, pasteChangeCount: Int) -> Int {
        generation += 1
        pending = Pending(generation: generation, items: items, pasteChangeCount: pasteChangeCount)
        return generation
    }

    /// The items to write back when restore `generation` fires: nil when a
    /// later paste claimed it, or when anything wrote to the clipboard after
    /// Whispur's paste (a copy in between is never clobbered).
    mutating func take(generation: Int, currentChangeCount: Int) -> Items? {
        guard let pending, pending.generation == generation else { return nil }
        self.pending = nil
        return pending.pasteChangeCount == currentChangeCount ? pending.items : nil
    }
}

/// Pastes text into the active application while preserving the previous clipboard contents when possible.
@MainActor
enum TextInjector {
    /// How long the transcript stays on the clipboard after Cmd+V. The
    /// target app reads the pasteboard whenever it gets to the key event:
    /// Chromium and Electron apps (Chrome, Slack, Aircall) read it
    /// asynchronously, and a busy main thread can take hundreds of
    /// milliseconds, so a short delay put the user's old clipboard back
    /// before they read and pasted that instead. The wait runs after the
    /// paste, so it adds no latency; its only cost is that a manual Cmd+V
    /// inside the window pastes the transcript again.
    static let restoreDelay: Duration = .milliseconds(1500)

    private static var restoreQueue = ClipboardRestoreQueue<[NSPasteboardItem]>()
    private static var restoreTask: Task<Void, Never>?

    /// Returns right after Cmd+V; the clipboard restore runs later on its own.
    static func paste(_ text: String, preserveClipboard: Bool = true) async {
        let pasteboard = NSPasteboard.general
        let pasteKey = await KeyboardLayout.keyCode(forCommandShortcut: "v", fallback: CGKeyCode(kVK_ANSI_V))

        // A restore still waiting from the previous paste would put back
        // the clipboard this paste is about to snapshot as the "previous"
        // one; take it over instead.
        restoreTask?.cancel()
        restoreTask = nil
        let claimChangeCount = pasteboard.changeCount
        let inherited = restoreQueue.claim(currentChangeCount: claimChangeCount)

        // Snapshot the current clipboard in parallel with the key-release
        // wait. The two are independent, and snapshotting takes ~1–5 ms, so
        // running them concurrently shaves measurable paste latency.
        async let snapshot: [NSPasteboardItem]? = preserveClipboard && inherited == nil
            ? snapshotPasteboard(pasteboard)
            : nil
        await waitForKeyRelease()
        let snapshotted = await snapshot
        let savedItems = preserveClipboard ? (inherited ?? snapshotted) : nil

        guard !Task.isCancelled else {
            logger.info("Paste cancelled before clipboard write")
            // The clipboard still holds the previous paste; keep its restore.
            if let inherited, preserveClipboard {
                scheduleRestore(inherited, pasteChangeCount: claimChangeCount)
            }
            return
        }

        // Write text to clipboard
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        let pasteChangeCount = pasteboard.changeCount

        // Brief wait for app focus to return. 15ms is enough on modern
        // hardware; the prior 30ms was defensive padding.
        try? await Task.sleep(for: .milliseconds(15))

        // If cancelled after clipboard write but before paste, restore and bail.
        guard !Task.isCancelled else {
            logger.info("Paste cancelled before simulating Cmd+V — restoring clipboard")
            if let savedItems {
                pasteboard.clearContents()
                pasteboard.writeObjects(savedItems)
            }
            return
        }

        // Simulate Cmd+V
        simulatePaste(keyCode: pasteKey)

        if let savedItems {
            scheduleRestore(savedItems, pasteChangeCount: pasteChangeCount)
        }
    }

    /// Puts `items` back after `restoreDelay`, unless a later paste claims
    /// them or something else writes to the clipboard first. Runs outside
    /// the caller's task: cancelling a dictation after Cmd+V must not cut
    /// the wait short.
    private static func scheduleRestore(_ items: [NSPasteboardItem], pasteChangeCount: Int) {
        let generation = restoreQueue.schedule(items, pasteChangeCount: pasteChangeCount)
        restoreTask = Task { @MainActor in
            do {
                try await Task.sleep(for: restoreDelay)
            } catch {
                return
            }
            let pasteboard = NSPasteboard.general
            guard let items = restoreQueue.take(generation: generation, currentChangeCount: pasteboard.changeCount) else {
                logger.info("Clipboard changed after paste — skipping restore to preserve new contents")
                return
            }
            pasteboard.clearContents()
            if pasteboard.writeObjects(items) {
                logger.debug("Clipboard restored")
            } else {
                logger.warning("Clipboard restore failed: writeObjects returned false")
            }
        }
    }

    private static func snapshotPasteboard(_ pasteboard: NSPasteboard) async -> [NSPasteboardItem]? {
        pasteboard.pasteboardItems?.compactMap { item -> NSPasteboardItem? in
            let newItem = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) {
                    newItem.setData(data, forType: type)
                }
            }
            return newItem
        }
    }

    /// Wait up to 500ms for modifier keys to be released. Polls at 8ms so
    /// the average wait after a quick release is ~4ms (previously ~12ms).
    private static func waitForKeyRelease() async {
        let maxAttempts = 62  // 62 × 8ms ≈ 500ms
        for _ in 0..<maxAttempts {
            let flags = CGEventSource.flagsState(.hidSystemState)
            let hasModifiers = flags.contains(.maskSecondaryFn)
                || flags.contains(.maskCommand)
                || flags.contains(.maskAlternate)
                || flags.contains(.maskControl)
            if !hasModifiers { return }
            try? await Task.sleep(for: .milliseconds(8))
        }
        logger.warning("Key release wait timed out after 500ms")
    }

    private static func simulatePaste(keyCode: CGKeyCode) {
        let source = CGEventSource(stateID: .hidSystemState)

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        keyDown?.flags = .maskCommand
        keyDown?.post(tap: .cgSessionEventTap)

        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        keyUp?.flags = .maskCommand
        keyUp?.post(tap: .cgSessionEventTap)

        logger.debug("Simulated Cmd+V paste")
    }
}
