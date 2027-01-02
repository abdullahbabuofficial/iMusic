/// Names that end-to-end tests look for. Never shown to people. Shared by the app and the UI tests.
enum AccessibilityID {
    static let libraryList = "library.list"
    static let libraryEmpty = "library.empty"
    static let addMusic = "library.add"
    static let addFiles = "import.files"
    static let linkFolder = "import.folder"
    static let onboardingStart = "onboarding.start"
    static let onboardingContinue = "onboarding.continue"
    static let onboardingMusicApp = "onboarding.musicApp"
    static let onboardingFolder = "onboarding.folder"
    static let onboardingFiles = "onboarding.files"
    static let onboardingSkip = "onboarding.skip"
    static let onboardingListen = "onboarding.listen"
    static let scanProgress = "scan.progress"
    static let undoMessage = "undo.message"
    static let undoButton = "undo.button"

    static let miniPlayer = "player.mini"
    static let player = "player.screen"
    static let playerTitle = "player.title"
    /// The position before and after the song was measured.
    static let playerLine = "player.line"
    static let playerWaveform = "player.waveform"
    static let playerClose = "player.close"
    static let playerPlayPause = "player.playPause"
    static let playerNext = "player.next"
    static let playerQueue = "player.queue"
    static let playerLyrics = "player.lyrics"
    static let playerMessageClose = "player.message.close"
    static let playerFavorite = "player.favorite"
    static let addToPlaylist = "playlist.add"
    static let newPlaylist = "playlist.new"
    static let newSmartPlaylist = "playlist.newSmart"
    static let addRule = "rules.add"
    static let select = "select.start"
    static let selectAll = "select.all"
    static let selectDone = "select.done"
    static let selectedPlayNext = "select.playNext"
    static let selectedAddToPlaylist = "select.addToPlaylist"
    static let selectedFavorite = "select.favorite"
    static let selectedRemove = "select.remove"
    static let removeSong = "song.remove"
    static let settings = "settings.open"
    static let newPlaylistName = "playlist.name"
    static let removeFromPlaylist = "playlist.removeSong"
    static let newPlaylistSave = "playlist.save"

    /// `fileName` has no ending: a01.flac gives "song.row.a01".
    static func songRow(_ fileName: String) -> String { "song.row.\(fileName)" }
    /// A kind of smart playlist rule, such as "rules.kind.hiRes".
    static func ruleKind(_ name: String) -> String { "rules.kind.\(name)" }
    static func album(_ title: String) -> String { "album.\(title)" }
    /// A line of the Library screen, such as "library.songs".
    static func library(_ name: String) -> String { "library.\(name)" }
}
