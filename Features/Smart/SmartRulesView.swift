import iMusicCore
import SwiftUI

/// Figma 26 and 69: a playlist that fills itself from rules.
struct SmartRulesView: View {
    private struct Line: Identifiable {
        let id = UUID()
        var condition: SmartRules.Condition
    }

    /// Nil makes a new playlist.
    let playlist: UUID?
    @State private var name = ""
    @State private var lines: [Line] = []
    @State private var match = SmartRules.Match.all
    @State private var order = SmartRules.Order.recentlyAdded
    @State private var limit: Int?
    @State private var found: Int?
    @State private var isReady = false
    @State private var hasFailed = false
    @State private var isSaving = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var rules: SmartRules { SmartRules(match: match, conditions: lines.map(\.condition), order: order, limit: limit) }
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            if playlist == nil {
                TextField("Playlist name", text: $name).submitLabel(.done).accessibilityIdentifier(AccessibilityID.newPlaylistName)
            }
            Section {
                if lines.count > 1 {
                    Picker("Songs must fit", selection: $match) {
                        Text("All rules").tag(SmartRules.Match.all)
                        Text("Any rule").tag(SmartRules.Match.any)
                    }
                }
                ForEach($lines) { $line in ConditionRow(condition: $line.condition) }
                    .onDelete { lines.remove(atOffsets: $0) }
                addMenu
            } header: {
                Text("Rules")
            } footer: {
                if lines.isEmpty {
                    Text("Add a rule to start.")
                } else if let found {
                    Text("Fits now: \(CountText.songs(found)). The playlist changes by itself when your library changes.")
                }
            }
            Section {
                Picker("Order", selection: $order) { ForEach(SmartRules.Order.allCases, id: \.self) { Text($0.title).tag($0) } }
                Picker("Limit", selection: $limit) {
                    Text("No limit").tag(Int?.none)
                    ForEach([25, 50, 100, 250], id: \.self) { Text(CountText.songs($0)).tag(Int?.some($0)) }
                }
            }
        }
        .disabled(!isReady)
        .overlay {
            if hasFailed {
                ErrorState(title: "These rules can’t be read right now", message: "The playlist stays as it is.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.bgPrimary)
            }
        }
        .navigationTitle(playlist == nil ? "New Smart Playlist" : "Edit Rules")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(!isReady || isSaving || lines.isEmpty || (playlist == nil && trimmed.isEmpty))
                    .accessibilityIdentifier(AccessibilityID.newPlaylistSave)
            }
        }
        .task {
            guard !isReady else { return }
            if let playlist {
                // Rules that can't be read must not be replaced by an empty form.
                guard let saved = try? await model.store.playlist(playlist)?.rules else { return hasFailed = true }
                lines = saved.conditions.map { Line(condition: $0) }
                match = saved.match
                order = saved.order
                limit = saved.limit
            }
            isReady = true
        }
        .task(id: Preview(conditions: lines.map(\.condition), match: match, limit: limit)) {
            guard !lines.isEmpty else { return found = nil }
            try? await Task.sleep(for: .milliseconds(200)) // while the person is still typing
            guard !Task.isCancelled else { return }
            let count = try? await model.store.songs(fitting: rules).count
            if !Task.isCancelled { found = count }
        }
    }

    private struct Preview: Equatable {
        var conditions: [SmartRules.Condition]
        var match: SmartRules.Match
        var limit: Int?
    }

    private var addMenu: some View {
        Menu {
            ForEach(Array(SmartRules.Condition.examples.enumerated()), id: \.offset) { _, example in
                Button(example.title) { lines.append(Line(condition: example)) }
                    .accessibilityIdentifier(AccessibilityID.ruleKind(String("\(example)".prefix { $0 != "(" })))
            }
        } label: {
            // The whole row opens the menu, not only the words.
            Label("Add Rule", systemImage: "plus")
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(.rect)
        }
        .accessibilityIdentifier(AccessibilityID.addRule)
        .settingsListRow()
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                if let playlist {
                    try await model.store.setRules(rules, playlist: playlist)
                    dismiss()
                } else {
                    let id = try await model.store.createSmartPlaylist(trimmed, rules: rules)
                    dismiss()
                    model.open(.playlist(id))
                }
            } catch {
                model.notice = "The playlist couldn’t be saved. Try again."
            }
        }
    }
}

