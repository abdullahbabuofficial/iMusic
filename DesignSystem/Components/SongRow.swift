import iMusicCore
import SwiftUI

/// One song. A tap plays it. The ellipsis, a long press and VoiceOver offer the same actions.
///
///     SongRow(SongRowContent(track)) { play(track) } actions: { SongActions(track) }
struct SongRow<Actions: View>: View {
    private let song: SongRowContent
    private let play: (() -> Void)?
    private let actions: Actions
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ song: SongRowContent, play: (() -> Void)? = nil, @ViewBuilder actions: () -> Actions) {
        self.song = song
        self.play = play
        self.actions = actions()
    }

    private var hasActions: Bool { Actions.self != EmptyView.self }

    var body: some View {
        Group {
            if hasActions {
                row.contextMenu { actions }.accessibilityActions { actions }
            } else {
                row
            }
        }
    }

    @ViewBuilder private var row: some View {
        let content = HStack(spacing: Spacing.s12) {
            if let play {
                Button(action: play) { info(stacked: typeSize.stacksRows) }.buttonStyle(.pressable)
            } else {
                info(stacked: typeSize.stacksRows)
            }
            if hasActions { MoreMenu(actions: actions) }
        }
        .frame(minHeight: 60)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SpokenText.song(song))
        .accessibilityValue(SpokenText.state(song))

        if let play {
            content.accessibilityAddTraits([.isButton, .startsMediaSession]).accessibilityAction { play() }
        } else {
            content
        }
    }

    private func info(stacked: Bool) -> some View {
        HStack(spacing: Spacing.s12) {
            if !stacked { SongArtwork(song: song) }
            VStack(alignment: .leading, spacing: Spacing.s2) {
                HStack(spacing: Spacing.s8) {
                    if stacked && song.playback != .none { PlayingSymbol(isPlaying: song.playback == .playing) }
                    Text(song.title)
                        .typeStyle(song.playback == .none ? .bodyMedium : .bodyStrong)
                        .foregroundStyle(titleColor)
                        .lineLimit(stacked ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                details(stacked: stacked)
            }
            .padding(.vertical, Spacing.s8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
    }

    private var titleColor: Color {
        if song.problem != nil { return .labelSecondary }
        return song.playback == .none ? .labelPrimary : .accentDefault
    }

    @ViewBuilder private func details(stacked: Bool) -> some View {
        if let problem = song.problem {
            Label { Text(problem).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.circle") }
                .labelStyle(TightLabelStyle())
                .typeStyle(.footnote)
                .foregroundStyle(Color.statusWarning)
        } else if stacked {
            VStack(alignment: .leading, spacing: 0) {
                if !song.artist.isEmpty { Text(song.artist) }
                if let format = song.badge?.name, !format.isEmpty { Text(format) }
                if song.isFavorite { Image(systemName: "heart.fill") }
            }
            .typeStyle(.footnote)
            .foregroundStyle(Color.labelSecondary)
        } else {
            HStack(spacing: 6) {
                if !song.artist.isEmpty {
                    Text(song.artist).typeStyle(.footnote).foregroundStyle(Color.labelSecondary).lineLimit(1)
                }
                if let badge = song.badge { FormatBadgeView(badge: badge) }
                if song.isFavorite {
                    Image(systemName: "heart.fill").typeStyle(.micro).foregroundStyle(Color.labelTertiary)
                }
            }
        }
    }
}

extension SongRow where Actions == EmptyView {
    init(_ song: SongRowContent, play: (() -> Void)? = nil) {
        self.init(song, play: play) { EmptyView() }
    }
}

struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s4) {
            configuration.icon
            configuration.title
        }
    }
}

private struct SongArtwork: View {
    let song: SongRowContent

    var body: some View {
        ArtworkView(key: song.artworkKey, title: song.title, cornerRadius: 7)
            .opacity(song.problem == nil ? 1 : 0.4)
            .overlay {
                if song.playback != .none {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(PlayingSymbol.veil.color)
                    PlayingSymbol(isPlaying: song.playback == .playing).foregroundStyle(Color.labelOnArt)
                }
            }
            .frame(width: 44, height: 44)
    }
}

/// Bars that move while the song plays. Still when it is paused, and with Reduce Motion.
struct PlayingSymbol: View {
    let isPlaying: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Darker than `scrim`, so the white bars stay clear on a white cover.
    static let veil = RGBA(0x07060A, 0.6)

    var body: some View {
        Image(systemName: "waveform")
            .font(.body.weight(.semibold))
            .symbolEffect(.variableColor.iterative, options: .repeat(.continuous), isActive: isPlaying && !reduceMotion)
            .accessibilityHidden(true)
    }
}

/// The ellipsis at the end of a row.
struct MoreMenu<Actions: View>: View {
    let actions: Actions
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Menu { actions } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: typeSize.stacksRows ? 28 : 17, weight: .semibold))
                .foregroundStyle(typeSize.stacksRows ? Color.labelPrimary : Color.labelTertiary)
                .frame(width: typeSize.stacksRows ? 64 : 44, height: typeSize.stacksRows ? 64 : 44)
                .background { if typeSize.stacksRows { Circle().fill(Color.fillSecondary) } }
                .contentShape(.rect)
        }
        .accessibilityLabel("More")
    }
}

#if DEBUG
#Preview("Light") { ComponentGallery(boards: [.rows]) }
#Preview("Dark") { ComponentGallery(boards: [.rows]).preferredColorScheme(.dark) }
#Preview("Largest text") { ComponentGallery(boards: [.rows]).dynamicTypeSize(.accessibility5) }
#endif
