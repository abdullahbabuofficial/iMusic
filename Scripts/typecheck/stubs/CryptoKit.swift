@_exported import Foundation
public struct SHA256 { public struct Digest: Sequence, Sendable { public func makeIterator()->Array<UInt8>.Iterator{[UInt8]().makeIterator()} }
 public init(){}; public mutating func update(data:Data){}; public func finalize()->Digest{Digest()}; public static func hash(data:Data)->Digest{Digest()} }
