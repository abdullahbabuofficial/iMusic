import Foundation
import iMusicCore

/// Copies files the user picked, shared or sent with AirDrop into iMusic. Originals are never changed.
struct ImportService: Sendable {
    struct Report: Sendable, Equatable {
        var copied = 0
        var alreadyHere = 0
        var unsupported = 0
        var failed = 0
    }

    let store: LibraryStore
    let scanner: LibraryScanner
    let folder: URL

    @concurrent
    func importFiles(_ files: [URL]) async throws -> Report {
        let source = try await importedSource()
        let known = try await store.known(in: source.id)
        var sizes: [Int64: [String]] = [:]
        for item in known.files { sizes[item.file.size, default: []].append(item.file.path) }

        var report = Report()
        for file in files {
            try Task.checkCancellation()
            switch AudioFileKind(fileName: file.lastPathComponent) {
            case .ignored: continue
            case .unsupported:
                report.unsupported += 1
                continue
            case .playable: break
            }
            let hasAccess = file.startAccessingSecurityScopedResource()
            defer { if hasAccess { file.stopAccessingSecurityScopedResource() } }
            do {
                let size = Int64(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
                if try isHere(file, sameSize: sizes[size] ?? []) {
                    report.alreadyHere += 1
                    continue
                }
                let name = try copy(file)
                sizes[size, default: []].append(name)
                report.copied += 1
            } catch let error as CocoaError where error.code == .fileWriteOutOfSpace {
                throw SourceProblem.storageFull
            } catch {
                report.failed += 1
            }
        }
        if report.copied > 0 {
            await scanner.waitForRunningScan(of: source.id)
            await scanner.scanToEnd(source)
        }
        return report
    }

    private func importedSource() async throws -> SourceInfo {
        if let source = try await store.sources().first(where: { $0.kind == .imported }) { return source }
        return try await store.addSource(kind: .imported, name: "iMusic")
    }

    /// The same file only when size and every byte match.
    private func isHere(_ file: URL, sameSize paths: [String]) throws -> Bool {
        guard !paths.isEmpty else { return false }
        let hash = try Fingerprint.fullHash(of: file)
        return paths.contains { path in
            (try? Fingerprint.fullHash(of: folder.appending(path: path))) == hash
        }
    }

    /// Copies under a temporary name first, so a scan never sees half a file.
    private func copy(_ file: URL) throws -> String {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let part = folder.appending(path: ".\(UUID().uuidString).part")
        defer { try? manager.removeItem(at: part) }

        var readError: NSError?
        var copyError: (any Error)?
        NSFileCoordinator().coordinate(readingItemAt: file, options: .withoutChanges, error: &readError) { url in
            do { try manager.copyItem(at: url, to: part) } catch { copyError = error }
        }
        if let error = readError ?? copyError { throw error }

        let base = file.deletingPathExtension().lastPathComponent, type = file.pathExtension
        var name = file.lastPathComponent
        var number = 2
        while manager.fileExists(atPath: folder.appending(path: name).path) {
            name = "\(base) \(number).\(type)"
            number += 1
        }
        try manager.moveItem(at: part, to: folder.appending(path: name))
        return name
    }
}
