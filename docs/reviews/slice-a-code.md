# Slice a: code review

Reviewed commit `fde637d` on 2027-01-01. Scope: `App`, `Core`, `Features`, `DesignSystem`, `TestSupport`, `iMusicTests`, `iMusicUITests`, `project.yml`.

**Verdict:** two lines stop the build (1 and 2). Fix findings 3 to 6 before anyone trusts the library with real music. 13 findings in total.

## How this was checked

- **Compiled on Linux, Swift 6.3.2, Swift 6 mode:** everything in `Core` except `ArtworkStore`, plus `AppContainer`, `SongsModel`, `LibraryGrid`, `TestSupport` and `LibraryTests`. Debug and release for the app code. Apple's frameworks were replaced by small hand-written stand-ins, so this proves syntax, isolation, typed throws, `#Predicate` macros and calls into `iMusicCore`. It does not prove Apple's own signatures.
- **Read only:** `SongsView`, `RootView`, `IMusicApp`, `ArtworkStore`, `SmokeTests`, and the real `@Model`, `@ModelActor`, `#Index` and `#Unique` macros.
- **Nothing was run** on SwiftData, AVFoundation or a simulator. The Mac build still decides.
- CI uses Xcode 27.3, which has a newer compiler than the one used here.
- The fixes for 2 to 6 and 11, with their tests, compile against the same stand-ins. The same goes for the fix for 1. The other fixes were not compiled.

| # | Kind | Finding | Sure |
| --- | --- | --- | --- |
| 1 | Does not compile | `switch` inside `? :` in `MetadataReader` | Certain |
| 2 | Does not compile | `#expect(try await ...)` inside `measure` stops the whole unit test target | Very high |
| 3 | Wrong, lasting | A pulled-out drive or cancelled scan marks good songs as damaged for good | High |
| 4 | Loses history | Linking a folder again makes a new source when its bookmark no longer opens | High |
| 5 | Wrong | Songs imported during a scan do not appear | High |
| 6 | Wrong | Removing one copy of a song leaves the other copy hidden | Certain |
| 7 | Loses data | Covers are in Caches and are never made again | High |
| 8 | Test | Nothing checks the damaged file, and it copies another song's tags | High |
| 9 | Test | UI tests look for a row that is probably below the screen | Medium |
| 10 | Test | The Undo UI test passes even if Remove does nothing | High |
| 11 | Wrong | A removed song returns after its file is renamed | Certain |
| 12 | Wrong | MP3 compilations split into one album per singer | Medium |
| 13 | Minor | VoiceOver hears "Removed" before it happened, and only in English | High |

---

## 1. Does not compile

### 1. `Core/Library/MetadataReader.swift:75`

`depth = a ? b : switch ...` gives: "'switch' may only be used as expression in return, throw, or as the source of an assignment". **Certain:** the compiler reports it. Replace lines 74 to 82:

```swift
        if codec.isLossless, let stream {
            if stream.mBitsPerChannel > 0 {
                depth = Int(stream.mBitsPerChannel)
            } else {
                depth = switch stream.mFormatFlags {
                case kAppleLosslessFormatFlag_16BitSourceData: 16
                case kAppleLosslessFormatFlag_20BitSourceData: 20
                case kAppleLosslessFormatFlag_24BitSourceData: 24
                case kAppleLosslessFormatFlag_32BitSourceData: 32
                default: nil
                }
            }
        }
```

### 2. `iMusicTests/LibraryTests.swift:198`

The closure holds only the `#expect` macro, so the compiler decides it cannot throw. It then rejects the expanded code: "errors thrown from here are not handled". No unit test runs until this is fixed. **Very high:** reported by 6.3.2 with the real Testing library.

The comment on line 201 is also wrong. Two seconds for 200 of 10,000 rows would pass without an index. Replace lines 198 to 202:

```swift
        var first: TrackRow?
        let time = try await ContinuousClock().measure {
            first = try await lab.store.songs(SongQuery(limit: 200)).first
        }
        #expect(first?.title == "Song 0")
        // Only catches a very slow fetch. It does not prove that the index is used.
        #expect(time < .seconds(2))
```

---

## 2. Lost data and wrong behaviour

