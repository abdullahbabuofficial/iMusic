/// Puts things of different widths into lines, as words in a text. Used for the filter buttons.
public enum LineBreaks {
    /// The places of the items in each line. An item wider than a line gets a line of its own.
    public static func lines(widths: [Double], spacing: Double, limit: Double) -> [Range<Int>] {
        var lines: [Range<Int>] = [], start = 0, used = 0.0
        for (index, width) in widths.enumerated() {
            // Half a point of tolerance: measured widths are rounded to pixels.
            if index > start, used + spacing + width > limit + 0.5 {
                lines.append(start..<index)
                (start, used) = (index, width)
            } else {
                used += index > start ? spacing + width : width
            }
        }
        if start < widths.count { lines.append(start..<widths.count) }
        return lines
    }
}
