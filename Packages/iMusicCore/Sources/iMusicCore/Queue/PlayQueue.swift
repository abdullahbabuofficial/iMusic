import Foundation

/// The order songs play in: a plain value with no audio and no database.
///
/// Rules this type guarantees:
/// - Shuffle plays every song of the context once per round and never moves the current song.
/// - Turning shuffle off continues after the current song, in the original order.
/// - Repeat One repeats only when a song ends by itself. Skip still moves on.
/// - Play Next songs come before everything else, in the order they were added.
/// - Songs the user added play once. They do not come back in the next round.
/// - If every song fails to play, the queue stops instead of looping forever.
public struct PlayQueue: Equatable, Codable, Sendable {
    /// Previous restarts the song after this many seconds.
    public static let restartThreshold: Double = 3

    public private(set) var current: QueueItem?
    /// Oldest first.
    public private(set) var history: [QueueItem] = []
    public private(set) var upNext: [QueueItem] = []
    public private(set) var isShuffled = false
    public private(set) var repeatMode: RepeatMode = .off

    /// The started list in its original order. Used for shuffle off and repeat all.
    /// Songs taken from it always get a new identity, so a row is never in the queue twice.
    private var context: [QueueItem] = []
    private var failuresInARow = 0
    /// The next Repeat All round, drawn early so its first song can be prepared.
    private var nextRound: [QueueItem]?

    public init() {}

    public var isEmpty: Bool { current == nil }

    /// Every track the queue still refers to. After a restart, check these against
    /// the library and pass the missing ones to `removeTracks`.
    public var allTrackIDs: Set<UUID> {
        Set((context + history + upNext + [current].compactMap(\.self)).map(\.trackID))
    }

    // MARK: Starting

    /// Replaces the queue. An index outside the list starts at the nearest valid song.
    public mutating func start(
        _ trackIDs: [UUID],
        at index: Int = 0,
        shuffled: Bool,
        using random: inout some RandomNumberGenerator
    ) {
        context = trackIDs.enumerated().map {
            QueueItem(trackID: $0.element, origin: .context, position: $0.offset)
        }
        history = []
        upNext = []
        failuresInARow = 0
        nextRound = nil
        isShuffled = shuffled

        guard !context.isEmpty else {
            current = nil
            return
        }
        let start = min(max(index, 0), context.count - 1)
        current = context[start]
        if shuffled {
            var rest = context
            rest.remove(at: start)
            rest.fisherYatesShuffle(using: &random)
            upNext = rest
        } else {
            history = Array(context[..<start])
            upNext = Array(context[(start + 1)...])
        }
    }

    // MARK: Moving through the queue

    /// Whether Next has somewhere to go. With Repeat, the last song leads back to the first.
    public var canSkip: Bool { current != nil && (!upNext.isEmpty || (repeatMode != .off && !context.isEmpty)) }

    /// Moves to the next song and returns it.
    /// Returns `nil` when playback should stop. The last song then stays current.
    @discardableResult
    public mutating func advance(
        _ reason: AdvanceReason,
        using random: inout some RandomNumberGenerator
    ) -> QueueItem? {
        guard let playing = current else { return nil }

        failuresInARow = reason == .songFailed ? failuresInARow + 1 : 0

        if reason == .songFinished, repeatMode == .one {
            return playing
        }
        if upNext.isEmpty {
            // A full round of failures means nothing here can play.
            guard repeatMode != .off, !context.isEmpty, failuresInARow < context.count else {
                failuresInARow = 0
                return nil
            }
            upNext = nextRound ?? newRound(after: playing, using: &random)
            nextRound = nil
        }
        history.append(playing)
        current = upNext.removeFirst()
        return current
    }

    /// Goes back one song, or restarts the current one after three seconds.
    @discardableResult
    public mutating func goBack(elapsed: Double) -> QueueItem? {
        guard let playing = current else { return nil }
        guard elapsed <= Self.restartThreshold, let previous = history.popLast() else {
            return playing
        }
        upNext.insert(playing, at: 0)
        current = previous
        failuresInARow = 0
        return previous
    }

    /// Plays a song further down the list. Songs passed over move to the history.
    @discardableResult
    public mutating func jump(to id: QueueItem.ID) -> QueueItem? {
        guard let playing = current, let index = upNext.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        history.append(playing)
        history.append(contentsOf: upNext[..<index])
        current = upNext[index]
        upNext.removeSubrange(...index)
        failuresInARow = 0
        return current
    }

    /// The songs that will play after the current one if each ends by itself, in order.
    /// Call it after every change to the queue and give the result to the audio engine.
    /// It draws the next Repeat All round early when needed, so what is prepared is what plays.
    /// Repeat One returns the current song again and again.
    public mutating func upcoming(
        _ count: Int,
        using random: inout some RandomNumberGenerator
    ) -> [QueueItem] {
        guard let playing = current, count > 0 else { return [] }
        if repeatMode == .one { return Array(repeating: playing, count: count) }
        var songs = Array(upNext.prefix(count))
        if songs.count < count, repeatMode == .all, !context.isEmpty, failuresInARow < context.count {
            let round = nextRound ?? newRound(after: upNext.last ?? playing, using: &random)
            nextRound = round
            songs += round.prefix(count - songs.count)
        }
        return songs
    }

