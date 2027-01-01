import iMusicCore
import SwiftUI

/// Figma 29 and 74. Hold and drag to move a song, swipe to take it out, tap to play it.
struct UpNextView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player, songs = player.upcoming
        VStack(alignment: .leading, spacing: Spacing.s8) {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Up Next").typeStyle(.title3).foregroundStyle(Color.labelOnArt).accessibilityAddTraits(.isHeader)
                    Text(CountText.songs(player.upcomingCount)).typeStyle(.footnote).foregroundStyle(Color.labelOnArt.opacity(0.8))
                }
                Spacer()
                if !player.upcoming.isEmpty {
                    Button("Clear") { player.clear() }.typeStyle(.subhead).foregroundStyle(Color.labelOnArt).frame(minHeight: Spacing.touchTarget)
                }
            }
            if player.upcoming.isEmpty {
                ContentUnavailableView("Nothing up next", systemImage: "list.bullet", description: Text("Add songs with “Play Next” or “Add to Up Next”."))
                    .foregroundStyle(Color.labelOnArt)
            } else {
                List {
                    ForEach(songs) { item in
                        if let song = item.song {
                            SongRow(SongRowContent(song)) { player.jump(to: item.id) }
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                                .listRowSeparatorTint(.white.opacity(0.16))
                                .accessibilityAction(named: "Move up") { move(item.id, by: -1) }
                                .accessibilityAction(named: "Move down") { move(item.id, by: 1) }
                                .accessibilityAction(named: "Remove from Up Next") { player.remove([item.id]) }
                                .accessibilityIdentifier("queue.row.\(song.fileName)")
                        }
                    }
                    // A song can end during the drag, so the songs are named, not their places.
                    .onMove { places, target in player.move(places.map { songs[$0].id }, before: target < songs.count ? songs[target].id : nil) }
                    .onDelete { places in player.remove(Set(places.map { songs[$0].id })) }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    /// Dragging is not possible with VoiceOver, so each row can also be moved one place.
    private func move(_ id: QueueItem.ID, by step: Int) {
        let player = model.player
        guard let index = player.upcoming.firstIndex(where: { $0.id == id }), player.upcoming.indices.contains(index + step) else { return }
        player.move(fromOffsets: [index], toOffset: step < 0 ? index - 1 : index + 2)
    }
}
