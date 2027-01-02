import Foundation
import iMusicCore
import Observation

/// The only owner of what is playing. Screens, the Lock Screen, CarPlay and widgets all call the
/// same actions here. The order of songs is decided by PlayQueue, the sound is made by the renderer.
///
/// Every start, seek and repeat has its own load ID. An event is used only when it names the load
/// that is current, so a late "finished" from an old song cannot skip the new one.
@MainActor @Observable
final class PlaybackController {
    struct UpcomingSong: Identifiable, Equatable, Sendable {
        /// The place in the queue. Use it to move, remove or jump.
        let id: QueueItem.ID
        let trackID: UUID
        /// Nil for a moment, until the library answers.
        var song: TrackRow?
    }

    enum SleepTimer: Equatable, Sendable { case minutes(Int), endOfSong }

    enum Message: Equatable, Sendable {
        /// One song was skipped. The title is empty when it is not known.
        case skipped(title: String, TrackProblem)
        /// No song in the queue can play. Playback stopped.
        case nothingPlays(TrackProblem)
        /// iOS did not allow sound, for example during a call.
        case cannotStart
    }

    enum PauseReason: Equatable { case user, interruption, outputRemoved, sleepTimer, audioReset }

    /// Songs given to the renderer after the current one.
    static let songsAhead = 5
    /// `upcoming` shows this many. Moving and removing work on the whole queue.
    static let upcomingLimit = 200
    static let sleepFade = 8.0
    static let saveInterval = 30.0

    // MARK: State for screens

    private(set) var current: TrackRow?
    private(set) var isPlaying = false
    /// Also true on the last song when Repeat is on.
    private(set) var canGoNext = false
    /// Sound stopped because the file is read too slowly.
    private(set) var isStalled = false
    private(set) var upcoming: [UpcomingSong] = []
    private(set) var upcomingCount = 0
    private(set) var repeatMode: RepeatMode = .off
    private(set) var isShuffled = false
    private(set) var message: Message?
    private(set) var sleepTimer: SleepTimer?
    /// For a timer in minutes.
    private(set) var sleepEndsAt: Date?
    private(set) var mix = MixSettings()

    /// True from the first song until the queue is emptied. `current` can follow a moment later.
    var hasSong: Bool { queueItem != nil }
    private(set) var queueItem: QueueItem?

    var duration: Double { current?.duration ?? 0 }

    /// Seconds into the song, worked out when it is read. Nothing is published while a song plays:
    /// read it in a TimelineView. A jump, pause or new song does publish.
    var elapsed: Double {
        _ = positionChanges
        guard isLoaded, let position = renderer.clock.position(), position.load == plan.first?.load else { return restPosition }
        return duration > 0 ? min(position.seconds, duration) : position.seconds
    }

    // MARK: Private state

    private struct Planned {
        let load = LoadID()
        let item: QueueItem
    }

    private var positionChanges = 0

    @ObservationIgnored private let renderer: any AudioRendering
    @ObservationIgnored private let files: any TrackURLProviding
    @ObservationIgnored private let library: any PlaybackLibrary
    @ObservationIgnored private let saved: any QueueSaving
    @ObservationIgnored private let time: PlayerTime

    @ObservationIgnored private var queue = PlayQueue()
    @ObservationIgnored private var random = SystemRandomNumberGenerator()
    /// What the renderer has, in order. The first one is the current song.
    @ObservationIgnored private var plan: [Planned] = []
    /// The renderer has `plan`. False after a restore, a stop or an audio reset.
    @ObservationIgnored private var isLoaded = false
    /// The position while the renderer has no answer.
    @ObservationIgnored private var restPosition = 0.0
    @ObservationIgnored private var pauseReason: PauseReason?
    /// Since `play` was called with a new list.
    @ObservationIgnored private var hasHeardSong = false
    /// Seconds heard of this playing before the last seek, and where the part after it began.
    @ObservationIgnored private var heardBefore = 0.0
    @ObservationIgnored private var heardFrom = 0.0

