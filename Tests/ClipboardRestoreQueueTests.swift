import XCTest
@testable import Whispur

final class ClipboardRestoreQueueTests: XCTestCase {
    func testRestoresTheUsersClipboardWhenNothingElseWroteToIt() {
        var queue = ClipboardRestoreQueue<String>()
        let generation = queue.schedule("user's clipboard", pasteChangeCount: 5)
        XCTAssertEqual(queue.take(generation: generation, currentChangeCount: 5), "user's clipboard")
        XCTAssertNil(queue.take(generation: generation, currentChangeCount: 5), "A restore fires once")
    }

    func testNeverClobbersACopyMadeAfterThePaste() {
        var queue = ClipboardRestoreQueue<String>()
        let generation = queue.schedule("user's clipboard", pasteChangeCount: 5)
        XCTAssertNil(queue.take(generation: generation, currentChangeCount: 6))
    }

    func testBackToBackPastesEndWithTheUsersClipboard() {
        var queue = ClipboardRestoreQueue<String>()
        let first = queue.schedule("user's clipboard", pasteChangeCount: 5)

        // The second paste starts while the clipboard still holds the first transcript.
        XCTAssertEqual(queue.claim(currentChangeCount: 5), "user's clipboard")
        let second = queue.schedule("user's clipboard", pasteChangeCount: 7)

        XCTAssertNil(queue.take(generation: first, currentChangeCount: 7), "The first restore must not touch the second paste")
        XCTAssertEqual(queue.take(generation: second, currentChangeCount: 7), "user's clipboard")
    }

    func testACopyBetweenPastesIsWhatTheNextPasteKeeps() {
        var queue = ClipboardRestoreQueue<String>()
        let first = queue.schedule("user's clipboard", pasteChangeCount: 5)

        // The user copied something new before the next dictation pasted:
        // that copy is the clipboard to snapshot and later put back.
        XCTAssertNil(queue.claim(currentChangeCount: 6))
        XCTAssertNil(queue.take(generation: first, currentChangeCount: 6))
    }

    func testClaimWithNothingWaiting() {
        var queue = ClipboardRestoreQueue<String>()
        XCTAssertNil(queue.claim(currentChangeCount: 1))
    }
}
