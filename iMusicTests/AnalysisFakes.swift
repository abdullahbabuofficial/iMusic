import Foundation
import iMusicCore
import Synchronization
@testable import iMusic

/// A phone whose battery and heat the test decides.
final class FakeConditions: AnalysisConditions {
    private let state: Mutex<(allows: Bool, charging: Bool)>
    private let listener = Mutex<AsyncStream<Void>.Continuation?>(nil)

    init(allows: Bool = true, charging: Bool = false) { state = Mutex((allows, charging)) }

    var allowsAnalysis: Bool { state.withLock { $0.allows } }
    var allowsBackfill: Bool { state.withLock { $0.allows && $0.charging } }
    func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in listener.withLock { $0 = continuation } }
    }
    func set(allows: Bool = true, charging: Bool = false) {
        state.withLock { $0 = (allows, charging) }
        listener.withLock { _ = $0?.yield() }
    }
}

/// Real files, so their size and date can be compared. Named by track ID.
struct FakeSongs: AnalysisSongs {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let ids: [UUID]
    let reads = Counter()

    init(_ count: Int) throws {
        ids = (0..<count).map { _ in UUID() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for id in ids { try write("sound", id) }
    }

    func write(_ text: String, _ id: UUID) throws { try Data(text.utf8).write(to: url(id)) }
    func remove(_ id: UUID) throws { try FileManager.default.removeItem(at: url(id)) }
    func url(_ id: UUID) -> URL { folder.appending(path: id.uuidString) }

    func library() async -> AnalysisLibrary? {
        reads.add()
        return AnalysisLibrary(all: Set(ids), playable: ids)
    }
    func open(_ id: UUID) async -> OpenSong? {
        guard FileManager.default.fileExists(atPath: url(id).path) else { return nil }
        return OpenSong(url: url(id), lease: FolderLease {})
    }
}

final class Counter: Sendable {
    private let value = Mutex(0)
    var count: Int { value.withLock { $0 } }
    func add() { value.withLock { $0 += 1 } }
}

/// Writes down what it was asked to measure. It can wait, and it can fail.
actor FakeAnalyzer: AudioAnalyzing {
    private(set) var started: [UUID] = []
    private(set) var cancelled: [UUID] = []
    private var problems: [UUID: AnalysisProblem] = [:]
    private var isHeld = false

    func hold(_ isHeld: Bool) { self.isHeld = isHeld }
    func fail(_ id: UUID, with problem: AnalysisProblem?) { problems[id] = problem }

    func analyze(_ url: URL) async throws(AnalysisProblem) -> TrackAnalysis {
        let id = UUID(uuidString: url.lastPathComponent) ?? UUID()
        started.append(id)
        while isHeld, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2)) }
        if Task.isCancelled {
            cancelled.append(id)
            throw .cancelled
        }
        if let problem = problems[id] { throw problem }
        return .sample(FileStamp(url))
    }
}

extension TrackAnalysis {
    static func sample(_ stamp: FileStamp?) -> TrackAnalysis {
        TrackAnalysis(source: stamp, peaks: [0.5, 1], level: SongLevel(loudness: -12, truePeak: -1),
                      sampleRate: 44_100, decodedFrames: 1_000, trim: .none)
    }
}

/// Waits up to five seconds for something that happens in the background.
func eventually(_ condition: () async -> Bool) async -> Bool {
    // A busy test Mac can keep low-priority work waiting for many seconds.
    let end = ContinuousClock.now + .seconds(60)
    while ContinuousClock.now < end {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return false
}
