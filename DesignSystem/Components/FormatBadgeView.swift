import iMusicCore
import SwiftUI

/// Hi-Res has an outline, every other format is plain small text. One in a row, after the artist.
/// The outline is 1 point, not 0.75 as in Figma: on an iPad a part of a pixel turns into a pale line.
/// Hidden from VoiceOver: the row says the format itself.
struct FormatBadgeView: View {
    let badge: FormatBadge

    var body: some View {
        if !badge.name.isEmpty {
            Text(badge.name)
                .typeStyle(.micro)
                .foregroundStyle(badge == .hiRes ? Color.labelSecondary : Color.labelTertiary)
                .padding(.horizontal, badge == .hiRes ? 5 : 0)
                .padding(.vertical, 1)
                .overlay {
                    if badge == .hiRes { RoundedRectangle(cornerRadius: Radius.xs).strokeBorder(Color.labelSecondary, lineWidth: 1) }
                }
                .fixedSize()
                .accessibilityHidden(true)
        }
    }
}

#if DEBUG
#Preview("Light") { ComponentGallery(boards: [.rows]) }
#Preview("Dark") { ComponentGallery(boards: [.rows]).preferredColorScheme(.dark) }
#Preview("Largest text") { ComponentGallery(boards: [.rows]).dynamicTypeSize(.accessibility5) }
#endif
