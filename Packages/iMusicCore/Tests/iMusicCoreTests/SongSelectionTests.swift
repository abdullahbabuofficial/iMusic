import Foundation
import Testing
@testable import iMusicCore

@Suite("Selected songs")
struct SongSelectionTests {
    private let songs = (0..<5).map { _ in UUID() }

    @Test("A second tap takes the mark away")
    func toggle() {
        var selection = SongSelection()
        selection.toggle(songs[1])
        selection.toggle(songs[3])
        #expect(selection.count == 2 && selection.contains(songs[1]) && !selection.contains(songs[0]))
        selection.toggle(songs[1])
        #expect(selection.ids == [songs[3]])
    }

    @Test("Select All marks all, and then none")
    func all() {
        var selection = SongSelection()
        selection.toggle(songs[2])
        #expect(!selection.hasAll(of: songs))
        selection.toggleAll(of: songs)
        #expect(selection.hasAll(of: songs) && selection.count == 5)
        selection.toggleAll(of: songs)
        #expect(selection.isEmpty)
        #expect(!selection.hasAll(of: []), "an empty list has nothing to select")
    }

    @Test("A song hidden by a filter loses its mark, so Remove can't reach it")
    func filter() {
        var selection = SongSelection()
        selection.toggleAll(of: songs)
        selection.keep(only: [songs[4], songs[0]])
        #expect(selection.ids == [songs[0], songs[4]])
        selection.keep(only: [])
        #expect(selection.isEmpty)
    }

    @Test("Songs are used in the order of the list, not of the taps")
    func order() {
        var selection = SongSelection()
        for index in [4, 0, 2] { selection.toggle(songs[index]) }
        #expect(selection.inOrder(of: songs) == [songs[0], songs[2], songs[4]])
    }
}
