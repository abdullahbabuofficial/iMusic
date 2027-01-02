import SwiftUI

/// Made-up covers for the first screen, before the person has any of their own. Drawn here, so no pictures are shipped.
struct WelcomeCovers: View {
    /// The columns start at different heights, and repeat when there are more of them.
    private static let starts = [0.45, 0.75, 0.15]

    var body: some View {
        GeometryReader { space in
            let side = min(max(112, (space.size.width - Spacing.s12) / 2.9), 176), step = side + Spacing.s12
            // An odd number, so that one column is in the middle. The outer ones go past the edges.
            let half = Int((space.size.width / 2 / step).rounded(.up)), rows = Int((space.size.height / step).rounded(.up)) + 1
            ZStack(alignment: .top) {
                ForEach(-half...half, id: \.self) { column in
                    VStack(spacing: Spacing.s12) {
                        ForEach(0..<rows, id: \.self) { row in
                            CoverDrawing(motif: motif(column: column + half, row: row))
                                .frame(width: side, height: side)
                                .clipShape(.rect(cornerRadius: Radius.lg, style: .continuous))
                        }
                    }
                    .offset(x: Double(column) * step, y: -side * Self.starts[(column + half) % Self.starts.count])
                }
            }
            .frame(width: space.size.width, height: space.size.height, alignment: .top)
        }
        .clipped()
        .mask {
            LinearGradient(stops: [.init(color: .black.opacity(0.1), location: 0), .init(color: .black, location: 0.24),
                                   .init(color: .black, location: 0.6), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
        }
        .accessibilityHidden(true)
    }

    /// Steps of 3 through 7 motifs: no cover has the same one beside, above or below it.
    private func motif(column: Int, row: Int) -> CoverDrawing.Motif {
        let all = CoverDrawing.Motif.allCases
        return all[(column * 3 + row) % all.count]
    }
}

/// The app's own sign, as on its icon.
struct AppMark: View {
    var body: some View {
        Image(systemName: "waveform")
            .font(.system(size: 30, weight: .semibold))
            .foregroundStyle(Color.labelOnAccent)
            .frame(width: 64, height: 64)
            .background(LinearGradient(colors: [.accentTop, .accentBottom], startPoint: .top, endPoint: .bottom),
                        in: .rect(cornerRadius: Radius.lg, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct CoverDrawing: View {
    enum Motif: CaseIterable { case rings, stripes, petals, sunset, rain, records, globe }

    let motif: Motif

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            func fill(_ path: Path, _ color: UInt32, _ opacity: Double = 1) { context.fill(path, with: .color(RGBA(color).color.opacity(opacity))) }
            func circle(_ x: Double, _ y: Double, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: (x - r) * w, y: (y - r) * h, width: 2 * r * w, height: 2 * r * h)) }
            func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Path { Path(CGRect(x: x * w, y: y * h, width: width * w, height: height * h)) }
            func sky(_ top: UInt32, _ bottom: UInt32) {
                context.fill(box(0, 0, 1, 1), with: .linearGradient(Gradient(colors: [RGBA(top).color, RGBA(bottom).color]),
                                                                    startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            }
            switch motif {
            case .rings:
                sky(0x0F3D46, 0x12323C)
                for (index, color) in ([0x14606A, 0x1B8189, 0x3CABA9, 0x9FD9CB, 0xF3EFD9] as [UInt32]).enumerated() {
                    fill(circle(0.5, 0.82, 0.62 - Double(index) * 0.125), color)
                }
            case .sunset:
                sky(0xFFB45C, 0xF0643C)
                fill(circle(0.5, 0.56, 0.27), 0xFFE6AE)
                fill(box(0, 0.57, 1, 0.43), 0x7A1F2E)
                for line in 0..<3 { fill(box(0, 0.68 + Double(line) * 0.1, 1, 0.02), 0xF0643C) }
            case .rain:
                sky(0x2B3473, 0x46679F)
                for (index, x) in [0.08, 0.2, 0.33, 0.45, 0.58, 0.7, 0.82, 0.93].enumerated() {
                    fill(box(x, [0.0, 0.18, 0.06, 0.28][index % 4], 0.012, 0.34), 0xD5E1FF, 0.75)
                }
                fill(Path(ellipseIn: CGRect(x: -0.2 * w, y: 0.72 * h, width: 1.4 * w, height: 0.8 * h)), 0x161D42)
                fill(box(0.38, 0.64, 0.24, 0.17), 0xF6EBD0)
            case .petals:
                sky(0xFAD3DC, 0xF6BECB)
                for petal in 0..<8 {
                    let angle = Double(petal) * .pi / 4
                    fill(circle(0.5 + cos(angle) * 0.19, 0.5 + sin(angle) * 0.19, 0.16), 0xDB3B69, 0.55)
                }
                fill(circle(0.5, 0.5, 0.1), 0xFBD34D)
            case .globe:
                sky(0x1E4FD6, 0x3C6BE4)
                for width in [0.72, 0.44, 0.16] {
                    context.stroke(Path(ellipseIn: CGRect(x: (0.5 - width / 2) * w, y: 0.14 * h, width: width * w, height: 0.72 * h)),
                                   with: .color(.white.opacity(0.9)), lineWidth: max(1, w * 0.012))
                }
                for y in [0.34, 0.5, 0.66] { fill(box(y == 0.5 ? 0.14 : 0.18, y, y == 0.5 ? 0.72 : 0.64, 0.012), 0xFFFFFF, 0.9) }
                fill(circle(0.78, 0.22, 0.05), 0xFF6B4A)
            case .records:
                sky(0xF4C431, 0xEFB92B)
                for (x, y, r, center) in [(0.38, 0.4, 0.28, UInt32(0xF4C431)), (0.72, 0.7, 0.24, UInt32(0xE4512F))] {
                    fill(circle(x, y, r), 0x191715)
                    fill(circle(x, y, r * 0.5), 0xF4C431)
                    fill(circle(x, y, r * 0.22), center == 0xF4C431 ? 0x191715 : center)
                }
            case .stripes:
                sky(0x150F33, 0x221848)
                for (index, color) in ([0x5B45D6, 0xFF5C6C, 0xFFB45C] as [UInt32]).enumerated() {
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: h * (0.72 + Double(index) * 0.1)))
                    line.addLine(to: CGPoint(x: w, y: h * (0.4 + Double(index) * 0.1)))
                    context.stroke(line, with: .color(RGBA(color).color), lineWidth: h * (index == 0 ? 0.07 : 0.025))
                }
                fill(circle(0.72, 0.22, 0.08), 0xF6EBD0)
            }
        }
    }
}

/// A large choice with a symbol, two lines of text and a check mark.
struct ChoiceCard: View {
    let title: LocalizedStringResource
    let message: LocalizedStringResource
    let systemImage: String
    var isWarning = false
    @Binding var isChosen: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button { isChosen.toggle() } label: {
            HStack(spacing: Spacing.s16) {
                if !typeSize.stacksRows {
                    Image(systemName: systemImage)
                        .typeStyle(.title3)
                        .foregroundStyle(isChosen ? Color.accentDefault : .labelPrimary)
                        .frame(width: Spacing.touchTarget, height: Spacing.touchTarget)
                        .background(isChosen ? Color.accentTint : .fillSecondary, in: .rect(cornerRadius: Radius.md, style: .continuous))
                }
                VStack(alignment: .leading, spacing: Spacing.s2) {
                    Text(title).typeStyle(.headline).foregroundStyle(Color.labelPrimary)
                    Text(message).typeStyle(.footnote).foregroundStyle(isWarning ? Color.statusWarning : .labelSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .typeStyle(.title2)
                    .foregroundStyle(isChosen ? Color.accentDefault : .labelTertiary)
            }
            .padding(Spacing.s16)
            .frame(minHeight: 96)
            .background { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Color.bgCard).elevation(.card) }
            .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(Color.accentDefault, lineWidth: 1.5).opacity(isChosen ? 1 : 0) }
            .contentShape(.rect(cornerRadius: Radius.lg))
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityHint(Text(message))
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { isChosen.toggle() }
    }
}
