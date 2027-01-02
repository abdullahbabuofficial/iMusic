/// Which colors may lie on which, and how clearly they must differ. The unit tests check every line.
struct ContrastRule: Sendable {
    /// WCAG 2.2 AA.
    enum Need: Double, Sendable { case text = 4.5, icon = 3 }

    let front: ColorToken
    /// From the top down. The last one is solid.
    let back: [ColorToken]
    let need: Need

    init(_ front: ColorToken, on back: ColorToken..., need: Need = .text) {
        self.front = front
        self.back = back
        self.need = need
    }

    func contrast(_ look: ColorToken.Look) -> Double {
        let solid = back.reversed().map { $0.rgba(look) }
        guard let base = solid.first else { return 1 }
        return front.rgba(look).contrast(on: solid.dropFirst().reduce(base) { $1.over($0) })
    }

    private static let pages: [ColorToken] = [.bgPrimary, .bgGrouped, .bgElevated, .bgSidebar, .bgCard]

    static let all: [ContrastRule] = pages.flatMap { page in
        [
            ContrastRule(.labelPrimary, on: page),
            ContrastRule(.labelSecondary, on: page),
            ContrastRule(.labelTertiary, on: page),
            ContrastRule(.accentDefault, on: page),
            ContrastRule(.statusError, on: page),
            ContrastRule(.statusSuccess, on: page),
            ContrastRule(.statusWarning, on: page),
            ContrastRule(.labelPrimary, on: .fillSecondary, page),
            ContrastRule(.labelSecondary, on: .fillSecondary, page),
            ContrastRule(.accentDefault, on: .fillSecondary, page, need: .icon),
            ContrastRule(.accentOnTint, on: .accentTint, page),
            // A song that is marked while several are selected.
            ContrastRule(.labelPrimary, on: .accentTint, page),
            ContrastRule(.labelSecondary, on: .accentTint, page),
            ContrastRule(.statusWarning, on: .accentTint, page),
            ContrastRule(.accentDefault, on: .accentTint, page),
            ContrastRule(.labelTertiary, on: .accentTint, page, need: .icon),
            ContrastRule(.statusError, on: .statusErrorTint, page, need: .icon),
            ContrastRule(.labelPrimary, on: .glassSurface, page),
            ContrastRule(.labelSecondary, on: .glassSurface, page),
            ContrastRule(.accentDefault, on: .glassSurface, page),
        ]
    } + [
        // White on violet: only on the fill and its two gradient ends, never on accentDefault.
        ContrastRule(.labelOnAccent, on: .accentFill),
        ContrastRule(.labelOnAccent, on: .accentTop),
        ContrastRule(.labelOnAccent, on: .accentBottom),
        ContrastRule(.labelOnAccent, on: .statusErrorFill),
        // The selected chip is the page turned inside out.
        ContrastRule(.bgPrimary, on: .labelPrimary),
    ]
}