### 3. `Core/Library/LibraryScanner.swift:105-107`: good songs become "damaged" for good

`MetadataReader` turns every error into `.damaged`. When a drive is pulled out, or `cancel` is called, every song in the current batch fails. `apply` then saves `.damaged` with the file's current size and date, and clears its fingerprint. The next scan sees the same size and date and does not read the file again. The song says "This file is damaged" until its file changes.

**High.** The package confirms the last step: `ScanDiff` reports nothing to do for such a file. That AVFoundation throws on cancel is assumed. Replace line 107:

```swift
            // A cancelled scan or a pulled-out drive makes every read fail. That is not damage.
            try Task.checkCancellation()
            guard (try? folder.url.checkResourceIsReachable()) == true else { throw SourceProblem.folderNotConnected }
            // No fingerprint: the file could not even be opened. Leave it for the next scan.
            try await store.apply(patches.filter { $0.availability != .damaged || $0.fingerprint != nil }, to: source.id)
```

Test, which should fail today:

```swift
    @Test("A file that cannot be opened now is read by the next scan")
    func unreadable() async throws {
        let lab = try await Lab(songs: ["a01.flac"])
        let path = lab.folder.appending(path: "a01.flac").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
        _ = try await lab.scan()
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
        _ = try await lab.scan()
        #expect(try await lab.song("a01").availability == .ready)
    }
```

### 4. `Core/Library/FolderAccess.swift:59`: linking again can lose all history

The comment says that linking a folder again reconnects the same source. A source whose bookmark no longer opens is skipped, and that is exactly when a person links again. The app then adds a second source. Every song arrives as new, without favorites, play counts, edits or playlists. The app has no other way to reconnect.

**High** on the logic. Matching by folder name is not safe, because two drives can both have a "Music" folder. Compare the files instead. Replace line 59:

```swift
            guard let open = try? await self.open(source) else {
                guard try await holdsSongs(of: source, in: picked) else { continue }
                try await store.relink(source.id, bookmark: bookmark)
                var reconnected = source
                reconnected.bookmark = bookmark // the scan that follows opens this one
                return reconnected
            }
```

Add to `FolderAccess`:

```swift
    /// For a source whose bookmark no longer opens: most of its first 50 songs must be here, with the same size.
    private func holdsSongs(of source: SourceInfo, in folder: URL) async throws -> Bool {
        let sample = try await store.known(in: source.id).files.prefix(50)
        let found = sample.count { known in
            let url = folder.appending(path: known.file.path)
            return (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map { Int64($0) } == known.file.size
        }
        return found * 2 > sample.count
    }
```

A folder whose files were mostly changed still becomes a new source. A "Reconnect" button for a chosen source would cover that, but needs a design.

### 5. `Core/Library/ImportService.swift:51`: songs imported during a scan do not appear

`scanToEnd` joins a scan that is already running. If that scan listed the folder before the files were copied, it ends without them. The screen says they were added, but they only show after the next launch or import. This is easy to hit, because every launch starts a scan. **High.** Replace line 51:

```swift
        if report.copied > 0 {
            await scanner.waitForRunningScan(of: source.id)
            await scanner.scanToEnd(source)
        }
```

Add to `LibraryScanner`, above `cancel`:

```swift
    /// A scan that is already running may have listed the folder before the last change.
    func waitForRunningScan(of sourceID: UUID) async {
        if let task = running[sourceID]?.task { await task.value }
    }
```

### 6. `Core/Persistence/LibraryStore.swift:110` and `:128`: the other copy stays hidden

With two copies of a song, the lists hide the second one (`isPreferredCopy` is false). Removing the visible copy does not refresh that flag. The remaining song is then in no list until a later scan finds a change. Editing tags has the same fault. The contract says the flag is "updated after scans and edits". **Certain** from reading. Replace line 131, the last line of `finishRemovals`:

```swift
        guard !removed.isEmpty else { return }
        announce(.tracks(updated: [], removed: removed))
        try await refreshDuplicates()
```

And in `setEdits`:

```swift
        try await database.setEdits(edits, for: id)
        announce(.tracks(updated: [id], removed: []))
        try await refreshDuplicates()
```

Test, which should fail today:

