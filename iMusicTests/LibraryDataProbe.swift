import Foundation
import iMusicCore
import SwiftData
import Testing

// TEMPORARY: measures why adding songs was slow, with the old model shapes. Deleted after one run.

@Model final class OldSource {
    var id: UUID
    @Relationship(deleteRule: .cascade, inverse: \OldTrack.source) var tracks: [OldTrack]
    init() { id = UUID(); tracks = [] }
}
@Model final class OldTrack {
    #Index<OldTrack>([\.locationKey], [\.sortTitle], [\.addedAt], [\.lastPlayedAt], [\.playCount], [\.fingerprint], [\.duplicateKey], [\.availabilityRaw])
    var id: UUID
    var locationKey: String
    var source: OldSource?
    var fingerprint: String?
    var tags: Data
    var title: String
    var artistName: String
    var albumTitle: String
    var sortTitle: String
    var addedAt: Date
    var lastPlayedAt: Date?
    var playCount: Int
    var duplicateKey: String?
    var availabilityRaw: String
    var album: OldAlbum?
    var artist: OldArtist?
    init(_ key: String) {
        id = UUID(); locationKey = key; tags = Data(); title = ""; artistName = ""; albumTitle = ""; sortTitle = ""
        addedAt = .now; playCount = 0; availabilityRaw = "ready"
    }
}
@Model final class OldAlbum {
    #Index<OldAlbum>([\.matchKey])
    var id: UUID
    var matchKey: String
    var artist: OldArtist?
    @Relationship(inverse: \OldTrack.album) var tracks: [OldTrack]
    init(_ key: String) { id = UUID(); matchKey = key; tracks = [] }
}
@Model final class OldArtist {
    #Index<OldArtist>([\.matchKey])
    var id: UUID
    var matchKey: String
    @Relationship(inverse: \OldTrack.artist) var tracks: [OldTrack]
    @Relationship(inverse: \OldAlbum.artist) var albums: [OldAlbum]
    init(_ key: String) { id = UUID(); matchKey = key; tracks = []; albums = [] }
}

enum Probe: String, CaseIterable, Sendable {
    case old, groupsInMemory, noCleanup, noSource, noSourceGroupsInMemory, noSourceInMemoryNoCleanup, newContext, noRelationships
}

@Suite("Probe", .serialized)
struct LibraryDataProbe {
    @Test("Why slow", arguments: Probe.allCases)
    func probe(_ kind: Probe) async throws {
        let count = 4_000
        let container = try ModelContainer(for: OldSource.self, OldTrack.self, OldAlbum.self, OldArtist.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        var context = ModelContext(container)
        let source = OldSource(), sourceID = source.id
        context.insert(source)
        try context.save()
        let inMemory = [.groupsInMemory, .noSourceGroupsInMemory, .noSourceInMemoryNoCleanup, .noRelationships, .newContext].contains(kind)
        let cleans = ![.noCleanup, .noSourceInMemoryNoCleanup, .noRelationships, .newContext].contains(kind)
        let links = kind != .noRelationships
        let linksSource = [.old, .groupsInMemory, .noCleanup].contains(kind)
        var albums: [String: OldAlbum] = [:], artists: [String: OldArtist] = [:]
        let clock = ContinuousClock()
        let start = clock.now
        var fetchTime = Duration.zero, linkTime = Duration.zero, saveTime = Duration.zero, cleanTime = Duration.zero, marks: [String] = []
        for batch in stride(from: 0, to: count, by: 200) {
            if kind == .newContext { context = ModelContext(container); albums = [:]; artists = [:] }
            let owner = try context.fetch(FetchDescriptor<OldSource>(predicate: #Predicate { $0.id == sourceID })).first
            let keys = (batch..<batch + 200).map { "s/\($0).flac" }
            let noIDs: [UUID] = []
            _ = try context.fetch(FetchDescriptor<OldTrack>(predicate: #Predicate { keys.contains($0.locationKey) || noIDs.contains($0.id) }))
            if !inMemory { albums = [:]; artists = [:] }
            for n in batch..<batch + 200 {
                let track = OldTrack("s/\(n).flac")
                context.insert(track)
                if linksSource { linkTime += clock.measure { track.source = owner } }
                track.title = "Song \(n)"; track.sortTitle = TextKey.sort(track.title)
                track.artistName = "Artist \(n % 300)"; track.albumTitle = "Album \(n % 800)"
                track.tags = try JSONEncoder().encode(TrackTags(title: track.title, artist: track.artistName, album: track.albumTitle))
                let artistKey = track.artistName, albumKey = track.artistName + track.albumTitle
                var artist = artists[artistKey], album = albums[albumKey]
                if kind != .noRelationships {
                    try fetchTime += clock.measure {
                        if artist == nil { artist = try context.fetch(FetchDescriptor<OldArtist>(predicate: #Predicate { $0.matchKey == artistKey })).first }
                    }
                }
                if artist == nil { let new = OldArtist(artistKey); context.insert(new); artist = new }
                if kind != .noRelationships {
                    try fetchTime += clock.measure {
                        if album == nil { album = try context.fetch(FetchDescriptor<OldAlbum>(predicate: #Predicate { $0.matchKey == albumKey })).first }
                    }
                }
                if album == nil {
                    let new = OldAlbum(albumKey); context.insert(new); album = new
                    if links { new.artist = artist }
                }
                artists[artistKey] = artist; albums[albumKey] = album
                if links { linkTime += clock.measure { track.artist = artist; track.album = album } }
            }
            try saveTime += clock.measure { try context.save() }
            if cleans {
                try cleanTime += clock.measure {
                    for a in try context.fetch(FetchDescriptor<OldAlbum>(predicate: #Predicate { $0.tracks.isEmpty })) { context.delete(a) }
                    try context.save()
                    for a in try context.fetch(FetchDescriptor<OldArtist>(predicate: #Predicate { $0.tracks.isEmpty && $0.albums.isEmpty })) { context.delete(a) }
                    try context.save()
                }
            }
            if (batch + 200) % 1_000 == 0 { marks.append("\((clock.now - start).components.seconds)s") }
        }
        Attachment.record("PROBE \(kind.rawValue): total \(clock.now - start), one-by-one fetches \(fetchTime), linking \(linkTime), save \(saveTime), cleanup \(cleanTime), at each 1,000: \(marks)", named: "probe-\(kind.rawValue).txt")
    }
}
