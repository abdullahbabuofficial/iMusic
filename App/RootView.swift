import iMusicCore
import SwiftUI

/// Tabs on a narrow screen, a sidebar or top tabs on a wide one. The player opens from the bar above the tabs.
struct RootView: View {
    let app: AppContainer
    @State private var model: AppModel
    @State private var loader: ArtworkLoader
    // Stays a plain state: the zoom from the bar fails when this lives in an observed object.
    @State private var isPlayerShown = false
    /// The first launch: the welcome screens show in place of the tabs.
    @State private var isNew: Bool
    @Namespace private var space
    @AppStorage(SettingKey.theme) private var theme = Theme.system
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Environment(\.accessibilitySwitchControlEnabled) private var isSwitchControlOn

    private struct PlayerNotice: Equatable {
        var message: PlaybackController.Message?
        var stays: Bool
    }

    init(app: AppContainer) {
        self.app = app
        _model = State(initialValue: AppModel(app: app))
        _loader = State(initialValue: .library(app.artwork, musicApp: app.musicApp))
        var isNew = !UserDefaults.standard.bool(forKey: SettingKey.didOnboard)
        #if DEBUG
        if let test = TestLaunch() { isNew = test.showsOnboarding }
        #endif
        _isNew = State(initialValue: isNew)
    }

    var body: some View {
        Group {
            if isNew {
                OnboardingView {
                    UserDefaults.standard.set(true, forKey: SettingKey.didOnboard)
                    isNew = false
                }
            } else {
                tabs
            }
        }
        .motion(.standard, value: isNew)
        .modifier(NoticeAlert(isOnTop: !isPlayerShown && model.sheet == nil))
        .task(id: PlayerNotice(message: app.player.message, stays: ToastBar.staysOpen(voiceOver: isVoiceOverOn, switchControl: isSwitchControlOn))) {
            // A skipped song is old news after a while. The other messages stay until they are closed.
            guard case .skipped = app.player.message, !ToastBar.staysOpen(voiceOver: isVoiceOverOn, switchControl: isSwitchControlOn) else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { app.player.dismissMessage() }
        }
        .tint(.accentDefault)
        .environment(model)
        .environment(\.artworkLoader, loader)
        .preferredColorScheme(theme.scheme)
        .task { await app.start() }
    }

    @ViewBuilder private var tabs: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("Listen Now", systemImage: "house", value: AppTab.listenNow) {
                TabScreen(path: $model.listenNowPath) { ListenNowView() }
            }
            Tab("Library", systemImage: "square.stack", value: AppTab.library) {
                TabScreen(path: $model.libraryPath) { LibraryView() }
            }
            Tab("Smart", systemImage: "sparkles", value: AppTab.smart) {
                TabScreen(path: $model.smartPath) { SmartView() }
            }
            Tab(value: AppTab.search, role: .search) {
                TabScreen(path: $model.searchPath) { SearchView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: app.player.hasSong) {
            MiniPlayer { isPlayerShown = true }
                .matchedTransitionSource(id: "player", in: space)
        }
        .fullScreenCover(isPresented: $isPlayerShown) { player }
        .onChange(of: isPlayerShown) { model.isPlayerOpen = isPlayerShown }
        .onChange(of: model.isPlayerOpen) { if !model.isPlayerOpen { isPlayerShown = false } }
        .onChange(of: app.player.hasSong) { if !app.player.hasSong { isPlayerShown = false } }
        .modifier(AppSheets(isActive: !isPlayerShown))
        .modifier(MusicPickers())
    }

    @ViewBuilder private var player: some View {
        let screen = NowPlayingView { isPlayerShown = false }
            .overlay(alignment: .top) { ToastOverlay().padding(.horizontal, Spacing.s20).padding(.top, Spacing.s40) }
            .modifier(AppSheets(isActive: isPlayerShown))
            .modifier(NoticeAlert(isOnTop: isPlayerShown && model.sheet == nil))
            .environment(model)
            .environment(\.artworkLoader, loader)
        if reduceMotion {
            screen
        } else {
            screen.navigationTransition(.zoom(sourceID: "player", in: space))
        }
    }
}

