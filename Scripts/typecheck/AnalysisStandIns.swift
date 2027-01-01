import Foundation
import iMusicCore
enum AnalysisProblem: Error, Equatable, Sendable { case paused, cancelled, unreadable }
protocol AudioAnalyzing: Sendable { func analyze(_ url: URL) async throws(AnalysisProblem) -> TrackAnalysis }
struct AudioAnalyzer: AudioAnalyzing {
    let conditions: any AnalysisConditions
    @concurrent func analyze(_ url: URL) async throws(AnalysisProblem) -> TrackAnalysis { throw .paused }
}
extension FileStamp { init?(_ url: URL) { return nil } }
protocol AnalysisConditions: Sendable {
    var allowsAnalysis: Bool { get }
    var allowsBackfill: Bool { get }
    func changes() -> AsyncStream<Void>
}
final class DeviceConditions: AnalysisConditions {
    @MainActor init() {}
    var allowsAnalysis: Bool { true }
    var allowsBackfill: Bool { true }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}
struct MusicAppLibrary: MediaLibraryProviding {
    var permission: MediaLibraryPermission { .denied }
    func askPermission() async -> MediaLibraryPermission { .denied }
    @concurrent func songs() async throws(SourceProblem) -> [MediaLibrarySong] { [] }
    func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
    @concurrent func assetURL(for persistentID: UInt64) async -> URL? { nil }
    @concurrent func artwork(for persistentID: UInt64, side: Int) async -> Data? { nil }
}
