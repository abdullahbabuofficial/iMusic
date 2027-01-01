@_exported import Foundation
public protocol PersistentModel: AnyObject, Hashable, Identifiable {}
public extension PersistentModel { static func ==(a:Self,b:Self)->Bool{a===b}; func hash(into h: inout Hasher){h.combine(ObjectIdentifier(self))} }
public final class Schema: @unchecked Sendable { public struct Version: Sendable { public init(_ a:Int,_ b:Int,_ c:Int){} }
 public init(versionedSchema: any VersionedSchema.Type){} }
public protocol VersionedSchema { static var models: [any PersistentModel.Type]{get}; static var versionIdentifier: Schema.Version {get} }
public enum MigrationStage {}
public protocol SchemaMigrationPlan { static var schemas: [any VersionedSchema.Type]{get}; static var stages:[MigrationStage]{get} }
public struct ModelConfiguration: Sendable { public struct G: Sendable { public static var none: G {G()} }
 public init(_ n:String?=nil, schema: Schema?=nil, isStoredInMemoryOnly: Bool=false, allowsSave: Bool=true, groupContainer: G, cloudKitDatabase: G){}
 public init(_ n:String?=nil, schema: Schema?=nil, url: URL, allowsSave: Bool=true, cloudKitDatabase: G){} }
public final class ModelContainer: Sendable { public init(for s: Schema, migrationPlan: (any SchemaMigrationPlan.Type)?=nil, configurations: ModelConfiguration...) throws {} }
public struct FetchDescriptor<T: PersistentModel> { public var predicate: Predicate<T>?; public var sortBy:[SortDescriptor<T>]; public var fetchLimit:Int?; public var fetchOffset:Int?; public var propertiesToFetch:[PartialKeyPath<T>]=[]; public var relationshipKeyPathsForPrefetching:[PartialKeyPath<T>]=[]
 public init(predicate: Predicate<T>?=nil, sortBy:[SortDescriptor<T>]=[]){self.predicate=predicate;self.sortBy=sortBy} }
public final class ModelContext { public init(_ c: ModelContainer){}
 public func insert<T:PersistentModel>(_ m:T){}; public func delete<T:PersistentModel>(_ m:T){}; public func save() throws {}
 public func fetch<T>(_ d: FetchDescriptor<T>) throws -> [T] {[]}; public func fetchCount<T>(_ d: FetchDescriptor<T>) throws -> Int {0}
 public func delete<T:PersistentModel>(model:T.Type, where p: Predicate<T>?=nil, includeSubclasses: Bool=true) throws {} }
@available(*, unavailable) extension ModelContext: Sendable {}
