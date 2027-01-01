# iMusic development plan

January 1, 2027

The core of iMusic is built and passes 75 tests, and the first app slice is written. The next gate is the first Mac build on GitHub, which needs your GitHub account. Four specialist reviews and one code review changed this plan on January 1, 2027.

## Where the work stands

| Part | State | Proof |
| --- | --- | --- |
| Design, V4.1 in [Figma](https://www.figma.com/design/yhmWRgaDv87pjDsDAQUKhU) | Done | 86 iPhone screens, plus dark, iPad, CarPlay and widgets |
| Core: queue, shuffle, scan rules, duplicates, search, lyrics, smart rules, stations, FLAC reader | Done | 75 automatic tests pass |
| Slice a: database, folders, scanner, import, first screen | Written | Passes a type check without a Mac. Not yet compiled by Xcode |
| Automatic Mac builds and end-to-end tests | Written | The setup file is checked. It has never run |
| GitHub, app name, developer account | Waiting for you | See the decisions below |
| Slices b to f | Not started | Split into tasks |

## Decisions for you

| # | Decision | Recommended | Why |
| --- | --- | --- | --- |
| 2 | GitHub repository | Private on GitHub Pro, or public | Mac builds are [free for public repositories](https://docs.github.com/en/billing/concepts/product-billing/github-actions). A private one on the Free plan can’t block untested merges |
| 3 | iPhone Duo | Add 10 frames to Figma before slice c | It is on sale, and [Apple requires its screenshots from April 2027](https://developer.apple.com/news/?id=kkphp5qo) |
| 4 | Minimum iOS | iOS 26.1 | On 26.0 an empty MiniPlayer bar can’t be hidden |
| 5 | Edit Tags | Saves in iMusic only, never in your files | Your original files stay safe |
| 6 | Smart stations in version 1 | Match by artist and genre | Mood and tempo need audio analysis that is not in your spec |
| 7 | Bangla | English in version 1, Bangla in 1.1 | Bangla song names already work. All app text is prepared for translation from slice c |

## How the AI team works

*Diagram: No AI tool approves its own work, and you make the final decisions (how one task travels · 8 stations)*

Lead · Splits the plan into small tasks · Gives each one its own files\
Builders, in parallel · Claude, Codex, Antigravity · One task, one branch each\
Free checks · Core tests and type check · No Mac needed\
Mac build on GitHub · Xcode 27.3, iPhone and iPad · Unit and end-to-end tests\
Review by another tool · Never the one that wrote it · Problems go back to the builder\
Merge · Only when every check is green · and the review is answered\
Your iPhone · Sound, AirPlay, calls, VoiceOver · Installed through TestFlight\
Only you decide · App name, design changes, spending, signing and passwords, · new outside code, and every App Store step

Every tool reads the same rules from one file, `AGENTS.md`, so they can work at the same time without breaking each other.

| Tool | Role here | Connected? |
| --- | --- | --- |
| Claude | Lead, builder and reviewer | Yes, it is working now |
| OpenAI Codex | Builder, and reviewer of Claude’s work | Its rules and five roles are ready. You sign in with your own account |
| Google Antigravity | Builder, and design checks against Figma | Its rules and five roles are ready. You sign in with your own account |
| “qai” | Not clear yet | A small tool with this name exists, but it is too weak for this app. Tell Claude which one you mean |

The five roles are core builder, app builder, test engineer, design checker and reviewer. Tasks, files and order are in `docs/TASKS.md`.

## What you need

- A GitHub account connected to Claude. This starts the automatic builds
- A paid Apple Developer Program membership at the start of slice b. The Simulator has no music library, so the playback test needs a real iPhone
- An iPhone on iOS 26.1 or later, and an AirPlay 2 speaker for the sound checks
- A Mac is no longer required for daily work. CarPlay testing still needs one, with your iPhone connected

A Mac build costs [$0.062 a minute](https://docs.github.com/en/billing/reference/actions-runner-pricing) on a private repository, after the included monthly amount. Builds run only for finished work, which keeps this low.

## Technical choices

### Minimum iOS 26.1, built with Xcode 27.3

At the end of November 2026, iOS 27 and iOS 26 together ran on about 93% of devices in [TelemetryDeck’s survey](https://telemetrydeck.com/survey/apple/iOS/majorSystemVersions). From April 2027, [Apple accepts only apps built with the iOS 27 SDK](https://developer.apple.com/app-store/submitting), so the project starts on it. The MiniPlayer uses the system bar that [can be hidden when nothing plays](<https://developer.apple.com/documentation/swiftui/view/tabviewbottomaccessory(isenabled:content:)>).

### One layout system for every size

Layout follows the space available, never the device. That covers iPhone SE, every iPhone, iPad windows, and iPhone Duo closed (466 × 678 points) and open (951 × 669). Opening or closing a Duo never loses the song, the screen or the place in a list. On a Duo the tab bar moves to the side, and no button sits on the fold.

### Playback engine

| Need in the design | AVQueuePlayer | AVAudioEngine | Sample-buffer renderer |
| --- | --- | --- | --- |
| Gapless joins | Good, not exact | Exact | Exact |
| Crossfade | Needs two players | Yes | Yes, mixed before output |
| Match song volume | Lower only | Yes | Yes |
| Songs from the Music app | Yes | Yes, as decoded sound | Yes |
| AirPlay 2 long buffer | Yes | No | Yes |

The sample-buffer renderer is the first choice, because Apple names it as [one of two routes to the AirPlay 2 long buffer](https://developer.apple.com/documentation/avfoundation/supporting-airplay-in-your-app) and it allows our own mixing. A small test app, EngineLab, decides before any player screen is built:

1. If it passes all pass/fail tests, it is used everywhere.
2. If only AirPlay fails, AVQueuePlayer plays on AirPlay, without crossfade there.
3. If it fails on the iPhone itself, AVAudioEngine replaces it.
4. AVQueuePlayer alone is the last resort. Crossfade then leaves the design.

The 12 tests and their limits are in `docs/reviews/audio.md`.

### Storage

- The library stays in the app’s own folder. iOS can close an app that holds a shared database open in the background.
- Widgets read a small snapshot file that the app writes after each change.
- A plain actor stands in front of the database, so a scan never makes scrolling stutter.
- The queue and position are saved, so Play works after iOS closes the app.

## Structure and file tree

*Diagram: Every screen and system control goes through one player and one library (app structure · 2 owners, 2 services)*

Screens · iPhone and iPad views in SwiftUI · Show state, send actions, hold no logic\
System controls · Lock Screen, AirPods, widgets, CarPlay · Send the same actions as the screens\
PlaybackController · The only owner of what is playing · Uses PlayQueue for order, shuffle, repeat · Handles calls, unplugging, sleep timer\
LibraryStore · The only writer of the library · Turns a track ID into a file to play · Undo, favorites, play counts, playlists\
AudioRendering · Decodes, joins, fades, matches volume · Can be replaced without touching the rest\
LibraryScanner · Finds new, changed and missing files · Reads tags, artwork and waveforms\
Speaker, headphones, AirPlay, car\
Music app, linked folders, imports

A button on the Lock Screen and a button in the app run the same code, so they can never disagree.

```text
iMusic/
├─ AGENTS.md, CLAUDE.md, .claude/, .codex/, .agents/   AI team rules and roles
├─ project.yml                    makes the Xcode project
├─ .github/workflows/ci.yml       automatic builds and tests
├─ Packages/iMusicCore/           pure logic, tested without a Mac
│  └─ Queue/  Library/  Lyrics/  Smart/
├─ App/                           entry point, services, root view
├─ Core/
│  ├─ Audio/                      player, renderer, session, Lock Screen, saved queue
│  ├─ Library/                    scanner, folders, import, tags, artwork
│  └─ Persistence/                models, database, store
├─ DesignSystem/                  colors, type, spacing, components
├─ Features/                      Onboarding, ListenNow, Library, Search, Smart, Player, Settings
├─ TestSupport/                   test start mode and identifiers, never in the release
├─ Fixtures/                      generated test songs, no real music
├─ iMusicTests/  iMusicUITests/   unit and end-to-end tests
├─ iMusicWidgets/  iMusicShare/   added in slices a and e
├─ CarPlay/                       added in slice f
├─ Scripts/                       type check, app tests, test songs
└─ docs/                          this plan, tasks, full reviews
```

## Data contracts

Nine SwiftData models hold the library: source, track, track detail, album, artist, playlist, playlist entry, play event and ignored file. The full code is in `Core/Persistence/LibrarySchema.swift`. These rules protect the user’s data:

| Case | Rule |
| --- | --- |
| A song is scanned again | Favorites, play counts and edits never change. A record is looked up before anything is added |
| A file is renamed or moved | It stays the same song, matched by date and size, then by content. Never guessed when two files fit |
| A folder is unplugged or a scan stops halfway | Songs stay, marked as missing. Nothing is deleted or called damaged |
| The same folder is linked again | It reconnects, with all history |
| Remove from library | Undo for 6 seconds, or until closed when VoiceOver or Switch Control is on. The file stays. A Removed Songs list in Settings can restore it |
| Same file imported twice | No second copy is made, after every byte is compared |
| Same song in two formats | Both stay. Lists show the best copy that can play now |
| Edited tags | Kept apart from the file’s tags, and they win everywhere |
| The library file can’t be opened | The app says so and keeps the file |
| Format badge | Hi-Res when lossless and above 48 kHz. Lossless for other FLAC, ALAC, WAV and AIFF |

## Playback contracts

The queue is finished and tested in `iMusicCore`. The player around it follows these rules:

- **Order:** shuffle plays each song once per round. Turning it off continues in the original order. Play Next songs come first.
- **Prepared songs are the played songs.** The engine gets several songs ahead, also across a new shuffle round, because AirPlay 2 can ask for minutes of sound.
- **Every sound event names its load.** A late “finished” message from an old song can’t skip the new one.
- **Titles and play counts change when a song is heard,** not when it is decoded.
- **Calls and alarms:** music resumes only when iOS recommends it and the call is what paused it. Unplugged headphones never resume by themselves.
- **Crossfade:** never between two songs that follow each other on the same album, and never after Next.
- **Volume matching:** one level for a whole album, and quiet songs are never raised into distortion.
- **Failures:** a damaged song is skipped once. If every song fails, playback stops with a message.

## Build slices

Each slice ends with a green Mac build, its end-to-end tests, and a review by a tool that didn’t write it.

| Slice | Builds | Automatic proof | You check on an iPhone |
| --- | --- | --- | --- |
| a. Library | Database, folders, scanner, import, Music app songs, waveforms, Share Sheet | Every format, rename, missing folder, undo, 10,000 songs | Link a folder, restart, songs still open |
| b. Playback | EngineLab first, then player, Lock Screen, calls, saved queue | Joined files match sample by sample, with no gap | Gapless, calls, AirPlay, one hour with the screen off |
| c. Screens | Design system, tabs and sidebar, MiniPlayer, library, search, smart, settings | 16 user journeys, screenshots, accessibility audit | VoiceOver, feel and speed |
| d. Player | Now Playing, waveform scrubber, lyrics, Up Next, folders and formats | Lyric timing, queue edits, iPhone Duo open and closed | Drag to open and close, AirPlay and back |
| e. Release | Widgets, Control Center, iPad check, App Store page | Widgets with no music and no artwork | TestFlight for a week |
| f. CarPlay | Lists and player in Apple’s templates | List limits and order | In a car, after Apple grants permission |

## Testing

| Level | When it runs | Cost |
| --- | --- | --- |
| Core tests | Every change | Almost free |
| App build, unit tests and 5 short end-to-end flows on iPhone and iPad | When work is ready for review | Mac minutes |
| All journeys, screenshots and accessibility audit | Every night, only if something changed | Mac minutes |
| Oldest iOS | Every week | Mac minutes |
| Sound, AirPlay, calls, battery, VoiceOver, CarPlay | Before each release | Your time |

End-to-end tests start with an empty library and scan generated songs with the real scanner. They never use real music or the internet.

## App Store preparation

- Privacy policy, both on a public page and inside the app
- A privacy file for the app, the widgets and the Share Sheet. The app’s first version is written
- Permission text for the Music app, folder sharing and background audio. Written
- Sample songs and short instructions for Apple’s reviewer, because an empty library looks broken
- Screenshots for iPhone, iPhone Duo and iPad, with invented artists only
- The EU trader declaration, age rating and support page
- [CarPlay permission](https://developer.apple.com/documentation/carplay/preparing-your-ios-app-for-carplay-development), requested as soon as your developer account is active

## Limits and risks

### What iOS does not allow

| Limit | What iMusic does |
| --- | --- |
| Songs kept only in Apple Music, or copy protected, give no file to other apps | Hidden by default, with a clear reason when shown |
| Apps cannot list AirPlay speakers | Change Output opens Apple’s own picker |
| Apple draws the Lock Screen and Dynamic Island player | iMusic sends title, artwork, time and buttons |
| CarPlay uses Apple’s templates, [5 levels deep at most](https://developer.apple.com/documentation/carplay/building-your-apps-initial-carplay-interface) | Short lists, favorites and recent items first |
| Widgets refresh at times iOS chooses | The waveform in a widget moves in steps |
| WMA files cannot be decoded | Shown as unsupported, never dropped silently |

### Main risks

| Risk | How we reduce it |
| --- | --- |
| Slice a has never met the real Xcode compiler | It is the first gate. No other app work starts before it is green |
| The sound engine is harder than planned | EngineLab decides with numbers, and three fallbacks are ready |
| Several AI tools break each other’s work | One task, one branch, fixed files, and review by another tool |
| Mac build costs grow | Free checks run first, and the spending limit is yours to set |
| The Now Playing opening animation has known iOS bugs | Tested first in slice c, with a standard sheet as the fallback |
| USB audio at 96 or 192 kHz may not work as people expect | Measured on a real device, and not advertised before that |
