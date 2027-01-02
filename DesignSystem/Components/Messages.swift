import iMusicCore
import SwiftUI

/// A short message over the list, with one action such as Undo. Says itself to VoiceOver when it appears.
///
/// The caller removes it: after 6 seconds, or only when it is closed if `staysOpen` is true.
struct ToastBar: View {
    let title: LocalizedStringResource
    var message: LocalizedStringResource?
    let systemImage: String
    var actionTitle: LocalizedStringResource?
    var action: () -> Void = {}
    /// Adds a Close button while VoiceOver or Switch Control is on.
    var onClose: (() -> Void)?
    /// For end-to-end tests.
    var actionIdentifier = AccessibilityID.undoButton

    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Environment(\.accessibilitySwitchControlEnabled) private var isSwitchControlOn
    @Environment(\.dynamicTypeSize) private var typeSize

    /// People who use these need more than 6 seconds.
    static func staysOpen(voiceOver: Bool, switchControl: Bool) -> Bool { voiceOver || switchControl }

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s4)) : AnyLayout(HStackLayout(spacing: Spacing.s12))
        layout {
            HStack(spacing: Spacing.s12) {
                if !isLarge { Image(systemName: systemImage).typeStyle(.title3).foregroundStyle(Color.labelPrimary).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).typeStyle(.subheadStrong).foregroundStyle(Color.labelPrimary)
                    if let message { Text(message).typeStyle(.footnote).foregroundStyle(Color.labelSecondary) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: Spacing.s8) {
                if let actionTitle {
                    Button(action: action) {
                        Text(actionTitle)
                            .typeStyle(.subheadStrong)
                            .foregroundStyle(Color.accentDefault)
                            .frame(minWidth: Spacing.touchTarget, minHeight: Spacing.touchTarget)
                    }
                    .accessibilityIdentifier(actionIdentifier)
                }
                if let onClose, Self.staysOpen(voiceOver: isVoiceOverOn, switchControl: isSwitchControlOn) {
                    Button(action: onClose) {
                        Image(systemName: "xmark").foregroundStyle(Color.labelPrimary)
                            .frame(width: Spacing.touchTarget, height: Spacing.touchTarget)
                    }
                    .accessibilityLabel("Close")
                }
            }
            .buttonStyle(.pressable)
        }
        .padding(.horizontal, Spacing.s16)
        .padding(.vertical, isLarge ? Spacing.s12 : 6)
        .glass(.bar, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
        .onAppear { announce() }
    }

    private func announce() {
        let parts = [String(localized: title), message.map { String(localized: $0) }, actionTitle.map { String(localized: $0) }]
        AccessibilityNotification.Announcement(parts.compactMap { $0 }.joined(separator: ". ")).post()
    }
}

/// A button under an empty or failed screen.
struct StateAction {
    let title: LocalizedStringResource
    var systemImage: String?
    var isLoading = false
    /// For end-to-end tests.
    var identifier = ""
    let run: () -> Void
}

/// Nothing here yet, and what to do about it.
struct EmptyState: View {
    let title: LocalizedStringResource
    let message: LocalizedStringResource
    var systemImage = "music.note"
    var action: StateAction?
    var second: StateAction?

    var body: some View {
        StateScreen(title: title, message: message, systemImage: systemImage, isError: false, action: action, second: second)
    }
}

/// Something went wrong: what happened, what was kept, and a way to try again.
struct ErrorState: View {
    let title: LocalizedStringResource
    let message: LocalizedStringResource
    var systemImage = "exclamationmark.triangle"
    /// Shows a ring on Try Again.
    var isRetrying = false
    var retry: (() -> Void)?
    var second: StateAction?

    var body: some View {
        StateScreen(title: title, message: message, systemImage: systemImage, isError: true,
                    action: retry.map { StateAction(title: "Try Again", systemImage: "arrow.clockwise", isLoading: isRetrying, run: $0) },
                    second: second)
    }
}

private struct StateScreen: View {
    let title: LocalizedStringResource
    let message: LocalizedStringResource
    let systemImage: String
    let isError: Bool
    let action: StateAction?
    let second: StateAction?

    var body: some View {
        // Large text on a small phone is taller than the screen.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
    }

