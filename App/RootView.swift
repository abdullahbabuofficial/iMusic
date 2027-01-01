import SwiftUI

/// Slice a shows one plain list. Tabs, sidebar and MiniPlayer arrive in slice c.
struct RootView: View {
    let app: AppContainer

    var body: some View {
        NavigationStack {
            SongsView(model: SongsModel(store: app.store), app: app)
        }
        .task { await app.start() }
    }
}
