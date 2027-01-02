# Tasks

Claim a task before starting: write the tool, the branch and the status in its row.
Status: open, taken, review, done. One task is one branch and one small pull request.

## Gate 0: first green Mac build

Nothing else in the app starts before this is done. It proves the database, scanner and tests on a real compiler.

| ID | Task | Files | Tool | Status |
| --- | --- | --- | --- | --- |
| G1 | Push to GitHub, run CI, fix every compile error and failing test | all of slice a | lead | done, CI run 53186319178, pull request 1 |
| G2 | Read `docs/reviews/slice-a-code.md` and confirm each fix in CI | slice a | reviewer, another tool | done with G1: every fix has a test that passes in CI |

## Slice a: library

| ID | Task | Files | Needs | Status |
| --- | --- | --- | --- | --- |
| A1 | Queue, scan compare, duplicates, search, lyrics, smart rules, stations, FLAC reader | `Packages/iMusicCore` | none | done, 118 core tests with slices b and c |
| A2 | Database, folder access, scanner, import, first screen | `App`, `Core`, `Features/Library` | G1 | done |
| A3 | Music app songs with `MPMediaQuery`, behind `MediaLibraryProviding`, with a fake for tests | `Core/Library/MediaLibrary*.swift` | G1 | review, pull request 6. Real Music app songs need an iPhone |
| A4 | Waveform peaks, loudness, true peak and frame count in one decode pass | `Core/Library/AudioAnalyzer.swift` | G1 | review, pull request 6 |
| A5 | Xing and LAME header reader for the gapless trim | `Packages/iMusicCore/Sources/iMusicCore/Library/MP3Header.swift` | none | review, pull request 6. MP3 trim on iOS is being measured |
| A6 | Share Sheet extension that copies to an Inbox | `iMusicShare` | G1, final app ID | open |
| A7 | Removed Songs list with Restore | `Core/Persistence`, `Features/Settings` | G1 | review, pull request 6 |

## Slice b: playback

| ID | Task | Files | Needs | Status |
| --- | --- | --- | --- | --- |
| B1 | EngineLab: decoder, mixer, recording, tests T1 and T3 | `EngineLab` | G1, A5 | open |
| B2 | EngineLab on a real iPhone: T2 and T4 to T12, then the decision table | `docs/engine-test.md` | B1, owner's iPhone and developer account | open |
| B3 | `PlaybackController` with a fake renderer | `Core/Audio` | G1 | review, pull request 6 |
| B4 | Winning renderer, session and interruption rules | `Core/Audio` | B2, B3 | review, pull request 6, with AVAudioEngine. The final engine needs B2 |
| B5 | Save and restore the queue and position | `Core/Audio/QueueStore.swift` | B3 | review, pull request 6 |
| B6 | Lock Screen and remote buttons | `Core/Audio/NowPlayingBridge.swift` | B4 | review, pull request 6 |

## Slice c: screens

| ID | Task | Files | Needs | Status |
| --- | --- | --- | --- | --- |
| C0 | iPhone Duo frames D1 to D10 in Figma | Figma | owner's approval | open |
| C1 | Tokens from Figma, with contrast tests | `DesignSystem` | G1 | review, pull request 6 |
| C2 | Tabs, sidebar, MiniPlayer, and the opening test for Now Playing | `App`, `Features/Player` | C1, B3 | review, pull request 6 |
| C3 | Library screens | `Features/Library` | C2 | review, pull request 6 |
| C4 | Search | `Features/Search` | C2 | review, pull request 6 |
| C5 | Smart collections and stations | `Features/Smart` | C2 | review, pull request 6 |
| C6 | Onboarding and settings | `Features/Onboarding`, `Features/Settings` | C2 | settings in review, pull request 6. Onboarding in review, pull request 7. Its third choice becomes AirDrop and Share Sheet (Figma 02) after A6 |

## Slices d, e, f

| ID | Task | Status |
| --- | --- | --- |
| D1 | Now Playing, waveform, lyrics, Up Next, sleep timer | review, pull request 6 |
| D2 | iPad and large text: compare every screen with Figma | open |
| D3 | New smart playlist with rules (Figma 26, 69) | open |
| D4 | Select several songs (Figma 47) | open |
| E1 | Widgets and Control Center | open, needs the final app ID |
| E2 | App Store page and TestFlight | open, needs the owner's developer account and the app name |
| F1 | CarPlay | open, needs Apple's permission |
