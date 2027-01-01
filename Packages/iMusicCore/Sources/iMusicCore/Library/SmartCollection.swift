import Foundation

/// The ready-made collections on the Smart screen. Collections made by the user are smart playlists.
public enum SmartCollection: String, Codable, Sendable, CaseIterable {
    case hiResOnly, neverPlayed, addedThisMonth, forgottenFavorites, overTenMinutes, missingArtwork

    /// Nil for missing artwork: covers are not part of `SmartRules`.
    public var rules: SmartRules? {
        switch self {
        case .hiResOnly: SmartRules(conditions: [.hiRes])
        case .neverPlayed: SmartRules(conditions: [.neverPlayed])
        case .addedThisMonth: SmartRules(conditions: [.addedWithin(days: 30)])
        case .forgottenFavorites: SmartRules(conditions: [.favorite, .notPlayedFor(days: 180)], order: .mostPlayed)
        case .overTenMinutes: SmartRules(conditions: [.longerThan(seconds: 600)], order: .longest)
        case .missingArtwork: nil
        }
    }
}
