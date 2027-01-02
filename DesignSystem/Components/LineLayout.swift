import iMusicCore
import SwiftUI

/// A row that goes on in a second line when the space or the text size asks for it. Nothing is hidden at the side.
struct LineLayout: Layout {
    var spacing: CGFloat = Spacing.s8
    var lineSpacing: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let limit = proposal.width ?? .infinity
        let sizes = sizes(of: subviews, limit: limit)
        let lines = lines(of: sizes, limit: limit)
        var width: CGFloat = 0, height: CGFloat = 0
        for line in lines {
            var length = spacing * CGFloat(line.count - 1)
            for index in line { length += sizes[index].width }
            width = max(width, length)
            height += self.height(of: sizes[line])
        }
        height += lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: limit.isFinite ? max(width, limit) : width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = sizes(of: subviews, limit: bounds.width)
        var y = bounds.minY
        for line in lines(of: sizes, limit: bounds.width) {
            let height = height(of: sizes[line])
            var x = bounds.minX
            for index in line {
                subviews[index].place(at: CGPoint(x: x, y: y + height / 2), anchor: .leading, proposal: ProposedViewSize(sizes[index]))
                x += sizes[index].width + spacing
            }
            y += height + lineSpacing
        }
    }

    /// A title wider than the whole line gets the line and breaks its text.
    private func sizes(of subviews: Subviews, limit: CGFloat) -> [CGSize] {
        subviews.map {
            let size = $0.sizeThatFits(.unspecified)
            return size.width > limit ? $0.sizeThatFits(ProposedViewSize(width: limit, height: nil)) : size
        }
    }

    private func lines(of sizes: [CGSize], limit: CGFloat) -> [Range<Int>] {
        LineBreaks.lines(widths: sizes.map { Double($0.width) }, spacing: Double(spacing), limit: Double(limit))
    }

    private func height(of line: ArraySlice<CGSize>) -> CGFloat { line.map(\.height).max() ?? 0 }
}