    @ObservationIgnored private var rows: [UUID: TrackRow] = [:]
    /// Asked for and not in the library.
    @ObservationIgnored private var unknownRows: Set<UUID> = []
    @ObservationIgnored private var rowSearch: Task<Void, Never>?
    @ObservationIgnored private var sleep: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var following: [Task<Void, Never>] = []

    init(renderer: any AudioRendering, files: any TrackURLProviding, library: any PlaybackLibrary,
         saved: any QueueSaving, time: PlayerTime = .system) {
        self.renderer = renderer
        self.files = files
        self.library = library
        self.saved = saved
        self.time = time
    }

    /// Starts listening to the renderer, the library and the audio session. Call it once.
    func follow(session: AsyncStream<SessionEvent>) {
        guard following.isEmpty else { return }
        let events = renderer.events, library = library
        following = [
            Task { [weak self] in for await event in events { self?.handle(event) } },
            Task { [weak self] in for await event in session { self?.handle(event) } },
            Task { [weak self] in for await change in await library.changes() { self?.handle(change) } },
        ]
    }

    // MARK: Playing

    /// Plays a list. Without an index it starts at the first song, or at any song when shuffled.
    /// - Parameter shuffled: nil keeps the setting.
    func play(_ trackIDs: [UUID], startingAt index: Int? = nil, shuffled: Bool? = nil) {
        guard !trackIDs.isEmpty else { return }
        let shuffled = shuffled ?? queue.isShuffled
        let start = index ?? (shuffled ? Int.random(in: trackIDs.indices, using: &random) : 0)
        queue.start(trackIDs, at: start, shuffled: shuffled, using: &random)
        hasHeardSong = false
        message = nil
        startCurrent(playing: true)
    }

    /// The same for a list on screen. Titles are there at once.
    func play(_ songs: [TrackRow], startingAt index: Int? = nil, shuffled: Bool? = nil) {
        for song in songs { rows[song.id] = song }
        play(songs.map(\.id), startingAt: index, shuffled: shuffled)
    }

    func toggle() { if isPlaying { pause() } else { resume() } }

    /// Safe to call twice: headphones and cars send Play in different ways.
    func resume() {
        guard queue.current != nil, !isPlaying else { return }
        pauseReason = nil
        message = nil
        isStalled = false
        setPlaying(true)
        if isLoaded {
            renderer.play()
            positionChanges += 1
        } else {
            load(at: restPosition)
        }
    }

    func pause() { pause(because: .user) }

    func next() {
        guard queue.current != nil else { return }
        if queue.advance(.userSkipped, using: &random) != nil {
            startCurrent(playing: isPlaying)
        } else {
            stopAtEnd()
        }
    }

    /// Goes back one song, or to the start of this one after three seconds.
    func previous() {
        guard queue.goBack(elapsed: elapsed) != nil else { return }
        startCurrent(playing: isPlaying)
    }

    func seek(to seconds: Double) {
        guard queue.current != nil else { return }
        let target = max(0, duration > 0 ? min(seconds, duration) : seconds)
        heardBefore += max(0, elapsed - heardFrom)
        heardFrom = target
        restPosition = target
        if isLoaded { load(at: target) } else { positionChanges += 1 }
        save()
    }

    // MARK: Queue

    func setShuffled(_ on: Bool) {
        queue.setShuffled(on, using: &random)
        queueChanged()
    }

    func setRepeatMode(_ mode: RepeatMode) {
        queue.setRepeatMode(mode)
        queueChanged()
    }

    /// With an empty queue the first song waits, paused.
    func playNext(_ trackIDs: [UUID]) { add { $0.playNext(trackIDs) } }
    func addToEnd(_ trackIDs: [UUID]) { add { $0.addToEnd(trackIDs) } }

    /// `nil` moves to the end.
    func move(_ ids: [QueueItem.ID], before target: QueueItem.ID?) {
        queue.move(ids, before: target)
        queueChanged()
    }

