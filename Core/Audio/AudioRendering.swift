import Foundation
import iMusicCore

/// One planned playing of one song. A new one is made for every start, seek and repeat, so a
/// late event from an older playing can never be mistaken for this one.
struct LoadID: Hashable, Sendable {
    private let value = UUID()
}

/// A song that is ready to open.
struct PlayableSong: Sendable {
    var url: URL
    /// Keeps a linked folder readable for as long as this value exists.
    var access: FolderLease?
    /// Used only while volume matching is on. 1 changes nothing.
    var matchGain: Float = 1
    var place: AlbumPlace?
    /// Silence an encoder added, in frames of the file. Only what iOS does not remove by itself.
    var trimStart = 0
    var trimEnd = 0
}

struct RenderLoad: Sendable, Identifiable {
    let id: LoadID
    let trackID: UUID
    /// Finds the file when its turn comes near, not when the song is queued.
    let open: @Sendable () async -> Result<PlayableSong, TrackProblem>
}

struct MixSettings: Equatable, Sendable {
    /// Seconds. 0 joins songs without a gap.
    var crossfade: Double = 0
    var matchesVolume = false
}

/// What was heard, in the order it was heard. Decoding ahead sends nothing.
enum RenderEvent: Equatable, Sendable {
    /// The first sound of this load.
    case started(LoadID)
    /// It ended by itself. With a crossfade: the middle of the overlap.
    case finished(LoadID)
    /// It cannot play, or it broke off. Sent when its turn comes, not when the problem is found.
    /// The renderer goes on with the next load by itself.
    case failed(LoadID, TrackProblem)
    /// Sound stopped because reading is too slow, and came back.
    case stalled(LoadID)
    case recovered(LoadID)
    /// iOS did not let sound start, for example during a call. The renderer is empty now, and `at` is
    /// where the song was, when that is known. It names the song that is heard, not the one being prepared.
    case refused(LoadID, at: Double? = nil)

    var load: LoadID {
        switch self {
        case .started(let id), .finished(let id), .failed(let id, _), .stalled(let id), .recovered(let id),
             .refused(let id, _): id
        }
    }
}

/// Makes sound from a list of loads. It knows nothing about the queue, and nothing here names an
/// audio API, so the engine can be replaced.
///
/// Calls return at once and run in the order they were made. Results arrive as events.
protocol AudioRendering: Sendable {
    /// Which load is heard now, and where. Safe to read from any thread, as often as needed.
    var clock: PlaybackClock { get }
    /// For one listener.
    var events: AsyncStream<RenderEvent> { get }

    /// Drops all sound that is waiting and starts this list. Play, Next, Previous and seek all use it:
    /// a seek is the same song under a new load ID. There is no crossfade into the first load.
    func start(_ loads: [RenderLoad], at seconds: Double, playing: Bool)
    /// Replaces everything after `current`, without a break when that sound is not made yet.
    /// When `current` has already ended, the first load of `loads` that is wanted takes over.
    func setUpcoming(_ loads: [RenderLoad], after current: LoadID)
    func play()
    func pause()
    /// Drops everything. Nothing is loaded afterwards.
    func stop()
    func setMix(_ mix: MixSettings)
    /// Lowers the sound to nothing. The caller pauses at the end, and pausing restores the level.
    func fadeOut(over seconds: Double)
    func cancelFade()
    /// Throws away every audio object, after iOS restarted its audio service. Nothing is loaded afterwards.
    func rebuild()
}
