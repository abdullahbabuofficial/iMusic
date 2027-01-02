import iMusicCore
import SwiftUI
import UniformTypeIdentifiers

/// Figma 01 to 04: what iMusic is, where the music is, and how far the first scan is.
struct OnboardingView: View {
    private enum Page { case welcome, places, reading }

    let finish: () -> Void
    @State private var page = Page.welcome
    @State private var run = FirstRun()
    @State private var isAsking = false
    @State private var isMusicAppRefused = false
    @State private var isPickingFolder = false
    @State private var isPickingFiles = false
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch page {
            case .welcome: WelcomePage { page = .places }
            case .places: places
            case .reading: ReadingPage(finish: finish)
            }
        }
        .background(Color.bgPrimary)
        .motion(.standard, value: page)
        // Two pickers on one view cancel each other, so each has a view of its own.
        .background {
            Color.clear.fileImporter(isPresented: $isPickingFolder, allowedContentTypes: [.folder], allowsMultipleSelection: false) { result in
                Task { await link(result) }
            } onCancellation: {
                go(run.finished(.folder, added: false))
            }
        }
        .background {
            Color.clear.fileImporter(isPresented: $isPickingFiles, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
                model.addFiles(result)
                go(run.finished(.files, added: (try? result.get())?.isEmpty == false))
            } onCancellation: {
                go(run.finished(.files, added: false))
            }
        }
    }

    private var places: some View {
        OnboardingPage(title: "Where is your music?", message: "Pick any. You can add more later in Settings.") {
            VStack(spacing: Spacing.s12) {
                ChoiceCard(title: "The Music app",
                           message: isMusicAppRefused ? "iMusic may not read the Music app. You can allow it in the Settings app, under Privacy & Security."
                               : "Songs you synced or bought, without copy protection.",
                           systemImage: "music.note.house", isWarning: isMusicAppRefused, isChosen: chosen(.musicApp))
                    .accessibilityIdentifier(AccessibilityID.onboardingMusicApp)
                ChoiceCard(title: "A folder", message: "Link it once. New songs in it show up on their own.",
                           systemImage: "folder", isChosen: chosen(.folder))
                    .accessibilityIdentifier(AccessibilityID.onboardingFolder)
                ChoiceCard(title: "Single files", message: "iMusic keeps a copy. Your files stay where they are.",
                           systemImage: "doc.badge.plus", isChosen: chosen(.files))
                    .accessibilityIdentifier(AccessibilityID.onboardingFiles)
            }
        } buttons: {
            ActionButton(title: "Continue", isLoading: isAsking, fillsWidth: true) { go(run.start()) }
                .disabled(!run.canContinue)
                .accessibilityIdentifier(AccessibilityID.onboardingContinue)
            ActionButton(title: "Skip for Now", kind: .plain, fillsWidth: true, action: finish)
                .disabled(isAsking)
                .accessibilityIdentifier(AccessibilityID.onboardingSkip)
        }
    }

    private func chosen(_ place: FirstRun.Place) -> Binding<Bool> {
        Binding { run.chosen.contains(place) } set: { if $0 { run.chosen.insert(place) } else { run.chosen.remove(place) } }
    }

    private func go(_ step: FirstRun.Step) {
        switch step {
        case .choose: break
        case .read: page = .reading
        case .ask(.folder): show($isPickingFolder)
        case .ask(.files): show($isPickingFiles)
        case .ask(.musicApp):
            Task {
                isAsking = true
                let answer = await model.addMusicApp()
                isAsking = false
                isMusicAppRefused = answer == .refused
                // With a message on screen, the next picker could not open.
                go(answer == .failed ? run.stop() : run.finished(.musicApp, added: answer == .added))
            }
        }
    }

    /// The last question or picker may still be closing, and iOS drops what is asked meanwhile.
    private func show(_ picker: Binding<Bool>) {
        picker.wrappedValue = false
        isAsking = true
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            isAsking = false
            picker.wrappedValue = true
        }
    }

    private func link(_ result: Result<[URL], any Error>) async {
        guard case .success(let folders) = result else {
            model.linkFolder(.failure(SourceProblem.accessDenied)) // says so
            return go(run.stop())
        }
        guard let folder = folders.first else { return go(run.finished(.folder, added: false)) }
        isAsking = true
        let isLinked = await model.link(folder)
        isAsking = false
        go(isLinked ? run.finished(.folder, added: true) : run.stop())
    }
}

private struct WelcomePage: View {
    let next: () -> Void