```swift
    @Test("Removing the shown copy of a song shows the other copy")
    func removingOneCopy() async throws {
        let lab = try await Lab(songs: ["a01.flac", "a01-copy.flac"])
        _ = try await lab.scan()
        let shown = try #require(try await lab.store.songs().first)
        try await lab.store.requestRemoval(of: shown.id)
        try await lab.store.finishRemovals(olderThan: 0)
        #expect(try await lab.store.songs().count == 1)
    }
```

**Owner's choice:** after Remove, the second copy now appears in the list. If Remove should take every copy, that is a different rule and needs a decision.

### 7. `Core/Library/ArtworkStore.swift:14`: covers can disappear for good

Apple says iOS [may purge the caches directory](https://developer.apple.com/documentation/foundation/using-the-file-system-effectively) while the app is not running, so an app must be able to make those files again. This app cannot: the database keeps `artworkKey`, and a scan does not read an unchanged file again. Nothing shows covers yet, so changing it now is free. **High.**

```swift
    /// Not in Caches: iOS may empty that folder, and a scan does not read unchanged files again.
    static func defaultFolder() -> URL {
        URL.applicationSupportDirectory.appending(path: "Artwork", directoryHint: .isDirectory)
    }
```

This adds the covers to the person's iCloud backup. The alternative is to stay in Caches and read the file again when a cover is missing.

### 11. `Core/Persistence/LibraryDatabase.swift:81-84`: a removed song returns after a rename

`IgnoredFile.fingerprint` is saved but never used, so only the old path is skipped. The architecture review (finding 19) added that field "so a renamed file stays removed". **Certain** from reading. In `apply`, add after line 66:

```swift
        // A removed song stays away after a rename. Importing it again is a choice, so that brings it back.
        var removedFiles: Set<String> = []
        if source.kindRaw == SourceKind.linkedFolder.rawValue {
            removedFiles = Set(try modelContext.fetch(
                FetchDescriptor<IgnoredFile>(predicate: #Predicate { $0.sourceID == sourceID })
            ).compactMap(\.fingerprint))
        }
```

And add a branch before the final `else` on line 83:

```swift
            } else if let fingerprint = patch.fingerprint, removedFiles.contains(fingerprint) {
                continue
            } else {
```

The renamed file is read again on every scan, because it has no row. That is acceptable for a few files.

### 12. `Core/Library/MetadataReader.swift:120-122`: the MP3 compilation flag is not read

FLAC and M4A are covered, but MP3 files keep the flag in an ID3 frame named `TCMP`. Without it, a compilation with no album artist becomes one album per singer. **Medium:** the gap is certain, but whether AVFoundation returns that frame needs a real file. Add after line 122:

```swift
        if let compilation = AVMetadataItem.identifier(forKey: "TCMP", keySpace: .id3), await text(compilation) == "1" {
            result.tags.isCompilation = true
        }
```

Add an MP3 fixture made with `-metadata compilation=1` to test it.

### 13. `Features/Library/SongsView.swift:71`: the announcement is early and not translated

[`Announcement`](https://developer.apple.com/documentation/accessibility/accessibilitynotification/announcement) takes a plain `String`, so this text is never translated. It is also spoken before the removal, even if the removal fails. **High.**

```swift
    private func remove(_ song: TrackRow) {
        Task {
            await model.remove(song, keepsUndo: isVoiceOverOn || isSwitchControlOn)
            guard model.removed?.id == song.id else { return }
            AccessibilityNotification.Announcement(String(localized: "Removed \(song.title). Undo available.")).post()
        }
    }
```

With VoiceOver on, the Undo bar also has no Close button, although `SongsModel` says it stays "until it is closed". That needs a small design.

---

## 3. Tests that fail or prove nothing

### 8. `iMusicTests/LibraryTests.swift:69-76`: the damaged file is never checked

The test name promises that a damaged file is shown with its reason, but no line checks it. Two real problems hide behind this:

- `damaged.flac` starts with the header of `a02.flac`. The package's FLAC reader gives it the title "Second Light", the same album and 12 seconds. If it counts as ready, the app treats the two as copies of one song and may hide the good one. That would also break the `a02` UI tests.
- `MetadataReader` only checks headers. Whether AVFoundation rejects this file is unknown.

**High** that the test misses this. **Unknown** whether the app marks the file as damaged today. Add to the test:

```swift
        #expect(try await lab.song("damaged").availability == .damaged)
```

If it fails in CI, decode a little sound. In `MetadataReader.read`, add after line 37:

```swift
        guard canDecode(url) else { throw .damaged }
```

```swift
    /// A good header says nothing about the sound. Decoding a little finds most broken files.
    private static func canDecode(_ url: URL) -> Bool {
        guard let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4_096),
              (try? file.read(into: buffer)) != nil else { return false }
        return buffer.frameLength > 0
    }
```

Give the fixture its own tags in `Scripts/make-fixtures.sh:41`, then make the file again:

```bash
song .broken.flac 600 12 44100 "Broken Song" "Test Artist" "Broken Album" 1 Rock -c:a flac -sample_fmt s16
head -c 4000 "$OUT/.broken.flac" > "$OUT/damaged.flac"; head -c 20000 /dev/urandom >> "$OUT/damaged.flac"
rm "$OUT/.broken.flac"
```

### 9. `iMusicUITests/SmokeTests.swift:28` and `:49`: row `a02` is probably below the screen

A SwiftUI `List` only creates rows near the visible area. By the app's own sort order, "Second Light" is row 11 or 12. With a large title, an iPhone 17 probably shows about 11 rows, so `waitForExistence` can time out. iPad should pass. **Medium:** the order was computed, the row height is an estimate. Add a helper:

```swift
    /// Rows outside the screen do not exist for a UI test, so scroll to them.
    @MainActor private func scrollToRow(_ fileName: String, in app: XCUIApplication) -> XCUIElement {
        let song = row(fileName, in: app)
        for _ in 0..<6 where !song.exists { app.swipeUp() }
        return song
    }
```

Then use it in both tests:

```swift
    @MainActor func testScanFillsTheLibrary() {
        let app = launch()
        let first = row("aac", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 40))
        XCTAssertTrue(first.label.contains("AAC"), first.label)
        let song = scrollToRow("a02", in: app)
        XCTAssertTrue(song.exists)
        XCTAssertTrue(song.label.contains("Second Light"), song.label)
        XCTAssertTrue(song.label.contains("Lossless"), song.label)
    }

    @MainActor func testAccessibilityAudit() throws {
        let app = launch()
        XCTAssertTrue(row("aac", in: app).waitForExistence(timeout: 40))
        try app.performAccessibilityAudit()
    }
```

### 10. `iMusicUITests/SmokeTests.swift:40-44`: Undo passes even if Remove does nothing

The test never checks that the row went away, so the last line is true at once. **High.** Replace lines 40 to 44:

```swift
        app.buttons["Remove"].firstMatch.tap()
        let undo = app.buttons[AccessibilityID.undoButton]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(song.waitForNonExistence(timeout: 4))
        undo.tap()
        XCTAssertTrue(song.waitForExistence(timeout: 10))
```

Undo lasts only 6 seconds, which is tight on a slow CI machine. If this test becomes flaky, make the time longer under `-uiTest`.

---

## Checked, no change needed

- **`@State` is now a macro in Xcode 27.** Apple's [TN3211](https://developer.apple.com/documentation/technotes/tn3211-resolving-swiftui-source-incompatibilities-for-state-and-contentbuilder) says some views lose their automatic initializer. `SongsView` should keep its own, because `model` and `app` are not private. If Xcode reports a missing or private initializer there, write `init(model:app:)` by hand.
- **Names and signatures found in Apple's documentation:** all 26 metadata identifiers, both `ModelConfiguration` initializers, the `ModelContainer` initializer, and `alert` with a `LocalizedStringResource`.
- **Calls into `iMusicCore`:** everything used is public, with the right labels.
- **`ModelContext(container)` in the playlist test** keeps its container alive, [according to an Apple engineer](https://developer.apple.com/forums/thread/798061). Only `mainContext` does not.
- **Watch in the first CI run:** SwiftData can reject a predicate at run time even when it compiles. The two to watch are `!merges || $0.isPreferredCopy` and the `if let` in `finishRemovals`. The existing tests run both.
