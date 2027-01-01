import Foundation

/// Text prepared for comparing, sorting and searching.
public enum TextKey {
    /// Lowercase, one space between words, and no Latin accents ("Beyoncé" equals "beyonce").
    /// Vowel signs in Bangla and other scripts stay, because there they change the word.
    public static func match(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.decomposedStringWithCanonicalMapping.unicodeScalars
        where !(0x0300...0x036F).contains(scalar.value) {
            scalars.append(scalar)
        }
        return String(scalars)
            .precomposedStringWithCanonicalMapping
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// Like `match`, without a leading "The", "A" or "An", and with numbers padded, so a plain
    /// binary sort in the database puts "Track 2" before "Track 10".
    public static func sort(_ text: String) -> String {
        var key = match(text)[...]
        for article in ["the ", "a ", "an "] where key.hasPrefix(article) {
            key = key.dropFirst(article.count)
            break
        }
        var result = "", digits = ""
        func flush() {
            guard !digits.isEmpty else { return }
            result += String(repeating: "0", count: max(0, 10 - digits.count)) + digits
            digits = ""
        }
        for character in key {
            if let value = character.wholeNumberValue, (0...9).contains(value) {
                digits.append(String(value)) // Bangla digits sort with Latin ones
            } else {
                flush()
                result.append(character)
            }
        }
        flush()
        return result
    }

    /// `Album.matchKey`. `nil` when there is no album title.
    public static func album(title: String, albumArtist: String, artist: String, isCompilation: Bool) -> String? {
        let album = match(title)
        guard !album.isEmpty else { return nil }
        let named = match(albumArtist)
        let owner = !named.isEmpty ? named : isCompilation ? "\u{1}various" : match(artist)
        return owner + "\u{1F}" + album
    }

    /// Paths from different file providers can encode the same letters differently.
    public static func path(_ path: String) -> String {
        path.precomposedStringWithCanonicalMapping
    }
}