    // MARK: Editing

    public mutating func playNext(_ trackIDs: [UUID]) {
        let items = trackIDs.map { QueueItem(trackID: $0, origin: .playNext) }
        guard !startIfIdle(items) else { return }
        let end = upNext.lastIndex { $0.origin == .playNext }.map { $0 + 1 } ?? 0
        upNext.insert(contentsOf: items, at: end)
    }

    public mutating func addToEnd(_ trackIDs: [UUID]) {
        let items = trackIDs.map { QueueItem(trackID: $0, origin: .addedToEnd) }
        guard !startIfIdle(items) else { return }
        upNext.append(contentsOf: items)
    }

    /// For a drag on screen: IDs stay right when a song ends during the drag. `nil` means the end.
    public mutating func move(_ ids: [QueueItem.ID], before target: QueueItem.ID?) {
        let moving = upNext.filter { ids.contains($0.id) && $0.id != target }
        let movingIDs = Set(moving.map(\.id))
        upNext.removeAll { movingIDs.contains($0.id) }
        let index = target.flatMap { id in upNext.firstIndex { $0.id == id } } ?? upNext.count
        upNext.insert(contentsOf: moving, at: index)
    }

    /// Same meaning as SwiftUI's `onMove`: `destination` counts positions before the move.
    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let valid = source.filter { upNext.indices.contains($0) }
        guard !valid.isEmpty else { return }
        let target = min(max(destination, 0), upNext.count)
        let moving = valid.map { upNext[$0] }
        let before = valid.count { $0 < target }
        for index in valid.reversed() { upNext.remove(at: index) }
        upNext.insert(contentsOf: moving, at: target - before)
    }

    /// Removes places from the queue. Returns `true` when the current song changed.
    @discardableResult
    public mutating func remove(_ ids: Set<QueueItem.ID>) -> Bool {
        let places = history + upNext + [current].compactMap(\.self)
        let positions = Set(places.filter { ids.contains($0.id) }.compactMap(\.position))
        context.removeAll { item in item.position.map(positions.contains) ?? false }
        return drop { ids.contains($0.id) }
    }

    /// Removes every place of these tracks, for example after a delete from the library.
    /// Returns `true` when the current song changed.
    @discardableResult
    public mutating func removeTracks(_ trackIDs: Set<UUID>) -> Bool {
        context.removeAll { trackIDs.contains($0.trackID) }
        return drop { trackIDs.contains($0.trackID) }
    }

    /// Empties the list. With Repeat All on, only the current song keeps repeating.
    public mutating func clearUpNext() {
        upNext = []
        context = current.map { [$0.again()] } ?? []
        nextRound = nil
    }

    // MARK: Modes

    public mutating func setRepeatMode(_ mode: RepeatMode) {
        repeatMode = mode
        nextRound = nil
    }

    public mutating func setShuffled(_ on: Bool, using random: inout some RandomNumberGenerator) {
        guard on != isShuffled else { return }
        isShuffled = on
        nextRound = nil
        let first = upNext.filter { $0.origin == .playNext }
        let last = upNext.filter { $0.origin == .addedToEnd }
        var middle: [QueueItem]
        if on {
            middle = upNext.filter { $0.origin == .context }
            middle.fisherYatesShuffle(using: &random)
        } else {
            middle = contextAfterCurrent()
        }
        upNext = first + middle + last
    }

    // MARK: Private

    private mutating func startIfIdle(_ items: [QueueItem]) -> Bool {
        guard current == nil else { return false }
        guard let first = items.first else { return true }
        current = first
        upNext = Array(items.dropFirst())
        return true
    }

    private func newRound(
        after playing: QueueItem,
        using random: inout some RandomNumberGenerator
    ) -> [QueueItem] {
        var round = context.map { $0.again() }
        guard isShuffled else { return round }
        round.fisherYatesShuffle(using: &random)
        // Do not play the same song twice in a row across two rounds.
        if round.count > 1, round[0].position == playing.position {
            round.swapAt(0, Int.random(in: 1..<round.count, using: &random))
        }
        return round
    }

    /// The rest of the original list after the current song. When the current song was
    /// added by the user, the last song of the list that played is the starting point.
    private func contextAfterCurrent() -> [QueueItem] {
        let played = (history + [current].compactMap(\.self)).last { $0.origin == .context }
        let position = played?.position ?? -1
        return context.filter { ($0.position ?? -1) > position }.map { $0.again() }
    }

    private mutating func drop(where matches: (QueueItem) -> Bool) -> Bool {
        nextRound = nil
        history.removeAll(where: matches)
        upNext.removeAll(where: matches)
        guard let playing = current, matches(playing) else { return false }
        current = upNext.isEmpty ? nil : upNext.removeFirst()
        return true
    }
}

extension Array {
    /// Fisher-Yates: every order is equally likely.
    mutating func fisherYatesShuffle(using random: inout some RandomNumberGenerator) {
        guard count > 1 else { return }
        for last in stride(from: count - 1, to: 0, by: -1) {
            swapAt(last, Int.random(in: 0...last, using: &random))
        }
    }
}
