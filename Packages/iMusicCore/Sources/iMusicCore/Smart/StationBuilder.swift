import Foundation

/// A station made only from the user's own files, by artist and genre.
public enum StationBuilder {
    public static let minimumSongs = 25

    public enum Seed: Equatable, Codable, Sendable {
        case artist(String)
        case genres([String])
    }

    public enum Outcome: Equatable, Sendable {
        case ready([UUID])
        /// Shown as "Not enough music".
        case notEnough(have: Int, need: Int)
    }

    /// An artist station plays that artist and artists who share a genre with them.
    /// The same artist never plays twice in a row while another one is left.
    public static func build(
        _ seed: Seed,
        from tracks: [TrackFacts],
        limit: Int = 100,
        using random: inout some RandomNumberGenerator
    ) -> Outcome {
        let playable = tracks.filter { $0.availability == .ready }
        let chosen: [TrackFacts]
        switch seed {
        case .genres(let names):
            let wanted = Set(names.map(TextKey.match))
            chosen = playable.filter { wanted.contains(TextKey.match($0.genre)) }
        case .artist(let name):
            let artist = TextKey.match(name)
            let genres = Set(playable.filter { TextKey.match($0.artist) == artist }
                .map { TextKey.match($0.genre) }.filter { !$0.isEmpty })
            chosen = playable.filter {
                TextKey.match($0.artist) == artist || genres.contains(TextKey.match($0.genre))
            }
        }
        guard chosen.count >= minimumSongs else {
            return .notEnough(have: chosen.count, need: minimumSongs)
        }
        var first: String?
        if case .artist(let name) = seed { first = TextKey.match(name) }
        return .ready(spread(chosen, startingWith: first, limit: max(limit, minimumSongs), using: &random))
    }

    private static func spread(
        _ tracks: [TrackFacts],
        startingWith first: String?,
        limit: Int,
        using random: inout some RandomNumberGenerator
    ) -> [UUID] {
        var shuffled = tracks.sorted { $0.id.uuidString < $1.id.uuidString }
        shuffled.fisherYatesShuffle(using: &random)
        var piles: [(artist: String, songs: [UUID])] = []
        var index: [String: Int] = [:]
        for track in shuffled {
            let artist = TextKey.match(track.artist)
            if let found = index[artist] {
                piles[found].songs.append(track.id)
            } else {
                index[artist] = piles.count
                piles.append((artist, [track.id]))
            }
        }

        var result: [UUID] = []
        var last: String?
        var left = shuffled.count
        while result.count < limit, left > 0 {
            let open = piles.indices.filter { !piles[$0].songs.isEmpty }
            let allowed = open.filter { piles[$0].artist != last }
            let pick: Int?
            if result.isEmpty, let first, let start = index[first] {
                pick = start
            } else if let biggest = allowed.max(by: { piles[$0].songs.count < piles[$1].songs.count }),
                      piles[biggest].songs.count * 2 > left {
                pick = biggest // must be used now, or it ends up alone at the end
            } else {
                pick = weighted(allowed, piles.map(\.songs.count), using: &random) ?? open.first
            }
            guard let pick else { break }
            result.append(piles[pick].songs.removeLast())
            last = piles[pick].artist
            left -= 1
        }
        return result
    }

    /// Artists with more songs come up more often.
    private static func weighted(
        _ options: [Int], _ weights: [Int], using random: inout some RandomNumberGenerator
    ) -> Int? {
        let total = options.reduce(0) { $0 + weights[$1] }
        guard total > 0 else { return nil }
        var ticket = Int.random(in: 0..<total, using: &random)
        for option in options {
            ticket -= weights[option]
            if ticket < 0 { return option }
        }
        return options.last
    }
}