enum Theme: String, CaseIterable {
    case system, light, dark

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
    var title: LocalizedStringResource {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// One tab: its own stack of screens, with messages above the tab bar.
struct TabScreen<Root: View>: View {
    @Binding var path: [Route]
    @ViewBuilder let root: Root

    var body: some View {
        NavigationStack(path: $path) {
            root
                .modifier(Messages())
                .navigationDestination(for: Route.self) { RouteView(route: $0).modifier(Messages()) }
        }
    }
}

/// What a screen of a stack shows above the tab bar: Undo, and the progress of a scan.
private struct Messages: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom) {
            VStack(spacing: Spacing.s8) {
                if let scan = model.scan {
                    ProgressBanner(phase: scan, onOpen: scan.isFinal ? { model.dismissScan() } : nil,
                                   onRetry: { Task { await model.rescanAll() } })
                        .accessibilityIdentifier(AccessibilityID.scanProgress)
                }
                // Under the player it would be covered, and VoiceOver would still say it.
                if !model.isPlayerOpen, let message = model.player.message {
                    ToastBar(title: "\(message.text)", systemImage: "exclamationmark.circle", actionTitle: "Close",
                             action: { model.player.dismissMessage() }, actionIdentifier: AccessibilityID.playerMessageClose)
                        .id(message.text)
                }
                if !model.isPlayerOpen { ToastOverlay() }
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.bottom, Spacing.s8)
            .motion(.standard, value: model.player.message)
        }
    }
}

/// What was just done, with Undo.
private struct ToastOverlay: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let toast = model.toast {
                ToastBar(title: toast.title, systemImage: toast.systemImage,
                         actionTitle: toast.undo == nil ? nil : "Undo",
                         action: { Task { await model.undo() } },
                         onClose: { Task { await model.finishToast() } })
                    .id(toast.id)
                    .transition(.rise(reduceMotion: reduceMotion))
            }
        }
        .motion(.standard, value: model.toast?.id)
    }
}

/// A message that has to be closed. It comes from the screen on top: iOS shows nothing from a screen that is covered.
struct NoticeAlert: ViewModifier {
    let isOnTop: Bool
    @Environment(AppModel.self) private var environmentModel: AppModel?

    func body(content: Content) -> some View {
        content.alert(environmentModel?.notice ?? "", isPresented: Binding {
            isOnTop && environmentModel?.notice != nil
        } set: {
            if !$0 && isOnTop { environmentModel?.notice = nil }
        }) {}
    }
}

struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .playlists: PlaylistsView()
        case .favorites: SongsView(title: "Favorites", fixed: SongFilter(isFavorite: true), emptyText: "Tap the heart on a song to keep it here.")
        case .artists: ArtistsView()
        case .albums: AlbumsView()
        case .songs: SongsView(title: "Songs", emptyText: "Add files or link a folder to start.")
        case .folders: FoldersView()
        case .genres: GenresView()
        case .formats: FormatsView()
        case .recentlyAdded: AlbumsView(title: "Recently Added", sort: .recentlyAdded)
        case .onRepeat: OnRepeatView()
        case .album(let id): AlbumView(id: id)
        case .artist(let id): ArtistView(id: id)
        case .playlist(let id): PlaylistView(id: id)
        case .genre(let id): GenreView(id: id)
        case .folder(let source, let path, let name): FolderView(source: source, path: path, name: name)
        case .format(let codec): SongsView(verbatim: codec.rawValue.uppercased(), fixed: SongFilter(codec: codec), emptyText: "No songs in this format.")
        case .smart(let collection): SmartCollectionView(collection: collection)
        case .settings: SettingsView()
        case .sources: SourcesView()
        case .removedSongs: RemovedSongsView()
        case .about: AboutView()
        }
    }
}

/// Sheets come from the screen on top, because a sheet under the player would not show.
struct AppSheets: ViewModifier {
    let isActive: Bool
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.sheet(item: Binding { isActive ? model.sheet : nil } set: { if isActive { model.sheet = $0 } }) { sheet in
            NavigationStack {
                switch sheet {
                case .info(let id): SongInfoView(id: id)
                case .editTags(let id): EditTagsView(id: id)
                case .addToPlaylist(let songs): AddToPlaylistView(songs: songs)
                case .newPlaylist(let songs): NewPlaylistView(songs: songs)
                case .newSmartPlaylist: SmartRulesView(playlist: nil)
                case .editRules(let id): SmartRulesView(playlist: id)
                }
            }
            .modifier(NoticeAlert(isOnTop: true))
            .environment(model)
        }
    }
}

/// Two pickers on one view cancel each other, so each has a view of its own.
private struct MusicPickers: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        content
            .background {
                Color.clear.fileImporter(isPresented: $model.isPickingFiles, allowedContentTypes: [.audio], allowsMultipleSelection: true) { model.addFiles($0) }
            }
            .background {
                Color.clear.fileImporter(isPresented: $model.isPickingFolder, allowedContentTypes: [.folder]) { model.linkFolder($0) }
            }
    }
}
