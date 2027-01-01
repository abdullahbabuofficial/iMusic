# iMusic plan review: UI/UX, accessibility, UI tests, localization

Reviewed: `/home/claude/imusic/docs/PLAN.md` (466 lines, read in full), 2027-01-01.
Sources are public Apple pages unless marked **(third party)**. I had no Mac: the Swift below is not compiled. The fixture script in Appendix A was run here and works. I did not open Figma.

**Verdict.** The plan is sound for a normal iPhone. It is not ready for the phones on sale today: iPhone Duo is missing from both design and plan, and building with Xcode 27.3 switches its full layout on. There are also no UI tests. All 86 iPhone screens are assigned to a slice; I found no gap there.

| # | Severity | Finding |
| --- | --- | --- |
| 1 | Blocker | iPhone Duo has no design and no plan |
| 2 | Blocker (release) | iPhone Duo screenshots are required from April 2027 |
| 3 | Blocker (autonomy) | No UI test target, no test music, no fake music library |
| 4 | Important | CarPlay cannot be tested before Apple grants the entitlement |
| 5 | Important | Minimum should be iOS 26.1, or an empty MiniPlayer bar stays on screen |
| 6 | Important | The Now Playing transition has known SwiftUI bugs; the plan names no method |
| 7 | Important | No layout rule; the adaptive shell comes too late (slice e) |
| 8 | Important | Now Playing has no wide or folded layout |
| 9 | Important | The waveform scrubber has no accessibility contract |
| 10 | Important | "Undo for 6 seconds" shuts out VoiceOver and Switch Control users |
| 11 | Important | VoiceOver is one line in the plan: no labels, actions, rotors or announcements |
| 12 | Important | No Dynamic Type limits or Large Content Viewer |
| 13 | Important | Bangla song names can split into duplicate artists and albums |
| 14 | Important | Toolbar items are not ready for vertical bars |
| 15 | Important | No screenshot comparison method; "compare with Figma" is by eye |
| 16 | Minor | Reduce Motion, transparency and contrast rules are incomplete |
| 17 | Minor | Dynamic Island view duplicates Apple's; StandBy is missing |
| 18 | Minor | Bangla: prepare now, translate after version 1 |
| 19 | Minor | iOS 27 features to use, behind version checks |
| 20 | Minor | Accessibility labels for the App Store are not planned |

---

## 1. Blocker: iPhone Duo has no design and no plan

