/// Every color of the Figma collection "Color", with the same names and values.
///
/// Figma has light and dark. The two increased-contrast values are ours: a stronger step of the
/// same Figma scale where there is one, otherwise a darker or lighter shade of the same hue.
enum ColorToken: String, CaseIterable, Sendable {
    case bgPrimary, bgGrouped, bgElevated, bgSidebar, bgCard, bgPrimaryClear
    case fillSecondary, fillTertiary
    case labelPrimary, labelSecondary, labelTertiary, labelOnAccent, labelOnArt
    /// Ours. Second-line text that stays readable when a white or black cover scrolls under the glass.
    case labelOnGlass
    case separator, artEdge, scrim
    case accentDefault, accentTint, accentOnTint, accentFill, accentTop, accentBottom
    case glassSurface, glassStroke, glassHighlight, glassOnArt
    /// Ours. `glassSurface`, less clear in dark, for bars whose text must stay readable over any cover.
    case glassBar
    case shadowKey, shadowAmbient
    case statusError, statusErrorTint, statusErrorFill, statusSuccess, statusWarning
    case chart1, chart2, chart3, chart4, chart5

    struct Values: Hashable, Sendable {
        let light, dark, lightHigh, darkHigh: RGBA

        init(_ light: RGBA, _ dark: RGBA, high lightHigh: RGBA? = nil, _ darkHigh: RGBA? = nil) {
            self.light = light
            self.dark = dark
            self.lightHigh = lightHigh ?? light
            self.darkHigh = darkHigh ?? dark
        }
    }

    enum Look: String, CaseIterable, Sendable { case light, dark, lightHigh, darkHigh }

    func rgba(_ look: Look) -> RGBA {
        switch look {
        case .light: values.light
        case .dark: values.dark
        case .lightHigh: values.lightHigh
        case .darkHigh: values.darkHigh
        }
    }

    var values: Values {
        switch self {
        case .bgPrimary: Values(RGBA(0xFBFAFD), RGBA(0x0B0A0F))
        case .bgGrouped: Values(RGBA(0xF4F3F8), RGBA(0x0B0A0F))
        case .bgElevated: Values(RGBA(0xFFFFFF), RGBA(0x22202C))
        case .bgSidebar: Values(RGBA(0xF4F3F8), RGBA(0x121118))
        case .bgCard: Values(RGBA(0xFFFFFF), RGBA(0x1C1A25))
        case .bgPrimaryClear: Values(RGBA(0xFBFAFD, 0), RGBA(0x0B0A0F, 0))

        case .fillSecondary: Values(RGBA(0x1E1B27, 0.05), RGBA(0xB9B0D9, 0.12), high: RGBA(0x1E1B27, 0.10), RGBA(0xB9B0D9, 0.22))
        case .fillTertiary: Values(RGBA(0x1E1B27, 0.16), RGBA(0xB9B0D9, 0.22), high: RGBA(0x8D8A99), RGBA(0x8D8A99))

        case .labelPrimary: Values(RGBA(0x0E0C14), RGBA(0xFFFFFF))
        case .labelSecondary: Values(RGBA(0x55525F), RGBA(0xA8A5B3), high: RGBA(0x2B2836), RGBA(0xDAD7E3))
        case .labelTertiary: Values(RGBA(0x6E6B7B), RGBA(0x8F8C9C), high: RGBA(0x55525F), RGBA(0xDAD7E3))
        case .labelOnAccent, .labelOnArt: Values(RGBA(0xFFFFFF), RGBA(0xFFFFFF))

        case .labelOnGlass: Values(RGBA(0x0E0C14, 0.78), RGBA(0xFFFFFF, 0.78), high: RGBA(0x0E0C14), RGBA(0xFFFFFF))

        case .separator: Values(RGBA(0x1E1B27, 0.10), RGBA(0xFFFFFF, 0.10), high: RGBA(0x6E6B7B), RGBA(0x8D8A99))
        case .artEdge: Values(RGBA(0x1E1B27, 0.08), RGBA(0xFFFFFF, 0.12), high: RGBA(0x6E6B7B), RGBA(0x8D8A99))
        case .scrim: Values(RGBA(0x0E0C14, 0.32), RGBA(0x000000, 0.60), high: RGBA(0x0E0C14, 0.60), RGBA(0x000000, 0.75))

        case .accentDefault: Values(RGBA(0x6A35E6), RGBA(0xAE90FF), high: RGBA(0x5222C2), RGBA(0xBFA6FF))
        case .accentTint: Values(RGBA(0x6A35E6, 0.10), RGBA(0x8557F7, 0.24))
        case .accentOnTint: Values(RGBA(0x5222C2), RGBA(0xBFA6FF), high: RGBA(0x5222C2), RGBA(0xD9CCFF))
        case .accentFill: Values(RGBA(0x6A35E6), RGBA(0x7C4DF2), high: RGBA(0x5222C2), RGBA(0x5F2BDB))
        case .accentTop: Values(RGBA(0x7844F0), RGBA(0x7C4DF2), high: RGBA(0x5222C2), RGBA(0x5F2BDB))
        case .accentBottom: Values(RGBA(0x5F2BDB), RGBA(0x6A3DE8), high: RGBA(0x5222C2), RGBA(0x5F2BDB))

        case .glassSurface: Values(RGBA(0xFFFFFF, 0.86), RGBA(0x282533, 0.78), high: RGBA(0xFFFFFF), RGBA(0x22202C))
        case .glassBar: Values(RGBA(0xFFFFFF, 0.86), RGBA(0x282533, 0.92), high: RGBA(0xFFFFFF), RGBA(0x22202C))
        case .glassStroke: Values(RGBA(0x1E1B27, 0.08), RGBA(0xFFFFFF, 0.12), high: RGBA(0x6E6B7B), RGBA(0x8D8A99))
        case .glassHighlight: Values(RGBA(0xFFFFFF, 0.90), RGBA(0xFFFFFF, 0.10))
        case .glassOnArt: Values(RGBA(0xFFFFFF, 0.14), RGBA(0xFFFFFF, 0.14))

        case .shadowKey: Values(RGBA(0x14102B, 0.07), RGBA(0x000000, 0.45))
        case .shadowAmbient: Values(RGBA(0x14102B, 0.12), RGBA(0x000000, 0.45))

        case .statusError: Values(RGBA(0xD12B3F), RGBA(0xFF6B7A), high: RGBA(0xA31427), RGBA(0xFF9CA6))
        case .statusErrorTint: Values(RGBA(0xD12B3F, 0.10), RGBA(0xFF6B7A, 0.18))
        case .statusErrorFill: Values(RGBA(0xCF2A3E), RGBA(0xD7384C), high: RGBA(0xA31427), RGBA(0xA31427))
        case .statusSuccess: Values(RGBA(0x147A46), RGBA(0x4CD58A), high: RGBA(0x0B5730), RGBA(0x86E8B3))
        case .statusWarning: Values(RGBA(0x8F5600), RGBA(0xF5B84B), high: RGBA(0x6B3F00), RGBA(0xFFD27F))

        case .chart1: Values(RGBA(0x5222C2), RGBA(0x7C4DF2))
        case .chart2: Values(RGBA(0x7C4DF2), RGBA(0xA583FF))
        case .chart3: Values(RGBA(0xBFA6FF), RGBA(0xD9CCFF))
        case .chart4: Values(RGBA(0x55525F), RGBA(0xA8A5B3))
        case .chart5: Values(RGBA(0xA8A5B3), RGBA(0x65626F))
        }
    }
}
