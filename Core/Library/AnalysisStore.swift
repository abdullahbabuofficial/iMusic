import Foundation
import iMusicCore

/// What was measured, as one small file for each song, named by track ID.
/// Losing these files costs only time, so they are not part of a backup.
actor AnalysisStore {
    private let folder: URL
    private var isReady = false

    init(folder: URL) { self.folder = folder }

    /// Not in Caches: iOS may empty that folder, and measuring a large library again takes hours.
    static func defaultFolder() -> URL {
        URL.applicationSupportDirectory.appending(path: "Analysis", directoryHint: .isDirectory)
    }

    /// - Parameter file: the song as it is now. When it changed since it was measured, the answer is nil,
    ///   because its trim would cut into other music. Leave it out only for drawing.
    func analysis(for id: UUID, file: FileStamp? = nil) -> TrackAnalysis? {
        guard let data = try? Data(contentsOf: url(for: id)), let stored = TrackAnalysis(data: data) else { return nil }
        if let file, stored.source != file { return nil }
        return stored
    }

    /// One for each ID, in order, for `VolumeMatch.albumGain(for:)`. Nil where a song is not measured.
    func levels(for ids: [UUID]) -> [SongLevel?] { ids.map { analysis(for: $0)?.level } }

    /// The same for playing. A level of an older file could make the new one clip, so it does not count.
    func levels(for songs: [(id: UUID, file: FileStamp?)]) -> [SongLevel?] { songs.map { analysis(for: $0.id, file: $0.file)?.level } }

    func save(_ analysis: TrackAnalysis, for id: UUID) throws {
        try prepare()
        try analysis.encoded().write(to: url(for: id), options: .atomic)
    }

    /// Deletes what belongs to songs that are no longer in the library.
    func removeAll(except ids: Set<UUID>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent), !ids.contains(id) else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func url(for id: UUID) -> URL { folder.appending(path: id.uuidString + ".json") }

    private func prepare() throws {
        guard !isReady else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var target = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try target.setResourceValues(values)
        isReady = true
    }
}
