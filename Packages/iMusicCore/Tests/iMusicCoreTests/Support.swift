import Foundation

/// A repeatable random source (SplitMix64), so a failing shuffle can be replayed.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

func ids(_ count: Int) -> [UUID] { (0..<count).map { _ in UUID() } }

extension Date {
    static let base = Date(timeIntervalSince1970: 1_798_800_000)
}
