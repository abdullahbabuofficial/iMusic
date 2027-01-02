/// Names of the saved settings.
enum SettingKey {
    /// Seconds. 0 is gapless.
    static let crossfade = "crossfade"
    static let matchesVolume = "matchesVolume"
    /// system, light or dark.
    static let theme = "theme"
    /// True after the first screens were finished or skipped.
    static let didOnboard = "didOnboard"
    static let recentSearches = "recentSearches"
}