/// One rule: what it asks, and the number or text to compare with.
private struct ConditionRow: View {
    @Binding var condition: SmartRules.Condition

    var body: some View {
        switch condition {
        case .losslessOrBetter, .hiRes, .neverPlayed, .favorite, .missingAlbumOrArtist:
            Text(condition.title).frame(minHeight: Spacing.touchTarget)
        case .codec(let codec):
            Picker(selection: Binding { codec } set: { condition = .codec($0) }) {
                ForEach(TrackCodec.allCases.filter { $0 != .other }, id: \.self) { Text($0.rawValue.uppercased()).tag($0) }
            } label: { Text(condition.title) }
        case .genre(let text): field(text) { .genre($0) }
        case .artist(let text): field(text) { .artist($0) }
        case .longerThan(let seconds): stepper(Int(seconds / 60), 1...60, "\(Int(seconds / 60)) minutes") { .longerThan(seconds: Double($0) * 60) }
        case .shorterThan(let seconds): stepper(Int(seconds / 60), 1...60, "\(Int(seconds / 60)) minutes") { .shorterThan(seconds: Double($0) * 60) }
        case .playedAtLeast(let times): stepper(times, 1...1_000, "\(times) times") { .playedAtLeast(times: $0) }
        case .addedWithin(let days): stepper(days, 1...730, "\(days) days") { .addedWithin(days: $0) }
        case .notPlayedFor(let days): stepper(days, 1...730, "\(days) days") { .notPlayedFor(days: $0) }
        case .releasedBetween(let first, let last):
            VStack(alignment: .leading) {
                Text(condition.title)
                Stepper(value: Binding { first } set: { condition = .releasedBetween(first: $0, last: max($0, last)) }, in: 1900...2100) { Text("From \(String(first))") }
                Stepper(value: Binding { last } set: { condition = .releasedBetween(first: min(first, $0), last: $0) }, in: 1900...2100) { Text("To \(String(last))") }
            }
        }
    }

    private func field(_ text: String, _ make: @escaping (String) -> SmartRules.Condition) -> some View {
        LabeledContent {
            TextField(text: Binding { text } set: { condition = make($0) }) { Text(condition.title) }.multilineTextAlignment(.trailing)
        } label: {
            Text(condition.title)
        }
    }

    private func stepper(_ value: Int, _ range: ClosedRange<Int>, _ shown: LocalizedStringResource, _ make: @escaping (Int) -> SmartRules.Condition) -> some View {
        Stepper(value: Binding { value } set: { condition = make($0) }, in: range) {
            VStack(alignment: .leading, spacing: 0) {
                Text(condition.title)
                Text(shown).typeStyle(.footnote).foregroundStyle(Color.labelSecondary)
            }
        }
    }
}

extension SmartRules.Condition {
    /// Every kind of rule, with a good first value.
    static let examples: [SmartRules.Condition] = [
        .favorite, .neverPlayed, .playedAtLeast(times: 5), .notPlayedFor(days: 90), .addedWithin(days: 30),
        .genre(""), .artist(""), .releasedBetween(first: 1990, last: 1999), .longerThan(seconds: 600), .shorterThan(seconds: 180),
        .losslessOrBetter, .hiRes, .codec(.flac), .missingAlbumOrArtist,
    ]

    var title: LocalizedStringResource {
        switch self {
        case .losslessOrBetter: "Lossless or better"
        case .hiRes: "Hi-Res"
        case .codec: "Format is"
        case .genre: "Genre is"
        case .artist: "Artist is"
        case .longerThan: "Longer than"
        case .shorterThan: "Shorter than"
        case .neverPlayed: "Never played"
        case .playedAtLeast: "Played at least"
        case .addedWithin: "Added in the last"
        case .notPlayedFor: "Not played for"
        case .releasedBetween: "Released between"
        case .favorite: "Is a favorite"
        case .missingAlbumOrArtist: "Album or artist is missing"
        }
    }
}

extension SmartRules.Order {
    var title: LocalizedStringResource {
        switch self {
        case .recentlyAdded: "Recently Added"
        case .title: "Title"
        case .artist: "Artist"
        case .mostPlayed: "Most Played"
        case .recentlyPlayed: "Recently Played"
        case .longest: "Longest First"
        }
    }
}
