import iMusicCore
import SwiftUI

/// Figma 34, 36 and 62.
struct SettingsView: View {
    @AppStorage(SettingKey.crossfade) private var crossfade = 0.0
    @AppStorage(SettingKey.matchesVolume) private var matchesVolume = false
    @AppStorage(SettingKey.theme) private var theme = Theme.system
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            Section("Library") {
                SettingsRow(title: "Music sources", systemImage: "folder", trailing: .value("")) { model.open(.sources) }
                SettingsRow(title: "Scan for new songs", systemImage: "arrow.clockwise") { Task { await model.rescanAll() } }
                SettingsRow(title: "Removed songs", systemImage: "trash", trailing: .value("")) { model.open(.removedSongs) }
            }
            Section {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Crossfade").typeStyle(.body)
                        Spacer()
                        Text(crossfade == 0 ? "Off, gapless" : "\(Int(crossfade)) seconds").typeStyle(.body).foregroundStyle(Color.labelSecondary)
                    }
                    .accessibilityHidden(true)
                    Slider(value: $crossfade, in: 0...12, step: 1) { Text("Crossfade") }
                        .tint(.accentFill)
                        .accessibilityValue(crossfade == 0 ? Text("Off, gapless") : Text("\(Int(crossfade)) seconds"))
                }
                .padding(.vertical, Spacing.s12)
                .settingsListRow()
                SettingsRow(title: "Match song volume", trailing: .toggle($matchesVolume))
            } header: {
                Text("Playback")
            } footer: {
                Text("Songs of one album always join without a gap. Match song volume works once a song was measured, which happens while it plays or charges.")
            }
            Section("Appearance") {
                Picker("Theme", selection: $theme) {
                    ForEach(Theme.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .frame(minHeight: 52)
                .settingsListRow()
            }
            Section {
                SettingsRow(title: "About iMusic", systemImage: "info.circle", trailing: .value("")) { model.open(.about) }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: crossfade) { apply() }
        .onChange(of: matchesVolume) { apply() }
    }

    private func apply() { model.player.setMix(MixSettings(crossfade: crossfade, matchesVolume: matchesVolume)) }
}

/// Figma 35.
struct SourcesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        LiveContent { store in
            try await store.storage()
        } content: { sources in
            List {
                ForEach(sources) { source in
                    FolderLine(name: source.displayName, detail: source.detail,
                               symbol: source.kind == .mediaLibrary ? "music.note.house" : source.kind == .imported ? "iphone" : "folder", isWarning: !source.isConnected)
                        .settingsListRow()
                }
                Button("Link a Folder", systemImage: "folder.badge.plus") { model.isPickingFolder = true }.frame(minHeight: 52).settingsListRow()
                if !sources.contains(where: { $0.kind == .mediaLibrary }) {
                    Button("Songs from the Music App", systemImage: "music.note.house") { model.connectMusicApp() }.frame(minHeight: 52).settingsListRow()
                }
            }
        } empty: {
            EmptyView()
        }
        .navigationTitle("Music Sources")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Songs that were taken out of the library. Their files were never deleted.
struct RemovedSongsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        LiveContent(isEmpty: { $0.isEmpty }) { store in
            try await store.removedSongs()
        } content: { songs in
            List(songs) { song in
                HStack(spacing: Spacing.s12) {
                    ArtworkView(key: song.artworkKey, title: song.title, cornerRadius: 7).frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(song.title).typeStyle(.bodyMedium).foregroundStyle(Color.labelPrimary)
                        Text(CountText.artist(song.artist)).typeStyle(.footnote).foregroundStyle(Color.labelSecondary)
                    }
                    Spacer()
                    Button("Restore") { Task { await model.attempt("The song couldn’t be restored. Try again.") { try await $0.restore([song.id]) } } }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Restore \(song.title)")
                }
                .frame(minHeight: 60)
                .libraryListRow()
            }
            .libraryList()
        } empty: {
            EmptyState(title: "No removed songs", message: "Songs you remove from the library can be restored here. Their files stay where they are.", systemImage: "trash")
        }
        .navigationTitle("Removed Songs")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Figma 85.
struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    var body: some View {
        List {
            LabeledContent("Version", value: version)
            Section("Your privacy") {
                Text("Your music stays on your devices. iMusic has no account, shows no ads, and sends nothing to anyone.")
            }
            Section("Your files") {
                Text("iMusic reads your music files and never changes, moves or deletes them. Edited tags are saved inside iMusic only.")
            }
        }
        .navigationTitle("About iMusic")
        .navigationBarTitleDisplayMode(.inline)
    }
}
