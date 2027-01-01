import iMusicCore
import Observation
import SwiftUI

/// Loads a value from the library and keeps it current while its screen is open.
@MainActor @Observable
final class Live<Value: Sendable> {
    private(set) var state: ScreenState<Value> = .loading

    func follow(_ store: LibraryStore, isEmpty: @MainActor (Value) -> Bool, load: @MainActor (LibraryStore) async throws -> Value) async {
        let changes = await store.changes(latestOnly: true)
        await read(store, isEmpty, load)
        for await _ in changes {
            if Task.isCancelled { return }
            await read(store, isEmpty, load)
            // A scan sends many changes. Twice a second is enough.
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    private func read(_ store: LibraryStore, _ isEmpty: @MainActor (Value) -> Bool, _ load: @MainActor (LibraryStore) async throws -> Value) async {
        do {
            let value = try await load(store)
            guard !Task.isCancelled else { return }
            state = isEmpty(value) ? .empty : .ready(value)
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed(.interrupted)
        }
    }
}

/// A screen with the four states that every list has: loading, empty, ready and failed.
struct LiveContent<Value: Sendable, Content: View, Empty: View>: View {
    /// A new key loads again, for example after another sort order was chosen.
    var key = AnyHashable(0)
    var loading = LoadingRows.Shape.rows
    var isEmpty: @MainActor (Value) -> Bool = { _ in false }
    let load: @MainActor (LibraryStore) async throws -> Value
    @ViewBuilder let content: (Value) -> Content
    @ViewBuilder let empty: () -> Empty

    @State private var live = Live<Value>()
    @State private var attempt = 0
    @Environment(AppModel.self) private var model

    private struct Load: Hashable {
        var key: AnyHashable
        var attempt: Int
    }

    var body: some View {
        ZStack { // stays the same view in every state, so the task below is not started again
            switch live.state {
            case .loading:
                ScrollView { LoadingRows(shape: loading).padding(.horizontal, Spacing.s20) }.scrollDisabled(true)
            case .empty:
                empty().frame(maxHeight: .infinity)
            case .ready(let value):
                content(value)
            case .failed:
                ErrorState(title: "This can’t be shown right now", message: "Your music is safe.") { attempt += 1 }
                    .frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.bgPrimary)
        .task(id: Load(key: key, attempt: attempt)) { await live.follow(model.store, isEmpty: isEmpty, load: load) }
    }
}
