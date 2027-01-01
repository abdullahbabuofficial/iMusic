@_exported import Foundation
import Dispatch
// Linux has no DispatchSerialQueue. On Apple systems it comes from Dispatch.
public final class DispatchSerialQueue: SerialExecutor { public init(label: String, qos: DispatchQoS = .unspecified) {}
 public func async(execute work: @escaping @Sendable () -> Void) {}
 public func enqueue(_ job: UnownedJob) {}
 public func asUnownedSerialExecutor() -> UnownedSerialExecutor { UnownedSerialExecutor(ordinary: self) } }
public typealias AVAudioFrameCount = UInt32
public typealias AVAudioFramePosition = Int64
public class AVAudioFormat { public init?(standardFormatWithSampleRate: Double, channels: UInt32) {}; public var sampleRate: Double {0}; public var channelCount: UInt32 {0} }
public class AVAudioBuffer {}
public class AVAudioPCMBuffer: AVAudioBuffer { public init?(pcmFormat: AVAudioFormat, frameCapacity: AVAudioFrameCount) {}
 public var format: AVAudioFormat { fatalError() }; public var frameLength: AVAudioFrameCount = 0
 public var floatChannelData: UnsafePointer<UnsafeMutablePointer<Float>>? { nil } }
public class AVAudioFile { public init(forReading: URL) throws {}; public var processingFormat: AVAudioFormat { fatalError() }
 public var length: Int64 {0}; public var framePosition: Int64 = 0; public func read(into: AVAudioPCMBuffer, frameCount: AVAudioFrameCount) throws {} }
public enum AVAudioConverterInputStatus { case haveData, noDataNow, endOfStream }
public enum AVAudioConverterOutputStatus { case haveData, inputRanDry, endOfStream, error }
public class AVAudioConverter { public init?(from: AVAudioFormat, to: AVAudioFormat) {}; public var channelMap: [NSNumber] = []; public var downmix = false; public func reset() {}
 public func convert(to: AVAudioBuffer, error: UnsafeMutablePointer<NSError?>?, withInputFrom: (UInt32, UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer?) -> AVAudioConverterOutputStatus { .error } }
public class AVAudioNode {}
public class AVAudioMixerNode: AVAudioNode { public var outputVolume: Float = 1 }
public class AVAudioOutputNode: AVAudioNode { public var presentationLatency: Double {0} }
public enum AVAudioPlayerNodeCompletionCallbackType: Sendable { case dataConsumed, dataRendered, dataPlayedBack }
public struct AVAudioPlayerNodeBufferOptions: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue } }
public class AVAudioTime {}
public class AVAudioPlayerNode: AVAudioNode { public override init() {}; public func play() {}; public func pause() {}; public func stop() {}
 public func scheduleBuffer(_ b: AVAudioPCMBuffer, at: AVAudioTime?, options: AVAudioPlayerNodeBufferOptions = [], completionCallbackType: AVAudioPlayerNodeCompletionCallbackType, completionHandler: (@Sendable (AVAudioPlayerNodeCompletionCallbackType) -> Void)? = nil) {} }
public enum AVAudioEngineManualRenderingMode { case offline, realtime }
public enum AVAudioEngineManualRenderingStatus { case success, insufficientDataFromInputNode, cannotDoInCurrentContext, error }
public class AVAudioEngine { public init() {}; public var isRunning: Bool {false}; public var mainMixerNode: AVAudioMixerNode { fatalError() }; public var outputNode: AVAudioOutputNode { fatalError() }
 public var manualRenderingFormat: AVAudioFormat { fatalError() }
 public func attach(_ n: AVAudioNode) {}; public func connect(_ a: AVAudioNode, to: AVAudioNode, format: AVAudioFormat?) {}
 public func start() throws {}; public func pause() {}; public func stop() {}
 public func enableManualRenderingMode(_ m: AVAudioEngineManualRenderingMode, format: AVAudioFormat, maximumFrameCount: AVAudioFrameCount) throws {}
 public func renderOffline(_ n: AVAudioFrameCount, to: AVAudioPCMBuffer) throws -> AVAudioEngineManualRenderingStatus { .success } }
public extension Notification.Name { static let AVAudioEngineConfigurationChange = Notification.Name("c") }
public let AVAudioSessionInterruptionTypeKey = "t", AVAudioSessionInterruptionOptionKey = "o", AVAudioSessionInterruptionReasonKey = "r", AVAudioSessionRouteChangeReasonKey = "c"
public final class AVAudioSession: Sendable {
 public struct Category: Equatable, Sendable { public static let playback = Category() }
 public struct Mode: Sendable { public static let `default` = Mode() }
 public enum RouteSharingPolicy: Sendable { case `default`, longFormAudio }
 public enum InterruptionType: UInt, Sendable { case ended, began }
 public struct InterruptionOptions: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let shouldResume = InterruptionOptions(rawValue: 1) }
 public enum InterruptionReason: UInt, Sendable { case `default` = 0, builtInMicMuted = 2, routeDisconnected = 4 }
 public enum RouteChangeReason: UInt, Sendable { case unknown, newDeviceAvailable, oldDeviceUnavailable }
 public enum DeactivationSource: Int, Sendable { case app, system }
 public enum ResumptionRecommendation: Int, Sendable { case shouldResume, shouldNotResume }
 public class InterruptionContext { public var reason: InterruptionReason { .default } }
 public class DeactivationContext { public var source: DeactivationSource { .app }; public var interruptionContext: InterruptionContext? { nil } }
 public class ResumptionContext { public var recommendation: ResumptionRecommendation { .shouldResume } }
 public static func sharedInstance() -> AVAudioSession { AVAudioSession() }
 public var category: Category { .playback }
 public func setCategory(_ c: Category, mode: Mode, policy: RouteSharingPolicy) throws {}; public func setActive(_ on: Bool) throws {}
 public static let interruptionNotification = Notification.Name("i"), routeChangeNotification = Notification.Name("r"), mediaServicesWereResetNotification = Notification.Name("m")
 public static let didBecomeInactiveNotification = Notification.Name("d"), resumptionRecommendationNotification = Notification.Name("s")
 public static let deactivationContextKey = "d", resumptionContextKey = "s" }
