import Foundation

/// Where a song is, as text that is stable across launches.
public enum LocationKey {
    public static func file(source: UUID, path: String) -> String { source.uuidString + "/" + TextKey.path(path) }
    public static func media(_ persistentID: UInt64) -> String { "m:\(persistentID)" }

    /// The path inside its source. Nil for Music app songs.
    public static func path(in key: String) -> String? {
        guard !key.hasPrefix("m:"), let slash = key.firstIndex(of: "/") else { return nil }
        return String(key[key.index(after: slash)...])
    }

    /// The name of the file without its ending. Empty for Music app songs.
    public static func fileName(in key: String) -> String {
        guard let path = path(in: key) else { return "" }
        let name = path.split(separator: "/").last ?? ""
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return String(name) }
        return String(name[..<dot])
    }
}

/// The header a name stands under in an A to Z list.
public enum SectionKey {
    /// "A" to "Z", "#" for a number or a sign, or the first letter of another script, for example "আ".
    public static func letter(for name: String) -> String { letter(forSortKey: TextKey.sort(name)) }

    /// - Parameter key: made by `TextKey.sort`.
    public static func letter(forSortKey key: String) -> String {
        guard let first = key.first, first.isLetter else { return "#" }
        return first.uppercased()
    }
}