    /// For SwiftUI's `onMove`.
    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        queue.move(fromOffsets: source, toOffset: destination)
        queueChanged()
    }

    /// For a list that shows `shown` while songs go on ending: the drop keeps its meaning when the list
    /// changed during the drag, or shows only the start of a long queue.
    func move(_ places: IndexSet, to target: Int, in shown: [QueueItem.ID]) {
        let moved = places.map { shown[$0] }, waiting = queue.upNext.map(\.id)
        func stays(_ id: QueueItem.ID) -> Bool { !moved.contains(id) }
        let isWaiting = Set(waiting)
        let before = shown.dropFirst(target).first { stays($0) && isWaiting.contains($0) } ?? {
            // Below the last song that is shown: in front of the first one that is not.
            let visible = Set(shown)
            let next = waiting.lastIndex(where: visible.contains).map { waiting[($0 + 1)...] } ?? []
            return next.first(where: stays)
        }()
        move(moved.filter(isWaiting.contains), before: before)
    }

    func remove(_ ids: Set<QueueItem.ID>) { removed(currentChanged: queue.remove(ids)) }

    /// Plays a song further down the list.
    func jump(to id: QueueItem.ID) {
        guard queue.jump(to: id) != nil else { return }
        startCurrent(playing: true)
    }

    /// Empties Up Next. The current song plays on.
    func clear() {
        queue.clearUpNext()
        queueChanged()
    }

    // MARK: Settings

    func setMix(_ mix: MixSettings) {
        guard mix != self.mix else { return }
        self.mix = mix
        renderer.setMix(mix)
    }

    /// Nil turns it off. It ends by itself when the person pauses.
    func setSleepTimer(_ timer: SleepTimer?) {
        sleep?.cancel()
        sleep = nil
        sleepEndsAt = nil
        renderer.cancelFade()
        sleepTimer = timer
        sendUpcoming() // the last song before sleep has nothing after it
        guard case .minutes(let minutes) = timer else { return }
        let end = time.now() + Double(minutes) * 60
        sleepEndsAt = Date.now + Double(minutes) * 60
        sleep = Task { [weak self, time] in
            guard (try? await time.sleepUntil(end - Self.sleepFade)) != nil, !Task.isCancelled else { return }
            if self?.isPlaying == true { self?.renderer.fadeOut(over: Self.sleepFade) }
            guard (try? await time.sleepUntil(end)) != nil, !Task.isCancelled else { return }
            self?.sleepNow()
        }
    }

    func dismissMessage() { message = nil }

    // MARK: Saved queue

    /// Brings back the queue from the last launch, paused. Songs that left the library are dropped.
    func restore() async {
        guard let session = await saved.load() else { return }
        var restored = session.queue
        guard let existing = await library.existing(restored.allTrackIDs) else { return }
        let currentChanged = restored.removeTracks(restored.allTrackIDs.subtracting(existing))
        guard queue.isEmpty, !restored.isEmpty else { return } // the person was faster
        queue = restored
        restPosition = currentChanged ? 0 : max(0, session.position)
        heardFrom = restPosition // what came before was not heard now
        publish()
    }

    // MARK: Events

    func handle(_ event: RenderEvent) {
        guard isLoaded, event.load == plan.first?.load else { return } // from an older playing
        switch event {
        case .started:
            hasHeardSong = true
            positionChanges += 1
        case .finished:
            countPlay()
            songEnded()
        case .failed(_, let problem):
            songFailed(problem)
        case .stalled:
            isStalled = true
        case .recovered:
            isStalled = false
            positionChanges += 1
        case .refused(_, let position):
            restPosition = position ?? elapsed
            isStalled = false
            isLoaded = false
            plan = []
            setPlaying(false)
            message = .cannotStart
            positionChanges += 1
        }
    }

    func handle(_ event: SessionEvent) {
        switch event {
        case .interruptionBegan:
            if isPlaying { pause(because: .interruption) }
        case .interruptionEnded(let shouldResume):
            guard pauseReason == .interruption else { return }
            if shouldResume { resume() }
        case .outputRemoved:
            // It can arrive after the interruption that iOS sends for the same cable.
            if isPlaying || pauseReason == .interruption { pause(because: .outputRemoved) }
        case .mediaServicesReset:
            restPosition = elapsed
            isLoaded = false
            plan = []
            renderer.rebuild()
            renderer.setMix(mix)
            pauseReason = .audioReset
            setPlaying(false)
            positionChanges += 1
        }
    }

    func handle(_ change: LibraryChange) {
        switch change {
        case .tracks(let updated, let removedIDs):
            let gone = removedIDs.intersection(queue.allTrackIDs)
            if !gone.isEmpty { removed(currentChanged: queue.removeTracks(gone)) }
            refreshRows(updated)
        case .reloadEverything:
            unknownRows = []
            refreshRows(Set(rows.keys))
        case .playlists, .sources:
            break
        }
    }

    // MARK: Moving on

    private func songEnded() {
        guard sleepTimer != .endOfSong else {
            sleepTimer = nil
            queue.advance(.songFinished, using: &random)
            pauseReason = .sleepTimer
            unload()
            publish()
            return save()
        }
        moveOn(.songFinished)
    }

    private func songFailed(_ problem: TrackProblem) {
        message = .skipped(title: current?.title ?? "", problem)
        guard moveOn(.songFailed) == false else { return }
        // Repeat ends only when a whole round failed.
        if queue.repeatMode != .off || !hasHeardSong { message = .nothingPlays(problem) }
    }

    /// Returns false when the queue ended.
    @discardableResult
    private func moveOn(_ reason: AdvanceReason) -> Bool {
        guard let item = queue.advance(reason, using: &random) else {
            stopAtEnd()
            return false
        }
        plan.removeFirst()
        guard plan.first?.item.id == item.id else {
            startCurrent(playing: isPlaying)
            return true
        }
        // The renderer goes on by itself.
        resetPosition()
        publish()
        sendUpcoming()
        save()
        return true
    }

    /// The last song stays, at its start.
    private func stopAtEnd() {
        unload()
        publish()
        save()
    }

    private func unload() {
        renderer.stop()
        isLoaded = false
        plan = []
        resetPosition()
        setPlaying(false)
    }

    private func resetPosition() {
        restPosition = 0
        heardBefore = 0
        heardFrom = 0
        isStalled = false
        positionChanges += 1
    }

    private func countPlay() {
        // A song counts when it ends by itself and at least half of it was really heard.
        let heard = heardBefore + max(0, duration - heardFrom)
        // Right after a launch the length can still be unknown. Then only a song heard from its start counts.
        guard let id = queue.current?.trackID, duration > 0 ? heard >= duration / 2 : heardFrom == 0 else { return }
        let library = library
        Task { await library.countPlay(of: id) }
    }

    // MARK: Talking to the renderer

    /// Starts the queue's current song from its beginning.
    private func startCurrent(playing: Bool) {
        resetPosition()
        setPlaying(playing)
        if playing { pauseReason = nil }
        publish()
        load(at: 0)
        save()
    }

    /// Gives the current song a new load ID, so everything the renderer said before is out of date.
    private func load(at seconds: Double) {
        guard let item = queue.current else { return }
        let old = Array(plan.dropFirst())
        plan = [Planned(item: item)] + following(old)
        restPosition = seconds
        isLoaded = true
        isStalled = false
        positionChanges += 1
        renderer.start(plan.map(renderLoad), at: seconds, playing: isPlaying)
    }

    /// Tells the renderer what comes next, if that changed.
    private func sendUpcoming() {
        guard isLoaded, let first = plan.first else { return }
        let old = Array(plan.dropFirst()), new = following(old)
        guard old.map(\.load) != new.map(\.load) else { return }
        plan = [first] + new
        renderer.setUpcoming(new.map(renderLoad), after: first.load)
    }

    /// The songs after the current one. Those that stay in their place keep their load ID.
    private func following(_ old: [Planned]) -> [Planned] {
        guard sleepTimer != .endOfSong else { return [] }
        let items = queue.upcoming(Self.songsAhead, using: &random)
        let kept = zip(old, items).prefix { $0.item.id == $1.id }.map(\.0)
        return kept + items.dropFirst(kept.count).map { Planned(item: $0) }
    }

    private func renderLoad(_ planned: Planned) -> RenderLoad {
        let files = files, trackID = planned.item.trackID
        return RenderLoad(id: planned.load, trackID: trackID) {
            do throws(TrackProblem) {
                return .success(try await files.song(for: trackID))
            } catch {
                return .failure(error)
            }
        }
    }

    private func pause(because reason: PauseReason) {
        guard queue.current != nil else { return }
        pauseReason = reason // also while paused: Pause during a call means it stays paused
        if isPlaying {
            restPosition = elapsed // the renderer may have no answer later
            isStalled = false
            setPlaying(false)
            renderer.pause()
            positionChanges += 1
            save()
        }
        if reason == .user, sleepTimer != nil { setSleepTimer(nil) }
    }

    private func sleepNow() {
        sleep = nil
        sleepTimer = nil
        sleepEndsAt = nil
        pause(because: .sleepTimer)
    }

    private func setPlaying(_ playing: Bool) {
        guard playing != isPlaying else { return }
        isPlaying = playing
        saving?.cancel()
        guard playing else { return }
        saving = Task { [weak self, time] in
            while let next = self.map({ _ in time.now() + Self.saveInterval }) {
                guard (try? await time.sleepUntil(next)) != nil, !Task.isCancelled else { return }
                self?.savePosition()
            }
        }
    }

    // MARK: Publishing and saving

    private func add(_ change: (inout PlayQueue) -> Void) {
        let wasEmpty = queue.isEmpty
        change(&queue)
        if wasEmpty { resetPosition() }
        queueChanged()
    }

    private func removed(currentChanged: Bool) {
        if !currentChanged {
            queueChanged()
        } else if queue.current == nil {
            stopAtEnd()
        } else if isLoaded {
            startCurrent(playing: isPlaying)
        } else {
            resetPosition()
            queueChanged()
        }
    }

    private func queueChanged() {
        publish()
        sendUpcoming()
        save()
    }

    private func publish() {
        if queueItem != queue.current { queueItem = queue.current }
        if repeatMode != queue.repeatMode { repeatMode = queue.repeatMode }
        if isShuffled != queue.isShuffled { isShuffled = queue.isShuffled }
        upcomingCount = queue.upNext.count
        if canGoNext != queue.canSkip { canGoNext = queue.canSkip }
        showRows()
        findRows()
    }

    private func showRows() {
        let song = queue.current.flatMap { rows[$0.trackID] }
        if current != song { current = song }
        let list = queue.upNext.prefix(Self.upcomingLimit).map { UpcomingSong(id: $0.id, trackID: $0.trackID, song: rows[$0.trackID]) }
        if upcoming != list { upcoming = list }
    }

    private var shownTracks: Set<UUID> {
        Set(queue.upNext.prefix(Self.upcomingLimit).map(\.trackID) + [queue.current?.trackID].compactMap(\.self))
    }

    /// Asks the library for the titles that are not known yet, the current song first.
    private func findRows() {
        guard rowSearch == nil else { return } // it looks again when it is done
        let shown = shownTracks
        if rows.count > 5 * Self.upcomingLimit { rows = rows.filter { shown.contains($0.key) } }
        let missing = shown.subtracting(rows.keys).subtracting(unknownRows)
        guard !missing.isEmpty else { return }
        let first = queue.current.map(\.trackID).flatMap { missing.contains($0) ? [$0] : nil }
        let wanted = first ?? Array(missing)
        rowSearch = Task { [weak self, library] in
            let found = await library.rows(wanted)
            self?.received(found, for: wanted)
        }
    }

    private func received(_ found: [UUID: TrackRow], for wanted: [UUID]) {
        rowSearch = nil
        for id in wanted {
            rows[id] = found[id]
            if found[id] == nil { unknownRows.insert(id) } else { unknownRows.remove(id) }
        }
        showRows()
        findRows()
    }

    /// The old title stays on screen until the new one is here.
    private func refreshRows(_ ids: Set<UUID>) {
        unknownRows.subtract(ids)
        let changed = Array(ids.intersection(rows.keys))
        guard !changed.isEmpty else { return findRows() }
        Task { [weak self, library] in
            let found = await library.rows(changed)
            guard let self else { return }
            for (id, row) in found { rows[id] = row }
            showRows()
            findRows()
        }
    }

    private func save() { saved.save(SavedSession(queue: queue, position: elapsed)) }

    private func savePosition() {
        guard let item = queue.current else { return }
        saved.savePosition(elapsed, in: item.id)
    }
}
