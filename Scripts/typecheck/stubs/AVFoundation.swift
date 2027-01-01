@_exported import Foundation
public struct AudioStreamBasicDescription { public var mFormatID: UInt32=0, mFormatFlags: UInt32=0, mBitsPerChannel: UInt32=0; public var mSampleRate: Double=0 }
public let kAudioFormatFLAC: UInt32=1, kAudioFormatAppleLossless: UInt32=2, kAudioFormatMPEGLayer3: UInt32=3, kAudioFormatMPEG4AAC: UInt32=4, kAudioFormatMPEG4AAC_HE: UInt32=5, kAudioFormatMPEG4AAC_HE_V2: UInt32=6, kAudioFormatMPEG4AAC_LD: UInt32=7, kAudioFormatLinearPCM: UInt32=8
public let kAppleLosslessFormatFlag_16BitSourceData: UInt32=1, kAppleLosslessFormatFlag_20BitSourceData: UInt32=2, kAppleLosslessFormatFlag_24BitSourceData: UInt32=3, kAppleLosslessFormatFlag_32BitSourceData: UInt32=4
public final class CMFormatDescription { public var audioStreamBasicDescription: AudioStreamBasicDescription? {nil} }
public struct CMTime: Sendable { public var seconds: Double {0} }
public class AVPartialAsyncProperty<Root> {}
public final class AVAsyncProperty<Root, Value>: AVPartialAsyncProperty<Root> {}
public protocol Loading: AnyObject {}
public extension Loading { func load<T>(_ p: AVAsyncProperty<Self,T>) async throws -> T { fatalError() } }
public final class AVURLAsset: Loading, Sendable { public init(url:URL, options:[String:Any]?){}
 public func loadTracks(withMediaType:AVMediaType) async throws->[AVAssetTrack] {[]} }
public struct AVMediaType: Sendable { public static let audio=AVMediaType() }
public final class AVAssetTrack: Loading {}
public let AVURLAssetPreferPreciseDurationAndTimingKey=""
public extension AVPartialAsyncProperty where Root==AVURLAsset { static var isPlayable: AVAsyncProperty<Root,Bool>{fatalError()}; static var hasProtectedContent: AVAsyncProperty<Root,Bool>{fatalError()}; static var duration: AVAsyncProperty<Root,CMTime>{fatalError()}; static var metadata: AVAsyncProperty<Root,[AVMetadataItem]>{fatalError()}; static var lyrics: AVAsyncProperty<Root,String?>{fatalError()} }
public extension AVPartialAsyncProperty where Root==AVAssetTrack { static var formatDescriptions: AVAsyncProperty<Root,[CMFormatDescription]>{fatalError()}; static var estimatedDataRate: AVAsyncProperty<Root,Float>{fatalError()} }
public extension AVPartialAsyncProperty where Root==AVMetadataItem { static var stringValue: AVAsyncProperty<Root,String?>{fatalError()}; static var dataValue: AVAsyncProperty<Root,Data?>{fatalError()}; static var numberValue: AVAsyncProperty<Root,NSNumber?>{fatalError()} }
public struct AVMetadataIdentifier: Sendable {}
public final class AVMetadataItem: Loading { public static func metadataItems(from:[AVMetadataItem], filteredByIdentifier:AVMetadataIdentifier)->[AVMetadataItem]{[]} }
public extension AVMetadataIdentifier {
 static var commonIdentifierAlbumName: Self { Self() }
 static var commonIdentifierArtist: Self { Self() }
 static var commonIdentifierArtwork: Self { Self() }
 static var commonIdentifierCreationDate: Self { Self() }
 static var commonIdentifierTitle: Self { Self() }
 static var commonIdentifierType: Self { Self() }
 static var iTunesMetadataAlbum: Self { Self() }
 static var iTunesMetadataAlbumArtist: Self { Self() }
 static var iTunesMetadataArtist: Self { Self() }
 static var iTunesMetadataDiscCompilation: Self { Self() }
 static var iTunesMetadataDiscNumber: Self { Self() }
 static var iTunesMetadataLyrics: Self { Self() }
 static var iTunesMetadataReleaseDate: Self { Self() }
 static var iTunesMetadataSongName: Self { Self() }
 static var iTunesMetadataTrackNumber: Self { Self() }
 static var iTunesMetadataUserGenre: Self { Self() }
 static var id3MetadataAlbumTitle: Self { Self() }
 static var id3MetadataBand: Self { Self() }
 static var id3MetadataContentType: Self { Self() }
 static var id3MetadataLeadPerformer: Self { Self() }
 static var id3MetadataPartOfASet: Self { Self() }
 static var id3MetadataRecordingTime: Self { Self() }
 static var id3MetadataTitleDescription: Self { Self() }
 static var id3MetadataTrackNumber: Self { Self() }
 static var id3MetadataUnsynchronizedLyric: Self { Self() }
 static var id3MetadataYear: Self { Self() }
}

public struct AVMetadataKeySpace: Sendable { public static var id3: AVMetadataKeySpace { AVMetadataKeySpace() } }
extension AVMetadataItem {
    public class func identifier(forKey key: Any, keySpace: AVMetadataKeySpace) -> AVMetadataIdentifier? { nil }
}
public class AVAudioFormat { public var streamDescription: UnsafePointer<AudioStreamBasicDescription> { fatalError() }; }
public class AVAudioPCMBuffer {
    public init?(pcmFormat: AVAudioFormat, frameCapacity: UInt32) { nil }
    public var frameLength: UInt32 { 0 }
}
public class AVAudioFile { public var length: Int64 { 0 }; public var fileFormat: AVAudioFormat { fatalError() }; 
    public init(forReading url: URL) throws {}
    public var processingFormat: AVAudioFormat { AVAudioFormat() }
    public func read(into buffer: AVAudioPCMBuffer) throws {}
}
