import SwiftUI

@main
struct IMusicApp: App {
    @State private var launch = Result { try AppContainer() }

    var body: some Scene {
        WindowGroup {
            switch launch {
            case .success(let app):
                RootView(app: app)
            case .failure:
                // The library file is kept. Never delete it to "fix" this.
                ContentUnavailableView(
                    "Your library can’t be opened",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Your music and playlists are safe. Restart your iPhone, then update iMusic.")
                )
            }
        }
    }
}
