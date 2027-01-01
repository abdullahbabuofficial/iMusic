import SwiftUI

/// The Figma text styles, set in SF Pro. Every one grows with the text size the person chose.
///
/// Inter in Figma is a stand-in, so its letter spacing is not copied: SF Pro has its own.
enum TypeStyle: String, CaseIterable, Sendable {
    case display, displayTitle, largeTitle, title1, lyric, stat, heroTitle
    case title2, title3, title3Medium, title3Regular
    case headline, body, bodyMedium, bodyStrong, callout
    case subhead, subheadMedium, subheadStrong
    case footnote, footnoteStrong, caption, captionStrong, time, micro

    /// Points at the standard text size.
    var size: CGFloat {
        switch self {
        case .display: 64
        case .displayTitle: 44
        case .largeTitle: 34
        case .title1, .lyric, .stat: 28
        case .heroTitle: 24
        case .title2: 22
        case .title3, .title3Medium, .title3Regular: 20
        case .headline, .body, .bodyMedium, .bodyStrong: 17
        case .callout: 16
        case .subhead, .subheadMedium, .subheadStrong: 15
        case .footnote, .footnoteStrong: 13
        case .caption, .captionStrong, .time: 12
        case .micro: 11
        }
    }

    var weight: Font.Weight {
        switch self {
        case .display, .displayTitle, .largeTitle, .title1, .lyric, .heroTitle: .bold
        case .title2, .title3, .headline, .bodyStrong, .subheadStrong, .footnoteStrong, .captionStrong: .semibold
        case .stat, .title3Medium, .bodyMedium, .subheadMedium, .time, .micro: .medium
        case .title3Regular, .body, .callout, .subhead, .footnote, .caption: .regular
        }
    }

    /// The system style it grows with.
    var textStyle: Font.TextStyle {
        switch self {
        case .display, .displayTitle, .largeTitle: .largeTitle
        case .title1, .lyric, .stat: .title
        case .heroTitle, .title2: .title2
        case .title3, .title3Medium, .title3Regular: .title3
        case .headline: .headline
        case .body, .bodyMedium, .bodyStrong: .body
        case .callout: .callout
        case .subhead, .subheadMedium, .subheadStrong: .subheadline
        case .footnote, .footnoteStrong: .footnote
        case .caption, .captionStrong, .time: .caption
        case .micro: .caption2
        }
    }

    /// True when Apple has a text style of this size.
    var isSystemSize: Bool {
        switch self {
        case .display, .displayTitle, .heroTitle: false
        default: true
        }
    }
}

private struct TypeStyleModifier: ViewModifier {
    let style: TypeStyle
    @ScaledMetric private var size: CGFloat

    init(style: TypeStyle) {
        self.style = style
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.textStyle)
    }

    func body(content: Content) -> some View {
        let font: Font = style.isSystemSize
            ? .system(style.textStyle, design: .default, weight: style.weight)
            : .system(size: size, weight: style.weight)
        content.font(style == .time || style == .stat ? font.monospacedDigit() : font)
    }
}

extension View {
    func typeStyle(_ style: TypeStyle) -> some View { modifier(TypeStyleModifier(style: style)) }
}
