import Foundation

/// The rules of a smart collection, for example "lossless, over 6 minutes, never played".
public struct SmartRules: Equatable, Codable, Sendable {
    public enum Condition: Equatable, Codable, Sendable {
        case losslessOrBetter
        case hiRes
        case codec(TrackCodec)
        case genre(String)
        case artist(String)
        case longerThan(seconds: Double)
        case shorterThan(seconds: Double)
        case neverPlayed
        case playedAtLeast(times: Int)
        case addedWithin(days: Int)
        case notPlayedFor(days: Int)
        case releasedBetween(first: Int, last: Int)
        case favorite
        case missingAlbumOrArtist
    }

    public enum Match: String, Codable, Sendable { case all, any }

    public enum Order: String, Codable, Sendable, CaseIterable {
        case recentlyAdded, title, artist, mostPlayed, recentlyPlayed, longest
    }

    public var match: Match
    public var conditions: [Condition]
    public var order: Order
    public var limit: Int?

    public init(match: Match = .all, conditions: [Condition], order: Order = .recentlyAdded, limit: Int? = nil) {
        self.match = match
        self.conditions = conditions
        self.order = order
        self.limit = limit
    }

    /// No conditions means every song.
    public func songs(from tracks: [TrackFacts], now: Date) -> [TrackFacts] {
        let chosen = tracks.filter { track in
            guard !conditions.isEmpty else { return true }
            return switch match {
            case .all: conditions.allSatisfy { Self.fits(track, $0, now: now) }
            case .any: conditions.contains { Self.fits(track, $0, now: now) }
            }
        }
        let sorted = chosen.sorted { Self.comesFirst($0, $1, order) }
        return limit.map { Array(sorted.prefix(max($0, 0))) } ?? sorted
    }

    private static func fits(_ track: TrackFacts, _ condition: Condition, now: Date) -> Bool {
        func daysAgo(_ date: Date) -> Double { now.timeIntervalSince(date) / 86_400 }
        return switch condition {
        case .losslessOrBetter: track.format.codec.isLossless
        case .hiRes: track.format.badge == .hiRes
        case .codec(let codec): track.format.codec == codec
        case .genre(let name): TextKey.match(track.genre) == TextKey.match(name)
        case .artist(let name): TextKey.match(track.artist) == TextKey.match(name)
        case .longerThan(let seconds): track.duration > seconds
        case .shorterThan(let seconds): track.duration < seconds
        case .neverPlayed: track.playCount == 0
        case .playedAtLeast(let times): track.playCount >= times
        case .addedWithin(let days): daysAgo(track.addedAt) <= Double(days)
        case .notPlayedFor(let days): track.lastPlayedAt.map { daysAgo($0) >= Double(days) } ?? true
        case .releasedBetween(let first, let last): track.year.map { $0 >= first && $0 <= last } ?? false
        case .favorite: track.isFavorite
        case .missingAlbumOrArtist: TextKey.match(track.album).isEmpty || TextKey.match(track.artist).isEmpty
        }
    }

    private static func comesFirst(_ a: TrackFacts, _ b: TrackFacts, _ order: Order) -> Bool {
        switch order {
        case .recentlyAdded where a.addedAt != b.addedAt: return a.addedAt > b.addedAt
        case .mostPlayed where a.playCount != b.playCount: return a.playCount > b.playCount
        case .longest where a.duration != b.duration: return a.duration > b.duration
        case .recentlyPlayed where a.lastPlayedAt != b.lastPlayedAt:
            return (a.lastPlayedAt ?? .distantPast) > (b.lastPlayedAt ?? .distantPast)
        case .artist:
            let left = TextKey.sort(a.artist), right = TextKey.sort(b.artist)
            if left != right { return left < right }
        default: break
        }
        return (TextKey.sort(a.title), a.id.uuidString) < (TextKey.sort(b.title), b.id.uuidString)
    }
}
