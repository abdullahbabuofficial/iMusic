import SwiftUI

/// An album or playlist in a grid. Content only: put it in a `NavigationLink` or `Button` with `.buttonStyle(.pressable)`.
///
/// At accessibility text sizes the grid has one column, and the text goes beside the cover.
struct AlbumCard: View {
    let title: String
    let subtitle: String
    /// Not shown. VoiceOver says it, for example "12 songs".
    var spokenDetail: String?
    let artworkKeys: [String]
    @Environment(\.dynamicTypeSize) private var typeSize

    init(title: String, subtitle: String, artworkKey: String?, spokenDetail: String? = nil) {
        self.init(title: title, subtitle: subtitle, mosaic: artworkKey.map { [$0] } ?? [], spokenDetail: spokenDetail)
    }

    /// A playlist, with covers from inside it.
    init(title: String, subtitle: String, mosaic artworkKeys: [String], spokenDetail: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.artworkKeys = artworkKeys
        self.spokenDetail = spokenDetail
    }

    var body: some View {
        let isWide = typeSize.isAccessibilitySize
        let layout = isWide ? AnyLayout(HStackLayout(spacing: Spacing.s16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        layout {
            PlaylistCover(artworkKeys: artworkKeys, title: title)
                .elevation(.card)
                .frame(maxWidth: isWide ? 96 : .infinity)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).typeStyle(.subheadStrong).foregroundStyle(Color.labelPrimary).lineLimit(isWide ? 3 : 1)
                if !subtitle.isEmpty {
                    Text(subtitle).typeStyle(.footnote).foregroundStyle(Color.labelSecondary).lineLimit(isWide ? 2 : 1)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SpokenText.label(title, subtitle))
        .accessibilityValue(spokenDetail ?? "")
    }
}

/// Content only, like `AlbumCard`. In a `List`, `NavigationLink` adds the chevron.
struct ArtistCell: View {
    let name: String
    /// "4 albums, 51 songs".
    let detail: String
    let artworkKey: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Spacing.s12) {
            if !typeSize.stacksRows {
                ArtworkView(key: artworkKey, title: name, cornerRadius: 22).frame(width: 44, height: 44)
            }
            VStack(alignment: .leading, spacing: Spacing.s2) {
                Text(name).typeStyle(.bodyMedium).foregroundStyle(Color.labelPrimary)
                if !detail.isEmpty { Text(detail).typeStyle(.footnote).foregroundStyle(Color.labelSecondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, Spacing.s8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .frame(minHeight: 60)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// A heading. With an action it opens the full list and shows a chevron.
struct SectionHeader: View {
    private let title: Text
    private let open: (() -> Void)?

    init(_ title: LocalizedStringResource, open: (() -> Void)? = nil) {
        self.title = Text(title)
        self.open = open
    }

    /// For names from the library, such as a genre.
    init(verbatim title: String, open: (() -> Void)? = nil) {
        self.title = Text(verbatim: title)
        self.open = open
    }

    var body: some View {
        if let open {
            Button(action: open) { label.frame(minHeight: Spacing.touchTarget) }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(.isHeader)
        } else {
            label.accessibilityAddTraits(.isHeader)
        }
    }

    private var label: some View {
        HStack(spacing: Spacing.s4) {
            title.typeStyle(.title2).foregroundStyle(Color.labelPrimary).multilineTextAlignment(.leading)
            if open != nil {
                Image(systemName: "chevron.right").typeStyle(.subheadStrong).foregroundStyle(Color.labelTertiary).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One choice out of a few, in as many lines as it needs.
struct FilterChips<ID: Hashable>: View {
    struct Option: Identifiable {
        let id: ID
        let title: LocalizedStringResource
    }

    let options: [Option]
    @Binding var selection: ID
    @Environment(\.accessibilityDifferentiateWithoutColor) private var needsMark
    @ScaledMetric(relativeTo: .subheadline) private var wide: CGFloat = 16
    @ScaledMetric(relativeTo: .subheadline) private var high: CGFloat = 15
    private let test = ProcessInfo.processInfo.environment["CHIP"] ?? ""

    var body: some View {
        // Lines and not a row that scrolls: a filter at the side would be cut by the edge, and with large text most would be hidden.
        LineLayout { ForEach(options) { chip($0) } }
        .motion(.quick, value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func chip(_ option: Option) -> some View {
        let isSelected = option.id == selection
        return Button { selection = option.id } label: {
            HStack(spacing: Spacing.s4) {
                if isSelected && needsMark { Image(systemName: "checkmark") }
                Text(option.title)
            }
            .typeStyle(.subheadMedium)
            .foregroundStyle(isSelected ? Color.bgPrimary : Color.labelPrimary)
            // 16 and not 14 as in Figma: so even "All" in the smallest text is wide enough for a finger,
            // without a minimum width that would stop it from following the text size.
            .padding(.horizontal, test == "scaled" ? wide : Spacing.s16)
            // The same for the height: room for a finger around the text, and the capsule is drawn inside it.
            // So the button grows with every text size, not only when the text is taller than a minimum.
            .padding(.vertical, test == "scaled" ? high : 15)
            .background { Capsule().fill(isSelected ? Color.labelPrimary : Color.fillSecondary).padding(.vertical, 8) }
            .contentShape(.rect)
        }
        .modifier(TestStyle(plain: test == "plain"))
        .accessibilityAddTraits(isSelected && test != "notrait" ? .isSelected : [])
    }
}

private struct TestStyle: ViewModifier {
    let plain: Bool
    func body(content: Content) -> some View { if plain { content.buttonStyle(.plain) } else { content.buttonStyle(.pressable) } }
}

#if DEBUG
#Preview("Light") { ComponentGallery(boards: [.library, .rows]) }
#Preview("Dark") { ComponentGallery(boards: [.library, .rows]).preferredColorScheme(.dark) }
#Preview("Largest text") { ComponentGallery(boards: [.library, .rows]).dynamicTypeSize(.accessibility5) }
#endif
