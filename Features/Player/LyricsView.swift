import iMusicCore
import SwiftUI

/// Figma 28, 75 and 76. Lyrics come from the file itself. Nothing is looked up online.
struct LyricsView: View {
    let song: TrackRow
    @State private var state = ScreenState<Lyrics>.loading
    @State private var attempt = 0
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack { // also there while nothing is shown yet, or the task below would never start
            Color.clear
            switch state {
            case .loading: ProgressView().tint(.labelOnArt).accessibilityLabel("Loading")
            case .ready(.synced(let lines)): SyncedLyrics(lines: lines, lyrics: .synced(lines))
            case .ready(.plain(let lines)):
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.s8) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { Text($0.element).typeStyle(.title3Regular).foregroundStyle(Color.labelOnArt) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Spacing.s16)
                }
            case .empty:
                ContentUnavailableView("No lyrics in this file", systemImage: "quote.bubble",
                                       description: Text("iMusic shows lyrics that are saved inside the song."))
                    .foregroundStyle(Color.labelOnArt)
            case .failed:
                ContentUnavailableView {
                    Label("The lyrics can’t be read right now", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("Try Again") { attempt += 1 }.buttonStyle(.bordered)
                }
                .foregroundStyle(Color.labelOnArt)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: attempt) {
            do {
                if let text = try await model.store.details(of: song.id)?.lyrics, let lyrics = Lyrics(text) {
                    state = .ready(lyrics)
                } else {
                    state = .empty
                }
            } catch {
                if !Task.isCancelled { state = .failed(.interrupted) }
            }
        }
    }
}

private struct SyncedLyrics: View {
    let lines: [LyricLine]
    let lyrics: Lyrics
    @State private var current: Int?
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let player = model.player
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.s16) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        Button { player.seek(to: line.time) } label: {
                            Text(line.text.isEmpty ? "♪" : line.text)
                                .typeStyle(.lyric)
                                .foregroundStyle(Color.labelOnArt.opacity(index == current ? 1 : 0.6))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .multilineTextAlignment(.leading)
                        }
                        .buttonStyle(.pressable)
                        .id(index)
                        .accessibilityHint("Plays from this line")
                        .accessibilityAddTraits(index == current ? .isSelected : [])
                    }
                }
                .padding(.vertical, Spacing.s40)
            }
            .scrollIndicators(.hidden)
            .onChange(of: current) {
                guard let current else { return }
                withAnimation(Motion.slow.animation(reduceMotion: reduceMotion)) { scroll.scrollTo(current, anchor: .center) }
            }
        }
        .task {
            // Ten times a second is as exact as an eye can follow.
            while !Task.isCancelled {
                let line = lyrics.lineIndex(at: player.elapsed)
                if line != current { current = line }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
}
