import iMusicCore
import MediaPlayer
import Observation
import UIKit

/// A button outside the app: Lock Screen, Control Center, headphones, a car.
enum RemoteCommand: Equatable, Sendable {
    case play, pause, toggle, next, previous
    case seek(Double)
    case shuffle(Bool)
    case repeatMode(RepeatMode)
}

extension PlaybackController {
    /// The same actions as the buttons in the app.
    func perform(_ command: RemoteCommand) {
        switch command {
        case .play: resume()
        case .pause: pause()
        case .toggle: toggle()
        case .next: next()
        case .previous: previous()
        case .seek(let seconds): seek(to: seconds)
        case .shuffle(let on): setShuffled(on)
        case .repeatMode(let mode): setRepeatMode(mode)
        }
    }
}

/// Shows the song on the Lock Screen and takes its buttons.
///
/// It uses MPNowPlayingInfoCenter on every system. Apple warns not to mix it with the Now Playing
/// framework of iOS 27. It writes only when something changes: iOS moves the time by itself.
@MainActor
final class NowPlayingBridge {
    /// What the Lock Screen shows.
    struct Snapshot: Equatable {
        var song: TrackRow?
        var isPlaying = false
        var elapsed = 0.0
        var duration = 0.0
        var isShuffled = false
        var repeatMode = RepeatMode.off

        @MainActor init(_ player: PlaybackController) {
            song = player.current
            isPlaying = player.isPlaying && !player.isStalled
            elapsed = player.elapsed
            duration = player.duration
            isShuffled = player.isShuffled
            repeatMode = player.repeatMode
        }
    }

    private let player: PlaybackController
    /// The picture for a key: a file, or from the Music app.
    private let artworkData: @Sendable (String) async -> Data?
    private var artwork: (key: String, picture: MPMediaItemArtwork)?
    private var loading: (key: String, task: Task<Void, Never>)?

    init(player: PlaybackController, artworkData: @escaping @Sendable (String) async -> Data?) {
        self.player = player
        self.artworkData = artworkData
    }

    /// Call it once, at launch.
    func start() {
        connect(.shared())
        update()
    }

    private func update() {
        let snapshot = withObservationTracking {
            Snapshot(player)
        } onChange: { [weak self] in
            Task { @MainActor in self?.update() }
        }
        show(snapshot)
    }

    private func show(_ snapshot: Snapshot) {
        let commands = MPRemoteCommandCenter.shared()
        commands.changeShuffleModeCommand.currentShuffleType = snapshot.isShuffled ? .items : .off
        commands.changeRepeatModeCommand.currentRepeatType = switch snapshot.repeatMode {
        case .off: .off
        case .all: .all
        case .one: .one
        }
        guard let song = snapshot.song else {
            // Between two songs the title can be missing for a moment. Only an empty queue clears the screen.
            if !player.hasSong { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil }
            return
        }
        if let key = song.artworkKey, artwork?.key != key { loadArtwork(key) }
        let picture = artwork?.key == song.artworkKey ? artwork?.picture : nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = Self.info(snapshot, artwork: picture)
    }

    static func info(_ snapshot: Snapshot, artwork: MPMediaItemArtwork?) -> [String: Any] {
        var info: [String: Any] = [
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPMediaItemPropertyPlaybackDuration: snapshot.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: snapshot.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: snapshot.isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
        ]
        if let song = snapshot.song {
            info[MPMediaItemPropertyTitle] = song.title
            if !song.artist.isEmpty { info[MPMediaItemPropertyArtist] = song.artist }
            if !song.album.isEmpty { info[MPMediaItemPropertyAlbumTitle] = song.album }
        }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        return info
    }

    // MARK: Artwork

    private func loadArtwork(_ key: String) {
        guard loading?.key != key else { return }
        loading?.task.cancel()
        loading = (key, Task { [weak self, artworkData] in
            let image = await Self.readImage(key, artworkData)
            guard !Task.isCancelled, let self, let image else { return }
            artwork = (key, Self.makeArtwork(image))
            show(Snapshot(player))
        })
    }

    @concurrent private nonisolated static func readImage(_ key: String, _ data: @Sendable (String) async -> Data?) async -> UIImage? {
        await data(key).flatMap { UIImage(data: $0) }
    }

    /// iOS calls the block on a thread of its own. Made outside the main actor, or Swift 6 would stop the app there.
    nonisolated static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }

    // MARK: Buttons

    private func connect(_ center: MPRemoteCommandCenter) {
        // With these on, iOS would show them in place of Next and Previous.
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        add(center.playCommand) { _ in .play }
        add(center.pauseCommand) { _ in .pause }
        add(center.stopCommand) { _ in .pause }
        add(center.togglePlayPauseCommand) { _ in .toggle }
        add(center.nextTrackCommand) { _ in .next }
        add(center.previousTrackCommand) { _ in .previous }
        add(center.changePlaybackPositionCommand) { ($0 as? MPChangePlaybackPositionCommandEvent).map { .seek($0.positionTime) } }
        add(center.changeShuffleModeCommand) { ($0 as? MPChangeShuffleModeCommandEvent).map { .shuffle($0.shuffleType != .off) } }
        add(center.changeRepeatModeCommand) { event in
            (event as? MPChangeRepeatModeCommandEvent).map {
                switch $0.repeatType {
                case .one: .repeatMode(.one)
                case .all: .repeatMode(.all)
                default: .repeatMode(.off)
                }
            }
        }
    }

    private func add(_ command: MPRemoteCommand, _ read: @escaping @Sendable (MPRemoteCommandEvent) -> RemoteCommand?) {
        let player = player
        command.isEnabled = true
        // The block can run on any thread, so it only reads the event there.
        command.addTarget { @Sendable event in
            guard let action = read(event) else { return .commandFailed }
            Task { @MainActor in player.perform(action) }
            return .success
        }
    }
}
