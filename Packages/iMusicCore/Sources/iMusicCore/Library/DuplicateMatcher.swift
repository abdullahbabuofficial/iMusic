import Foundation

public enum DuplicateMatcher {
    /// Copies of one song in different formats, for "Merge duplicate songs".
    public struct Group: Equatable, Sendable {
        /// The copy to show and play.
        public var best: UUID
        public var others: [UUID]
    }

    /// Two files are the same file only when size and content hash both match.
    public static func isSameFile(
        size: Int64, hash: String, otherSize: Int64, otherHash: String
    ) -> Bool {
        size == otherSize && !hash.isEmpty && hash == otherHash
    }

    /// Groups copies of the same song. Careful on purpose: title, artist and album must all be
    /// known and equal, the track number must not disagree, and the length may differ by one second.
    public static func groups(in tracks: [TrackFacts]) -> [Group] {
        var candidates: [[String]: [TrackFacts]] = [:]
        for track in tracks {
            let key = [track.title, track.artist, track.album].map(TextKey.match)
            guard !key.contains("") else { continue }
            candidates[key, default: []].append(track)
        }

        var result: [Group] = []
        for copies in candidates.values where copies.count > 1 {
            var clusters: [[TrackFacts]] = []
            for track in copies.sorted(by: shorterFirst) {
                // Compare with the first copy, so a chain of small differences cannot grow.
                if let index = clusters.firstIndex(where: { isSameSong($0[0], track) }) {
                    clusters[index].append(track)
                } else {
                    clusters.append([track])
                }
            }
            for cluster in clusters where cluster.count > 1 {
                let ranked = cluster.sorted(by: betterFirst)
                result.append(Group(best: ranked[0].id, others: ranked.dropFirst().map(\.id)))
            }
        }
        return result.sorted { $0.best.uuidString < $1.best.uuidString }
    }

    private static func isSameSong(_ a: TrackFacts, _ b: TrackFacts) -> Bool {
        func agree(_ x: Int?, _ y: Int?) -> Bool { x == nil || y == nil || x == y }
        return abs(a.duration - b.duration) <= 1
            && agree(a.trackNumber, b.trackNumber)
            && agree(a.discNumber ?? 1, b.discNumber ?? 1)
    }

    private static func shorterFirst(_ a: TrackFacts, _ b: TrackFacts) -> Bool {
        (a.duration, a.id.uuidString) < (b.duration, b.id.uuidString)
    }

    /// A copy that can play now wins over a better one that cannot.
    private static func betterFirst(_ a: TrackFacts, _ b: TrackFacts) -> Bool {
        let aReady = a.availability == .ready, bReady = b.availability == .ready
        if aReady != bReady { return aReady }
        if AudioFormat.isWorse(b.format, than: a.format) { return true }
        if AudioFormat.isWorse(a.format, than: b.format) { return false }
        return (a.addedAt, a.id.uuidString) < (b.addedAt, b.id.uuidString)
    }
}
