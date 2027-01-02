import iMusicCore
import SwiftUI

/// The bar above the tabs.
struct MiniPlayer: View {
    let open: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player
        MiniPlayerBar(title: player.current?.title ?? "", artist: player.current?.artist ?? "", artworkKey: player.current?.artworkKey,
                      isPlaying: player.isPlaying, isLoading: player.isStalled, canGoNext: player.canGoNext,
                      onOpen: open, onPlayPause: { player.toggle() }, onNext: { player.next() })
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(AccessibilityID.miniPlayer)
    }
}

/// The waveform of the playing song, moving with it.
struct LiveScrubber: View {
    let song: TrackRow
    var caption: String?
    @State private var peaks: [Float]?
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player
        TimelineView(.animation(minimumInterval: 0.2, paused: !player.isPlaying)) { _ in
            WaveformScrubber(peaks: peaks, elapsed: player.elapsed, duration: player.duration > 0 ? player.duration : nil, caption: caption) {
                player.seek(to: $0)
            }
        }
        .id(song.id) // a finger that is still down must not seek the next song
        .accessibilityIdentifier(peaks == nil ? AccessibilityID.playerLine : AccessibilityID.playerWaveform)
        .task(id: song.id) {
            peaks = nil
            // Listen first, so a result that comes in between is not missed.
            let finished = await model.app.analysis.finished()
            peaks = await model.app.analysisStore.analysis(for: song.id)?.peaks
            guard peaks == nil else { return }
            for await id in finished where id == song.id {
                peaks = await model.app.analysisStore.analysis(for: id)?.peaks
                return
            }
        }
    }
}
