import Foundation
import SwiftData
final class NSFileCoordinator { struct O { static var withoutChanges: O {O()} }
 func coordinate(readingItemAt:URL, options:O, error: UnsafeMutablePointer<NSError?>?, byAccessor:(URL)->Void){} }
struct UbiStatus: Equatable { static var notDownloaded: UbiStatus {UbiStatus()} }
extension URLResourceKey { static var isUbiquitousItemKey:URLResourceKey{URLResourceKey(rawValue:"a")}; static var ubiquitousItemDownloadingStatusKey:URLResourceKey{URLResourceKey(rawValue:"b")} }
extension URLResourceValues { var isUbiquitousItem:Bool?{nil}; var ubiquitousItemDownloadingStatus:UbiStatus?{nil} }
struct BO { static var minimalBookmark:BO{BO()} }
extension URL { func startAccessingSecurityScopedResource()->Bool{true}; func stopAccessingSecurityScopedResource(){}
 init(resolvingBookmarkData:Data, bookmarkDataIsStale: inout Bool) throws { self.init(filePath:"") }
 func bookmarkData(options:BO) throws->Data{Data()} }
actor ArtworkStore { init(folder:URL){}; static func defaultFolder()->URL{URL(filePath:"")}; func save(_ d:Data)->String?{nil}; nonisolated func url(for key:String)->URL{URL(filePath:key)} }
extension LibraryDatabase { init(modelContainer: ModelContainer){ self.init(modelContext: ModelContext(modelContainer)) } }
extension URL { static var applicationSupportDirectory: URL { URL(filePath:"/x") } }
extension String { init(localized: String) { self = localized } }
