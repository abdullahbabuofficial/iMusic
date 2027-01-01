#if DEBUG
import iMusicCore
import SwiftUI

/// Every component with every state, to compare with the Figma page "Components". Never in the release.
struct ComponentGallery: View {
    enum Board: String, CaseIterable, Identifiable {
        case colors, type, rows, library, buttons, messages, states, settings, player
        var id: Self { self }
    }

    var boards = Board.allCases
    /// False when a test makes a picture of all of it.
    var scrolls = true

    @State private var filter = 0
    @State private var isOn = true
    @State private var isPlaying = true
    @State private var elapsed = 98.0

    var body: some View {
        if scrolls {
            ScrollView { content }.background(Color.bgPrimary)
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Spacing.s32) {
            ForEach(boards) { board in
                VStack(alignment: .leading, spacing: Spacing.s16) {
                    SectionHeader(verbatim: board.rawValue.capitalized)
                    view(board)
                }
            }
        }
        .previewBoard()
    }

    @ViewBuilder private func view(_ board: Board) -> some View {
        switch board {
        case .colors: colors
        case .type: types
        case .rows: rows
        case .library: library
        case .buttons: buttons
        case .messages: messages
        case .states: states
        case .settings: settings
        case .player: player
        }
    }

    private var colors: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], spacing: Spacing.s8) {
            ForEach(ColorToken.allCases, id: \.self) { token in
                HStack(spacing: Spacing.s8) {
                    RoundedRectangle(cornerRadius: Radius.sm).fill(token.color).frame(width: 32, height: 32)
                        .overlay { RoundedRectangle(cornerRadius: Radius.sm).strokeBorder(Color.separator) }
                    Text(verbatim: token.rawValue).typeStyle(.caption).foregroundStyle(Color.labelSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var types: some View {
        ForEach(TypeStyle.allCases, id: \.self) { style in
            Text(verbatim: style.rawValue).typeStyle(style).foregroundStyle(Color.labelPrimary)
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(SampleCovers.songs, id: \.self) { song in
                SongRow(song) {} actions: { Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {} }
                Divider().overlay(Color.separator)
            }
            ArtistCell(name: "Nora Vale", detail: "4 albums, 51 songs", artworkKey: "sun")
            LoadingRows(count: 2)
        }
    }

    private var library: some View {
        VStack(spacing: Spacing.s20) {
            FilterChips(options: [.init(id: 0, title: "All"), .init(id: 1, title: "Hi-Res"), .init(id: 2, title: "Lossless")], selection: $filter)
            SectionHeader("Recently Added") {}
            AdaptiveGrid {
                AlbumCard(title: "Tidal Memory", subtitle: "Nora Vale", artworkKey: "tidal", spokenDetail: "12 songs")
                AlbumCard(title: "stairwell_take_03", subtitle: "Unknown artist", artworkKey: nil)
                AlbumCard(title: "Rainy Commute", subtitle: "21 songs", mosaic: SampleCovers.keys)
                AlbumCard(title: "Low Sun", subtitle: "The Halden Trio", artworkKey: "sun")
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: Spacing.s16) {
            PlayShuffleButtons(onPlay: {}, onShuffle: {})
            PlayShuffleButtons(isLoading: true, onPlay: {}, onShuffle: {})
            PlayShuffleButtons(onPlay: {}, onShuffle: {}).disabled(true)
            ForEach(ActionButton.Kind.allCases, id: \.self) { kind in
                ActionButton(title: "Play", systemImage: "play.fill", kind: kind) {}
            }
            HStack(spacing: Spacing.s16) {
                ForEach(IconButton.Surface.allCases, id: \.self) { surface in
                    IconButton(systemImage: "ellipsis", label: "More", surface: surface) {}
                        .background { if surface == .onArt { GlowColors.neutral.middle.color.padding(-6) } }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var messages: some View {
        VStack(spacing: Spacing.s16) {
            ToastBar(title: "Undertow removed", message: "The file is still in FLAC Archive", systemImage: "trash", actionTitle: "Undo")
            ToastBar(title: "Paused", message: "AirPods Pro disconnected", systemImage: "headphones", actionTitle: "Resume")
            ProgressBanner(phase: .reading(done: 1_248, total: 1_912)) {}
            ProgressBanner(phase: .looking(found: 1))
            ProgressBanner(phase: .stopped(.storageFull, done: 9, total: 14), onRetry: {})
            MiniPlayerBar(title: "First Rain, Old Town", artist: "Rafi Anwar", artworkKey: "rain", isPlaying: true,
                          onOpen: {}, onPlayPause: {}, onNext: {}).glass(.bar)
            MiniPlayerBar(title: "stairwell_take_03", artist: "Unknown artist", artworkKey: nil, isPlaying: false, canGoNext: false,
                          onOpen: {}, onPlayPause: {}, onNext: {}).glass(.bar)
        }
    }

    private var states: some View {
        VStack(spacing: Spacing.s16) {
            EmptyState(title: "No music yet", message: "Add songs from Files, AirDrop or your device library.",
                       action: StateAction(title: "Add a Folder", systemImage: "folder") {},
                       second: StateAction(title: "Use iPhone Library", systemImage: "iphone") {})
            ErrorState(title: "Your songs can’t be shown", message: "Your music is safe. Try again in a moment.") {}
        }
    }

    private var settings: some View {
        VStack(spacing: 0) {
            SettingsRow(title: "Crossfade", trailing: .value("6 seconds"))
            SettingsRow(title: "Gapless playback", message: "Albums play without a pause", trailing: .toggle($isOn))
            SettingsRow(title: "Dark", trailing: .check(true))
            SettingsRow(title: "Light", trailing: .check(false))
            SettingsRow(title: "Removed Songs", systemImage: "trash", trailing: .value("3"))
            SettingsRow(title: "Clear History", isDestructive: true)
        }
    }

    private var player: some View {
        VStack(spacing: Spacing.s24) {
            ArtworkView(key: "rain", title: "Monsoon Letters", cornerRadius: 18, label: "Artwork for Monsoon Letters")
                .elevation(.artwork).frame(maxWidth: 200)
            WaveformScrubber(peaks: SampleCovers.peaks, elapsed: elapsed, duration: 259, caption: "Hi-Res · FLAC 24/96") { elapsed = $0 }
            WaveformScrubber(peaks: nil, elapsed: elapsed, duration: 259, buffered: 0.7) { elapsed = $0 }
            WaveformScrubber(peaks: nil, elapsed: 0, duration: nil) { _ in }
            PlayerControls(isPlaying: isPlaying, isShuffled: true, repeatMode: .off,
                           onPlayPause: { isPlaying.toggle() }, onBack: {}, onNext: {}, onShuffle: {}, onRepeat: {})
            PlayerControls(isPlaying: false, isLoading: true, isShuffled: false, repeatMode: .one, canGoBack: false, size: .compact,
                           onPlayPause: {}, onBack: {}, onNext: {}, onShuffle: {}, onRepeat: {})
        }
        .padding(.vertical, Spacing.s24)
        .padding(.horizontal, Spacing.s12)
        .background { ArtworkGlow(color: RGBA(0x4E6FAE)) }
        .environment(\.colorScheme, .dark)
    }
}

/// Columns as the library will have them.
private struct AdaptiveGrid<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = LibraryGrid.columns(width: 362, isLargeText: typeSize.isAccessibilitySize)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.s16), count: count), spacing: Spacing.s20) { content }
    }
}

#Preview("Gallery, light") { ComponentGallery() }
#Preview("Gallery, dark") { ComponentGallery().preferredColorScheme(.dark) }
#Preview("Gallery, AX5") { ComponentGallery().dynamicTypeSize(.accessibility5) }
#endif
