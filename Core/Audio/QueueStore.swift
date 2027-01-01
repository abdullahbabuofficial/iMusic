import Foundation
import iMusicCore

/// Everything needed to go on after iOS closed the app. Shuffle and repeat are part of the queue.
struct SavedSession: Codable, Equatable, Sendable {
    var queue: PlayQueue
    /// Seconds into the current song.
    var position: Double
}

protocol QueueSaving: Sendable {
    /// Returns at once. Calls are written in order.
    func save(_ session: SavedSession)
    /// Only the time, for the regular save during a song. A long queue is not written again.
    func savePosition(_ seconds: Double, in item: QueueItem.ID)
    func load() async -> SavedSession?
}

/// Two small files in the app's own folder. Each is replaced as a whole, so a crash leaves the old one.
final class QueueStore: QueueSaving {
    private struct SavedPosition: Codable {
        var item: QueueItem.ID
        var seconds: Double
    }

    private let folder: URL
    private let queue = DispatchQueue(label: "player.saved-queue", qos: .utility)

    private var sessionFile: URL { folder.appending(path: "queue.json") }
    private var positionFile: URL { folder.appending(path: "position.json") }

    init(folder: URL) { self.folder = folder }

    static func defaultFolder() -> URL {
        URL.applicationSupportDirectory.appending(path: "Player", directoryHint: .isDirectory)
    }

    func save(_ session: SavedSession) {
        queue.async { [self] in
            write(session, to: sessionFile)
            try? FileManager.default.removeItem(at: positionFile) // it is older now
        }
    }

    func savePosition(_ seconds: Double, in item: QueueItem.ID) {
        queue.async { [self] in write(SavedPosition(item: item, seconds: seconds), to: positionFile) }
    }

    func load() async -> SavedSession? {
        await withCheckedContinuation { result in
            queue.async { [self] in
                guard var session: SavedSession = read(sessionFile) else { return result.resume(returning: nil) }
                if let later: SavedPosition = read(positionFile), later.item == session.queue.current?.id {
                    session.position = later.seconds
                }
                result.resume(returning: session)
            }
        }
    }

    private func write(_ value: some Encodable, to file: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// Nil when the file is missing, or was written by a version this one cannot read.
    private func read<Value: Decodable>(_ file: URL) -> Value? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }
}
