/// The questions of the first launch: which places hold music, asked one after the other.
/// iOS can show only one question or picker at a time.
public struct FirstRun: Equatable, Sendable {
    public enum Place: CaseIterable, Hashable, Sendable {
        case musicApp, folder, files
    }

    public enum Step: Equatable, Sendable {
        /// Show the question or picker of this place.
        case ask(Place)
        /// Music is coming in: show how far it is.
        case read
        /// Nothing was added. Stay, so the person can choose again.
        case choose
    }

    public var chosen: Set<Place>
    private var waiting: [Place] = []
    public private(set) var hasMusic = false

    public init(chosen: Set<Place> = [.musicApp, .folder]) { self.chosen = chosen }

    public var canContinue: Bool { !chosen.isEmpty }

    /// The person pressed Continue. What was added before is kept.
    public mutating func start() -> Step {
        waiting = Place.allCases.filter(chosen.contains)
        return next()
    }

    /// The place that was asked is done. A place that gave music is not asked again.
    public mutating func finished(_ place: Place, added: Bool) -> Step {
        if added {
            hasMusic = true
            chosen.remove(place)
        }
        return next()
    }

    /// Something went wrong and a message shows. The rest waits until Continue is pressed again.
    public mutating func stop() -> Step {
        waiting = []
        return .choose
    }

    private mutating func next() -> Step {
        if !waiting.isEmpty { return .ask(waiting.removeFirst()) }
        return hasMusic ? .read : .choose
    }
}
