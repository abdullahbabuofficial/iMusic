@_exported import Foundation
public final class UIImage: Sendable { public init?(contentsOfFile: String) {}; public init?(data: Data) {}; public var size: CGSize { .zero } }
public let MPMediaItemPropertyPersistentID = "id", MPMediaItemPropertyPlaybackDuration = "d", MPMediaItemPropertyTitle = "t", MPMediaItemPropertyArtist = "a", MPMediaItemPropertyAlbumTitle = "b", MPMediaItemPropertyArtwork = "w"
public let MPNowPlayingInfoPropertyMediaType = "m", MPNowPlayingInfoPropertyElapsedPlaybackTime = "e", MPNowPlayingInfoPropertyPlaybackRate = "r", MPNowPlayingInfoPropertyDefaultPlaybackRate = "f"
public enum MPNowPlayingInfoMediaType: UInt { case none, audio, video }
public enum MPMediaLibraryAuthorizationStatus { case notDetermined, denied, restricted, authorized }
public class MPMediaLibrary { public static func authorizationStatus() -> MPMediaLibraryAuthorizationStatus { .denied } }
public class MPMediaPredicate: Hashable { public static func == (a: MPMediaPredicate, b: MPMediaPredicate) -> Bool { a === b }; public func hash(into h: inout Hasher) {} }
public class MPMediaPropertyPredicate: MPMediaPredicate { public init(value: Any?, forProperty: String) {} }
public class MPMediaItem { public var assetURL: URL? { nil }; public var hasProtectedAsset: Bool { false } }
public class MPMediaQuery { public init(filterPredicates: Set<MPMediaPredicate>?) {}; public var items: [MPMediaItem]? { nil } }
public class MPMediaItemArtwork { public init(boundsSize: CGSize, requestHandler: @escaping (CGSize) -> UIImage) {}; public func image(at: CGSize) -> UIImage? { nil } }
public class MPNowPlayingInfoCenter { public static func `default`() -> MPNowPlayingInfoCenter { MPNowPlayingInfoCenter() }; public var nowPlayingInfo: [String: Any]? }
public enum MPRemoteCommandHandlerStatus { case success, commandFailed }
public enum MPShuffleType { case off, items, collections }
public enum MPRepeatType { case off, one, all }
public class MPRemoteCommandEvent {}
public class MPChangePlaybackPositionCommandEvent: MPRemoteCommandEvent { public var positionTime: Double { 0 } }
public class MPChangeShuffleModeCommandEvent: MPRemoteCommandEvent { public var shuffleType: MPShuffleType { .off } }
public class MPChangeRepeatModeCommandEvent: MPRemoteCommandEvent { public var repeatType: MPRepeatType { .off } }
public class MPRemoteCommand { public var isEnabled = true; @discardableResult public func addTarget(handler: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus) -> Any { 0 } }
public class MPChangeShuffleModeCommand: MPRemoteCommand { public var currentShuffleType = MPShuffleType.off }
public class MPChangeRepeatModeCommand: MPRemoteCommand { public var currentRepeatType = MPRepeatType.off }
public class MPRemoteCommandCenter { public static func shared() -> MPRemoteCommandCenter { MPRemoteCommandCenter() }
 public let playCommand = MPRemoteCommand(), pauseCommand = MPRemoteCommand(), stopCommand = MPRemoteCommand(), togglePlayPauseCommand = MPRemoteCommand(), nextTrackCommand = MPRemoteCommand(), previousTrackCommand = MPRemoteCommand()
 public let skipForwardCommand = MPRemoteCommand(), skipBackwardCommand = MPRemoteCommand(), changePlaybackPositionCommand = MPRemoteCommand()
 public let changeShuffleModeCommand = MPChangeShuffleModeCommand(), changeRepeatModeCommand = MPChangeRepeatModeCommand() }