    var body: some View {
        GeometryReader { space in
            if space.size.width > space.size.height && space.size.width >= 600 {
                HStack(spacing: Spacing.s40) {
                    WelcomeCovers().frame(maxWidth: .infinity).ignoresSafeArea()
                    ScrollView { words.padding(.vertical, Spacing.s24) }
                        .scrollBounceBehavior(.basedOnSize)
                        .defaultScrollAnchor(.center)
                        .frame(maxWidth: 440)
                }
                .padding(.trailing, Spacing.s40)
            } else {
                // The covers get what the words leave, so large text still fits.
                ScrollView {
                    VStack(spacing: Spacing.s24) {
                        WelcomeCovers()
                            .frame(minHeight: 160, maxHeight: .infinity)
                            .padding(.top, -space.safeAreaInsets.top) // up behind the clock
                        words.padding(.horizontal, Spacing.s20).padding(.bottom, Spacing.s16).frame(maxWidth: 560)
                    }
                    .frame(maxWidth: .infinity, minHeight: space.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            AppMark()
            Text("Your files. Full quality. Nothing uploaded.")
                .typeStyle(.largeTitle).foregroundStyle(Color.labelPrimary).accessibilityAddTraits(.isHeader)
            Text("iMusic plays the FLAC, ALAC, WAV, AIFF, M4A and MP3 files you already own.")
                .typeStyle(.body).foregroundStyle(Color.labelSecondary)
            ActionButton(title: "Get Started", fillsWidth: true, action: next)
                .padding(.top, Spacing.s16)
                .accessibilityIdentifier(AccessibilityID.onboardingStart)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Covers and numbers that grow while the songs are read. Nobody has to wait for the end.
private struct ReadingPage: View {
    private struct Contents: Sendable {
        var totals: LibraryTotals
        var albums: [AlbumRow]
    }

    let finish: () -> Void
    @State private var live = Live<Contents>()
    @State private var attempt = 0
    @Environment(AppModel.self) private var model

    private var contents: Contents? { if case .ready(let value) = live.state { value } else { nil } }

    var body: some View {
        let isReading = model.scan != nil || model.isAddingFiles || model.isReadingMusicApp
        OnboardingPage(title: hasFailed ? "Your library can’t be read right now" : isReading || contents == nil ? "Reading your library" : "Your library is ready",
                       message: "Tags and artwork are read on this device. You can start listening now.") {
            VStack(spacing: Spacing.s20) {
                if hasFailed {
                    ActionButton(title: "Try Again", systemImage: "arrow.clockwise", kind: .neutral) { attempt += 1 }
                } else {
                    covers
                }
                if let scan = model.scan {
                    ProgressBanner(phase: scan, onRetry: { Task { await model.rescanAll() } })
                        .accessibilityIdentifier(AccessibilityID.scanProgress)
                } else if model.isAddingFiles {
                    ProgressView("Adding your files").frame(maxWidth: .infinity)
                } else if model.isReadingMusicApp {
                    ProgressView("Reading the Music app").frame(maxWidth: .infinity)
                }
                if !hasFailed { numbers }
            }
        } buttons: {
            let songs = contents?.totals.songs ?? 0
            ActionButton(title: songs > 0 ? "Start Listening" : "Open iMusic", systemImage: songs > 0 ? "play.fill" : nil, fillsWidth: true) {
                if songs > 0 { listen() } else { finish() }
            }
            .accessibilityIdentifier(AccessibilityID.onboardingListen)
        }
        .task(id: attempt) {
            await live.follow(model.store, isEmpty: { _ in false }) { store in
                Contents(totals: try await store.totals(), albums: Array(try await store.albums(sort: .recentlyAdded).prefix(12)))
            }
        }
    }

    private var hasFailed: Bool { if case .failed = live.state { true } else { false } }

    private var covers: some View {
        let albums = contents?.albums ?? []
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.s8), count: 4), spacing: Spacing.s8) {
            ForEach(0..<12, id: \.self) { place in
                Group {
                    if albums.indices.contains(place) {
                        ArtworkView(key: albums[place].artworkKey, title: albums[place].title)
                    } else {
                        RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Color.fillSecondary)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
            }
        }
        .accessibilityHidden(true)
    }

    private var numbers: some View {
        let totals = contents?.totals ?? LibraryTotals()
        return HStack {
            number(totals.songs, "Songs")
            number(totals.albums, "Albums")
            number(totals.artists, "Artists")
        }
        .padding(.vertical, Spacing.s12)
        .background { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Color.bgCard).elevation(.card) }
    }

    private func number(_ count: Int, _ name: LocalizedStringResource) -> some View {
        VStack(spacing: 0) {
            Text(count, format: .number).typeStyle(.stat).monospacedDigit().foregroundStyle(Color.labelPrimary)
            Text(name).typeStyle(.footnote).foregroundStyle(Color.labelSecondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func listen() {
        Task {
            if let songs = try? await model.store.songIDs(), !songs.isEmpty { model.player.play(songs, shuffled: false) }
            finish()
        }
    }
}

/// A title, something to read or choose, and buttons that stay at the bottom.
private struct OnboardingPage<Content: View, Buttons: View>: View {
    let title: LocalizedStringResource
    let message: LocalizedStringResource
    @ViewBuilder let content: Content
    @ViewBuilder let buttons: Buttons

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s24) {
                VStack(alignment: .leading, spacing: Spacing.s8) {
                    Text(title).typeStyle(.largeTitle).foregroundStyle(Color.labelPrimary).accessibilityAddTraits(.isHeader)
                    Text(message).typeStyle(.body).foregroundStyle(Color.labelSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                content
            }
            .padding(.horizontal, Spacing.s20)
            .padding(.top, Spacing.s40)
            .padding(.bottom, Spacing.s24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Spacing.s4) { buttons }
                .padding(.horizontal, Spacing.s20)
                .padding(.vertical, Spacing.s8)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .background(Color.bgPrimary)
        }
    }
}