    private var content: some View {
        VStack(spacing: Spacing.s24) {
            VStack(spacing: Spacing.s8) {
                covers.padding(.bottom, Spacing.s16)
                Text(title).typeStyle(.title2).foregroundStyle(Color.labelPrimary).accessibilityAddTraits(.isHeader)
                Text(message).typeStyle(.body).foregroundStyle(Color.labelSecondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            if action != nil || second != nil {
                VStack(spacing: Spacing.s8) {
                    if let action { button(action, .primary) }
                    if let second { button(second, .neutral) }
                }
            }
        }
        .frame(maxWidth: 360)
        .padding(Spacing.s20)
        .frame(maxWidth: .infinity)
    }

    private func button(_ action: StateAction, _ kind: ActionButton.Kind) -> some View {
        ActionButton(title: action.title, systemImage: action.systemImage, kind: kind, isLoading: action.isLoading, fillsWidth: true, action: action.run)
            .accessibilityIdentifier(action.identifier)
    }

    private var covers: some View {
        let tint = isError ? Color.statusErrorTint : Color.accentTint
        let front = isError ? [RGBA(0xE0404F).color, RGBA(0xBE1E35).color] : [Color.accentTop, .accentBottom]
        return ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tint).frame(width: 64, height: 64)
                .rotationEffect(.degrees(-8)).offset(x: -29, y: 6).opacity(0.55)
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tint).frame(width: 64, height: 64)
                .rotationEffect(.degrees(8)).offset(x: 29, y: -2)
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: front, startPoint: .top, endPoint: .bottom))
                .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 0.5) }
                .frame(width: 84, height: 84)
                .elevation(.card)
                .overlay { Image(systemName: systemImage).font(.system(size: 34, weight: .medium)).foregroundStyle(Color.labelOnAccent) }
        }
        .frame(height: 104)
        .accessibilityHidden(true)
    }
}

/// Gray shapes in the place of rows or cards that are still loading.
struct LoadingRows: View {
    enum Shape: Sendable { case rows, cards(columns: Int) }

    var count = 8
    var shape = Shape.rows
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if reduceMotion {
                shapes
            } else {
                shapes.phaseAnimator([1.0, 0.5]) { view, opacity in view.opacity(opacity) } animation: { _ in .easeInOut(duration: 0.9) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
        .accessibilityAddTraits(.updatesFrequently)
    }

    @ViewBuilder private var shapes: some View {
        switch shape {
        case .rows:
            VStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    HStack(spacing: Spacing.s12) {
                        block(7).frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: Spacing.s8) {
                            block(4).frame(width: index.isMultiple(of: 2) ? 190 : 150, height: 14)
                            block(4).frame(width: index.isMultiple(of: 2) ? 110 : 130, height: 12)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(height: 60)
                }
            }
        case .cards(let columns):
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.s16), count: max(1, columns)), spacing: Spacing.s20) {
                ForEach(0..<count, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: Spacing.s8) {
                        block(Radius.md).aspectRatio(1, contentMode: .fit)
                        block(4).frame(width: 110, height: 14)
                    }
                }
            }
        }
    }

    private func block(_ radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.fillSecondary)
    }
}

