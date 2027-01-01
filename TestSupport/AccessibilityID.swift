/// Names that end-to-end tests look for. Never shown to people. Shared by the app and the UI tests.
enum AccessibilityID {
    static let libraryList = "library.list"
    static let libraryEmpty = "library.empty"
    static let addFiles = "import.files"
    static let linkFolder = "import.folder"
    static let scanProgress = "scan.progress"
    static let undoMessage = "undo.message"
    static let undoButton = "undo.button"

    /// `fileName` has no ending: a01.flac gives "song.row.a01".
    static func songRow(_ fileName: String) -> String { "song.row.\(fileName)" }
}
