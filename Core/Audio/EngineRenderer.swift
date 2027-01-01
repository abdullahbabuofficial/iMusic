import AVFAudio
import Dispatch
import iMusicCore

/// Plays on AVAudioEngine through one player node. Songs are joined and mixed before they reach
/// it, so a gapless join is two neighbouring samples, not two players started at the same time.
///
/// The actor runs on its own serial queue. Reading files happens in SongPipeline, so a slow drive
/// never delays Pause or Next.
actor EngineRenderer: AudioRendering {
    enum Output {
        case device
        /// Renders only when `render` asks. Needs no speaker and no audio session.
        case offline(sampleRate: Double)
    }

    /// Sound given to the player node in advance. Short, because an edit inside it costs a small break.
    private static let lead = 3.0
    /// Enough to start without running dry at once.
    private static let startLead = 2 * SongPipeline.chunkSeconds
    private static let offlineBlock: AVAudioFrameCount = 4_096

    private struct Waiting {
        let number: Int
        let chunk: SongPipeline.Chunk
        /// Sent after the chunk was heard.
        var events: [RenderEvent] = []
    }

    nonisolated let clock: PlaybackClock
    nonisolated let events: AsyncStream<RenderEvent>

    private let queue = DispatchSerialQueue(label: "player.engine", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let output: Output
    private let activateSession: @Sendable () throws -> Void
    private let listener: AsyncStream<RenderEvent>.Continuation

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var format: AVAudioFormat?
    private var configurationObserver: (any NSObjectProtocol)?

    /// The first one is heard now.
    private var loads: [RenderLoad] = []
    private var pipeline: SongPipeline?
    /// Rises with every change of the songs after the current one.
    private var listVersion = 0
    private var isTelling = false
    private var mix = MixSettings()
    /// Rises with every flush. Work that was asked for before it is thrown away.
    private var epoch = 0
    private var waiting: [Waiting] = []
    private var chunkNumber = 0
    private var announced: LoadID?
    private var fade: Task<Void, Never>?

    private var wantsToPlay = false
    /// The player node runs.
    private var isRunning = false
    private var isFetching = false
    /// The pipeline has nothing more.
    private var isComplete = false
    private var isStalled = false
    /// iOS stopped the engine, so the sound it held is gone.
    private var needsRefill = false
    private var offlineFramesLeft = 0

    /// - Parameter activateSession: runs on the engine's queue each time sound is about to start.
    init(output: Output = .device, time: PlayerTime = .system, activateSession: @escaping @Sendable () throws -> Void = {}) {
        self.output = output
        self.activateSession = activateSession
        clock = PlaybackClock(time: time)
        (events, listener) = AsyncStream.makeStream(of: RenderEvent.self)
    }

    // MARK: Commands

    nonisolated func start(_ loads: [RenderLoad], at seconds: Double, playing: Bool) {
        perform { $0.restart(loads, at: seconds, playing: playing) }
    }
    nonisolated func setUpcoming(_ loads: [RenderLoad], after current: LoadID) {
        perform { $0.replaceUpcoming(loads, after: current) }
    }
    nonisolated func play() { perform { $0.resume() } }
    nonisolated func pause() { perform { $0.halt() } }
    nonisolated func stop() { perform { $0.unload() } }
    nonisolated func setMix(_ mix: MixSettings) { perform { $0.change(mix) } }
    nonisolated func fadeOut(over seconds: Double) { perform { $0.startFade(seconds) } }
    nonisolated func cancelFade() { perform { $0.endFade() } }
    nonisolated func rebuild() {
        perform {
            $0.unload()
            $0.dropEngine()
        }
    }

    /// Keeps the order of the calls, which separate tasks would not promise.
    private nonisolated func perform(_ work: @escaping @Sendable (isolated EngineRenderer) -> Void) {
        queue.async { self.assumeIsolated { work($0) } }
    }

    private func restart(_ loads: [RenderLoad], at seconds: Double, playing: Bool) {
        flush()
        guard let first = loads.first else { return unload() }
        self.loads = loads
        wantsToPlay = playing
        clock.set(first.id, seconds: seconds, limit: seconds, isRunning: false)
        pipeline = SongPipeline(loads, at: seconds, mix: mix) { try AudioFileSource($0, rate: $1) }
        fetch()
    }

    private func replaceUpcoming(_ new: [RenderLoad], after current: LoadID) {
        guard let heard = loads.first else {
            // The last song ended while this call was on its way. After `stop` nothing starts again.
            if isComplete { restart(new, at: 0, playing: wantsToPlay) }
            return
        }
        var tail = new
        if heard.id != current {
            // The song ended while this call was on its way.
            guard let index = new.firstIndex(where: { $0.id == heard.id }) else {
                return restart(new, at: 0, playing: wantsToPlay)
            }
            tail = Array(new[(index + 1)...])
        }
        loads = [heard] + tail
        listVersion += 1
        tellPipeline()
    }

    /// One call at a time, and the last list always wins.
    private func tellPipeline() {
        guard !isTelling else { return }
        isTelling = true
        Task {
            var told = -1
            while told != listVersion, let pipeline {
                told = listVersion
                let wanted = loads, epoch = epoch
                let isPossible = await pipeline.setUpcoming(wanted)
                guard epoch == self.epoch, told == listVersion else { continue }
                if isPossible {
                    isComplete = false // it may have ended before the new songs came
                    fetch()
                } else if wanted.map(\.id) == loads.map(\.id) {
                    refill()
                } else {
                    told = -1 // a song ended meanwhile, so ask again with the shorter list
                }
            }
            isTelling = false
        }
    }

    private func resume() {
        guard !loads.isEmpty else { return }
        wantsToPlay = true
        if needsRefill { refill() } else { startIfReady() }
    }

    private func halt() {
        wantsToPlay = false
        clock.freeze()
        if isRunning {
            player?.pause()
            if engine?.isRunning == false { needsRefill = true }
            isRunning = false
        }
        isStalled = false
        engine?.pause()
        endFade()
    }

    private func unload() {
        flush()
        loads = []
        pipeline = nil
        wantsToPlay = false
        announced = nil
        clock.clear()
        engine?.pause()
        endFade()
    }

    private func change(_ new: MixSettings) {
        let old = mix
        mix = new
        guard !loads.isEmpty else { return }
        if old.matchesVolume != new.matchesVolume {
            refill() // the level is inside the samples
        } else if old.crossfade != new.crossfade {
            Task { await pipeline?.setCrossfade(new.crossfade) }
        }
    }

    // MARK: Flow

    private func flush() {
        epoch += 1
        player?.stop()
        waiting = []
        offlineFramesLeft = 0
        isRunning = false
        isFetching = false
        isComplete = false
        isStalled = false
        needsRefill = false
    }

    /// Makes the sound again from the point that is heard now.
    private func refill() {
        guard let heard = loads.first else { return }
        let position = clock.position()
        restart(loads, at: position?.load == heard.id ? position?.seconds ?? 0 : 0, playing: wantsToPlay)
    }

    private var bufferedSeconds: Double { waiting.reduce(0) { $0 + $1.chunk.duration } }

    private func fetch() {
        guard let pipeline, !isFetching, !isComplete else { return }
        guard bufferedSeconds < Self.lead else {
            Task { await pipeline.prepareNext() }
            return
        }
        isFetching = true
        let epoch = epoch, version = listVersion
        Task { accept(await pipeline.next(), epoch: epoch, version: version) }
    }

    private func accept(_ step: SongPipeline.Step, epoch: Int, version: Int) {
        guard epoch == self.epoch else { return }
        isFetching = false
        switch step {
        case .chunk(let chunk): schedule(chunk)
        case .finished(let id): sendWhenHeard(.finished(id))
        case .failed(let id, let problem): sendWhenHeard(.failed(id, problem))
        case .ended: isComplete = version == listVersion // otherwise new songs came since it was asked
        }
        guard epoch == self.epoch else { return } // the engine refused to start
        startIfReady()
        if isComplete, waiting.isEmpty { rest() }
        fetch()
    }

    private func schedule(_ chunk: SongPipeline.Chunk) {
        do {
            try prepareEngine(sampleRate: chunk.sampleRate)
        } catch {
            return refuse(chunk.load)
        }
        guard let player, let format, let buffer = chunk.samples.makeBuffer(format) else { return }
        chunkNumber += 1
        let number = chunkNumber, epoch = epoch
        waiting.append(Waiting(number: number, chunk: chunk))
        offlineFramesLeft += chunk.samples.count
        if waiting.count == 1, !isRunning { showPosition(isRunning: false) }
        var moment = AVAudioPlayerNodeCompletionCallbackType.dataPlayedBack
        if case .offline = output { moment = .dataRendered }
        player.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: moment) { [weak self] _ in
            self?.perform { $0.heard(number, epoch: epoch) }
        }
        if isStalled {
            isStalled = false
            showPosition(isRunning: true)
            listener.yield(.recovered(chunk.load))
            announce()
        }
    }

    private func startIfReady() {
        guard wantsToPlay, !isRunning, let first = waiting.first, isComplete || bufferedSeconds >= Self.startLead else { return }
        do {
            try activateSession()
            guard let engine, let player else { return }
            if !engine.isRunning { try engine.start() }
            player.play()
            isRunning = true
            clock.run(latency: latency)
            announce()
        } catch {
            refuse(first.chunk.load)
        }
    }

    private func heard(_ number: Int, epoch: Int) {
        guard epoch == self.epoch, waiting.first.map({ $0.number <= number }) == true else { return }
        while let first = waiting.first, first.number <= number {
            waiting.removeFirst()
            for event in first.events { send(event) }
        }
        if !waiting.isEmpty {
            showPosition(isRunning: isRunning)
            announce()
        } else if isComplete {
            rest()
        } else if isRunning, let load = loads.first {
            isStalled = true
            clock.freeze()
            listener.yield(.stalled(load.id))
        }
        fetch()
    }

    /// Everything was heard.
    private func rest() {
        clock.freeze()
        if isRunning { player?.stop() }
        isRunning = false
        engine?.pause()
    }

    private func refuse(_ load: LoadID) {
        // The next song can be the one that is refused. The player only knows the one that is heard.
        let heard = loads.first?.id ?? load, position = clock.position()
        unload()
        listener.yield(.refused(heard, at: position?.load == heard ? position?.seconds : nil))
    }

    private func sendWhenHeard(_ event: RenderEvent) {
        if waiting.isEmpty { send(event) } else { waiting[waiting.count - 1].events.append(event) }
    }

    /// A finished or failed song. The next one is heard from now on.
    private func send(_ event: RenderEvent) {
        if loads.first?.id == event.load { loads.removeFirst() }
        listener.yield(event)
    }

    private func announce() {
        guard let load = waiting.first?.chunk.load, load != announced else { return }
        announced = load
        listener.yield(.started(load))
    }

    /// Ties the clock to the start of the chunk that is heard now.
    private func showPosition(isRunning: Bool) {
        guard let chunk = waiting.first?.chunk else { return }
        clock.set(chunk.load, seconds: chunk.start, limit: chunk.start + chunk.duration, isRunning: isRunning)
    }

    // MARK: Engine

    private var latency: Double {
        guard case .device = output, let engine else { return 0 }
        return engine.outputNode.presentationLatency
    }

    private func prepareEngine(sampleRate: Double) throws {
        if engine == nil { try makeEngine() }
        guard let engine, let player, format?.sampleRate != sampleRate else { return }
        guard let new = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { throw TrackProblem.unsupported }
        engine.stop() // only right after a flush, because one pipeline keeps one rate
        engine.connect(player, to: engine.mainMixerNode, format: new)
        format = new
    }

    private func makeEngine() throws {
        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        if case .offline(let sampleRate) = output {
            guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { throw TrackProblem.unsupported }
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: Self.offlineBlock)
        }
        engine.attach(player)
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in self?.perform { $0.outputChanged() } }
        self.engine = engine
        self.player = player
        format = nil
    }

    private func dropEngine() {
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        configurationObserver = nil
        player = nil
        engine = nil
        format = nil
    }

    /// New headphones, a new speaker, or none. iOS has stopped the engine.
    private func outputChanged() {
        guard let engine, !engine.isRunning else { return }
        engine.connect(engine.mainMixerNode, to: engine.outputNode, format: nil)
        clock.freeze()
        isRunning = false
        needsRefill = true
        guard wantsToPlay else { return }
        let epoch = epoch
        Task {
            // When headphones were unplugged, the pause is on its way. Nothing may come out of the speaker first.
            try? await Task.sleep(for: .milliseconds(300))
            guard epoch == self.epoch, wantsToPlay, needsRefill else { return }
            refill()
        }
    }

    // MARK: Fade for the sleep timer

    private func startFade(_ seconds: Double) {
        fade?.cancel()
        fade = Task {
            let steps = max(1, Int(seconds / 0.05))
            for step in 1...steps {
                guard (try? await Task.sleep(for: .milliseconds(50))) != nil, !Task.isCancelled else { return }
                engine?.mainMixerNode.outputVolume = Float(pow(1 - Double(step) / Double(steps), 2))
            }
        }
    }

    private func endFade() {
        guard fade != nil else { return }
        fade?.cancel()
        fade = nil
        engine?.mainMixerNode.outputVolume = 1
    }

    // MARK: Offline

    /// Renders up to `frames` frames of what would be played. Shorter only when the songs end.
    func render(frames: Int) async throws -> StereoBlock {
        var result = StereoBlock()
        while result.count < frames {
            let block = min(Int(Self.offlineBlock), frames - result.count)
            guard isRunning, offlineFramesLeft >= block || isComplete else {
                if loads.isEmpty { break }
                try await Task.sleep(for: .milliseconds(1))
                continue
            }
            let count = min(block, offlineFramesLeft)
            guard count > 0 else { break }
            guard let engine, let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: Self.offlineBlock),
                  try engine.renderOffline(AVAudioFrameCount(count), to: buffer) == .success else { throw TrackProblem.damaged }
            offlineFramesLeft -= count
            result.append(StereoBlock(buffer))
        }
        return result
    }
}