iPhone Duo is real and [on sale](https://www.apple.com/iphone-duo/specs). An app built with the iOS 27.1 SDK or later [fills both displays and gets vertical bars](https://developer.apple.com/iphone-duo/prepare/). The plan uses Xcode 27.3, so this applies to iMusic from the first build.

### Sizes

| | Outer (closed) | Inner (open) |
| --- | --- | --- |
| Panel, [Apple](https://www.apple.com/iphone-duo/specs) | 5.4 in, 1398 × 2034 px | 7.6 in, 1878 × 2670 px |
| Drawing size, [Apple screenshots](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications) | 1398 × 2034 px | 2007 × 2853 px |
| **Points at 3x** | **466 × 678** | **669 × 951** (opens as 951 × 669) |
| Size class, portrait | compact width, regular height | regular, regular |
| Size class, landscape | compact, compact | regular, regular |
| Safe area, vertical bars **(third party)** | 84 on the bar side, 34 bottom, 0 top | landscape: 84 right, 34 bottom, 0 top |
| Safe area, inner portrait **(third party)** | n/a | 82 top, 34 bottom, 0 sides |
| Space left for content | 382 × 644 portrait, 594 × 432 landscape | 867 × 635 landscape, 669 × 835 portrait |

- Points come from Apple's pixel sizes divided by 3 and match [measured](https://individuation.dev/guides/iphone-duo-screen-sizes) [values](https://sarunw.com/posts/size-classes-on-iphone-duo) **(third party, Simulator)**. Do not divide the 1878 × 2670 panel size: it gives a wrong 626 × 890.
- Size classes are from [Apple's Duo talk](https://developer.apple.com/videos/play/tech-talks/111461).
- Split View is [always 50/50](https://www.macrumors.com/2026/09/23/iphone-duo-split-view-not-like-ipad/) **(third party)**. Half of 951 is about 475 × 669 pt (my arithmetic). I found no published size class for that half: test it.
- The fold is a 40 pt strip in the middle when half open: x 455.5 to 495.5 in landscape [**(third party)**](https://raw.githubusercontent.com/alexey1312/iPhone-Duo-Agent-Skill/main/skills/iphone-duo-layout/references/device-geometry.md). Read it from the system, never hard-code it.

### Apple's guidance that changes this design

From [Designing for iPhone Duo](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo):

- Tab bar and toolbar move to the **side** on the outer display and on the inner display in landscape. Inner portrait keeps normal bars.
- Use two layouts only: compact for outer, regular for inner. Do not design one per pose.
- Use an even number of grid columns, so the fold falls between cards.
- Keep the same features and the same place in the app when the phone opens or closes.

### Figma frames to add (10)

| Frame | Size | Screen |
| --- | --- | --- |
| D1 | 466 × 678 | Library with MiniPlayer, side tab bar |
| D2 | 466 × 678 | Album detail |
| D3 | 466 × 678 | Now Playing (artwork must shrink: 644 pt of height) |
| D4 | 678 × 466 | Now Playing, standing like a tent |
| D5 | 951 × 669 | Library: list and album side by side |
| D6 | 951 × 669 | Now Playing with Up Next or Lyrics beside it |
| D7 | 951 × 669, half open | D6 with nothing in the middle 40 pt |
| D8 | 669 × 951 | Library, normal bars |
| D9 | 669 × 951, half open | Now Playing: artwork above the fold, controls below |
| D10 | 475 × 669 | Library in Split View |

### Add to the plan, under "Technical choices"

```text
### Devices

One layout system covers every size. Layout depends on the space available,
never on the device name.

| Group | Sizes in points | Layout |
| --- | --- | --- |
| iPhone SE, mini | 375 × 667, 375 × 812 | Compact |
| iPhone 16 to 18 Pro Max, Air, 17e | 390 × 844 to 440 × 956 | Compact |
| iPhone Duo closed | 466 × 678, 678 × 466 | Compact, bars on the side |
| iPhone Duo open | 669 × 951, 951 × 669 | Regular, fold in the middle |
| iPad and iPad windows | any | Regular or compact by width |

iPhone Duo is checked in all six poses in slices c and d, not in slice e.
```

iPhone SE is no longer sold but [still runs iOS 27](https://support.apple.com/en-us/128058), so keep it. The new iPad mini (8.5 in, [November 2026](https://www.apple.com/newsroom/2026/10/apple-gives-ipad-mini-its-biggest-update-ever/)) has no point size that I could confirm; a size-based layout does not need it.

---

## 2. Blocker for release: iPhone Duo screenshots

Apple says [screenshots for iPhone Duo are required from April 2027](https://developer.apple.com/news/?id=kkphp5qo). The [specification page](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications) limits this to apps using the iOS 27.1 SDK or later, which includes iMusic. The plan's own April 2027 SDK claim is [correct](https://developer.apple.com/app-store/submitting), but it misses this. If iMusic ships before April, they are still worth adding: they give the store page a Duo badge.

**Add to slice e, Builds:**

```text
App Store screenshots: iPhone 1206 × 2622, iPhone Duo outer 1398 × 2034,
iPhone Duo inner 2007 × 2853 or 2853 × 2007, iPad 2064 × 2752.
No transparency. Taken by the UI tests, from the test library.
Use invented artists and our own cover art only.
```

---

## 3. Blocker for autonomous work: no UI tests

The tree has only `iMusicTests`. Every screen check is "Check in Xcode" by hand. Agents cannot prove a slice works this way.

The Simulator [has no access to a music library](https://developer.apple.com/documentation/mediaplayer/playing-audio-using-the-built-in-music-player), so the Music app source must be replaceable. Everything else can run on real files there.

**Add to the file tree:**

```text
├─ TestSupport/                    DEBUG only, never in the release build
│  ├─ TestLaunch.swift             reads launch arguments, resets and fills the library
│  ├─ FakeMediaLibrarySource.swift stands in for MPMediaQuery and its permission
│  ├─ FakeRenderer.swift           silent, follows a test clock
│  └─ AccessibilityID.swift        shared by the app and the UI tests
├─ iMusicUITests/
│  ├─ Journeys/                    the 16 journeys in this review
│  ├─ Screens/                     one page object per screen
│  └─ AccessibilityAuditTests.swift
├─ iMusicSnapshotTests/            hosted in the app (see finding 15)
└─ Scripts/make-fixtures.sh, test.sh
```

**Add to "State contracts":**

```swift
/// Real: MPMediaQuery. Tests: FakeMediaLibrarySource.
protocol MediaLibraryProviding: Sendable {
    func authorization() async -> MediaAccess          // notAsked, denied, allowed
    func requestAccess() async -> MediaAccess
    func songs() async throws(SourceProblem) -> [ScannedItem]
}
```

```swift
#if DEBUG
struct TestLaunch {
    let isActive: Bool
    let library: String        // empty, standard, large
    let mediaAccess: String    // allowed, denied
    let renderer: String       // fake, real

    init(_ info: ProcessInfo = .processInfo) {
        isActive = info.arguments.contains("-uiTest")
        let env = info.environment
        library = env["LIBRARY"] ?? "standard"
        mediaAccess = env["MEDIA_ACCESS"] ?? "allowed"
        renderer = env["RENDERER"] ?? "fake"
    }
}
#endif
```

**How to give the Simulator test music:** put the files from Appendix A in the Debug app's `Fixtures` folder. At launch with `-uiTest`, the app uses an empty in-memory database and its own temporary folder, copies the fixtures there, and runs the **real** scanner. This tests real tag reading and decoding with no file picker.
- One journey uses the real Files picker. Copy a file in first: `cp song.flac "$(xcrun simctl get_app_container booted <bundle-id> data)/Documents/"`.
- Row identifiers use fixed fixture names, not random UUIDs.
- `large` creates 10,000 database rows in code, with no audio.

**Needs a real iPhone, always:** Music app songs, AirPlay, Bluetooth, real calls, CarPlay, sound quality. Calls and unplugging can be simulated by posting the audio session notification from `TestSupport`.

**Gate, add to "Build slices":** "A slice is done when `Scripts/test.sh` passes: unit tests, its journeys, its snapshots, and an accessibility audit with no unexplained issue."

---

## 4. Important: CarPlay cannot be tested before Apple says yes

Slice e checks "CarPlay Simulator with and without a knob". Since iOS 27 this [needs an iPhone connected to the Mac, the CarPlay entitlement and a matching provisioning profile](https://developer.apple.com/documentation/carplay/testing-your-app-in-carplay-simulator). With automatic signing [the app is not installed in CarPlay](https://developer.apple.com/documentation/carplay/preparing-your-ios-app-for-carplay-development). The [iOS Simulator is not supported](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_3-release-notes).

**Replace decision 5 with:**

> Ask Apple for the CarPlay entitlement the day the plan is approved. Until it is granted, CarPlay code can be written but not run. Put list building in `CarPlayListBuilder`, a plain type with unit tests. CarPlay is its own slice f and never blocks the release.

**Add to "What you need":** "For CarPlay checks: the granted entitlement, a manual provisioning profile, and your iPhone on a USB cable."

---

## 5. Important: set the minimum to iOS 26.1

The version of `tabViewBottomAccessory` the plan links to cannot be hidden. With nothing playing, [an empty bar stays on screen; Apple confirmed this is intended](https://developer.apple.com/forums/thread/803428). The fix, [`tabViewBottomAccessory(isEnabled:content:)`](https://developer.apple.com/documentation/swiftui/view/tabviewbottomaccessory(isenabled:content:)), starts at **iOS 26.1**. It is a free update for every iOS 26 phone.

**Change decision 1 to:** "iOS 26.1. The MiniPlayer can only be hidden when nothing is playing from 26.1."

```swift
.tabViewBottomAccessory(isEnabled: player.nowPlaying != nil) {
    MiniPlayer { isPlayerOpen = true }
        .matchedTransitionSource(id: "player", in: playerSpace)
}
.tabBarMinimizeBehavior(.onScrollDown)
```

`MiniPlayer` reads `\.tabViewBottomAccessoryPlacement`: `.expanded` shows artwork, title, artist, Play and Next; `.inline` shows artwork, title and Play.

On iPhone Duo with side bars, the accessory sits at the bottom beside the bar. There is a [reported width bug after rotating with a minimized tab bar](https://github.com/software-mansion/react-native-screens/blob/main/apps/src/tests/single-feature-tests/tabs/test-tabs-bottom-accessory-size-ios/scenario.md) **(third party)**. Do not write a custom MiniPlayer for it; re-check in each Xcode version.

---

## 6. Important: the Now Playing transition needs a method and a spike

"The expanding player" and "open and close by drag" are in slice d with no API named. Known problems:

- The zoom from the accessory fails when the open flag lives in an `@Observable` object: [thread 1](https://developer.apple.com/forums/thread/804704), [thread 2](https://developer.apple.com/forums/thread/809806). A plain `@State` works. `PlaybackController` is `@Observable`, so this trap is likely.
- A full-screen cover presented **inside** a tab [can close itself or crash](https://developer.apple.com/forums/thread/852844) when tabs change **(developer report)**. Present it above the `TabView`.
- Apple's engineer says a full-screen cover has [no built-in swipe to dismiss](https://developer.apple.com/forums/thread/820932) and suggests a sheet. The zoom transition may add a drag, so this must be tried, not assumed.

**Add to slice c** (the MiniPlayer is already there):

```text
Opening test, before the other screens: MiniPlayer to Now Playing with the
zoom transition, on iOS 26.1 and 27.3, on iPhone and iPhone Duo. Pass: opens,
closes by drag, closes by button, can be interrupted, list position is kept,
50 times with no fault. If the drag fails, use a large sheet. Do not build a
custom transition.
Now Playing always has a visible Close button.
```

```swift
struct RootView: View {
    @Environment(PlaybackController.self) private var player
    @Namespace private var playerSpace
    @State private var isPlayerOpen = false      // must stay @State, and stay here

    var body: some View {
        AppTabs()
            .tabViewBottomAccessory(isEnabled: player.nowPlaying != nil) { /* finding 5 */ }
            .fullScreenCover(isPresented: $isPlayerOpen) {
                NowPlayingView { isPlayerOpen = false }
                    .modifier(PlayerTransition(namespace: playerSpace))
                    .accessibilityAction(.escape) { isPlayerOpen = false }
            }
    }
}

struct PlayerTransition: ViewModifier {
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if !reduceMotion {
            content.navigationTransition(.zoom(sourceID: "player", in: namespace))
        } else if #available(iOS 27, *) {
            content.navigationTransition(.crossFade)
        } else {
            content                                // system default on iOS 26
        }
    }
}
```

The plan promises a fade under Reduce Motion. [`crossFade`](https://developer.apple.com/documentation/swiftui/navigationtransition/crossfade) is iOS 27 only. Change the check to: "Reduce Motion uses a fade on iOS 27 and the standard system transition on iOS 26."

---

## 7. Important: no layout rule, and the adaptive shell comes too late

`RootView` is described as "tabs on iPhone, sidebar on iPad". On iPhone Duo an iPhone app is regular width, and [Apple says not to choose layouts by device type, orientation or screen size](https://developer.apple.com/iphone-duo/prepare/). If slices c and d are built for narrow iPhones and slice e adds wide layouts, every screen is done twice.

**Add to "Technical choices":**

```text
### Layout rules (checked in every review and by Scripts/test.sh)

1. Never use UIScreen.main, UIDevice orientation, or userInterfaceIdiom for layout.
2. Use horizontalSizeClass for structure and measured size for detail.
3. Treat each safe-area side separately. Left and right can differ.
4. Opening, closing, rotating or resizing never loses the tab, path, scroll
   position, open sheet, search text or playback.
5. Grids come from LibraryGrid.columns. Even numbers when there is a fold.
```

**Move** "iPad sidebar, columns and resized windows" from slice e to slice c. Slice e keeps only the iPad visual check.

```swift
TabView(selection: $tab) {
    Tab("Listen Now", systemImage: "play.circle", value: AppTab.listenNow) { ListenNowView() }
    Tab("Library", systemImage: "square.stack", value: AppTab.library) { LibraryView() }
    Tab("Smart", systemImage: "sparkles", value: AppTab.smart) { SmartView() }
    Tab(value: AppTab.search, role: .search) { NavigationStack { SearchView() } }
}
.tabViewStyle(.sidebarAdaptable)
.defaultAdaptableTabBarPlacement(.sidebar)      // iPad only
```

Symbols above are examples: use the ones in Figma. Put `.searchable` on the search tab's content.

On iPhone Duo this style shows tabs unless [`defaultTabBarPlacement(.sidebar)`](https://developer.apple.com/documentation/swiftui/view/defaulttabbarplacement(_:)) (iOS 27) is set. **Recommendation:** keep tabs on iPhone Duo in version 1. Four destinations do not need a sidebar, and the bar stays in the same place when the phone opens.

```swift
enum LibraryGrid {                                // pure, unit tested
    static func columns(width: CGFloat, hasFold: Bool) -> Int {
        let fit = max(2, Int(width / 170))
        return hasFold && !fit.isMultiple(of: 2) ? fit - 1 : fit
    }
}
// Duo outer 382 gives 2. Duo open 867 gives 4. iPhone 17 (402 minus margins) gives 2.
```

`hasFold` on iOS 27.1: `proxy.reservedRegions(kind: .division, options: .includeInactive)` is not empty. On older versions it is `false`. At accessibility text sizes, use one column.

**Test rule:** `test.sh` fails if it finds `UIScreen.main`, `userInterfaceIdiom` or `UIDevice.current.orientation` outside a short allowed list.

---

## 8. Important: Now Playing needs a wide and a folded layout

Apple's [layout talk for iPhone Duo](https://developer.apple.com/videos/play/tech-talks/111463) uses this exact screen as its example: a player with Up Next beside it. Apple recommends a **split** `ArrangementView`. It is [iOS 27.1 only](https://developer.apple.com/documentation/swiftui/arrangementview) and must not sit inside a scroll view or a split view.

**Add to slice d, Builds:** "One `PlayerLayout` for all sizes: one column when taller than wide, two columns when wider than tall and at least 600 pt wide, and clear of the fold."

```swift
struct PlayerLayout<Player: View, Detail: View>: View {
    let showsDetail: Bool                         // Lyrics or Up Next is open
    @ViewBuilder let player: Player
    @ViewBuilder let detail: Detail

    var body: some View {
        GeometryReader { proxy in
            let isWide = proxy.size.width > proxy.size.height && proxy.size.width >= 600
            if showsDetail && isWide {
                if #available(iOS 27.1, *) {
                    ArrangementView { player } secondary: { detail }
                        .arrangementViewStyle(.split.axes(.horizontal))
                } else {
                    HStack(spacing: 24) { player; detail }
                }
            } else if showsDetail {
                detail                            // small player header on top
            } else {
                player
            }
        }
    }
}
```

- Keep the open panel, lyrics position and scrub state in a parent model, because the branches rebuild the views.
- With only the player showing and the phone half open, move it to one side with `reservedRegions(kind: .division)`. Standing half open in portrait: artwork above the fold, controls below (frame D9).
- Two lyrics tests: open and close the phone while lyrics scroll; the same line stays in view.
- iPhone SE and 678 × 466 landscape: give artwork the space left after controls, never a fixed size. Controls never scroll off.

---

## 9. Important: the waveform scrubber has no accessibility contract

It is a custom drawing. Without this it is silent or useless in VoiceOver, Voice Control and Switch Control. Apple's pattern is an [adjustable element with a label and a value](https://developer.apple.com/videos/play/wwdc2026/220).

**Add to slice d, and use as written:**

```swift
WaveformScrubber(progress: fraction, onScrub: scrub)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Playback position")
    .accessibilityValue("\(spoken(elapsed)) of \(spoken(duration))")
    .accessibilityAddTraits(.updatesFrequently)
    .accessibilityAdjustableAction { direction in
        let step = min(10, duration / 10)         // 10 seconds, less in short songs
        switch direction {
        case .increment: seek(min(elapsed + step, duration))
        case .decrement: seek(max(elapsed - step, 0))
        @unknown default: break
        }
    }
    .accessibilityAction(named: "Back to start") { seek(0) }
    .accessibilityIdentifier("player.scrubber")

func spoken(_ seconds: Double) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
}
```

- I chose explicit steps over `accessibilityRepresentation { Slider }` because 10 seconds is a predictable jump in a song of any length.
- Touch area at least 44 pt high, even if the wave is 28 pt.
- No waveform yet: show a plain line with the same behavior. Scrubbing never waits for the scan.
- Visible elapsed and remaining times use `.monospacedDigit()` and are hidden from VoiceOver, because the scrubber already says them.

---

## 10. Important: "Undo for 6 seconds" is not accessible

The data rule removes the song after 6 seconds. A VoiceOver or Switch Control user often cannot hear the message, find the button and press it in time. Someone with slow hands also cannot.

**Replace the rule with:**

> Remove from library: an Undo message stays 6 seconds. With VoiceOver, Switch Control or Voice Control on, it stays until it is dismissed or the user leaves the screen. The message is announced when it appears. After it closes, the song is still listed in Settings, Removed Songs, with Restore.

`IgnoredFile` already stores what Restore needs, plus a title to show: add `var title: String`. Check that the Settings design has a place for it.

```swift
let keepsUndo = voiceOverEnabled || switchControlEnabled || voiceControlEnabled
AccessibilityNotification.Announcement("Removed \(title). Undo available.").post()
```

Read the first two from the SwiftUI environment (`\.accessibilityVoiceOverEnabled`, `\.accessibilitySwitchControlEnabled`). If Voice Control has no public value in the SDK, use the longer time for everyone who enlarged text or turned on any assistive setting you can read.

---

## 11. Important: VoiceOver contract

The plan has one check ("VoiceOver reads every row"). Apple asks for [short labels, traits instead of words like "button", and every common task possible by VoiceOver alone](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/voiceover-evaluation-criteria).

**Add as a new section, "Accessibility contract":**

| Element | Label | Value | Traits, actions |
| --- | --- | --- | --- |
| Song row | "Title, Artist" | "Playing" or "Paused" if current; "Favorite"; the problem if unavailable | One element. Actions: Play Next, Add to Queue, Add to Playlist, Favorite, Remove |
| Album card | "Title, Artist" | "12 songs" | Button. Actions: Play, Shuffle |
| Format badge | none on its own | add "Lossless" or "Hi-Res" to the row's custom content | Hidden |
| MiniPlayer | "Now playing, Title, Artist" | "Playing" or "Paused" | Button "opens the player". Play and Next stay separate |
| Play/Pause | "Play" or "Pause" | none | Starts media session |
| Shuffle | "Shuffle" | "On" or "Off" | Toggle |
| Repeat | "Repeat" | "Off", "All", "One" | Button |
| Artwork | "Artwork for Album" in the player; hidden in lists | none | Image |
| Lyric line | the line | none | Button, seeks to the line. Current line is selected |
| Up Next row | "Title, Artist" | "3 of 12" | Actions: Move Up, Move Down, Remove |
| Output button | "Change output" | current route | Button |
| Scan progress | "Scanning library" | "240 of 2,000" | Updates often; announce start and end only |

Rules:

- **Rotors:** "Albums" and "Songs" on artist pages, "Current line" in lyrics, letters in long A to Z lists. Section titles are headings.
- Use the system section index (`sectionIndexLabel`, [iOS 26](https://developer.apple.com/documentation/swiftui/view/listsectionindexvisibility(_:))) for A to Z, not a custom one.
- Context menu and swipe actions are always repeated as accessibility actions.
- Magic Tap (two-finger double tap) plays and pauses anywhere: `.accessibilityAction(.magicTap) { player.togglePlayPause() }` on the root.
- Song changes are **not** announced: speech would cover the music. Errors are announced.
- Focus goes to the title when Now Playing opens, and back to the MiniPlayer when it closes.
- Current song and favorite never depend on color alone.

```swift
SongRow(song)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(song.title), \(song.artist)")
    .accessibilityValue(song.spokenState)
    .accessibilityCustomContent("Format", song.formatName)
    .accessibilityAddTraits(.isButton)
    .accessibilityActions { SongActions(song) }    // the same view the context menu uses
    .accessibilityIdentifier("song.row.\(song.testKey)")
```

---

## 12. Important: Dynamic Type limits

The plan asks that the largest size "cuts nothing off", but gives no rule for bars that cannot grow. Apple notes that [tab bars do not grow and points to the Large Content Viewer](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/larger-text-evaluation-criteria), and that [holding a fixed screen at the largest standard size can fail its criteria](https://developer.apple.com/forums/thread/847644).

**Add to the accessibility contract:**

| Part | Limit | At accessibility sizes (AX1 to AX5) |
| --- | --- | --- |
| Lists, settings, onboarding, errors, lyrics | none | Titles wrap to 3 lines; details go under the title |
| Album grid | none | One column, artwork beside the text |
| Now Playing title and artist | none | Wrap to 3 lines; artwork shrinks to 96 pt; page scrolls, transport controls stay fixed |
| MiniPlayer | `.xxxLarge` | Large Content Viewer |
| Transport, shuffle and repeat icons | `.accessibility1` | Large Content Viewer |
| Tab bar, toolbar | system | system |
| Widgets | `.accessibility1` | Drop the second line first |

```swift
MiniPlayer(...)
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    .accessibilityShowsLargeContentViewer {
        Label("\(song.title), \(song.artist)", systemImage: "music.note")
    }
```

Use text styles only, and `@ScaledMetric` for icons next to text. Test the worst case: iPhone SE at AX5. SE with Display Zoom is 320 pt wide (from memory, not checked); use 320 as the narrowest test width.

---

## 13. Important: Bangla names can create duplicate artists and albums

This matters now, whatever you decide on translation, because users have Bangla songs. Three Bangla letters (ড়, ঢ়, য়) can be stored in two ways that look the same. I checked: `U+09DF` and `U+09AF U+09BC` are different bytes and become equal only after Unicode normalization. The plan's `matchKey` is "lowercased and trimmed", and SQLite compares bytes. One artist would appear twice. Accented Latin letters have the same problem.

**Replace the `matchKey` comment with:** "album artist + title, through `MatchKey.make`".

```swift
enum MatchKey {                                   // pure, unit tested
    static func make(_ parts: String...) -> String {
        parts.map {
            $0.precomposedStringWithCompatibilityMapping
                .folding(options: [.caseInsensitive, .widthInsensitive],
                         locale: Locale(identifier: "en_US_POSIX"))
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }.joined(separator: "\u{1F}")
    }
}
```

- Use the same function for search text, plus `.diacriticInsensitive` for Latin text only. Removing Bangla vowel signs changes words.
- Sort with `localizedStandardCompare`, not by raw `sortTitle` bytes. Strip "The", "A", "An" only.
- A to Z index: Latin letters, then Bangla first letters, then "#".
- Allow extra line height: Bangla has marks above and below. No fixed-height rows.
- Old MP3 files can have a wrong text encoding. If a tag cannot be read cleanly, use the file name.

**Add to slice a tests:** "Bangla tags in both Unicode forms give one artist; a Bangla title sorts, searches and displays; a file with no tags shows its file name."

---

## 14. Important: toolbar items for vertical bars

In a side bar, iOS shows [only items that have an icon; text-only and custom items stay horizontal](https://developer.apple.com/documentation/technologyoverviews/adjusting-bar-behavior-on-iphone-duo). Extra items go into a system menu whose symbol is the ellipsis, so the app must not use an ellipsis for its own button.

**Add to slice c, design system:**

```text
Every toolbar button has a title and an SF Symbol.
Close uses .cancellationAction. Done uses .topBarPinnedTrailing (iOS 27).
Play and Shuffle on an album have .visibilityPriority(.high) (iOS 27).
The "more" menu uses ToolbarOverflowMenu on iOS 27. On iOS 26 it is a Menu.
Select and Done use icons in both states, or .axisBehavior(.horizontalOnly) (iOS 27.1).
Sheets with only a Close button use .toolbarVerticalBehavior(.disabled) (iOS 27.1).
```

Put these in one file, `DesignSystem/ToolbarCompat.swift`, so version checks are not spread over 86 screens. Album headers use `.backgroundExtensionEffect()` so artwork runs under the side bar.

---

## 15. Important: screenshot comparison

"Compare each screen with Figma" is by eye, and nothing stops a later slice from breaking an earlier screen.

**Method, three levels:**

1. **Snapshots in code (automatic gate).** Use `swift-snapshot-testing`. Glass [renders as a blank image unless the tests run inside the app and set `drawHierarchyInKeyWindow`](https://github.com/pointfreeco/swift-snapshot-testing/discussions/1031) **(third party)**, so make it an app-hosted target, not a package test. Start with `precision: 0.99, perceptualPrecision: 0.98`.
2. **Full screens from UI tests (reviewed by an agent).** Save with `XCTAttachment` and `.keepAlways`. These show real bars and glass. Crop out the status bar.
3. **Figma (judgment, once per screen).** Put the Figma frame and the screenshot side by side and list differences in spacing, type, color and content. Never compare pixels with Figma: fonts and glass are drawn differently. Then the approved screenshot becomes the baseline.

**24 key screens, 6 setups, 144 images** (not all 86 in every setup):

| Setup | Device | Appearance | Text |
| --- | --- | --- | --- |
| S1 | iPhone 17, 402 × 874 | light | default |
| S2 | iPhone 17 | dark, Increase Contrast | default |
| S3 | iPhone SE, 375 × 667 | light | AX5 |
| S4 | iPhone Duo outer, 466 × 678 | dark | default |
| S5 | iPhone Duo inner, 951 × 669 | light | default |
| S6 | iPad 13-inch | light | default |

Every other screen gets S1 only.

**Keep images stable:** one Xcode and one iOS version, fixed in `test.sh`; fixture library; fixed date and time; animations off; the playing indicator frozen.

```bash
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100
xcrun simctl ui "$UDID" appearance dark
xcrun simctl ui "$UDID" increase_contrast enabled
xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
xcrun simctl io "$UDID" screenshot --display=1 outer.png   # Duo closed
xcrun simctl io "$UDID" screenshot --display=3 inner.png   # Duo open
```

New baselines are a separate commit with the before and after images. An agent never accepts its own changed baseline.

---

## 16. Minor: motion, transparency and contrast

System glass [adapts by itself](https://developer.apple.com/videos/play/wwdc2025/219) to Reduce Transparency, Increase Contrast and Reduce Motion. The app handles only its own drawing. There is [no way to turn the glass design off](https://developer.apple.com/documentation/bundleresources/information-property-list/uidesignrequirescompatibility) with the iOS 27 SDK, and iOS 27 users can [set how clear or tinted it is](https://developer.apple.com/videos/play/wwdc2026/269).

**Add to the accessibility contract:**

| Setting | iMusic does |
| --- | --- |
| Reduce Motion | No artwork scaling, moving background, lyric slide or bouncing bars. Lyrics change by fade. The playing indicator is a still symbol |
| Reduce Transparency | The artwork color wash becomes a solid `systemBackground`. No own blur |
| Increase Contrast | Violet and gray tokens switch to their high-contrast values. Hairlines become 1 pt |
| Differentiate Without Color | Current song has a symbol, selected chips a check mark |
| Glass at both ends of the iOS 27 slider | Text over artwork stays readable |

- Each color token needs four values: light, dark, and both with Increase Contrast.
- Add a unit test: text tokens at least 4.5:1, icons and the played part of the waveform at least 3:1 ([Apple's figures](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/sufficient-contrast-evaluation-criteria)). Check violet first. I calculated sample violets, not your token: `#7C3AED` gives 5.7:1 on white but only 3.7:1 on black, and `#8B5CF6` gives 5.0:1 on black but 4.2:1 on white. One violet will probably not pass as text in both light and dark.
- Put glass only on controls that float over content. No glass on rows or cards.
- Colors taken from artwork go through a function that darkens them until white text reaches 4.5:1.

---

## 17. Minor: Dynamic Island and StandBy

- Slice e builds "the Dynamic Island view", but the limits table says Apple draws the player there. Both cannot be right. A Live Activity of our own would show the same song twice. **Delete it from slice e** and keep the system player through `NowPlayingBridge`. This is my judgment; Apple allows music controls in Live Activities.
- StandBy is designed but not in any slice. It uses the [small widget, scaled up, with its background removed](https://developer.apple.com/documentation/widgetkit/adding-standby-and-carplay-support-to-your-widget). **Add to slice e:** "The small widget uses `containerBackground(for: .widget)`, is readable with no background and in red night mode, and also serves StandBy and CarPlay."
- Widget `Button`s and `Toggle`s need labels that name the song.
- Testing limit: Xcode 27.1 could not run [most app extensions on the iPhone Duo Simulator](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_1-release-notes). The 27.2 and 27.3 notes do not say it was fixed. Check widgets on a normal iPhone first.

---

## 18. Minor: Bangla, prepare now and translate later

**Answer: worth planning for. Not worth translating for version 1.**

| Fact | Source |
| --- | --- |
| iOS 27 has Bangla as a system language | [Apple](https://www.apple.com/ios/feature-availability/) |
| App Store pages can be in Bangla since 31 March 2026 | [Apple](https://developer.apple.com/news/?id=97t4mt64) |
| **Apple lists no App Store for Bangladesh.** In the part of Apple's table I could read, Bangla appears only for India | [Apple](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations), [developer request](https://developer.apple.com/forums/thread/837641) |
| iOS was 9.2% of phone use in Bangladesh in December 2026 (7.7% in November) | [StatCounter](https://gs.statcounter.com/os-market-share/mobile/bangladesh/2026) **(third party)** |

So people in Bangladesh download from another country's store. A Bangla **store page** mainly reaches India. A Bangla **app** reaches anyone whose iPhone is set to Bangla.

| Work | Now | If left until later |
| --- | --- | --- |
| Text in a String Catalog with comments | Almost free: it is how each screen is written | Open and re-test all 86 screens |
| Plurals, dates, times and numbers through the system | Almost free | Find every hand-built string |
| No fixed-height text | Needed anyway for Dynamic Type | Layout fixes on many screens |
| Bangla translation, reviewed by a native speaker | Text still changes, so you pay twice | One pass over finished text |
| Bangla screenshots and store page | Not needed | One test run in Bangla |

Xcode 27 can have an [agent translate a String Catalog](https://developer.apple.com/videos/play/wwdc2026/213/), guided by a `TRANSLATION.md` glossary. Apple warns that less common languages can come out weaker, so you or another native speaker must read every line.

**Add to "Technical choices":**

```text
### Language

Version 1 ships in English. All text is in Localizable.xcstrings from slice c,
with a comment on each string. No sentence is built by joining pieces. Times use
Duration and counts use plural rules. Each slice is run once in Xcode's
double-length test language and once in Bangla (region Bangladesh) with the
Bangla test song. Bangla is the first added language, in version 1.1.
```

Bangla settings can show Bangla digits (৩:৪৫). Never read a number back from displayed text, in the app or in tests.

---

## 19. Minor: iOS 27 features to use

| Feature | Use | iOS 26 |
| --- | --- | --- |
| [`reorderable()`, `reorderContainer`](https://developer.apple.com/documentation/updates/swiftui) | Up Next, playlists | `List` with `onMove` |
| [`visibilityPriority`, `ToolbarOverflowMenu`](https://developer.apple.com/documentation/updates/swiftui) | Finding 14 | `Menu` |
| `toolbarMinimizationBehavior` | Long lists | nothing |
| `.crossFade` | Finding 6 | system default |
| `TabRole.prominent` | **Do not use.** The separate place belongs to Search | n/a |

For Up Next and playlists, use `List` with `onMove` on both versions in version 1: one code path, and it already works with VoiceOver. Move to the new API when the minimum becomes iOS 27.

**Add to slice c:** "Every slice is run on iOS 26.1 and iOS 27.3. No API above the minimum is used outside `DesignSystem` without a version check."

---

## 20. Minor: App Store accessibility labels

[Accessibility Nutrition Labels](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/overview-of-accessibility-nutrition-labels) are optional now. Apple says they will become required, with no date. iMusic can claim most of them if findings 9 to 12 and 16 are done.

**Add to slice e:** "Declare VoiceOver, Voice Control, Larger Text, Dark Interface, Differentiate Without Color Alone, Sufficient Contrast and Reduced Motion, each only after journeys 3, 4, 5, 8 and 9 pass with that setting on a real iPhone."

---

# UI test journeys (16)

**Identifier rule:** `area.element` or `area.element.key`. They are fixed, in English, in one file shared by app and tests, and never shown to users. On iPhone Duo a toolbar item can be inside the overflow menu, so page objects open that menu when the item is missing. If tab identifiers do not reach the test, find tabs by label.

| # | Journey | Main identifiers | Passes when |
| --- | --- | --- | --- |
| 1 | **First run.** Onboarding, import from Files, scan, library fills | `onboarding.continue`, `onboarding.addMusic`, `import.files`, `scan.progress`, `scan.summary`, `library.list` | The right number of songs; the copy of `a01.flac` is skipped; `old.wma` shows as unsupported |
| 2 | **Music access denied.** | `onboarding.musicAccess`, `error.accessDenied`, `error.openSettings`, `import.files` | Screen 37 shows; Files import still works |
| 3 | **Browse and play.** Library, album, song 2 | `tab.library`, `library.albums`, `album.card.joined-album`, `song.row.a02`, `miniPlayer`, `miniPlayer.title` | MiniPlayer shows Second Light; it was absent before |
| 4 | **Open and close the player** by button and by drag, 5 times each | `miniPlayer`, `player.title`, `player.close`, `player.artwork` | Same list position; playback never stops |
| 5 | **Scrub.** Drag, then `adjust` | `player.scrubber`, `player.elapsed`, `player.playPause` | Value changes; paused stays paused |
| 6 | **Queue.** Play Next two songs, move one, remove the next one | `song.action.playNext`, `player.upNext`, `upNext.list`, `upNext.row.hires`, `upNext.remove` | Order is right; the removed song never plays |
| 7 | **Shuffle, repeat, sleep timer.** | `player.shuffle`, `player.repeat`, `player.sleepTimer`, `sleepTimer.endOfSong` | Values read On, One, Off; playback stops at the end of the song |
| 8 | **Search.** English, Bangla, no result | `tab.search`, `search.field`, `search.result.a01`, `search.result.bangla`, `search.empty`, `search.recent` | Right song first; the song plays; text stays after returning |
| 9 | **Playlist.** Create, add 3, reorder, rename, delete | `playlist.new`, `playlist.name`, `playlist.save`, `playlist.row.road-trip`, `playlist.addSongs`, `playlist.delete`, `confirm.delete` | Order survives a relaunch; songs stay in the library |
| 10 | **Remove and undo,** then remove and rescan | `song.action.remove`, `undo.message`, `undo.button`, `settings.scanNow`, `settings.removedSongs`, `removed.restore` | Undo restores; rescan does not bring it back; Restore does |
| 11 | **Edit tags,** then rescan | `song.action.editTags`, `tags.title`, `tags.save`, `song.row.mp3` | New title everywhere; the file's bytes are unchanged |
| 12 | **Damaged song in the queue.** | `song.row.damaged`, `error.damagedFile`, `error.skip`, `player.title` | Clear message; the next song plays; no loop |
| 13 | **Folder missing.** | `source.row.test-folder`, `error.folderMissing`, `source.relink`, `song.row.a01` | Songs stay, marked; playlists kept; relink makes them play |
| 14 | **iPhone Duo.** Closed, open, half open, closed, with lyrics showing | `player.lyrics`, `lyrics.line.current`, `player.playPause`, `tab.library` | Same song, panel and lyric line; no button in the fold; playback continues |
| 15 | **iPad and landscape.** Sidebar, album, rotate, back | `sidebar.toggle`, `album.card.joined-album`, `library.list`, `player.upNext` | Selection and path are kept |
| 16 | **Accessibility walk.** Journey 3 and 5 at AX5 with Reduce Motion, then an audit of 12 screens | as above, plus `settings.list`, `lyrics.view` | No audit issue outside the written exception list |

**Run on each change:** 3, 4, 5, 8 on iPhone 17. **Every slice:** all 16. Journeys 1 and 3 also run once with `RENDERER=real`, to prove real decoding on the Simulator.

**By hand only:** free resizing of iPad windows, AirPlay, CarPlay, Music app songs, Lock Screen look.

```swift
final class DuoJourney: XCTestCase {
    @MainActor func testFoldKeepsPlayback() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTest"]
        app.launchEnvironment = ["LIBRARY": "standard", "RENDERER": "fake"]
        app.launch()
        let hinge = try XCTUnwrap(XCUIDevice.shared.hinge, "Run on iPhone Duo")

        hinge.angle = 0                                           // closed
        app.buttons["tab.library"].tap()
        app.buttons["album.card.joined-album"].tap()
        app.buttons["song.row.a02"].tap()
        app.buttons["miniPlayer"].tap()

        for angle in [CGFloat.pi, 2.2, 0] {                       // open, half open, closed
            hinge.angle = angle
            XCTAssertTrue(app.staticTexts["player.title"].waitForExistence(timeout: 10))
            XCTAssertEqual(app.staticTexts["player.title"].label, "Second Light")
            XCTAssertTrue(app.buttons["player.playPause"].isHittable)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "duo-\(angle)"; shot.lifetime = .keepAlways
            add(shot)
        }
        try app.performAccessibilityAudit()
    }
}
```

- [`XCUIHinge`](https://developer.apple.com/documentation/xcuiautomation/xcuihinge/angle) is new in [Xcode 27.3](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_3-release-notes) and uses radians. On a real iPhone Duo a closed phone cannot be opened by a test.
- [`XCUIVoiceOverService`](https://developer.apple.com/documentation/xcuiautomation/xcuivoiceoverservice) (iOS 27) moves VoiceOver and returns what it says. Use it on iPhone 17 for journey 3: the song row must speak title, artist and state once. Xcode 27.2 noted that [VoiceOver cannot read the iPhone Duo screen in Device Hub](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_2-release-notes), so do not rely on it there.
- The audit does not replace a person using VoiceOver. Keep the real-device checks in the plan.

**`Scripts/test.sh`, core command:**

```bash
xcodebuild test -project iMusic.xcodeproj -scheme iMusic -testPlan Journeys \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=27.3' \
  -resultBundlePath "build/journeys.xcresult"
```

Repeat for iPhone SE (3rd generation), iPhone Duo, iPad 13-inch, and one iPhone on iOS 26.1. Check the exact names with `xcrun simctl list devicetypes`.

---

# Open questions for the owner

1. Approve 10 iPhone Duo frames in Figma before slice c? The work in findings 1, 7 and 8 depends on it.
2. iOS 26.1 as the minimum?
4. Bangla in version 1.1?

# What I could not confirm

- Size classes and exact width for half of the iPhone Duo screen in Split View.
- Point size of the 2026 iPad mini.
- Whether widgets now run in the iPhone Duo Simulator.
- How the MiniPlayer zoom behaves on iOS 27.3: the bug reports are from iOS 26 versions.
- Hinge, safe-area and fold numbers come from developers' Simulator tests, not Apple documents.

---

# Appendix A: `Scripts/make-fixtures.sh`

Run here with ffmpeg 6.1: it makes 17 audio test files and a cover image, 8.9 MB. All are generated tones, so there are no rights problems. I checked formats, tags, embedded covers, the duplicate, that `damaged.flac` has readable tags but gives no sound, and that `join-a` plus `join-b` decode to exactly the original tone, which makes them a true gapless test. Commit the output, so the Mac does not need ffmpeg.

```bash
#!/bin/bash
# Makes short, rights-free test songs. Needs ffmpeg. Usage: make-fixtures.sh OUTDIR
set -euo pipefail
OUT="${1:?output folder}"; mkdir -p "$OUT"
ff() { ffmpeg -hide_banner -loglevel error -y "$@"; }

# Cover art: plain violet square
ff -f lavfi -i "color=c=0x7A3CFF:s=600x600" -frames:v 1 "$OUT/cover.png"

# song FILE HZ SECONDS RATE TITLE ARTIST ALBUM TRACK GENRE  [encoder options...]
song() {
  local f="$1" hz="$2" s="$3" sr="$4" t="$5" ar="$6" al="$7" n="$8" g="$9"; shift 9
  ff -f lavfi -i "sine=frequency=$hz:sample_rate=$sr:duration=$s" -ac 2 \
     -metadata title="$t" -metadata artist="$ar" -metadata album="$al" \
     -metadata track="$n" -metadata genre="$g" -metadata date=2026 "$@" "$OUT/$f"
}
song a01.flac 440 12 44100 "First Light"  "Test Artist" "Joined Album" 1 Ambient -c:a flac -sample_fmt s16
song a02.flac 554 12 44100 "Second Light" "Test Artist" "Joined Album" 2 Ambient -c:a flac -sample_fmt s16
song hires.flac 330 12 96000 "Wide Open"  "Hi-Res Band" "Studio"       1 Jazz    -c:a flac -sample_fmt s32 -bits_per_raw_sample 24
song alac.m4a 392 12 44100 "Apple Tree"   "Test Artist" "Formats"      1 Pop     -c:a alac
song aac.m4a  349 12 44100 "Compressed"   "Test Artist" "Formats"      2 Pop     -c:a aac -b:a 256k
song mp3.mp3  294 12 44100 "Old Friend"   "Test Artist" "Formats"      3 Rock    -c:a libmp3lame -b:a 320k
song wav.wav  262 12 48000 "Plain Wave"   "Test Artist" "Formats"      4 Rock    -c:a pcm_s24le
song aiff.aiff 247 12 44100 "Big Endian"  "Test Artist" "Formats"      5 Rock    -c:a pcm_s16be -write_id3v2 1
song bangla.mp3 220 12 44100 "আমার সোনার গান" "পরীক্ষা শিল্পী" "বাংলা অ্যালবাম" 1 Folk -c:a libmp3lame
song long.mp3 200 12 44100 "A Very Long Song Title That Must Wrap or Truncate Cleanly at the Largest Text Size" \
     "An Artist With a Long Name and Several Guests" "Formats" 6 Rock -c:a libmp3lame
song short.wav 500 1 44100 "One Second" "Test Artist" "Formats" 7 Rock -c:a pcm_s16le

# Put the cover inside two files. Every other song tests the "no artwork" design
for f in a01.flac mp3.mp3; do
  ff -i "$OUT/$f" -i "$OUT/cover.png" -map 0:a -map 1:v -c copy -disposition:v attached_pic "$OUT/tmp.${f##*.}"
  mv "$OUT/tmp.${f##*.}" "$OUT/$f"
done

# Same bytes, new name: must be skipped as a duplicate
cp "$OUT/a01.flac" "$OUT/a01-copy.flac"
# No tags at all: title must fall back to the file name
ff -f lavfi -i "sine=frequency=180:duration=12" -map_metadata -1 -c:a libmp3lame "$OUT/untagged file.mp3"
# Damaged: valid start, then random bytes
head -c 4000 "$OUT/a02.flac" > "$OUT/damaged.flac"; head -c 20000 /dev/urandom >> "$OUT/damaged.flac"
# Unsupported type
printf 'not audio' > "$OUT/old.wma"
# Gapless pair: one tone cut in two. Any gap or click at the join is measurable
ff -f lavfi -i "sine=frequency=441:sample_rate=44100:duration=20" -ac 2 -c:a pcm_s16le "$OUT/.whole.wav"
ff -i "$OUT/.whole.wav" -af "atrim=end_sample=441000" -c:a flac -metadata title="Join A" -metadata album="Gapless" -metadata track=1 "$OUT/join-a.flac"
ff -i "$OUT/.whole.wav" -af "atrim=start_sample=441000,asetpts=PTS-STARTPTS" -c:a flac -metadata title="Join B" -metadata album="Gapless" -metadata track=2 "$OUT/join-b.flac"
rm "$OUT/.whole.wav"
```

Also make a second Bangla file by hand in code: the same artist name with the other form of য় (`U+09AF U+09BC` against `U+09DF`), for the test in finding 13. In journeys, the key in an identifier is the file name without its ending: `a01.flac` gives `song.row.a01`.
