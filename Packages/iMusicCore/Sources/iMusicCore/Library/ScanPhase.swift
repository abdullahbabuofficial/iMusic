import Foundation

public struct ScanSummary: Equatable, Sendable {
    public var added = 0
    public var changed = 0
    public var missing = 0
    /// Files that could not be read, or formats iOS cannot play.
    public var problems = 0

    public init() {}
}

/// Why a source cannot be read. Each case has one screen that explains it.
public enum SourceProblem: Error, Equatable, Sendable {
    case accessDenied
    case folderNotConnected
    case storageFull
    case interrupted
    case alreadyLinked
}

/// Why one song cannot play.
public enum TrackProblem: Error, Equatable, Sendable {
    case damaged, notDownloaded, sourceMissing, unsupported, copyProtected
}

public enum ScanPhase: Equatable, Sendable {
    case looking(found: Int)
    case reading(done: Int, total: Int)
    case finished(ScanSummary)
    case stopped(SourceProblem, done: Int, total: Int)

    public var isFinal: Bool {
        switch self {
        case .looking, .reading: false
        case .finished, .stopped: true
        }
    }
}

/// What a list screen shows. Every list uses this, so none can forget its loading, empty or error design.
public enum ScreenState<Value: Sendable>: Sendable {
    case loading
    case empty
    case ready(Value)
    case failed(SourceProblem)
}
extension ScreenState: Equatable where Value: Equatable {}
