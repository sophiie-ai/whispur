import Foundation

/// How a dictionary term tends to be misheard: which "heard as" spellings
/// to suggest for it, and which ones should be replaced every time.
enum MisheardSpellings {
    /// Most suggestions shown for a term.
    static let suggestionLimit = 3

    /// Whether `alias` is a name spelled close to `term` ("Sophie" for
    /// "Sophiie", "Candice" for "Candiie"): a single word whose capitalised
    /// form is spelled correctly but whose lowercase form isn't, within two
    /// edits of the term (any case). Such a respelling is almost always the
    /// term, so "Always replace" starts on for it. Ordinary words
    /// ("Whisper" for "Whispur", "Hanks" for "Hanx") pass in lowercase and
    /// stay with cleanup.
    ///
    /// - Parameter isSpelled: Whether an exact form passes the spelling
    ///   checker (`CommonWords.isSpelled`).
    static func isRespelledName(_ alias: String, of term: String, isSpelled: (String) -> Bool) -> Bool {
        let word = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty, word.allSatisfy(\.isLetter), word.lowercased() != term.lowercased() else { return false }
        return isSpelled(CommonWords.capitalized(word))
            && !isSpelled(word.lowercased())
            && distance(word.lowercased(), term.lowercased()) <= 2
    }

    /// Whether adding `alias` to a term should turn on "Always replace":
    /// it is a respelled name, and every alias the term already has is
    /// either replaced in code anyway or a respelled name too, so the
    /// switch never takes an ordinary word ("Whisper") away from cleanup.
    static func startsAlwaysReplace(
        adding alias: String,
        to term: String,
        existing: [String],
        isSpelled: (String) -> Bool
    ) -> Bool {
        guard isRespelledName(alias, of: term, isSpelled: isSpelled) else { return false }
        return existing.allSatisfy { other in
            VocabularyAliasPlan.isClearCut(alias: other, term: term) { CommonWords.isCommon($0, isSpelled: isSpelled) }
                || isRespelledName(other, of: term, isSpelled: isSpelled)
        }
    }

    /// The spelling checker's guesses for a term that read as likely
    /// mishearings: within two edits of it (any case), not the term itself,
    /// not already `taken` (lowercased terms and aliases), letters and
    /// spaces only. Closest first, at most `suggestionLimit`.
    static func suggestions(for term: String, guesses: [String], taken: Set<String>) -> [String] {
        let key = term.lowercased()
        var seen = Set<String>()
        let ranked = guesses.enumerated().compactMap { index, guess -> (String, Int, Int)? in
            let lower = guess.lowercased()
            guard lower != key, !taken.contains(lower), seen.insert(lower).inserted,
                  guess.allSatisfy({ $0.isLetter || $0 == " " }), guess.contains(where: \.isLetter)
            else { return nil }
            let edits = distance(lower, key)
            return edits <= 2 ? (guess, edits, index) : nil
        }
        return ranked
            .sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.2 < $1.2 }
            .prefix(suggestionLimit)
            .map(\.0)
    }

    /// Levenshtein distance over characters.
    static func distance(_ a: String, _ b: String) -> Int {
        let left = Array(a), right = Array(b)
        guard !left.isEmpty else { return right.count }
        guard !right.isEmpty else { return left.count }
        var previous = Array(0...right.count)
        for i in 1...left.count {
            var current = [i] + Array(repeating: 0, count: right.count)
            for j in 1...right.count {
                let cost = left[i - 1] == right[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            previous = current
        }
        return previous[right.count]
    }
}
