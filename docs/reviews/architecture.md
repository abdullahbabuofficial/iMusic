# iMusic plan: architecture review

Reviewed `/home/claude/imusic/docs/PLAN.md` on 2027-01-01. Line numbers refer to that file.

**Verdict:** the overall shape is right (one player, one writer, IDs between actors). Fix findings 1 to 6 before slice a. Each one changes a stored model or a core contract.

**What was checked and how**

- **Compiled and tested:** the package additions (Swift 6.3.2 on Linux, Swift 6 mode, 64 tests passing). The player contract in finding 3 was type-checked only.
- **Shown to fail by running it:** the `elapsed` contract (finding 3), default main-actor isolation (finding 9, with a plain class in place of a real `@Model`), and the package gaps in findings 2, 6 and 18.
- **Not run:** anything using SwiftData or AVFoundation. There is no Xcode here, so those fixes rest on Apple documentation and the linked sources, and need a build on the Mac.

| # | Severity | Finding |
| --- | --- | --- |
| 1 | Blocker | `#Unique` silently overwrites favorites, play counts and IDs |
| 2 | Blocker | The plan's `PlayQueue` cannot obey its own rules (mostly fixed in the new package) |
| 3 | Blocker | The player contract does not compile, and late events can skip songs |
| 4 | Blocker | Removing a song leaves playlist entries pointing at nothing |
| 5 | Blocker | The library database should not be in the App Group |
| 6 | Important | Renames and partial listings have no rule |
| 7 | Important | No versioned schema in the first build, and `Codable` structs inside models |
| 8 | Important | Edited tags cannot be sorted, searched or grouped |
| 9 | Important | Default Xcode settings make the models main-actor only |
| 10 | Important | `LibraryStore` can run on the main thread |
| 11 | Important | No contract for how screens read or hear about changes |
| 12 | Important | Scan results can overwrite newer user actions |
| 13 | Important | Folder access has no owner, and relinking can lose history |
| 14 | Important | Music app songs do not fit the `Track` model |
| 15 | Important | The duplicate rule drops files and rehashes them on every scan |
| 16 | Important | Albums split or merge wrongly |
| 17 | Important | The queue is never saved |
| 18 | Minor | The `sortTitle` index is not used by a default sort |
| 19 | Minor | Undo and delete do not survive a crash |
| 20 | Minor | Wide rows, endless play events, artwork loss, long scans |

---

## Blockers

### 1. `#Unique` silently overwrites user data (lines 133, 145, 191, 203)

