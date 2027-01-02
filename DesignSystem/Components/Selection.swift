import SwiftUI

/// A song that is marked by a tap, while several songs are selected.
struct SelectableSongRow: View {
    let song: SongRowContent
    let isSelected: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: Spacing.s12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .typeStyle(.title2)
                    .foregroundStyle(isSelected ? Color.accentDefault : Color.labelTertiary)
                SongRow(song)
            }
            .padding(.horizontal, Spacing.s8)
            .background(isSelected ? Color.accentTint : .clear, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SpokenText.song(song))
        .accessibilityValue(SpokenText.state(song))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { toggle() }
    }
}

/// What can be done with everything that is selected. Takes the place of the tab bar.
struct SelectionBar: View {
    struct Action: Identifiable {
        let id: String
        let title: LocalizedStringResource
        let systemImage: String
        var isDestructive = false
        let run: () -> Void
    }

    let actions: [Action]
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 0) { ForEach(actions) { button($0) } }
            .padding(.horizontal, Spacing.s8)
            .glass(.bar)
            .elevation(.control)
    }

    private func button(_ action: Action) -> some View {
        Button(action: action.run) {
            VStack(spacing: Spacing.s4) {
                Image(systemName: action.systemImage).typeStyle(.title3Medium)
                // Four names side by side have no room for the largest texts. A long press shows them big, as in Apple's bars.
                if !typeSize.isAccessibilitySize { Text(action.title).typeStyle(.caption).multilineTextAlignment(.center) }
            }
            .foregroundStyle(!isEnabled ? Color.labelTertiary : action.isDestructive ? .statusError : .labelPrimary)
            .frame(maxWidth: .infinity, minHeight: 62)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(action.title))
        .accessibilityIdentifier(action.id)
        .accessibilityShowsLargeContentViewer { Label { Text(action.title) } icon: { Image(systemName: action.systemImage) } }
    }
}
