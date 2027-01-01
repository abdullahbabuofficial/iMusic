import AVFAudio

/// Sets up the audio session and reports what iOS does to it.
final class AudioSessionController: Sendable {
    /// For one listener.
    let events: AsyncStream<SessionEvent>
    private let listener: AsyncStream<SessionEvent>.Continuation

    init() {
        (events, listener) = AsyncStream.makeStream(of: SessionEvent.self)
    }

    /// Call it once, at launch. It does not interrupt other apps.
    func start() {
        // Talks to another process, so it must not hold up the first screen. `activate` checks it again.
        Task.detached(priority: .userInitiated) { try? Self.configure() }
        // iOS 27 has new notifications for interruptions. Listening to both would resume a song twice.
        #if compiler(>=6.4) // Xcode 27. Pull requests are also built with Xcode 26, which does not know these names
        if #available(iOS 27, *) {
            listen(to: AVAudioSession.didBecomeInactiveNotification, Self.deactivation)
            listen(to: AVAudioSession.resumptionRecommendationNotification, Self.resumption)
        } else {
            listen(to: AVAudioSession.interruptionNotification, Self.interruption)
        }
        #else
        listen(to: AVAudioSession.interruptionNotification, Self.interruption)
        #endif
        listen(to: AVAudioSession.routeChangeNotification, Self.routeChange)
        listen(to: AVAudioSession.mediaServicesWereResetNotification) { _ in
            try? Self.configure() // a reset also forgets the category
            return .mediaServicesReset
        }
    }

    /// Runs just before sound starts, never on the main thread, because it can take a while.
    /// It stops the sound of other apps. iOS refuses it during a call.
    static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback { try configure() }
        try session.setActive(true)
    }

    /// Long-form audio: AirPlay takes it as music, and it keeps its own route.
    private static func configure() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
    }

    /// The observers live as long as the app.
    private func listen(to name: Notification.Name, _ event: @escaping @Sendable ([AnyHashable: Any]) -> SessionEvent?) {
        _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [listener] notification in
            if let event = event(notification.userInfo ?? [:]) { listener.yield(event) }
        }
    }

    // MARK: Reading the notifications

    @Sendable static func interruption(_ info: [AnyHashable: Any]) -> SessionEvent? {
        guard let type = (info[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init) else { return nil }
        guard type == .began else {
            let options = AVAudioSession.InterruptionOptions(rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            return .interruptionEnded(shouldResume: options.contains(.shouldResume))
        }
        let reason = (info[AVAudioSessionInterruptionReasonKey] as? UInt).flatMap(AVAudioSession.InterruptionReason.init)
        return reason == .routeDisconnected ? .outputRemoved : .interruptionBegan
    }

    @Sendable static func routeChange(_ info: [AnyHashable: Any]) -> SessionEvent? {
        let reason = (info[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
        return reason == .oldDeviceUnavailable ? .outputRemoved : nil
    }

    #if compiler(>=6.4)
    @available(iOS 27, *)
    @Sendable private static func deactivation(_ info: [AnyHashable: Any]) -> SessionEvent? {
        guard let context = info[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext,
              context.source == .system else { return nil }
        return context.interruptionContext?.reason == .routeDisconnected ? .outputRemoved : .interruptionBegan
    }

    @available(iOS 27, *)
    @Sendable private static func resumption(_ info: [AnyHashable: Any]) -> SessionEvent? {
        guard let context = info[AVAudioSession.resumptionContextKey] as? AVAudioSession.ResumptionContext else { return nil }
        return .interruptionEnded(shouldResume: context.recommendation == .shouldResume)
    }
    #endif
}
