import SwiftUI
import UIKit

extension RGBA {
    var uiColor: UIColor { UIColor(red: red, green: green, blue: blue, alpha: alpha) }
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
}

extension ColorToken {
    /// Follows light, dark and Increase Contrast by itself.
    var uiColor: UIColor {
        UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let look: Look = traits.accessibilityContrast == .high ? (isDark ? .darkHigh : .lightHigh) : (isDark ? .dark : .light)
            return rgba(look).uiColor
        }
    }
    var color: Color { Color(uiColor: uiColor) }
}

/// The names match the iOS code syntax of the Figma variables.
extension Color {
    static let bgPrimary = ColorToken.bgPrimary.color
    static let bgGrouped = ColorToken.bgGrouped.color
    static let bgElevated = ColorToken.bgElevated.color
    static let bgSidebar = ColorToken.bgSidebar.color
    static let bgCard = ColorToken.bgCard.color
    static let bgPrimaryClear = ColorToken.bgPrimaryClear.color

    static let fillSecondary = ColorToken.fillSecondary.color
    static let fillTertiary = ColorToken.fillTertiary.color

    static let labelPrimary = ColorToken.labelPrimary.color
    static let labelSecondary = ColorToken.labelSecondary.color
    /// For symbols and the format badge. Not for text people must read.
    static let labelTertiary = ColorToken.labelTertiary.color
    /// White on `accentFill` only, never on `accentDefault`.
    static let labelOnAccent = ColorToken.labelOnAccent.color
    static let labelOnArt = ColorToken.labelOnArt.color
    static let labelOnGlass = ColorToken.labelOnGlass.color

    static let separator = ColorToken.separator.color
    static let artEdge = ColorToken.artEdge.color
    static let scrim = ColorToken.scrim.color

    /// Violet text, symbols and outlines: the playing song, the active tab and selection.
    static let accentDefault = ColorToken.accentDefault.color
    static let accentTint = ColorToken.accentTint.color
    static let accentOnTint = ColorToken.accentOnTint.color
    static let accentFill = ColorToken.accentFill.color
    static let accentTop = ColorToken.accentTop.color
    static let accentBottom = ColorToken.accentBottom.color

    static let glassSurface = ColorToken.glassSurface.color
    static let glassBar = ColorToken.glassBar.color
    static let glassStroke = ColorToken.glassStroke.color
    static let glassHighlight = ColorToken.glassHighlight.color
    static let glassOnArt = ColorToken.glassOnArt.color

    static let shadowKey = ColorToken.shadowKey.color
    static let shadowAmbient = ColorToken.shadowAmbient.color

    static let statusError = ColorToken.statusError.color
    static let statusErrorTint = ColorToken.statusErrorTint.color
    static let statusErrorFill = ColorToken.statusErrorFill.color
    static let statusSuccess = ColorToken.statusSuccess.color
    static let statusWarning = ColorToken.statusWarning.color

    static let chart1 = ColorToken.chart1.color
    static let chart2 = ColorToken.chart2.color
    static let chart3 = ColorToken.chart3.color
    static let chart4 = ColorToken.chart4.color
    static let chart5 = ColorToken.chart5.color
}