/// How far a scan is, on a card.
struct ProgressBanner: View {
    let phase: ScanPhase
    /// Opens the details.
    var onOpen: (() -> Void)?
    /// Shown after a scan that stopped.
    var onRetry: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 14))
        layout {
            if let onOpen {
                Button(action: onOpen) { info }.buttonStyle(.pressable)
            } else {
                info
            }
            if case .stopped = phase, let onRetry {
                Button(action: onRetry) {
                    Text("Try Again")
                        .typeStyle(.subheadStrong)
                        .foregroundStyle(Color.accentDefault)
                        .frame(minWidth: Spacing.touchTarget, minHeight: Spacing.touchTarget)
                }
                .buttonStyle(.pressable)
            }
        }
        .padding(14)
        .background { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.bgCard).elevation(.card) }
    }

    private var info: some View {
        HStack(spacing: 14) {
            if !typeSize.stacksRows { mark.frame(width: 36, height: 36) }
            VStack(alignment: .leading, spacing: 1) {
                Text(phase.title).typeStyle(.headline).foregroundStyle(Color.labelPrimary)
                Text(phase.detail).typeStyle(.footnote).monospacedDigit().foregroundStyle(Color.labelSecondary)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if onOpen != nil {
                Image(systemName: "chevron.right").typeStyle(.footnoteStrong).foregroundStyle(Color.labelTertiary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(phase.title))
        .accessibilityValue(Text(phase.detail))
        .accessibilityAddTraits(onOpen == nil ? [] : .isButton)
        .accessibilityAddTraits(phase.isFinal ? [] : .updatesFrequently)
        .accessibilityAction { onOpen?() }
    }

    @ViewBuilder private var mark: some View {
        switch phase {
        case .looking:
            ProgressView()
        case .reading(let done, let total):
            ZStack {
                Circle().stroke(Color.fillTertiary, lineWidth: 4)
                Circle()
                    .trim(from: 0, to: total > 0 ? min(1, Double(done) / Double(total)) : 0)
                    .stroke(Color.accentDefault, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .motion(.quick, value: done)
            }
            .padding(2)
        case .finished:
            Image(systemName: "checkmark.circle").font(.title2).foregroundStyle(Color.statusSuccess)
        case .stopped:
            Image(systemName: "exclamationmark.circle").font(.title2).foregroundStyle(Color.statusError)
        }
    }
}

extension ScanPhase {
    var title: LocalizedStringResource {
        switch self {
        case .looking: "Looking for songs"
        case .reading: "Reading your library"
        case .finished: "Up to date"
        case .stopped: "The scan stopped"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .looking(let found): "^[\(found) song](inflect: true) found"
        case .reading(let done, let total): "\(done) of ^[\(total) song](inflect: true)"
        case .finished(let summary):
            summary.added > 0 ? "^[\(summary.added) new song](inflect: true)" : "No new songs"
        case .stopped(let problem, let done, let total):
            switch problem {
            case .accessDenied: "iMusic has no access. \(done) of \(total) songs are in your library."
            case .folderNotConnected: "The folder isn’t connected. \(done) of \(total) songs are in your library."
            case .storageFull: "This iPhone is almost full. \(done) of \(total) songs are in your library."
            case .interrupted, .alreadyLinked: "\(done) of \(total) songs are in your library."
            }
        }
    }
}

/// A line in Settings. Put it in a grouped `List`.
struct SettingsRow: View {
    enum Trailing {
        case none
        /// Opens another screen. Shows the current choice.
        case value(LocalizedStringResource)
        case toggle(Binding<Bool>)
        /// One choice in a list of choices.
        case check(Bool)
    }

    let title: LocalizedStringResource
    var message: LocalizedStringResource?
    var systemImage: String?
    var isDestructive = false
    var trailing = Trailing.none
    /// Not used by a toggle.
    var action: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View { row.settingsListRow() }

    @ViewBuilder private var row: some View {
        switch trailing {
        case .toggle(let isOn):
            Toggle(isOn: isOn) { name }
                .tint(.accentFill)
                .frame(minHeight: 52)
        case .none:
            button { name }
        case .check(let isChosen):
            button {
                HStack(spacing: Spacing.s8) {
                    name
                    Image(systemName: "checkmark")
                        .typeStyle(.bodyStrong)
                        .foregroundStyle(Color.accentDefault)
                        .opacity(isChosen ? 1 : 0)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityAddTraits(isChosen ? .isSelected : [])
        case .value(let value):
            button {
                HStack(spacing: Spacing.s8) {
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: Spacing.s8))
                    layout {
                        name
                        Text(value).typeStyle(.body).foregroundStyle(Color.labelSecondary)
                    }
                    Image(systemName: "chevron.right").typeStyle(.footnoteStrong).foregroundStyle(Color.labelTertiary).accessibilityHidden(true)
                }
            }
        }
    }

    private func button<Content: View>(@ViewBuilder label: () -> Content) -> some View {
        Button(role: isDestructive ? .destructive : nil, action: action) {
            label().frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        }
        .buttonStyle(.pressable)
    }

    private var name: some View {
        HStack(spacing: Spacing.s12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(isDestructive ? Color.statusError : Color.labelPrimary)
                    .frame(minWidth: 28)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Spacing.s2) {
                Text(title).typeStyle(.body).foregroundStyle(isDestructive ? Color.statusError : Color.labelPrimary)
                if let message { Text(message).typeStyle(.footnote).foregroundStyle(Color.labelSecondary) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#if DEBUG
#Preview("Light") { ComponentGallery(boards: [.messages, .states, .settings]) }
#Preview("Dark") { ComponentGallery(boards: [.messages, .states, .settings]).preferredColorScheme(.dark) }
#Preview("Largest text") { ComponentGallery(boards: [.messages, .states, .settings]).dynamicTypeSize(.accessibility5) }
#endif
