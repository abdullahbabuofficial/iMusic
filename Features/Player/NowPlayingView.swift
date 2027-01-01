import AVKit
import iMusicCore
import SwiftUI

/// Figma 27 to 32. One column when the space is tall, two when it is wide. Always dark, in the light of the cover.
struct NowPlayingView: View {
    enum Panel: Hashable { case lyrics, upNext }

    let close: () -> Void
    @State private var panel: Panel?
    @State private var light: RGBA?
    @Environment(AppModel.self) private var model
    @Environment(\.artworkLoader) private var loader
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Environment(\.accessibilitySwitchControlEnabled) private var isSwitchControlOn

    var body: some View {
        GeometryReader { space in
            let size = space.size
            let isWide = size.width > size.height && size.width >= 600
            Group {
                if isWide {
                    HStack(spacing: Spacing.s32) {
                        if let panel {
                            controls(showsTitle: true).frame(maxWidth: 440)
                            panelView(panel)
                        } else {
                            artwork(side: min(size.height - 40, size.width * 0.42))
                            controls(showsTitle: true).frame(maxWidth: 480)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: Spacing.s16) {
                        if let panel {
                            compactTitle
                            panelView(panel)
                        } else {
                            Spacer(minLength: 0)
                            // The cover takes the room that the controls leave. Controls never scroll away.
                            artwork(side: min(size.width - 48, max(96, size.height * (typeSize.isAccessibilitySize ? 0.28 : 0.44)), 520))
                            Spacer(minLength: 0)
                        }
                        controls(showsTitle: panel == nil)
                    }
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, Spacing.s24)
            .padding(.top, Spacing.s40)
            .padding(.bottom, Spacing.s8)
            .overlay(alignment: .top) { closeButton }
        }
        .background { ArtworkGlow(color: light) }
        .environment(\.colorScheme, .dark)
        .tint(.labelOnArt)
        .motion(.standard, value: panel)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.player)
        .accessibilityAction(.escape, close)
        .task(id: model.player.message) {
            // A skipped song is old news after a while. The other messages stay until they are closed.
            guard case .skipped = model.player.message,
                  !ToastBar.staysOpen(voiceOver: isVoiceOverOn, switchControl: isSwitchControlOn) else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { model.player.dismissMessage() }
        }
        .task(id: model.player.current?.artworkKey) {
            light = if let key = model.player.current?.artworkKey { await loader.mainColor(key) } else { nil }
        }
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "chevron.compact.down").font(.title.weight(.semibold)).foregroundStyle(Color.labelOnArt.opacity(0.8))
                .frame(width: 88, height: Spacing.touchTarget)
                .contentShape(.rect)
        }
        .accessibilityLabel("Close player")
        .accessibilityIdentifier(AccessibilityID.playerClose)
    }

    // MARK: Parts

    private var song: TrackRow? { model.player.current }

    private func artwork(side: CGFloat) -> some View {
        ArtworkView(key: song?.artworkKey, title: song?.title ?? "", cornerRadius: Radius.lg)
            .elevation(.artwork)
            .frame(width: max(side, 0), height: max(side, 0))
            .scaleEffect(model.player.isPlaying ? 1 : 0.92)
            .motion(.standard, value: model.player.isPlaying)
            .accessibilityHidden(true)
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: Spacing.s2) {
            Text(song?.title ?? "").typeStyle(.title3).foregroundStyle(Color.labelOnArt).lineLimit(2)
                .accessibilityIdentifier(AccessibilityID.playerTitle)
            Text(CountText.artist(song?.artist ?? "")).typeStyle(.body).foregroundStyle(Color.labelOnArt.opacity(0.8)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var actions: some View {
        if let song {
            IconButton(systemImage: song.isFavorite ? "heart.fill" : "heart",
                       label: song.isFavorite ? "Remove from Favorites" : "Favorite", surface: .onArt) {
                model.setFavorite(!song.isFavorite, song.id)
            }
            .accessibilityIdentifier(AccessibilityID.playerFavorite)
            Menu {
                SongActions(song: song, inPlayer: true)
                Divider()
                SleepTimerMenu()
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(Color.labelOnArt)
                    .frame(width: Spacing.touchTarget, height: Spacing.touchTarget)
                    .glass(.onArt, in: Circle(), isInteractive: true)
            }
            .accessibilityLabel("More")
        }
    }

    private var compactTitle: some View {
        HStack(spacing: Spacing.s12) {
            if !typeSize.stacksRows { ArtworkView(key: song?.artworkKey, title: song?.title ?? "").frame(width: 56, height: 56) }
            names
            actions
        }
    }

    private func controls(showsTitle: Bool) -> some View {
        let player = model.player
        return VStack(spacing: Spacing.s16) {
            if showsTitle { HStack(spacing: Spacing.s12) { names; actions } }
            if let message = player.message {
                Button { player.dismissMessage() } label: {
                    Label(message.text, systemImage: "exclamationmark.circle").typeStyle(.footnote).foregroundStyle(Color.labelOnArt)
                        .padding(Spacing.s12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white.opacity(0.14), in: .rect(cornerRadius: Radius.md))
                }
                .accessibilityHint("Closes this message")
            }
            if let song { LiveScrubber(song: song, caption: caption(song)) }
            PlayerControls(isPlaying: player.isPlaying, isLoading: player.isStalled, isShuffled: player.isShuffled, repeatMode: player.repeatMode,
                           canGoNext: !player.upcoming.isEmpty, size: panel == nil ? .large : .compact,
                           onPlayPause: { player.toggle() }, onBack: { player.previous() }, onNext: { player.next() },
                           onShuffle: { player.setShuffled(!player.isShuffled) }, onRepeat: { player.setRepeatMode(player.repeatMode.following) })
            HStack {
                toggle(.lyrics, "quote.bubble", "Lyrics", AccessibilityID.playerLyrics)
                Spacer()
                OutputButton().frame(width: 52, height: Spacing.touchTarget)
                Spacer()
                toggle(.upNext, "list.bullet", "Up Next", AccessibilityID.playerQueue)
            }
        }
    }

    private func caption(_ song: TrackRow) -> String? {
        switch song.badge {
        case .hiRes: String(localized: "Hi-Res")
        case .lossless: String(localized: "Lossless")
        case .compressed(.other): nil
        case .compressed(let codec): codec.rawValue.uppercased()
        }
    }

    private func toggle(_ choice: Panel, _ symbol: String, _ label: LocalizedStringResource, _ id: String) -> some View {
        let isOn = panel == choice
        return Button { panel = isOn ? nil : choice } label: {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color.labelOnArt)
                .frame(width: Spacing.touchTarget, height: Spacing.touchTarget)
                .background(.white.opacity(isOn ? 0.24 : 0), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func panelView(_ panel: Panel) -> some View {
        switch panel {
        case .lyrics: if let song { LyricsView(song: song).id(song.id) }
        case .upNext: UpNextView()
        }
    }
}

extension RepeatMode {
    /// The button goes through off, all and one.
    var following: RepeatMode {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }
}

/// Apple's own list of speakers. Apps can't read it, so only iOS can show it.
private struct OutputButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .white
        view.prioritizesVideoDevices = false
        view.accessibilityLabel = String(localized: "Change output")
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

/// Figma 32.
private struct SleepTimerMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player
        Menu("Sleep Timer", systemImage: player.sleepTimer == nil ? "moon" : "moon.fill") {
            if player.sleepTimer != nil { Button("Turn Off", systemImage: "xmark") { player.setSleepTimer(nil) } }
            ForEach([15, 30, 45, 60], id: \.self) { minutes in
                Button("\(minutes) minutes") { player.setSleepTimer(.minutes(minutes)) }
            }
            Button("End of Song") { player.setSleepTimer(.endOfSong) }
        }
    }
}
