import SwiftUI

/// How things move. With Reduce Motion every one becomes a short fade.
enum Motion: CaseIterable, Sendable {
    /// A finger goes down or up.
    case press
    /// A chip, a symbol or a row changes.
    case quick
    /// A bar or a message comes and goes.
    case standard
    /// The background takes the color of the next cover.
    case slow

    func animation(reduceMotion: Bool) -> Animation {
        if reduceMotion { return .easeOut(duration: 0.15) }
        return switch self {
        case .press: .easeOut(duration: 0.12)
        case .quick: .snappy(duration: 0.22)
        case .standard: .smooth(duration: 0.35)
        case .slow: .easeInOut(duration: 0.8)
        }
    }
}

private struct MotionModifier<Value: Equatable>: ViewModifier {
    let motion: Motion
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(motion.animation(reduceMotion: reduceMotion), value: value)
    }
}

extension View {
    func motion(_ motion: Motion, value: some Equatable) -> some View {
        modifier(MotionModifier(motion: motion, value: value))
    }
}

extension AnyTransition {
    /// Comes up from below. Only fades with Reduce Motion.
    static func rise(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }
}
