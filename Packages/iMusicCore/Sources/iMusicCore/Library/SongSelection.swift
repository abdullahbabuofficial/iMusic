import Foundation

/// The songs a person marked in a list. An action never touches a song that is not shown.
public struct SongSelection: Equatable, Sendable {
    public private(set) var ids: Set<UUID> = []

    public init() {}

    public var count: Int { ids.count }
    public var isEmpty: Bool { ids.isEmpty }
    public func contains(_ id: UUID) -> Bool { ids.contains(id) }

    public mutating func toggle(_ id: UUID) {
        if ids.remove(id) == nil { ids.insert(id) }
    }

    /// Marks every song of the list, or none when all are marked.
    public mutating func toggleAll(of shown: [UUID]) { ids = hasAll(of: shown) ? [] : Set(shown) }

    public func hasAll(of shown: [UUID]) -> Bool { !shown.isEmpty && shown.allSatisfy(ids.contains) }

    /// After a filter or a scan: a song that left the list is not marked any more.
    public mutating func keep(only shown: [UUID]) { ids.formIntersection(shown) }

    /// In the order of the list, which is the order they will play in.
    public func inOrder(of shown: [UUID]) -> [UUID] { shown.filter(ids.contains) }
}
