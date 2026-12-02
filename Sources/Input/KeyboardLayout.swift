import Carbon.HIToolbox
import Foundation

/// Finds the key that types a shortcut letter on the user's keyboard layout.
///
/// A virtual key code names a position, not a letter: code 9 is V on a US
/// keyboard but K on Dvorak, and code 6 is Z on US but W on French and Y on
/// German. A synthetic Cmd+V or Cmd+Z has to be posted with the code the
/// current layout gives that letter.
enum KeyboardLayout {
    /// The key code that types `character` with Command held on the current
    /// layout. Tries the ASCII-capable layout next, for layouts with no Latin
    /// letters, and then `fallback`, the letter's position on a US keyboard.
    ///
    /// Main actor: Text Input Sources must be used on the main thread.
    @MainActor
    static func keyCode(forCommandShortcut character: Character, fallback: CGKeyCode) -> CGKeyCode {
        let sources = [
            TISCopyCurrentKeyboardLayoutInputSource(),
            TISCopyCurrentASCIICapableKeyboardLayoutInputSource(),
        ]
        for source in sources.compactMap({ $0?.takeRetainedValue() }) {
            if let code = keyCode(forCommandShortcut: character, in: source, preferring: fallback) {
                return code
            }
        }
        return fallback
    }

    /// The same in one layout, or nil when no key there types `character`.
    /// `preferred` wins when several keys do.
    static func keyCode(
        forCommandShortcut character: Character,
        in source: TISInputSource,
        preferring preferred: CGKeyCode
    ) -> CGKeyCode? {
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let layoutData = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        let wanted = String(character)
        return ([preferred] + Array(0 ..< 128)).first { commandCharacter(of: $0, in: layoutData) == wanted }
    }

    /// What `keyCode` types while Command is held. Layouts such as "Dvorak -
    /// QWERTY ⌘" answer differently with Command than without.
    private static func commandCharacter(of keyCode: CGKeyCode, in layoutData: Data) -> String? {
        layoutData.withUnsafeBytes { buffer -> String? in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            var deadKeyState: UInt32 = 0
            var characters = [UniChar](repeating: 0, count: 4)
            var length = 0
            let status = UCKeyTranslate(
                layout,
                keyCode,
                UInt16(kUCKeyActionDown),
                UInt32(cmdKey >> 8),
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &deadKeyState,
                characters.count,
                &length,
                &characters
            )
            guard status == noErr else { return nil }
            return String(utf16CodeUnits: characters, count: length)
        }
    }
}
