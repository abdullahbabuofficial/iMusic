import Foundation

public struct LibrarySearch: Sendable {
    private struct Entry: Sendable {
        let id: UUID
        let title: String
        let artist: String
        let album: String
        let playCount: Int
    }

    private let entries: [Entry]

    public init(_ tracks: [TrackFacts]) {
        entries = tracks.map {
            Entry(id: $0.id, title: TextKey.match($0.title), artist: TextKey.match($0.artist),
                  album: TextKey.match($0.album), playCount: $0.playCount)
        }
    }

    /// Every typed word must appear in the title, artist or album.
    /// Best first: exact title, title start, word start, anywhere. Ties go to songs played more.
    public func songs(matching query: String, limit: Int = 50) -> [UUID] {
        let key = TextKey.match(query)
        let words = key.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }

        var hits: [(id: UUID, score: Int, plays: Int, title: String)] = []
        for entry in entries {
            var score = 0
            for word in words {
                let best = max(Self.score(word, in: entry.title) * 3,
                               Self.score(word, in: entry.artist) * 2,
                               Self.score(word, in: entry.album))
                guard best > 0 else { score = 0; break }
                score += best
            }
            guard score > 0 else { continue }
            if entry.title == key { score += 1_000 } else if entry.title.hasPrefix(key) { score += 500 }
            hits.append((entry.id, score, entry.playCount, entry.title))
        }
        return hits
            .sorted { ($1.score, $1.plays, $0.title) < ($0.score, $0.plays, $1.title) }
            .prefix(max(limit, 0))
            .map(\.id)
    }

    private static func score(_ word: String, in text: String) -> Int {
        guard let range = text.range(of: word) else { return 0 }
        if range.lowerBound == text.startIndex { return 10 }
        return text.contains(" " + word) ? 8 : 3
    }
}
