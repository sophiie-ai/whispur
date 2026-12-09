import Carbon.HIToolbox
import XCTest
@testable import Whispur

/// Cmd+V and Cmd+Z have to be posted with the key codes the user's layout
/// gives V and Z. The layouts here ship with macOS; they are read without
/// being selected.
@MainActor
final class KeyboardLayoutTests: XCTestCase {
    private func layout(_ name: String) throws -> TISInputSource {
        let filter = [kTISPropertyInputSourceID as String: "com.apple.keylayout.\(name)"] as CFDictionary
        let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]
        guard let source = sources?.first else { throw XCTSkip("The \(name) layout is not available") }
        return source
    }

    private func keyCode(_ letter: Character, _ layoutName: String, usPosition: Int) throws -> Int? {
        KeyboardLayout.keyCode(forCommandShortcut: letter, in: try layout(layoutName), preferring: CGKeyCode(usPosition))
            .map(Int.init)
    }

    func testPasteAndUndoKeysFollowTheLayout() throws {
        let expected: [(layout: String, v: Int, z: Int)] = [
            ("US", kVK_ANSI_V, kVK_ANSI_Z),
            ("British", kVK_ANSI_V, kVK_ANSI_Z),
            ("French", kVK_ANSI_V, kVK_ANSI_W),
            ("German", kVK_ANSI_V, kVK_ANSI_Y),
            ("SwissGerman", kVK_ANSI_V, kVK_ANSI_Y),
            ("Colemak", kVK_ANSI_V, kVK_ANSI_Z),
            ("Dvorak", kVK_ANSI_Period, kVK_ANSI_Slash),
            // QWERTY while Command is held, Dvorak otherwise.
            ("DVORAK-QWERTYCMD", kVK_ANSI_V, kVK_ANSI_Z),
        ]
        for entry in expected {
            XCTAssertEqual(try keyCode("v", entry.layout, usPosition: kVK_ANSI_V), entry.v, "V on \(entry.layout)")
            XCTAssertEqual(try keyCode("z", entry.layout, usPosition: kVK_ANSI_Z), entry.z, "Z on \(entry.layout)")
        }
    }

    func testALetterTheLayoutCannotTypeIsNil() throws {
        XCTAssertNil(KeyboardLayout.keyCode(forCommandShortcut: "\u{4E00}", in: try layout("US"), preferring: 0))
    }

    func testTheCurrentLayoutAlwaysGivesAKey() {
        // Whatever this Mac uses; a letter no layout types gets the fallback.
        XCTAssertEqual(KeyboardLayout.keyCode(forCommandShortcut: "\u{4E00}", fallback: 42), 42)
    }

    func testUseRawShortcutUsesTheLayoutsZKey() {
        let manager = HotkeyManager()
        var keys: [HotkeyManager.UseRawKey] = []
        manager.onUseRawKey = { keys.append($0) }
        manager.useRawKeyCode = UInt16(kVK_ANSI_W) // Z on a French keyboard
        manager.useRawWatchEnabled = true
        XCTAssertTrue(manager.handleKeyDown(keyCode: UInt16(kVK_ANSI_W), modifiers: [.command, .option]))
        manager.handleKeyUp(keyCode: UInt16(kVK_ANSI_W))
        XCTAssertFalse(manager.handleKeyDown(keyCode: UInt16(kVK_ANSI_Z), modifiers: [.command, .option]),
                       "On French this is the W key")
        XCTAssertEqual(keys, [.useRaw, .otherKey])
    }
}