**What breaks.** A collision on a `#Unique` key is not an error. SwiftData [turns the insert into an update](https://developer.apple.com/videos/play/wwdc2023/10195/) of the stored row. If the scanner inserts a new `Track` whose `locationKey` already exists, the new values win: a fresh `id`, `isFavorite = false`, `playCount = 0`. The queue, widgets and play history then hold an ID that no longer exists. `Album` and `Artist` have the same problem through `matchKey`.

**Replace** the constraint lines, and add the rule:

```swift
// Track
#Unique<Track>([\.id])
#Index<Track>([\.locationKey], [\.sortTitle], [\.addedAt], [\.lastPlayedAt], [\.playCount],
              [\.fingerprint], [\.duplicateKey], [\.availabilityRaw])
// Album and Artist
#Unique<Album>([\.id])      #Index<Album>([\.matchKey], [\.sortTitle])
#Unique<Artist>([\.id])     #Index<Artist>([\.matchKey], [\.sortName])
```

> Nothing is inserted before it is looked up. Each batch first fetches existing rows by `locationKey` (or `matchKey`), changes those in place, and inserts only what is absent. A slice a test rescans a library with favorites and play counts and checks that every ID and count is unchanged.

With a plain index, a bug produces a visible duplicate that can be repaired. With `#Unique`, it destroys data quietly. CloudKit also [cannot enforce unique attributes](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices), so this keeps iCloud sync possible later.

### 2. The plan's `PlayQueue` cannot obey its own rules (lines 272 to 291)

**What breaks.**

- "Turning shuffle off continues in the original order" needs the original order. The struct stores only `current`, `history` and `upNext`.
- At the end of a shuffled round with Repeat All, `advance` must reshuffle, but `peekNext()` has no random source. The renderer cannot prepare the next song, so that join is not gapless.
- With Repeat All and every file broken, nothing stops the loop.
- `move(from: IndexSet, to: Int)` uses offsets, which go stale if a song ends during a drag. The matching array method also [comes from SwiftUI](https://forums.swift.org/t/mutablecollection-move-fromoffsets-cannot-be-called-without-importing-swiftui/59483), so a pure package cannot call it.

**State of the code.** `Packages/iMusicCore` was being written during this review. It already keeps the original order and stops when every song fails. Two gaps remain: `peekNext()` returns `nil` at the end of a shuffled Repeat All round (confirmed by running it), and moving still uses offsets.

**Replace** the plan's `PlayQueue` block with the package's public API, and replace `peekNext()` with:

```swift
/// The song `advance(.songFinished)` will return. Call it after every change to the queue.
public mutating func prepareNext(using random: inout some RandomNumberGenerator) -> QueueItem? {
    guard let playing = current else { return nil }
    if repeatMode == .one { return playing }
    if let next = upNext.first { return next }
    guard repeatMode == .all, !context.isEmpty, failuresInARow < context.count else { return nil }
    let round = nextRound ?? newRound(after: playing, using: &random)
    nextRound = round                                   // new: private var nextRound: [QueueItem]?
    return round.first
}
public mutating func move(_ ids: [QueueItem.ID], before target: QueueItem.ID?)   // nil: to the end
```

`advance` uses `nextRound` when it exists. Start, shuffle, repeat and remove clear it. With this change, the prepared song and the played song agreed over 50 steps, shuffled and not.

### 3. The player contract does not compile, and late events can skip songs (lines 297 to 328)

**What breaks.**

- `elapsed` is a synchronous getter on the main actor, but the clock is inside `AudioRendering: Actor`. The compiler rejects it: "actor-isolated property 'elapsed' can not be referenced from the main actor".
- `RenderEvent` is left undefined. Without an ID, a "finished" event from song A that arrives after the user taps Next advances the queue twice.
- `togglePlayPause()` and `next()` are synchronous, so each must start its own `Task`. Separate tasks have no guaranteed order, so a quick pause then play can arrive reversed.
- `PlaybackPhase` holds a track ID. The same song twice in a row, which the plan allows, produces no visible change.

**Replace** the protocol, and define the types the plan left out:

```swift
struct LoadToken: Hashable, Sendable { let value: UInt64 }      // new for every load, even the same song

struct PlayableItem: Sendable {
    let token: LoadToken
    let queueItemID: UUID
    let trackID: UUID
    let url: URL
    let lease: FolderLease?                                      // finding 13
    let gain: Double                                             // Match Song Volume, dB
}
struct PlaybackClock: Equatable, Sendable {                      // sent on start, pause, seek and join only
    var token: LoadToken
    var position: Double
    var hostTime: Double
    var rate: Double
    func elapsed(at now: Double) -> Double { max(0, position + (now - hostTime) * rate) }
}
enum RenderEvent: Sendable {
    case clock(PlaybackClock)
    case joined(from: LoadToken, to: LoadToken)                  // the gapless join was heard
    case finished(LoadToken)
    case failed(LoadToken, TrackProblem)
}
protocol AudioRendering: Actor {
    nonisolated var events: AsyncStream<RenderEvent> { get }     // one reader: PlaybackController
    func load(_ item: PlayableItem, at seconds: Double, playing: Bool) async throws(TrackProblem)
    func prepareNext(_ item: PlayableItem?) async
    func setPlaying(_ playing: Bool) async
    func seek(to seconds: Double, token: LoadToken) async throws(TrackProblem)
    func setTransition(_ transition: Transition) async
}
```

In `PlaybackController`, replace `var elapsed: Double { get }` with:

```swift
private(set) var clock: PlaybackClock?
func elapsed(at now: Double) -> Double { clock?.elapsed(at: now) ?? 0 }   // drawn with TimelineView
```

**Rules to add:** events whose token is not current are ignored. All renderer calls go through one `AsyncStream` of commands read by one task, and a queued load with an old token is skipped. `PlaybackPhase` carries the `QueueItem`, not a track ID. This version type-checks in Swift 6 mode.

**Renderer API.** `requestMediaDataWhenReady` is [deprecated in iOS 27](https://developer.apple.com/documentation/avfoundation/avsamplebufferaudiorenderer/requestmediadatawhenready(on:using:)). Its async replacement, [`Receiver`](https://developer.apple.com/documentation/avfoundation/avsamplebufferaudiorenderer/receiver), exists only from iOS 27. With an iOS 26 minimum, hide the choice behind a small internal `SampleSink` protocol, and run the engine test on both systems.

### 4. Removing a song leaves playlist entries pointing at nothing (line 227)

**What breaks.** `PlaylistEntry.track` has no inverse on `Track`. SwiftData's default store is Core Data, and Apple's Core Data guide says that without an inverse [you must clean up the relationship yourself](https://developer.apple.com/library/ios/DOCUMENTATION/Cocoa/Conceptual/CoreData/TroubleshootingCoreData.html) after a delete. Otherwise, opening a playlist that held the removed song touches a row that is gone, which usually crashes.

**Add** to `Track`:

```swift
@Relationship(deleteRule: .cascade, inverse: \PlaylistEntry.track) var playlistEntries: [PlaylistEntry]
```

Add a slice a test: put a song in two playlists, remove it, save, reopen the store, and read both playlists.

### 5. Keep the library database out of the App Group (lines 49, 423)

**What breaks.**

- iOS [kills an app that holds a SQLite lock when it is suspended](https://developer.apple.com/documentation/xcode/sigkill) (`0xdead10cc`). Experienced developers report this [for databases in a shared container](https://inessential.com/2020/02/13/how_we_fixed_the_dreaded_0xdead10cc_cras.html) and advise not sharing them. iMusic writes play counts just as playback stops, which is when it gets suspended.
- Two processes could also open and migrate the same store.
- Adding the App Group entitlement is enough to cause this. By default, SwiftData [places the store in the group container and copies an existing one there](https://developer.apple.com/documentation/coredata/adopting-swiftdata-for-a-core-data-app).

**Replace** line 49 with:

> SwiftData holds the library in the app's own Application Support folder. Only the app opens it. After a change, the app writes a small `WidgetSnapshot` JSON file and a few thumbnails to the App Group, then reloads the widgets. Widget buttons use `AudioPlaybackIntent`, which [runs in the app's process](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities). The Share Sheet extension only copies files to an `Inbox` folder in the App Group, and the app imports them.

```swift
let config = ModelConfiguration("Library", schema: schema, url: libraryURL, cloudKitDatabase: .none)
// libraryURL: Application Support/Library/iMusic.store. An explicit URL avoids the automatic group location.
```

---

## Important

### 6. Renames and partial listings have no rule (lines 155, 252, 377)

**What breaks.**

- The plan tests for renamed files but never says how to recognize one. `contentHash` cannot do it: it is "filled when needed", and once the old path is gone there is nothing left to hash. Without a rule, a renamed song arrives as new, with no favorites, plays or playlists.
- If a drive disconnects halfway through a listing, every file not yet seen looks gone.
- `fileResourceIdentifier` is no way out: it [does not survive a restart](https://developer.apple.com/documentation/foundation/urlresourcevalues/fileresourceidentifier).

**State of the code.** The package's `ScanDiff` already matches renames by size and date, and marks nothing missing after a partial listing. A file whose date changed on the way (copied to a new drive, for example) still loses its history.

**Replace** `var contentHash: String?` with:

```swift
var fingerprint: String?   // "size:sha256" of the first and last 64 KB. Always set when a local file is first read
```

**Add** the second try to `ScanDiff`, and these rows to "Rules the data must follow":

```swift
public mutating func resolveMoves(known: [UUID: String], found: [String: String])  // fingerprints
```

| Case | Rule |
| --- | --- |
| File renamed or moved inside a source | Match by size and date, then by fingerprint. Accept only one lost track and one new file. Keep the track and update `locationKey` |
| Source cannot be listed to the end | Mark nothing missing. Report `folderNotConnected` or `interrupted` |
| Whole source unavailable | Set `MusicSource.isConnected = false`. Do not rewrite 10,000 tracks |

### 7. Version the schema from the first build, and store structs as data (lines 100, 175, 218)

**What breaks.**

- Apps that ship unversioned models and add a migration plan later can fail to open the store with ["unknown model version"](https://developer.apple.com/forums/thread/761735).
- SwiftData spreads a `Codable` struct over database columns, so [changing its fields can break automatic migration](https://fatbobman.com/en/posts/considerations-for-using-codable-and-enums-in-swiftdata-models). `TagEdits` and `SmartRules` will both grow.
- Apple's fix, `@Attribute(.codable)`, needs iOS 27.

**Replace** the `SchemaVersions.swift` entry with this contract, and put every model in an extension of the schema:

```swift
enum LibrarySchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [MusicSource.self, Track.self, TrackDetail.self, Album.self, Artist.self,
         Playlist.self, PlaylistEntry.self, PlayEvent.self, IgnoredFile.self]
    }
}
enum LibraryMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [LibrarySchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
typealias Track = LibrarySchemaV1.Track        // one per model

// In the models
var editsData: Data?        // JSON of TagEdits
var rulesData: Data?        // JSON of SmartRules, which has its own version number
```

**Add the rule:** if the store cannot be opened, show an error and keep the file. Never delete it automatically. Keep a copy of each released store as a test fixture.

### 8. Edited tags cannot be sorted, searched or grouped (lines 158 to 183, 254)

**What breaks.** Edits sit in an optional struct, so the database sorts and filters by the old title. A developer's test on macOS 27.2 found that predicates into an optional struct [crash at fetch time](https://github.com/tenequm/skills/blob/main/skills/swift-dev/references/swiftdata-models.md). `Track` also has no stored artist or album text, and `TagEdits` cannot clear a number, because `nil` already means "not edited".

**Replace** the "Read from the file" tag fields and `edits` with:

```swift
// Truth
var fileTagsData: Data              // JSON of TrackTags, written by the scanner only
var editsData: Data?                // JSON of TagEdits, written by Edit Tags only
// Effective values: fileTags.applying(edits). Rewritten whenever either one changes
var title: String
var artistName: String              // "" when unknown, as in TrackFacts
var albumTitle: String
var albumArtistName: String
var genre: String
var year: Int?
var trackNumber: Int?
var discNumber: Int?
var sortTitle: String
var sectionKey: String              // A to Z list header
```

An edit to artist or album also moves the track to the right `Artist` and `Album`, and deletes either one if it is now empty.

### 9. Default Xcode settings make the models main-actor only (line 52)

**What breaks.** New Xcode projects [put everything on the main actor by default](https://developer.apple.com/videos/play/wwdc2025/268). A `@Model` class without an annotation then [cannot be created inside a `@ModelActor`](https://fatbobman.com/en/posts/default-actor-isolation). Approachable Concurrency also makes `nonisolated` async functions [run on the caller's actor](https://docs.swift.org/compiler/documentation/diagnostics/nonisolated-nonsending-by-default), so tag reading started from a screen would block scrolling.

**Replace** line 52 with:

> Swift 6 language mode. Default Actor Isolation is `nonisolated` in every target. Screens, `PlaybackController` and other UI state are marked `@MainActor` by hand. File reading, hashing, artwork and waveform functions are marked `@concurrent`. Only plain `Sendable` values cross between actors.

### 10. `LibraryStore` can run on the main thread (lines 50, 99)

**What breaks.** A `@ModelActor` created on the main thread [does its work on the main thread](https://www.massicotte.org/model-actor). That was [still true on OS 26](https://mjtsai.com/blog/2025/08/26/swiftdatas-modelactor-is-just-weird). A [December 2026 report](https://github.com/meshtastic/Meshtastic-Apple/pull/3255) says calls from the main actor can also stay there, wherever the actor was created. Saving 200 songs at a time would then stutter.

**Replace** the single type with a plain actor in front of the model actor. This covers both reported causes:

```swift
actor LibraryStore {                                    // plain actor: the only public door
    private let container: ModelContainer
    private lazy var database = LibraryDatabase(modelContainer: container)   // created off main
    init(container: ModelContainer) { self.container = container }
}
@ModelActor actor LibraryDatabase { /* fetches and writes; every batch calls modelContext.save() */ }
```

In debug builds, `LibraryDatabase` starts each write with `dispatchPrecondition(condition: .notOnQueue(.main))`. Save explicitly, because autosave is [off for contexts other than the main one](https://developer.apple.com/documentation/swiftdata/modelcontext/autosaveenabled).

### 11. No contract for how screens read or hear about changes (lines 50, 359)

**What breaks.** `ScreenState<Value: Sendable>` cannot hold SwiftData models, but the plan never says what it holds or how a list learns that a scan added songs. Each feature would invent its own way. Apple's [`ResultsObserver`](https://developer.apple.com/documentation/swiftdata/resultsobserver) needs iOS 27.

**Add** to "Library and screens":

```swift
extension LibraryStore {
    func songs(_ query: SongQuery) throws -> [TrackRow]           // plain values, never models
    func playable(_ trackID: UUID) async throws(TrackProblem) -> ResolvedTrack
    func changes() -> AsyncStream<LibraryChange>                  // a new stream for each caller
}
```

`SongQuery` holds a filter, a sort and a window. `LibraryStore` sends one `LibraryChange` after each save. Screens refetch at most twice a second during a scan. No screen uses `@Query`.

### 12. Scan results can overwrite newer user actions (lines 50, 342)

**What breaks.** A scan compares against a list read at the start and may write minutes later. Meanwhile the user can remove a song (it comes back), edit tags (they are overwritten) or start a second scan of the same folder (songs are inserted twice).

**Add** these rules to the `LibraryScanner` contract:

```swift
actor LibraryScanner {
    func scan(_ sourceID: UUID) -> AsyncStream<ScanPhase>   // joins a scan of this source already running
    func cancel(_ sourceID: UUID)
}
struct TrackPatch: Sendable {                               // file facts only, no user-owned fields
    let locationKey: String
    let existingID: UUID?
    let fileSize: Int64?
    let modifiedAt: Date?
    let fingerprint: String?
    let tags: TrackTags
    let format: AudioFormat
    let duration: Double
    let availability: Availability
}
```

> `LibraryStore.apply(_ patches: [TrackPatch], source: UUID)` checks again at write time. It skips paths now in `IgnoredFile`, skips an `existingID` that was deleted, and looks up `locationKey` before inserting.

### 13. Folder access has no owner, and relinking can lose history (lines 91, 137, 149, 455)

**What breaks.**

- Folder access must be [started and stopped in balance](https://developer.apple.com/documentation/foundation/nsurl/startaccessingsecurityscopedresource()). Unbalanced starts leak kernel resources until the app can open no more folders. If a scan stops access while a song plays, the song fails.
- `locationKey` contains the source ID. If relinking makes a new `MusicSource`, every song is new and all history is lost.
- Linking both `Music` and `Music/Jazz` adds every jazz song twice.

**Add** to the contracts:

```swift
final class FolderLease: Sendable {                 // access lasts as long as this object
    private let release: @Sendable () -> Void
    init(release: @escaping @Sendable () -> Void) { self.release = release }
    deinit { release() }
}
actor FolderAccess {
    func lease(for sourceID: UUID) throws(SourceProblem) -> (root: URL, lease: FolderLease)
    func makeBookmark(for picked: URL) throws(SourceProblem) -> Data     // starts access first
}
```

- The scanner and each `PlayableItem` hold their own lease.
- A stale bookmark is renewed while access is active, and saved at once.
- Relinking updates the bookmark of the **same** `MusicSource`. Its ID never changes.
- A folder inside an already linked folder, or around one, is refused with a clear message.
- Relative paths are stored in one Unicode form (NFC).
- Unlinking a folder asks first and says that its favorites and play counts go too.

### 14. Music app songs do not fit the `Track` model (lines 149 to 155)

**What breaks.**

- `fileSize` and `modifiedAt` are required, but [`MPMediaItem`](https://developer.apple.com/documentation/mediaplayer/mpmediaitem) lists neither.
- Music app songs give no readable file, so they have no hash.
- Their ID is [not guaranteed after a song is unsynced and synced again](https://developer.apple.com/documentation/mediaplayer/mpmediaitempropertypersistentid). History would be lost.

**Replace** the two fields, and add one rule:

```swift
var fileSize: Int64?        // nil for Music app songs
var modifiedAt: Date?       // nil for Music app songs
```

> A Music app song whose ID disappeared is matched to a new one by title, artist, album and whole seconds, only when exactly one of each fits. These songs use a separate `MediaLibraryDiff`. Do not pass them to `ScanDiff` with a made-up size and date: two unrelated songs would then look like a rename.

### 15. The duplicate rule drops files and rehashes them on every scan (lines 252, 253)

**What breaks.** In a linked folder, a skipped second copy has no row, so every scan sees it as new and reads it again. If the user deletes the first copy, the song disappears although a good copy exists. "Lists show the better one" would also regroup 10,000 songs on every screen.

**Replace** the two rows with:

| Case | Rule |
| --- | --- |
| Same file **imported** twice | Same fingerprint, then the same full SHA-256: the copy is not made. If the user had removed that song, importing brings it back |
| Same file twice in **linked folders** | Both get a track and share a `duplicateKey` |
| Same song in two formats | Both stay and share a `duplicateKey`. With Merge Duplicate Songs on, lists filter on `isPreferredCopy` |

```swift
var duplicateKey: String?   // from DuplicateMatcher
var isPreferredCopy: Bool   // true when there is no duplicate. Updated after scans and edits
```

An unavailable copy is never the preferred one while another copy can play.

### 16. Albums split or merge wrongly (lines 191 to 199)

**What breaks.** Many files have no album artist tag. Falling back to each song's artist splits a compilation into one album per singer. Joining two texts without a separator lets different pairs collide. The model also never says whether `Track.artist` is the song artist or the album artist.

**Replace** the `matchKey` comment with a shared function:

```swift
// nil when there is no album title
// owner = album artist, or "various" for a compilation, or the song artist. Then U+001F, then the title
public static func album(title: String, albumArtist: String, artist: String, isCompilation: Bool) -> String?   // in TextKey
```

State that `Track.artist` is the song artist and `Album.artist` is the album artist. `MetadataReader` must read the compilation flag.

### 17. The queue is never saved (lines 258 to 318)

**What breaks.** `PlayQueue` is `Codable`, but no file or type owns saving it. Once iOS ends the app, Play on the Lock Screen has nothing to resume. Saving it all on every song change is also wasteful: 10,000 songs encoded to 2.6 MB of JSON and took about 0.1 s in a debug build on Linux.

**Add** to the tree: `Core/Audio/QueueStore.swift  saves and restores the queue`. **Add** the contract:

> `queue.json` (Application Support) is written at most once every 5 seconds after a change, and when the app goes to the background. `position.json` (queue item ID and seconds) is written on pause, song change and background. Restoring loads the song **paused** and drops tracks that no longer exist. If the two files disagree, `queue.json` wins. An unreadable file means an empty queue, never a crash.

---

## Minor

### 18. The `sortTitle` index is not used by a default sort (line 146)

`SortDescriptor(\Track.sortTitle)` uses the [`localizedStandard` comparator by default](https://github.com/swiftlang/swift-foundation/blob/main/Sources/FoundationInternationalization/String/SortDescriptor.swift). That becomes [a custom SQL sort order](https://useyourloaf.com/blog/swiftdata-fetching-pending-changes), while the index is in plain binary order, so SQLite must sort every row.

The package's `TextKey.sort` also does not pad numbers, so a binary order puts "Track 10" before "Track 2" (confirmed by running it).

**Add:** "`sortTitle` holds `TextKey.sort(title)`: folded, no leading article, numbers padded to 10 digits. Fetches use `SortDescriptor(\.sortTitle, comparator: .lexical)`." The trade-off is that order follows Unicode rather than the phone's language, so check Bangla titles by eye.

### 19. Undo and delete do not survive a crash (lines 250, 251)

If the app is killed during the 6 seconds, the plan does not say whether the song is kept. Deleting a file and then its row can also stop halfway.

**Add** `var removalRequestedAt: Date?` to `Track`. Lists hide such tracks, Undo clears the value, and launch finishes any removal older than 6 seconds. For a stored song: set the value, delete the file, then delete the row. Add `sourceID: UUID` and `fingerprint: String?` to `IgnoredFile`, so a renamed file stays removed and unlinking a folder clears its entries.

### 20. Smaller items

- **Wide rows:** move `lyrics` to a one-to-one `TrackDetail` model with a cascade rule, so lists do not load it.
- **Play events:** nothing ever deletes `PlayEvent`. Keep 12 months, and remove events when their track goes.
- **Artwork:** Clear Cache is not safe for songs marked `sourceMissing`, because their pictures cannot be rebuilt. Skip those.
- **Long scans:** `processing` tasks run when iOS chooses. For a scan the user starts, use [`BGContinuedProcessingTask`](https://developer.apple.com/documentation/backgroundtasks/performing-long-running-tasks-on-ios-and-ipados), which begins in the foreground and continues in the background.

---

## Design change: the `iMusicCore` package

**Verdict: accept it.** It gives fast tests without a Mac, and the compiler then enforces that the rules stay free of audio and database code.

The package appeared in the repository while this review was running. Its 59 tests pass in a private copy. Keep its types rather than starting again, and apply the additions below. They are in `/home/claude/reviews/iMusicCore-additions.patch`, which also passes those 59 tests plus 5 new ones. From the package folder: `patch -p1 < /home/claude/reviews/iMusicCore-additions.patch`. The package may have changed since, so check the patch first with `--dry-run`.

**Conditions**

1. **Foundation only.** Hashing stays in the app (CryptoKit), and the package receives finished fingerprints.
2. **Shared vocabulary lives here.** `SourceKind`, `TagEdits` and `SmartRules` leave the model files. Otherwise the package cannot name them.
3. **Time and randomness are passed in.**
4. **Linux passing is not enough.** Text rules may differ between systems, so the same tests must also run on the iOS Simulator.

### Types to keep as they are

`AudioCodec`, `AudioFormat`, `FormatBadge`, `Availability`, `TrackFacts`, `FoundFile`, `KnownFile`, `ScanDiff`, `DuplicateMatcher`, `SmartRules`, `StationBuilder`, `LibrarySearch`, `Lyrics`, `LyricLine`, `RepeatMode`, `AdvanceReason`, `QueueItem`.

### Types to add

All are `public`, `Sendable`, and have a written `public init` in the patch.

```swift
public enum SourceKind: String, Codable, Sendable { case mediaLibrary, linkedFolder, imported }

/// Tags exactly as the file has them. "" means none.
public struct TrackTags: Hashable, Codable, Sendable {
    public var title: String
    public var artist, album, albumArtist, genre: String
    public var track, disc, year: Int?
    public var isCompilation: Bool
    public func applying(_ edits: TagEdits?) -> TrackTags
}
public enum NumberEdit: Hashable, Codable, Sendable { case keep, clear, set(Int) }
/// For text, nil keeps the file's value and "" clears it.
public struct TagEdits: Hashable, Codable, Sendable {
    public var title, artist, album, albumArtist, genre: String?
    public var track, disc, year: NumberEdit
}

/// A Music app song: no size, no date, no readable file.
public struct MediaSong: Hashable, Sendable {
    public var persistentID: UInt64
    public var title, artist, album: String
    public var duration: Double
}
public struct MediaLibraryDiff: Equatable, Sendable {
    public struct Match: Hashable, Sendable { public var trackID: UUID; public var song: MediaSong }
    public var added: [MediaSong]
    public var renumbered: [Match]          // new ID, same song: keep the track
    public var missing: [UUID]
    public init(known: [UUID: MediaSong], found: [MediaSong])
}

public struct TrackRow: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title, artist, album: String
    public var duration: Double
    public var badge: FormatBadge
    public var artworkKey: String?
    public var availability: Availability
    public var isFavorite: Bool
}
public enum LibraryChange: Hashable, Sendable {
    case tracks(updated: Set<UUID>, removed: Set<UUID>)
    case playlists(Set<UUID>)
    case sources(Set<UUID>)
    case reloadEverything
}
public struct WidgetSnapshot: Hashable, Codable, Sendable {
    public struct Song: Hashable, Codable, Sendable {
        public var id: UUID
        public var title, artist: String
        public var artworkFile: String?
    }
    public var version: Int
    public var nowPlaying: Song?
    public var isPlaying: Bool
    public var elapsed, duration: Double
    public var asOf: Date
    public var recent, favorites: [Song]
}
```

Changes to existing types: `PlayQueue.prepareNext` and `move(_:before:)`, `ScanDiff.resolveMoves`, `TextKey.album`, and number padding in `TextKey.sort`. The patch keeps `peekNext()` and the offset `move` so the current tests still compile. Remove both once nothing uses them.

### How SwiftData maps to them

All mapping lives in one app file, `Core/Persistence/Track+Mapping.swift`, and is called only inside `LibraryDatabase`. The package never sees a model, and models never leave the actor.

| Package type | Built from | Written back to |
| --- | --- | --- |
| `KnownFile` | `id`, relative path, `fileSize`, `modifiedAt`, `availabilityRaw == "sourceMissing"` | Never |
| `ScanDiff`, `MediaLibraryDiff` | Listing and known tracks | Becomes `[TrackPatch]`, then `LibraryStore.apply` |
| `MediaSong` (known side) | ID in `locationKey`, and `fileTagsData`, never edited tags | Never |
| `TrackTags` | `fileTagsData` | Scanner only |
| `TagEdits` | `editsData` | Edit Tags only |
| `fileTags.applying(edits)` | Both of the above | The effective columns, `Album` and `Artist` |
| `AudioFormat` | `codecRaw`, `sampleRate`, `bitDepth`, `bitRate` | Scanner only |
| `TrackFacts`, `TrackRow` | Fetched columns only | Never |
| `DuplicateMatcher.Group` | All `TrackFacts` after a scan or an edit | `duplicateKey` (the best copy's ID as text), `isPreferredCopy` |
| `SmartRules` | `Playlist.rulesData` | Playlist editor |
| `PlayQueue` | `queue.json`, not SwiftData | `QueueStore` |

`locationKey` is `<source ID>/<relative path>` or `m:<persistent ID>`. An unknown raw value, from a store written by a newer version, maps to `.other` or `.unsupported`. It must not crash.

### File tree changes

```text
iMusic/
├─ Packages/iMusicCore/
│  ├─ Package.swift
│  ├─ Sources/iMusicCore/         Library/, Lyrics/, Queue/, Smart/ as now, plus Library/LibraryValues.swift
│  └─ Tests/iMusicCoreTests/      moved from iMusicTests
├─ Core/
│  ├─ Audio/        remove PlayQueue.swift    add QueueStore.swift, SampleSink.swift
│  ├─ Library/      remove ScanDiff, DuplicateMatcher, StationBuilder    add FolderAccess.swift
│  └─ Persistence/  add LibraryDatabase.swift (@ModelActor), Track+Mapping.swift, WidgetSnapshotWriter.swift
│                   LibraryStore.swift becomes a plain actor
└─ iMusicTests/     PlaybackControllerTests, LibraryStoreTests, MigrationTests, Fixtures/
```

The widget target links `iMusicCore` for `WidgetSnapshot`. The Share Sheet extension needs only the Inbox path.
