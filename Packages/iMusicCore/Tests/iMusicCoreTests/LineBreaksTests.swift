import Testing
@testable import iMusicCore

@Suite("Lines of buttons")
struct LineBreaksTests {
    private func lines(_ widths: [Double], _ limit: Double) -> [Range<Int>] { LineBreaks.lines(widths: widths, spacing: 8, limit: limit) }

    @Test("One line when everything fits, also exactly")
    func fits() {
        #expect(lines([50, 72, 88], 400) == [0..<3])
        #expect(lines([50, 72, 88], 226) == [0..<3])
        #expect(lines([50, 72, 88], 225) == [0..<2, 2..<3])
    }

    @Test("The filters of Songs on an iPhone need two lines")
    func filters() {
        #expect(lines([50, 80, 92, 96, 126], 362) == [0..<4, 4..<5])
    }

    @Test("Something wider than the screen gets its own line, and nothing is lost")
    func tooWide() {
        #expect(lines([50, 500, 50, 50], 300) == [0..<1, 1..<2, 2..<4])
        #expect(lines([500], 300) == [0..<1])
        #expect(lines([], 300).isEmpty)
        #expect(lines([10, 20], .infinity) == [0..<2])
        #expect(lines([10, 20], 0) == [0..<1, 1..<2])
    }
}
