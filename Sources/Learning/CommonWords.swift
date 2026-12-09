import AppKit

/// Whether a word is an ordinary English or Spanish word or a common name,
/// by the macOS spelling dictionaries ("whisper", "Sophie", "hanks" are;
/// "Wispur", "Hanx" aren't). Decides which "heard as" spellings are safe to
/// replace in code (`VocabularyAliasPlan`).
///
/// A name counts: macOS accepts "Sophie" capitalised, so the alias is only
/// replaced when the user turns on "Always replace". Words the user taught
/// the Mac's spelling checker count too.
///
/// Uses `NSSpellChecker`, so call it on the main thread.
enum CommonWords {
    static let languages = ["en", "es"]

    private static var spelledCache: [String: Bool] = [:]
    private static var guessCache: [String: [String]] = [:]

    static func isCommon(_ word: String) -> Bool {
        isCommon(word, isSpelled: isSpelled)
    }

    /// `isCommon` with the spelling check passed in: true when the word as
    /// written, lowercased or capitalised passes it.
    static func isCommon(_ word: String, isSpelled: (String) -> Bool) -> Bool {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !trimmed.isEmpty else { return false }
        let forms = [trimmed, trimmed.lowercased(), capitalized(trimmed)]
        return forms.contains(where: isSpelled)
    }

    /// Whether this exact form passes the spelling checker in any of
    /// `languages`: "Sophie" does, "sophie" doesn't.
    static func isSpelled(_ form: String) -> Bool {
        guard !form.isEmpty else { return false }
        if let cached = spelledCache[form] { return cached }
        let checker = NSSpellChecker.shared
        let spelled = languages.contains { language in
            checker.checkSpelling(of: form, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
                .location == NSNotFound
        }
        spelledCache[form] = spelled
        return spelled
    }

    /// The spelling checker's corrections for a word, across `languages`,
    /// in its order ("Sophiie" → "Sophie", "Sophia").
    static func guesses(for word: String) -> [String] {
        if let cached = guessCache[word] { return cached }
        let checker = NSSpellChecker.shared
        let range = NSRange(location: 0, length: (word as NSString).length)
        var seen = Set<String>()
        let found = languages
            .flatMap { checker.guesses(forWordRange: range, in: word, language: $0, inSpellDocumentWithTag: 0) ?? [] }
            .filter { seen.insert($0).inserted }
        guessCache[word] = found
        return found
    }

    /// "sOPHIE" → "Sophie".
    static func capitalized(_ word: String) -> String {
        word.prefix(1).uppercased() + word.dropFirst().lowercased()
    }
}
