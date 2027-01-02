import os
import SwiftUI
import UIKit
import XCTest
@testable import iMusic

/// Needs a simulator. Pictures of every board are kept with the results, to compare with Figma.
final class DesignSystemViewTests: XCTestCase {
    private struct Setting {
        var name: String
        var width: CGFloat = 402
        var style = UIUserInterfaceStyle.light
        var contrast = UIAccessibilityContrast.normal
        var textSize = DynamicTypeSize.large
    }

    @MainActor private func makeHost(_ board: ComponentGallery.Board, _ setting: Setting) -> UIHostingController<AnyView> {
        let view = ComponentGallery(boards: [board], scrolls: false).dynamicTypeSize(setting.textSize)
        let host = UIHostingController(rootView: AnyView(view))
        host.safeAreaRegions = []
        return host
    }

    @MainActor private func keepPictures(_ setting: Setting, of boards: [ComponentGallery.Board] = ComponentGallery.Board.allCases) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = setting.style
        window.traitOverrides.accessibilityContrast = setting.contrast
        window.isHidden = false
        for board in boards {
            let host = makeHost(board, setting)
            let size = host.sizeThatFits(in: CGSize(width: setting.width, height: .greatestFiniteMagnitude))
            window.frame = CGRect(x: 0, y: 0, width: setting.width, height: min(size.height, 4_000))
            window.rootViewController = host
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(700))         // covers load
            let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: picture)
            attachment.name = "design \(board.rawValue) \(setting.name)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        window.isHidden = true
        window.rootViewController = nil
    }

    @MainActor func testPicturesLight() async throws { try await keepPictures(Setting(name: "light")) }
    @MainActor func testPicturesDark() async throws { try await keepPictures(Setting(name: "dark", style: .dark)) }

    @MainActor func testPicturesLargestText() async throws {
        try await keepPictures(Setting(name: "AX5", textSize: .accessibility5), of: [.rows, .library, .buttons, .messages, .states, .settings, .player])
    }

    @MainActor func testPicturesIncreasedContrast() async throws {
        try await keepPictures(Setting(name: "contrast", contrast: .high), of: [.rows, .library, .buttons, .messages])
    }

    /// 320 points is the narrowest iPhone, with Display Zoom.
    @MainActor func testNothingIsWiderThanTheScreen() {
        for board in ComponentGallery.Board.allCases where board != .type && board != .colors {
            for textSize in [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility5] {
                let setting = Setting(name: "narrow", width: 320, textSize: textSize)
                let size = makeHost(board, setting).sizeThatFits(in: CGSize(width: 320, height: CGFloat.greatestFiniteMagnitude))
                XCTAssertLessThanOrEqual(size.width, 320.5, "\(board) at \(textSize)")
                XCTAssertGreaterThan(size.height, 100, "\(board) at \(textSize)")
            }
        }
    }

    /// The accessibility audit sometimes doubts one of several equal labels, so this measures it.
    @MainActor func testEveryTextStyleGrowsWithTheTextSize() {
        func width(_ style: TypeStyle, _ size: DynamicTypeSize) -> CGFloat {
            let text = Text(verbatim: "Lossless songs").typeStyle(style).fixedSize().dynamicTypeSize(size)
            return UIHostingController(rootView: text).sizeThatFits(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)).width
        }
        let sizes = DynamicTypeSize.allCases
        for style in TypeStyle.allCases {
            for (small, large) in zip(sizes, sizes.dropFirst()) {
                if small >= .large {
                    XCTAssertGreaterThan(width(style, large), width(style, small), "\(style) from \(small) to \(large)")
                } else {
                    XCTAssertGreaterThanOrEqual(width(style, large), width(style, small), "\(style) from \(small) to \(large)")
                }
            }
        }
    }

    @MainActor func testFilterButtonsGrowWithTheTextSize() {
        func height(_ size: DynamicTypeSize) -> CGFloat {
            let chips = FilterChips(options: [.init(id: 0, title: "All"), .init(id: 1, title: "Hi-Res")], selection: .constant(0)).dynamicTypeSize(size)
            return UIHostingController(rootView: chips).sizeThatFits(in: CGSize(width: 800, height: CGFloat.greatestFiniteMagnitude)).height
        }
        XCTAssertGreaterThanOrEqual(height(.large), 44)
        // The shortest title has no minimum width, so it is measured at the smallest size.
        let title = Text("All").typeStyle(.subheadMedium).fixedSize().dynamicTypeSize(.xSmall)
        let width = UIHostingController(rootView: title).sizeThatFits(in: CGSize(width: 400, height: 400)).width
        XCTAssertGreaterThanOrEqual(width + 2 * Spacing.s16, 44)
        let sizes = DynamicTypeSize.allCases.filter { $0 >= .large }
        for (small, large) in zip(sizes, sizes.dropFirst()) {
            XCTAssertGreaterThan(height(large), height(small), "from \(small) to \(large)")
        }
        XCTAssertGreaterThanOrEqual(height(.xSmall), 44)
    }

    @MainActor func testEveryFilterIsOnTheScreen() {
        let titles: [LocalizedStringResource] = ["All", "Hi-Res", "Lossless", "Favorites", "Can play now"]
        func size(_ width: CGFloat, _ text: DynamicTypeSize) -> CGSize {
            let chips = FilterChips(options: titles.enumerated().map { .init(id: $0.offset, title: $0.element) }, selection: .constant(0))
            return UIHostingController(rootView: chips.dynamicTypeSize(text)).sizeThatFits(in: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        }
        let one = size(1_000, .large).height
        XCTAssertEqual(size(362, .large).height, one * 2, accuracy: 1, "an iPhone 17 needs two lines")
        for text in DynamicTypeSize.allCases { XCTAssertLessThanOrEqual(size(335, text).width, 335.5, "\(text)") }
        XCTAssertGreaterThan(size(335, .accessibility5).height, size(1_000, .accessibility5).height)
    }

    @MainActor func testColorsFollowTheSettings() throws {
        let looks: [(ColorToken.Look, UIUserInterfaceStyle, UIAccessibilityContrast)] = [
            (.light, .light, .normal), (.dark, .dark, .normal), (.lightHigh, .light, .high), (.darkHigh, .dark, .high),
        ]
        let asset = try XCTUnwrap(UIColor(named: "AccentColor"))
        for (look, style, contrast) in looks {
            let traits = UITraitCollection {
                $0.userInterfaceStyle = style
                $0.accessibilityContrast = contrast
            }
            for token in ColorToken.allCases {
                assertSame(UIColor(token.color).resolvedColor(with: traits), token.rgba(look), "\(token) \(look)")
            }
            assertSame(asset.resolvedColor(with: traits), ColorToken.accentDefault.rgba(look), "AccentColor \(look)")
        }
    }

    private func assertSame(_ color: UIColor, _ expected: RGBA, _ message: String) {
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        XCTAssertTrue(color.getRed(&red, green: &green, blue: &blue, alpha: &alpha), message)
        for (part, wanted) in [(red, expected.red), (green, expected.green), (blue, expected.blue), (alpha, expected.alpha)] {
            XCTAssertEqual(Double(part), wanted, accuracy: 0.006, message)
        }
    }

    func testACoverIsReadOnceForManyRows() async {
        let reads = OSAllocatedUnfairLock(initialState: 0)
        let loader = ArtworkLoader { _, _ in
            reads.withLock { $0 += 1 }
            try? await Task.sleep(for: .milliseconds(100))
            return UIImage(systemName: "music.note")
        }
        await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<12 { group.addTask { await loader.image("a", pixels: 130) != nil } }
            for await isLoaded in group { XCTAssertTrue(isLoaded) }
        }
        XCTAssertEqual(reads.withLock { $0 }, 1)
        XCTAssertNotNil(loader.cached("a", pixels: 150))
        XCTAssertNil(loader.cached("a", pixels: 151))
        XCTAssertNil(loader.cached("b", pixels: 130))
    }

    func testACoverFileIsMadeSmaller() async throws {
        let file = try XCTUnwrap(Bundle.main.url(forResource: "Fixtures", withExtension: nil)).appending(path: "cover.png")
        let loader = ArtworkLoader(fileURL: { $0 == "cover" ? file : nil })
        let image = await loader.image("cover", pixels: 100)
        let side = try XCTUnwrap(image).size
        XCTAssertLessThanOrEqual(max(side.width, side.height), 150)
        let color = await loader.mainColor("cover")
        XCTAssertNotNil(color)
        let missing = await loader.image("other", pixels: 100)
        XCTAssertNil(missing)
    }
}
