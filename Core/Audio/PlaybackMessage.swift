import Foundation
import iMusicCore

extension PlaybackController.Message {
    /// One short line for the screen and for VoiceOver.
    var text: String {
        switch self {
        case .skipped("", let problem):
            String(localized: "A song was skipped. \(problem.reason)")
        case .skipped(let title, let problem):
            String(localized: "“\(title)” was skipped. \(problem.reason)")
        case .nothingPlays(let problem):
            String(localized: "Playback stopped. \(problem.reason)")
        case .cannotStart:
            String(localized: "iMusic can’t play right now. Another app or a call is using the sound.")
        }
    }
}

private extension TrackProblem {
    var reason: String {
        switch self {
        case .damaged: String(localized: "The file is damaged.")
        case .notDownloaded: String(localized: "The file is in iCloud and not on this iPhone.")
        case .sourceMissing: String(localized: "The file or its folder can’t be found.")
        case .unsupported: String(localized: "iPhone can’t play this format.")
        case .copyProtected: String(localized: "The song is copy protected.")
        }
    }
}
