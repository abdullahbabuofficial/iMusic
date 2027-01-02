import SwiftUI
import iMusicCore

/// Shows and changes the place in a song.
///
/// Without peaks it is a plain line that works the same way: seeking never waits for the scan.
/// Set the new time in `onSeek` at once, or the bar jumps back for a moment.
struct WaveformScrubber: View {
    /// From the library scan, any number, 0 to 1. Nil or empty while they are not known.
    let peaks: [Float]?
    let elapsed: Double
    /// Nil while the song is opening.
    let duration: Double?
    /// 0 to 1: how much can play without waiting. Shown on the plain line only.
    var buffered: Double?
    /// Between the two times, such as "Hi-Res · FLAC 24/96".
    var caption: String?
    var color = Color.labelOnArt
    let onSeek: (_ seconds: Double) -> Void

    @State private var scrub: Scrub?
    @State private var width: CGFloat = 0
    @GestureState private var isTouched = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .footnote) private var waveHeight: CGFloat = 48

    private var length: Double { duration.map { $0.isFinite ? max($0, 0) : 0 } ?? 0 }
    private var shown: Double { Scrub.clamp(scrub?.seconds ?? elapsed, length) }
    private var progress: Double { length > 0 ? shown / length : 0 }
    private var restOpacity: Double { contrast == .increased ? 0.6 : 0.4 }

    var body: some View {
        VStack(spacing: Spacing.s8) {
            line
                .frame(height: min(waveHeight, 72))
                .frame(minHeight: Spacing.touchTarget)
                .contentShape(.rect)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .highPriorityGesture(drag, isEnabled: isEnabled && length > 0)
            times.accessibilityHidden(true)             // the scrubber says them
        }
        // Time runs from left to right in every language.
        .environment(\.layoutDirection, .leftToRight)
        .opacity(isEnabled ? 1 : 0.38)
        .sensoryFeedback(.selection, trigger: scrub == nil)
        .onChange(of: isTouched) { _, isTouched in
            // Also runs when the system takes the touch away, and then nothing is changed.
            if !isTouched { scrub = nil }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue(spokenValue)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityAdjustableAction { direction in
            guard isEnabled, length > 0 else { return }
            switch direction {
            case .increment: onSeek(Scrub.stepped(elapsed, forward: true, duration: length))
            case .decrement: onSeek(Scrub.stepped(elapsed, forward: false, duration: length))
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Back to start") { if isEnabled, length > 0 { onSeek(0) } }
    }

    private var spokenValue: String {
        guard length > 0 else { return String(localized: "Loading") }
        return String(localized: "\(SongTime.spoken(elapsed)) of \(SongTime.spoken(length))")
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3)
            .updating($isTouched) { _, state, _ in state = true }
            .onChanged { touch in
                var next = scrub ?? Scrub(from: elapsed)
                next.move(x: touch.translation.width, y: touch.translation.height, width: width, duration: length)
                scrub = next
            }
            .onEnded { _ in
                if let scrub { onSeek(scrub.seconds) }
                scrub = nil
            }
    }

    @ViewBuilder private var line: some View {
        if let peaks, !peaks.isEmpty, length > 0 {
            let bars = Waveform.bars(peaks, count: Waveform.barCount(width: width))
            Canvas { context, size in
                var path = Path()
                let full = Double(size.height)
                for (index, height) in bars.enumerated() {
                    let tall = max(Waveform.barWidth, height * full)
                    path.addRoundedRect(in: CGRect(x: Double(index) * Waveform.step, y: (full - tall) / 2,
                                                   width: Waveform.barWidth, height: tall),
                                        cornerSize: CGSize(width: 1.5, height: 1.5))
                }
                context.fill(path, with: .color(color.opacity(restOpacity)))
                context.clip(to: Path(CGRect(x: 0, y: 0, width: size.width * progress, height: size.height)))
                context.fill(path, with: .color(color))
            }
        } else {
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.25))
                    Capsule().fill(color.opacity(restOpacity)).frame(width: space.size.width * min(max(buffered ?? 0, 0), 1))
                    Capsule().fill(color).frame(width: space.size.width * progress)
                }
                .frame(height: scrub == nil ? 6 : 10)
                .frame(maxHeight: .infinity)
            }
            .motion(.quick, value: scrub == nil)
        }
    }

    private var times: some View {
        VStack(spacing: Spacing.s4) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s8) {
                Text(SongTime.shown(duration == nil ? nil : shown)).fixedSize()
                Spacer(minLength: 0)
                if !typeSize.isAccessibilitySize {
                    noteText.lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                }
                Text(SongTime.left(elapsed: shown, duration: duration)).fixedSize()
            }
            if typeSize.isAccessibilitySize { noteText }
        }
        .typeStyle(.footnoteStrong)
        .monospacedDigit()
        .foregroundStyle(color)
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }

    @ViewBuilder private var noteText: some View {
        if let note {
            Text(note).typeStyle(.time).foregroundStyle(color.opacity(GlowColors.secondaryOpacity)).multilineTextAlignment(.center)
        }
    }

    /// The caption, or how fine the finger seeks right now.
    private var note: String? { scrub == nil ? caption : String(localized: "Pull down for finer seeking") }
}

#if DEBUG
#Preview("Light") { ComponentGallery(boards: [.player]) }
#Preview("Dark") { ComponentGallery(boards: [.player]).preferredColorScheme(.dark) }
#Preview("Largest text") { ComponentGallery(boards: [.player]).dynamicTypeSize(.accessibility5) }
#endif
