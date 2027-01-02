#if DEBUG
import Foundation

/// `-uiTest` starts the app with an empty library in memory and fills it by running the
/// real scanner on generated test songs. Not part of the release build.
struct TestLaunch {
    enum Library: String { case empty, standard }

    let library: Library
    /// Starts at the welcome screen. Every other test starts in the app.
    let showsOnboarding: Bool

    init?(_ process: ProcessInfo = .processInfo) {
        guard process.arguments.contains("-uiTest") else { return nil }
        library = process.environment["LIBRARY"].flatMap(Library.init) ?? .standard
        showsOnboarding = process.arguments.contains("-onboarding")
    }

    /// A new folder for each launch, with the test songs inside.
    func makeMusicFolder() throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "UITest-\(UUID().uuidString)", directoryHint: .isDirectory)
        if library == .standard, let songs = Bundle.main.url(forResource: "Fixtures", withExtension: nil) {
            try FileManager.default.copyItem(at: songs, to: folder)
        } else {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder
    }
}
#endif
