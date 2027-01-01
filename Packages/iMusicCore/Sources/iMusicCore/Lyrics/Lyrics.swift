import Foundation

public struct LyricLine: Equatable, Codable, Sendable {
    /// Seconds from the start of the song.
    public var time: Double
    public var text: String

    public init(time: Double, text: String) {
        self.time = time
        self.text = text
    }
}

public enum Lyrics: Equatable, Codable, Sendable {
    case synced([LyricLine])
    case plain([String])

    /// Reads lyrics from a tag or an .lrc file. `nil` when there is nothing to show.
    public init?(_ text: String) {
        var timed: [LyricLine] = []
        var plain: [String] = []
        var offset = 0.0

        let source = text.replacing("\r\n", with: "\n").replacing("\r", with: "\n")
        for raw in source.split(separator: "\n", omittingEmptySubsequences: false) {
            var rest = raw.drop(while: \.isWhitespace)
            var times: [Double] = []
            var isHeader = false
            while rest.first == "[", let end = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<end]
                if let time = Self.seconds(tag) {
                    times.append(time)
                } else if let value = Self.header(tag) {
                    isHeader = true
                    if value.name == "offset" { offset = (Double(value.text) ?? 0) / 1_000 }
                } else {
                    break // "[Chorus]" is part of the words
                }
                rest = rest[rest.index(after: end)...]
            }
            let words = Self.withoutWordTimes(rest).trimmingCharacters(in: .whitespaces)
            timed.append(contentsOf: times.map { LyricLine(time: $0, text: words) })
            if times.isEmpty, !isHeader { plain.append(words) }
        }

        if timed.contains(where: { !$0.text.isEmpty }) {
            // A positive offset means the words come earlier.
            self = .synced(timed
                .map { LyricLine(time: max(0, $0.time - offset), text: $0.text) }
                .enumerated()
                .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
                .map(\.element))
            return
        }
        let first = plain.firstIndex { !$0.isEmpty }
        let last = plain.lastIndex { !$0.isEmpty }
        guard let first, let last else { return nil }
        self = .plain(Array(plain[first...last]))
    }

    /// The line being sung, or `nil` before the first line and for plain lyrics.
    public func lineIndex(at time: Double) -> Int? {
        guard case .synced(let lines) = self else { return nil }
        var low = 0, high = lines.count
        while low < high {
            let middle = (low + high) / 2
            if lines[middle].time <= time { low = middle + 1 } else { high = middle }
        }
        return low == 0 ? nil : low - 1
    }

    /// "01:23.45", "1:23", "1:02:03.5" and "01:23:45" (hundredths, as some tools write).
    private static func seconds(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count), parts.allSatisfy({ part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isNumber || $0 == ".") }
        }) else { return nil }
        let numbers = parts.compactMap { Double($0) }
        guard numbers.count == parts.count else { return nil }
        if numbers.count == 2 { return numbers[0] * 60 + numbers[1] }
        if parts[2].count == 2, !parts[2].contains(".") {
            return numbers[0] * 60 + numbers[1] + numbers[2] / 100
        }
        return numbers[0] * 3_600 + numbers[1] * 60 + numbers[2]
    }

    private static func header(_ tag: Substring) -> (name: String, text: String)? {
        guard let colon = tag.firstIndex(of: ":") else { return nil }
        let name = tag[..<colon].lowercased()
        guard ["ar", "ti", "al", "au", "by", "re", "ve", "length", "offset", "la", "#"].contains(name) else {
            return nil
        }
        return (name, tag[tag.index(after: colon)...].trimmingCharacters(in: .whitespaces))
    }

    /// Removes per-word times such as "<00:12.30>".
    private static func withoutWordTimes(_ text: Substring) -> String {
        var result = ""
        var rest = text
        while let open = rest.firstIndex(of: "<") {
            result += rest[..<open]
            let after = rest[rest.index(after: open)...]
            if let close = after.firstIndex(of: ">"), seconds(after[..<close]) != nil {
                rest = after[after.index(after: close)...]
            } else {
                result += "<"
                rest = after
            }
        }
        return result + rest
    }
}
