# iMusic plan review: audio

Reviewed: `/home/claude/imusic/docs/PLAN.md`, all 467 lines. Date: 2027-01-01. The plan was not edited.

**Verdict.** The engine choice is right. Apple names AVSampleBufferAudioRenderer with its synchronizer as one of two routes to AirPlay enhanced buffering, and it is the one meant for apps that process samples. But the plan cannot be built as written: the padding rule cuts real audio, the engine contract cannot fill an AirPlay 2 buffer, and the engine test has no pass mark.

**How sure each claim is**

- *Documented*: in Apple documentation, an Apple SDK header or a WWDC session.
- *Measured by others*: a third party published a test. Most of these ran on macOS, not iOS.
- *My judgement*: an engineering choice or a number I picked. Marked where it matters.
- Nothing here ran on an iPhone. The Swift was not compiled, because this machine has no Swift toolchain. I did run the fixture recipe and the MP3 header formula (section "Fixtures").

| # | Severity | Finding |
| --- | --- | --- |
| 1 | Blocker | Trimming padding ourselves would trim many files twice |
| 2 | Blocker | The engine accepts one next song; AirPlay 2 asks for minutes, and shuffle cannot be predicted |
| 3 | Blocker | The engine test has no pass/fail criteria, and the fallback skips a better option |
| 4 | Important | iOS 27 replaced the renderer and interruption APIs; the plan does not choose |
| 5 | Important | AVAssetReader is not built for real time and can fail in the background |
| 6 | Important | No limit on buffered audio: up to hundreds of MB for Hi-Res on AirPlay 2 |
| 7 | Important | Flush can fail, and the system can flush by itself |
| 8 | Important | `elapsed` cannot be read as written, and there is no song-to-clock map |
| 9 | Important | Crossfade rules and mixed sample rates are missing |
| 10 | Important | Match Song Volume needs peak and album loudness, and gain inside the samples |
| 11 | Important | Audio session setup, interruptions and media reset are not specified |
| 12 | Important | Widget and control playback has no design, and the queue is never saved |
| 13 | Important | Lock Screen: two APIs that must not be mixed, and a known Swift 6 crash |
| 14 | Important | 96/192 kHz output is checked but never built |
| 15 | Minor | Seeking is approximate by default in MP3 |
| 16 | Minor | Sleep timer: fade, crossfade and suspension are undefined |
| 17 | Minor | CarPlay: depth counts the root, and there may be no phone window |
| 18 | Minor | Siri is promised but no slice builds it |
| 19 | Minor | A database lock at suspension kills the app |

---

## Blockers

### 1. Trimming padding ourselves would trim many files twice

**Plan, line 453 and line 82:** "Trim by the file's own padding data"; `TrackDecoder.swift` "trims padding".

**What breaks.** Apple's decoders already trim many files. A second trim removes real music at both ends, which makes the gap problem worse.

- MP3: Core Audio trims by the LAME fields only when the encoder name starts with `LAME`. Files written by ffmpeg say `Lavc` and are left untrimmed, 576 frames late. Measured with AVAudioFile and AVPlayer on macOS ([nsgo #6042](https://github.com/nsgo-dev/nsgo/issues/6042)).
- M4A: AVAssetReader returned sample-exact PCM from a file with a normal edit list, with no trim attachments left to apply ([deadpan measurement, macOS 26.5](https://github.com/micthiesen/deadpan/blob/main/docs/qualification/native-audio-2026-09-28.md)).
- M4A without a `roll` sample group: AVFoundation removes 2,112 extra frames ([mediabunny #549](https://github.com/Vanilagy/mediabunny/issues/549)). That audio cannot be recovered through this path.
- Not measured by anyone I found: AVAssetReader with MP3. The engine test must settle it.

**Replace the risk row with:**

> | Gaps in some MP3 and AAC files, because encoders add silence | Measure first, trim only what is left. The scanner decodes each file once and counts the frames AVAssetReader returns. For MP3 it compares that count with the count in the LAME header and stores the remaining trim. AAC, ALAC, FLAC, WAV and AIFF are never trimmed by us |

**Add to `Track`:**

```swift
var pcmFrames: Int64?        // frames AVAssetReader really returns, at the file's own rate
var trimStartFrames: Int = 0 // extra frames to drop, after the system's own trim
var trimEndFrames: Int = 0
```

**Rule for MP3, run once in the scan:**

```swift
// header: Xing/Info frame with the encoder-delay extension.
// valid = mpegFrames * samplesPerFrame - encoderDelay - encoderPadding
func extraTrim(decoded: Int64, header: GaplessHeader?) -> (start: Int, end: Int) {
    guard let h = header else { return (0, 0) }          // no data: leave it alone
    let surplus = decoded - h.validFrames
    if surplus == 0 { return (0, 0) }                    // the system already trimmed
    guard surplus > 0, surplus <= Int64(4 * h.samplesPerFrame),
          Int64(h.encoderDelay) <= surplus else { return (0, 0) }   // odd file: log, do not cut
    return (h.encoderDelay, Int(surplus) - h.encoderDelay)
}
```

The start trim is the encoder delay alone, not delay plus 529. The macOS measurement shows 576 frames left over, so the decoder's own 529 are already gone. Confirm on iOS in test T1. Count frames with the same reader settings that playback uses.

### 2. The engine accepts one next song; AirPlay 2 asks for minutes, and shuffle cannot be predicted

**Plan, lines 284 and 322:** `func peekNext() -> QueueItem?` and `func prepareNext(_ item: PlayableItem?) async`.

**What breaks.**

- On an AirPlay 2 speaker the renderer asks for up to several minutes of audio; locally it asks for seconds ([WWDC17 session 509](https://nonstrict.eu/wwdcindex/wwdc2017/509)). Short tracks and interludes mean two, three or more songs fit in that window. With one prepared song the buffer runs dry or never fills.
- `peekNext()` takes no random source and cannot change the queue. At the end of a shuffled round with Repeat All, the next round is drawn later, inside `advance(_:using:)`. So `peekNext()` cannot return the song that will really play. The engine would prepare the wrong one.
- Apple's own sample passes the whole remaining list and compares it with what is already scheduled ([Playing custom audio with your own player](https://developer.apple.com/documentation/avfaudio/playing-custom-audio-with-your-own-player)).

**Replace in `PlayQueue`** (delete `peekNext()`):

```swift
/// The songs that will play after `current`, in order. Draws the next shuffle round
/// early if needed, so what is prepared is always what plays. Repeat One returns `current` again.
mutating func upcoming(_ count: Int,
                       using random: inout some RandomNumberGenerator) -> [QueueItem]
```

With Repeat One, each repeat needs its own `QueueItem.id`, or two scheduled copies look the same.

**Replace the protocol:**

```swift
protocol AudioRendering: Actor {
    func start(_ items: [PlayableItem], at seconds: Double, playing: Bool) async throws(PlayFailure)
    func setUpcoming(_ items: [PlayableItem]) async      // everything after the audible song
    func play() async throws(PlayFailure)
    func pause() async
    func seek(to seconds: Double) async throws(PlayFailure)
    func stop() async
    func setMix(_ mix: MixSettings) async                // transition and volume matching
    func pauseAfterFade(seconds: Double) async           // sleep timer
    nonisolated var clock: PlaybackClock { get }         // safe to read from the main actor
    nonisolated var events: AsyncStream<RenderEvent> { get }   // one consumer only
}
enum PlayFailure: Error, Equatable, Sendable { case track(UUID, TrackProblem), sessionRefused, engineFailed }
enum RenderEvent: Equatable, Sendable {
    case itemStarted(UUID)               // heard, not decoded. Advance the queue here
    case itemFinished(UUID)              // heard to the end. Count the play here
    case itemFailed(UUID, TrackProblem)
    case queueEnded, stalled, recovered
    case pausedBySystem                  // the rate went to 0 and we did not ask
}
```

`PlayableItem.id` is the `QueueItem.id`, not the track ID, because one song can be queued twice.

**Add to slice b tests:**

> - The songs handed to the engine are always the songs that play, including across a new shuffle round and with Repeat One.
> - Five 20-second songs in a row play with no gap on an AirPlay 2 speaker.

### 3. The engine test has no pass/fail criteria, and the fallback skips a better option

**Plan, lines 39 and 45:** AVAudioEngine "Songs from the Music app: Not supported"; the test "plays two joined FLAC files, two joined MP3 files and one Music app song. If it fails, the app ships on AVQueuePlayer without crossfade."

**What breaks.**

- "Fails" is undefined, so the decision will be made by feel. The listed files also miss every hard part: AirPlay, skip, queue edits, background, interruptions, crossfade and memory.
- The table cell is wrong. A published example plays a synced Music app song through AVAudioEngine by opening its `assetURL` with AVAudioFile ([Stack Overflow 56867503](https://stackoverflow.com/a/56867503)). Separately, AVAudioPlayerNode plays any PCM buffer it is given ([Apple](https://developer.apple.com/documentation/avfaudio/avaudioplayernode)), so the AVAssetReader path feeds it too.
- So if only the *output* part fails, AVAudioEngine keeps exact joins, crossfade and volume matching. Dropping to AVQueuePlayer throws them away for nothing.
- "So nothing else changes" is not true for AVQueuePlayer. Its volume runs from 0 to 1 ([Apple](https://developer.apple.com/documentation/avfoundation/avplayer/volume)), so quiet songs cannot be raised. Apple's header promises joins only as gapless as conditions allow.
- Apple says an app may use different playback APIs for AirPlay and for other routes ([WWDC23 session 10238](https://developer.apple.com/videos/play/wwdc2023/10238)).

**Replace the table row:**

> | Songs from the Music app | Yes | Yes | Yes |

**Replace the paragraph at line 45:**

> This is the riskiest part, so slice b opens with a small test app, **EngineLab**. The decoder and mixer are shared; only the output is swapped. Three outputs are tested: A sample-buffer renderer, B AVAudioEngine, C AVQueuePlayer. Each has the same numbered tests and pass marks. If A passes, we ship A. If A passes everywhere except AirPlay, we ship A for local sound and C for AirPlay. If A fails locally, we ship B, and AirPlay works without the long buffer. C alone is the last resort, and then crossfade and raising quiet songs are removed from Settings. The result table is saved in `docs/engine-test.md` before any player code is written.

The full test app is specified at the end of this file.

---

## Important

### 4. iOS 27 replaced the renderer and interruption APIs; the plan does not choose

**What breaks.** The plan targets iOS 26 and builds with the iOS 27 SDK, but does not say which API it uses. An engineer following current docs will write code that does not run on iOS 26.

| Area | Works on iOS 26, deprecated in 27.0 | iOS 27 only |
| --- | --- | --- |
| Enqueue | [`enqueue`](https://developer.apple.com/documentation/avfoundation/avsamplebufferaudiorenderer/enqueue(_:)), `requestMediaDataWhenReady`, `flush`, [`addRenderer`](https://developer.apple.com/documentation/avfoundation/avsamplebufferrendersynchronizer/addrenderer(_:)) | [`AVSampleBufferAudioRenderer.Receiver`](https://developer.apple.com/documentation/avfoundation/avsamplebufferaudiorenderer/receiver) |
| Interruptions | [`interruptionNotification`](https://developer.apple.com/documentation/avfaudio/handling-audio-interruptions) | `didBecomeInactiveNotification`, `resumptionRecommendationNotification` |
| Reading | `copyNextSampleBuffer`, `startReading` | none needed: [`outputProvider(for:)`](https://developer.apple.com/documentation/avfoundation/avassetreader/outputprovider(for:)) and `start()` exist from iOS 26 |

**Add after line 45:**

> With iOS 26 as the minimum, version 1 uses the renderer calls that exist on both systems (`addRenderer`, `requestMediaDataWhenReady`, `enqueue`, `flush`). They are deprecated in iOS 27 but still present, and all of them stay in one file, `SampleBufferRenderer.swift`. The decoder uses the iOS 26 `outputProvider(for:)`. Interruptions are the exception: iOS 27 uses the new session notifications, iOS 26 uses the old one, and never both, or a call would resume playback twice. When the minimum becomes iOS 27, only `SampleBufferRenderer.swift` moves to `Receiver`.

### 5. AVAssetReader is not built for real time and can fail in the background

**What breaks.**

- Apple's guide says the reader and writer classes are not meant for real-time processing ([AVFoundation Programming Guide](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/AVFoundationPG/Articles/05_Export.html)). It works for music because we decode ahead, but only with a real cushion and never on the thread that handles Pause and Next.
- Developers report error -11847 (operation interrupted) after the app was paused and sent to the background. The reader is dead and must be rebuilt at the same position ([Stack Overflow 15729742](https://stackoverflow.com/questions/15729742/cant-continue-reading-from-avassetreaderoutput-after-going-to-background-and-ba)).
- One report matches our case exactly: a Music app song keeps playing in the background, then starting the reader for the next song fails ([7615422](https://stackoverflow.com/questions/7615422/avassetreader-fails-after-the-app-is-put-in-the-background-why)). Both reports are old, so treat them as a test case, not a certainty.

**Add a risk row:**

> | The decoder stops in the background or after a long pause | Every song can be reopened at an exact frame. Error -11847 rebuilds the decoder at the last frame sent, twice at most, before the song is reported as failed. Each song opens its decoder while the one before is still playing. Tested with the screen locked for an hour |

### 6. No limit on buffered audio

**What breaks.** The renderer's appetite depends on the route: seconds locally, minutes on AirPlay 2 ([WWDC17](https://nonstrict.eu/wwdcindex/wwdc2017/509)). Our mixer sends stereo 32-bit float PCM. Five minutes of that is 106 MB at 44.1 kHz and 461 MB at 192 kHz (rate × 8 bytes × 300 s). How much counts against our app is not documented, so it must be measured. A deep buffer also makes each volume or crossfade change mean more flushing and decoding again.

There is a trap in the obvious fix. If we stop feeding while the renderer is still ready, it keeps calling our block. We must stop the request and start it again later.

**Add under the engine table:**

> The engine keeps its own limit on audio sent ahead: 10 seconds on local and Bluetooth output, 120 seconds on AirPlay and CarPlay. At the limit it calls `stopRequestingMediaData()` and asks again when the lead falls to three quarters. On AirPlay, audio above 48 kHz is converted to 48 kHz first.

The 10 s, 120 s and 48 kHz figures are my starting values. Tune them in T10. A merged open-source player also limits its lead on device outputs ([AudioStreaming #167](https://github.com/dimitris-c/AudioStreaming/pull/167)).

### 7. Flush can fail, and the system can flush by itself

**What breaks.** Queue edits and route changes work in a demo and then fail at random.

- `flush(fromSourceTime:)` can report failure, for example when the time is too close to the playhead. The queued audio is then unchanged and the old song still plays ([Apple](https://developer.apple.com/documentation/avfoundation/avsamplebufferaudiorenderer/flush(fromsourcetime:completionhandler:))).
- The system can empty the renderer on a route change while the clock keeps running. Apple advises calling `flush()` and enqueuing again from the current time ([Apple](https://developer.apple.com/documentation/avfoundation/avsamplebufferaudiorendererwasflushedautomaticallynotification)). If we ignore it, the progress bar moves in silence.
- With crossfade on, the last seconds of the current song already contain the next one. An edit must flush from the **start of the overlap**, not from the end of the song.

**Add to slice b "Builds":**

> Changing what comes next: stop feeding, flush from the join (or from the start of the crossfade), wait for the result, then feed the new song. If the flush fails, do a full flush and restart the current song from the current position. When the system empties the buffer itself, flush and refill from the current time. Edits that arrive during a flush are merged into one.

### 8. `elapsed` cannot be read as written, and there is no song-to-clock map

**Plan, line 311:** `var elapsed: Double { get }  // read from the audio clock, not stored`.

**What breaks.**

- The renderer knows one continuous timeline, not songs ([WWDC17](https://nonstrict.eu/wwdcindex/wwdc2017/509)). Song 3 starts at, say, 512.4 s on that clock. Someone must map it back.
- `PlaybackController` is on the main actor and the engine is another actor. A synchronous getter cannot wait for it, so this does not compile without a shared, thread-safe snapshot.
- With minutes decoded ahead, "decoded" and "heard" differ. If the queue advances on decode, the title, play count and Lock Screen change minutes early on AirPlay. Apple's sample advances on a boundary observer at each song's end.

**Add to `AudioRendering.swift`:**

```swift
/// Which song is at which point of the continuous timeline. Written by the engine, read by anyone.
final class PlaybackClock: Sendable {
    struct Span: Sendable { let itemID: UUID; let start: CMTime; let end: CMTime?; let offset: Double }
    private let state: Mutex<(spans: [Span], timelineNow: @Sendable () -> CMTime)>
    func position() -> (itemID: UUID, seconds: Double)?   // last span with start <= now
}
```

Use one time scale of 28,224,000 for all joins. It divides exactly by every common rate from 8 to 352.8 kHz (44,100 → 640, 48,000 → 588, 192,000 → 147), so joins never round. Checked by calculation. It does not divide by 384 kHz; convert those files to 192 kHz.

Check in T10 whether the synchronizer's time already includes AirPlay delay. I found no Apple statement on it.

### 9. Crossfade rules and mixed sample rates are missing

**What breaks.**

- Two renderers on one synchronizer is the tempting shortcut for crossfade. With long-form audio, Apple allows one audio renderer per synchronizer ([WWDC17](https://nonstrict.eu/wwdcindex/wwdc2017/509)). The plan's "mixed before output" is right, and should state this as a rule.
- A 44.1 kHz song cannot be added to a 96 kHz song without conversion. The plan does not mention it.
- The renderer accepts a change of format between songs, and Apple says it handles the transition. That is not a promise of a sample-exact join.
- Two full-level songs added together can pass full scale.
- Crossfading a live album or a DJ mix ruins it. The plan gives no rule.

**Add under the engine table:**

> **Joins.** There is always one renderer. Crossfade is mixed in our code, in 32-bit float stereo.
>
> | Case | Rule |
> | --- | --- |
> | Crossfade off, same sample rate | Exact join, no conversion |
> | Crossfade off, different rates | Each song keeps its rate. The join is in order but may not be exact |
> | Crossfade on | Everything is converted to one rate, 48 kHz, when playback starts |
> | Two songs in a row from the same album, in order, not shuffled | Never crossfaded |
> | Short songs | The overlap is at most a third of the shorter song |
> | User taps Next, or Repeat One | No crossfade |
> | Overlap too loud | A limiter keeps peaks under -1 dBFS |
>
> The fade is equal-power: `cos` for the song going out, `sin` for the song coming in. The song's title changes at the middle of the overlap.

### 10. Match Song Volume needs peak and album loudness, and gain inside the samples

**Plan, line 169:** `var loudness: Double?  // LUFS, for Match Song Volume`.

**What breaks.**

- Loudness alone cannot say how far a quiet song may be raised before it clips. Peak is needed too.
- Matching each track on its own changes the level at every join of a continuous album. AES recommends one gain for the whole album, taken from its loudest track ([AES](https://aes.org/resources/audio-topics/loudness-project/loudness-normalization)).
- `AVSampleBufferAudioRenderer.volume` acts on everything queued, so it cannot change exactly at a join. A developer also reports that it has no effect on a HomePod ([Apple forums 674583](https://developer.apple.com/forums/thread/674583)), and another player applies it locally only ([#167](https://github.com/dimitris-c/AudioStreaming/pull/167)).

**Replace line 169:**

```swift
var loudness: Double?       // integrated LUFS of the whole song
var truePeak: Double?       // dBTP. Limits how far a quiet song is raised
```

**Add to `Album`:**

```swift
var loudestTrackLUFS: Double?   // one gain for the whole album
var truePeak: Double?
```

**Add to "Rules the data must follow":**

> | Match Song Volume | Songs aim for -16 LUFS. Songs from one album played in order share one gain, which puts the album's loudest song at -14 LUFS. Gain is never above `-1 - truePeak` dB or +6 dB. It is applied to the samples before they are sent. A song not measured yet plays at its own level. Turning the setting on or off refills the buffer from half a second ahead |

The two LUFS targets come from [AES TD1008](https://aes.org/wp-content/uploads/2026/10/20210924_TD1008_v3.13.pdf). The +6 dB limit is my choice. Measuring needs the whole file decoded, so do it in the same pass as the waveform and the frame count from finding 1.

### 11. Audio session setup, interruptions and media reset are not specified

**What breaks.** The plan has the `AVInitialRouteSharingPolicy` key (correct, [WWDC23](https://developer.apple.com/videos/play/wwdc2023/10238)) but never sets the session policy in code. Without it the app is not long-form audio. The key alone is not enough.

Other missing cases:

- During a call the system sets the synchronizer's rate to 0 by itself (SDK header, [rate notification](https://github.com/xybp888/iOS-SDKs/blob/master/iPhoneOS13.0.sdk/System/Library/Frameworks/AVFoundation.framework/Headers/AVSampleBufferRenderSynchronizer.h)). `phase` would still say playing.
- Since iOS 17, unplugging also arrives as an interruption for the Now Playing app, as well as a route change ([Apple](https://developer.apple.com/documentation/avfaudio/avaudiosession/setprefersinterruptiononroutedisconnect(_:))). Handling both separately can resume music on the loudspeaker.
- "A phone call pauses and resumes" is not always right. Resume only when the system recommends it and only if the call is what paused us.
- After a media services reset, every audio object must be rebuilt, and playback must wait for the user ([Apple](https://developer.apple.com/documentation/avfaudio/avaudiosession/mediaserviceswereresetnotification)).

**Add to slice b "Builds":**

```swift
// At launch. This does not interrupt other apps.
try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
// Only when the user presses play, off the main thread:
try session.setActive(true)
```

> | Event | What iMusic does |
> | --- | --- |
> | Call, alarm or another app starts | Pause, reason `interruption` |
> | It ends and iOS recommends resuming | Resume only if the reason is still `interruption` |
> | Headphones unplugged, AirPods out of range | Pause, reason `outputRemoved`. Never resumes by itself, even if an interruption end follows |
> | New headphones or speaker | Keep playing, refill the buffer |
> | AirPods detect sleep | Arrives as a normal pause. Do nothing special |
> | The system stops the clock | Update the screen to paused |
> | Media services reset | Rebuild the renderer and the session, stay paused at the same position |
> | The user pauses during a call | Stays paused afterwards |

**Replace line 392's call check with:** "a phone call pauses and resumes; declining a call resumes; pausing during a call stays paused; Settings > Developer > Reset Media Services leaves the song paused in place and Play works".

Sleep detection: developers report a plain pause with no reason given ([Apple forums 842375](https://developer.apple.com/forums/thread/842375)).

### 12. Widget and control playback has no design, and the queue is never saved

**What breaks.** Slice e lists widgets and Control Center buttons, but there is no App Intent in the file tree. And if iOS has closed the app, Play on a widget, in the car or on AirPods has nothing to play: no model stores the queue or the position.

- A playback button must use [`AudioPlaybackIntent`](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities). Then iOS runs it in the app's process, where the player is. A plain `AppIntent` runs in the widget's process by default.
- A developer on Apple's forum fixed a failure to start audio by adding the intent to both targets ([736445](https://developer.apple.com/forums/thread/736445)).
- On a locked device these buttons do nothing until the user unlocks (same Apple page). Only the system player works when locked.
- A start with the app closed can take several seconds ([761677](https://developer.apple.com/forums/thread/761677)), so restoring must be light.

**Add to the file tree:**

```text
├─ Shared/                         in the app and widget targets
│  ├─ PlaybackIntents.swift        PlayPauseIntent, NextIntent, PreviousIntent, PlayPlaylistIntent
│  └─ NowPlayingSnapshot.swift     small file in the App Group that widgets draw from
│  Core/Audio/SavedSession.swift   queue, song and position, restored at launch
```

```swift
struct PlayPauseIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause"
    @Dependency var player: any PlaybackCommanding   // registered in iMusicApp.init, not in a view
    func perform() async throws -> some IntentResult {
        try await player.togglePlayPauseFromSystem()  // restores the saved session if needed
        return .result()                              // return only once sound has started or failed
    }
}
struct SavedSession: Codable, Sendable {              // file in the App Group, not SwiftData
    var queue: PlayQueue
    var position: Double
    var savedAt: Date
}
```

**Move to slice b:** saving and restoring the session. Save on every song change, pause, seek and queue edit, and every 30 seconds while playing. **Add the test:** "Close the app from the app switcher, then press Play on the AirPods or in Control Center: the same song continues within 3 seconds of where it stopped." Whether iOS routes a headset press to a closed app is up to iOS. If it does not, test with the widget.

### 13. Lock Screen: two APIs that must not be mixed, and a known Swift 6 crash

**What breaks.**

- iOS 27 has a new [Now Playing framework](https://developer.apple.com/documentation/nowplaying). Apple warns that using it together with MPNowPlayingInfoCenter and MPRemoteCommandCenter for local playback gives undefined behaviour. The plan does not name either.
- The plan uses Swift 6 and a main-actor controller. MPMediaItemArtwork calls its image block on its own thread, so a block written inside main-actor code crashes ([Apple engineer's reply](https://developer.apple.com/forums/thread/764874)). A December 2026 report shows the same crash on iOS 27.3, about a second after the first song starts ([soundsible #620](https://github.com/Arzuparreta/soundsible/pull/620)).
- `playbackState` applies only to macOS ([Apple](https://developer.apple.com/documentation/mediaplayer/mpnowplayinginfocenter/playbackstate)). On iOS the rate value must be right.

**Replace the `NowPlayingBridge.swift` comment and add to slice b:**

> Version 1 uses `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter` on every system, never the iOS 27 Now Playing framework beside them. The bridge publishes only on play, pause, seek, song change and artwork ready, not on a timer.

```swift
nonisolated func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
    MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
}
info[MPMediaItemPropertyPlaybackDuration] = duration              // needed for scrubbing
info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = clockSeconds   // heard position
info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = 1.0
// Enable: play, pause, togglePlayPause, nextTrack, previousTrack,
// changePlaybackPosition, changeShuffleMode, changeRepeatMode, like.
// Disable skipForward and skipBackward so Next and Previous are the buttons shown.
```

Play and Pause must each be safe to receive twice, because accessories send either the separate or the toggle command.

### 14. 96/192 kHz output is checked but never built

**Plan, line 463:** "a USB DAC at 96 and 192 kHz".

**What breaks.** Nothing in the plan asks iOS for that rate, so the check may simply show 48 kHz. The request is `setPreferredSampleRate`, and the result must be read back from `sampleRate` ([Apple](https://developer.apple.com/documentation/avfaudio/avaudiosession/setpreferredsamplerate(_:))). Sources disagree on what happens next: [BTR](https://www.btrlabs.com/guides/bit-perfect-audio-on-iphone) says a USB DAC follows the request, and [Benefic](https://benefic.com/blog/why-ios-caps-usb-dacs-at-48khz) says iOS stays at 44.1 or 48 kHz. I could not confirm either. I found no test of it with AVSampleBufferAudioRenderer.

**Replace line 463:**

> - [ ] AirPlay 2 and Bluetooth
> - [ ] USB DAC: play 44.1, 96 and 192 kHz files and write down the rate the DAC shows and the rate iOS reports

**Add to slice b:**

> On a USB output, when playback starts from stopped or the user picks a song, the engine asks iOS for the file's sample rate. It never changes the rate at a gapless join. Song Info shows the rate iOS reports, not the rate we asked for. The app and the App Store page do not say "bit-perfect" or "192 kHz output" unless the test shows it.

---

## Minor

### 15. Seeking is approximate by default in MP3

An asset gives exact random access only when asked; formats without timing tables need extra parsing ([Apple](https://developer.apple.com/documentation/avfoundation/avurlassetpreferprecisedurationandtimingkey)). A reader's range is fixed once it starts ([Apple](https://developer.apple.com/documentation/avfoundation/avassetreader/timerange)), so each seek opens a new reader. A developer found the start inexact even with the precise option ([47129043](https://stackoverflow.com/questions/47129043/sample-accurate-extraction-of-chunks-of-audio-using-avfoundation)).

**Add to slice b "Builds":**

> Seeking opens a new reader 100 ms before the target, with precise timing on, and drops frames by their timestamp until the exact position. While a finger is on the scrubber only the label moves; the seek happens on release.

Lyrics depend on this, so it belongs in slice b, before slice d.

### 16. Sleep timer: fade, crossfade and suspension are undefined

Renderer volume may do nothing on AirPlay (finding 10), so a volume fade can end as a sudden stop.

**Add to slice b "Builds":**

> The sleep timer stores an end time, not a countdown. At the end time minus 8 seconds the engine refills the buffer with a fade-out built into the samples, then pauses. If the refill fails, it pauses without a fade. "End of this song" sends no song after the current one and turns crossfade off for that join. If the user pauses before the end, the timer is cancelled. Pressing Play later does not bring it back.

**Add the tests:** timer with the screen locked; timer on AirPlay; end of song with crossfade on.

### 17. CarPlay: depth counts the root, and there may be no phone window

The "5 levels" claim is correct. The detail matters: the root counts, so an audio app can push four more, and a failed push without a completion block throws an exception ([Apple](https://developer.apple.com/documentation/carplay/cpinterfacecontroller/pushtemplate(_:animated:completion:))). Now Playing and Up Next each use a place. Some cars show only 12 rows ([CarPlay Developer Guide](https://developer.apple.com/download/files/CarPlay-Developer-Guide.pdf)). CarPlay can also launch the app with only its own scene.

**Replace "Long lists are cut to the limit, with favorites and recent items first" with:**

> Lists are at most 2 levels under the tab bar, which leaves room for Now Playing and Up Next. List length comes from `CPListTemplate.maximumItemCount`, and every list works with 12 rows. Every push has a completion block. The player is created in `iMusicApp.init`, so the car works when the phone app has never been opened. Opening the CarPlay app does not start or interrupt sound.

### 18. Siri is promised but no slice builds it

Line 59 lists Siri as a system control. No slice, file or capability covers it. "Play my Gym playlist in iMusic" needs real work: the `.audio.playAudio` App Intents schema is iOS 27 only ([Apple](https://developer.apple.com/documentation/appintents/appschema/audiointent/playaudio)), and iOS 26 needs [`INPlayMediaIntent`](https://developer.apple.com/documentation/intents/inplaymediaintent).

**Replace line 59:**

> System controls · Lock Screen, AirPods, CarPlay, widgets, Control Center · Send the same actions as the screens

**Add to slice e:** "Siri: ‘Play [playlist, album, artist] in iMusic’ on iOS 27 with the `playAudio` schema. On iOS 26, only App Shortcuts with fixed phrases." Or state that Siri search is not in version 1.

### 19. A database lock at suspension kills the app

The library is in an App Group and is written when songs end. When the queue ends with the screen locked, iOS suspends the app soon after. Holding a SQLite lock at that moment ends the process with `0xdead10cc` ([Apple](https://developer.apple.com/documentation/xcode/sigkill)).

**Add to "Storage and concurrency":**

> Every save that can happen in the background (play counts, scan batches) is inside `beginBackgroundTask`, started before the write.

Same area: a linked folder's access must stay open while its song is being read. `PlayableItem` opens the folder on creation and closes it when the decoder ends, including after a seek. If the file disappears mid-song, play what is buffered, then report `sourceMissing` and move on.

---

## What I checked and would not change

- Two routes to enhanced AirPlay buffering: correct ([Apple](https://developer.apple.com/documentation/avfoundation/supporting-airplay-in-your-app)). It also covers cars that support it.
- `AVInitialRouteSharingPolicy` = `LongFormAudio`: correct.
- One owner for playback, and Lock Screen and app buttons on one path: right design.
- Apps cannot list AirPlay speakers; the system picker is required: correct.

---

# Engine test: EngineLab

One target, one screen, no SwiftData, no design. It lives in `/EngineLab`. `TrackDecoder`, `Mixer`, `PlaybackClock` and the winning output then move to `Core/Audio` unchanged.

## Screen

- Output picker: A sample buffer, B AVAudioEngine, C AVQueuePlayer.
- Crossfade 0, 3, 6, 12 s. Match volume on/off.
- Song list with the fixtures, plus "Add from Music app".
- Play, pause, next, previous, scrubber, `AVRoutePickerView`.
- "Replace next song", "Seek x50", "Skip x100", "Save log".
- Live readout: heard position, lead in seconds, app memory, route, reported sample rate, renderer status, flush results.

Every event goes to a CSV with a host time. "Record" also writes the PCM sent to the output, placed by timestamp, into a WAV. This WAV makes T1 and T3 exact and needs no cable.

## Fixtures

A continuous 997 Hz tone, 20 s, cut at frame 441,337. That is not a multiple of 1,152 or 1,024, so padding always shows. Run on the Mac:

```bash
SPLIT=441337
ffmpeg -y -f lavfi -i "aevalsrc=exprs='0.4*sin(2*PI*997*t)|0.4*sin(2*PI*997*t)':s=44100:d=20" -c:a pcm_s16le full.wav
ffmpeg -y -i full.wav -af "atrim=end_sample=$SPLIT,asetpts=N/SR/TB" a.wav
ffmpeg -y -i full.wav -af "atrim=start_sample=$SPLIT,asetpts=N/SR/TB" b.wav
for x in a b; do
  ffmpeg -y -i $x.wav -c:a flac $x.flac
  ffmpeg -y -i $x.wav -c:a alac ${x}_alac.m4a
  ffmpeg -y -i $x.wav -c:a aac -b:a 192k ${x}_ffmpeg.m4a
  ffmpeg -y -i $x.wav -c:a libmp3lame -q:a 2 ${x}_lavc.mp3                    # header says Lavc
  ffmpeg -y -i $x.wav -c:a libmp3lame -q:a 2 -write_xing 0 ${x}_noheader.mp3
  afconvert -f m4af -d aac -b 256000 $x.wav ${x}_apple.m4a                     # macOS only
  lame -V2 $x.wav ${x}_lame.mp3                                                # brew install lame
done
```

I ran the ffmpeg lines here. Both parts kept their exact lengths (441,337 and 440,663 frames). The header formula in finding 1 gave those same two numbers from the `Lavc` MP3s, with a delay of 576. The `afconvert` and `lame` lines were not run.

Also needed: the same pair at 96 kHz/24-bit; a 48 kHz pair; 44.1 kHz pink noise for crossfade; five 20-second songs; two joined tracks from one album you own, **synced from the Mac** to the Music app; one damaged file; one real one-hour album.

## Types

```swift
struct PlayableItem: Sendable, Identifiable {
    let id: UUID                     // QueueItem.id
    let trackID: UUID
    let url: URL                     // file or ipod-library
    let sampleRate: Double
    let trimStart: Int, trimEnd: Int // finding 1
    let gain: Float                  // linear, finding 10
    let joinsPrevious: Bool          // same album, next track: no crossfade
}
struct PCMChunk: Sendable {          // interleaved stereo Float32, about 1 s, the first one 0.25 s
    let epoch: Int
    let samples: [Float]
    let firstFrame: Int64            // in the trimmed song
}
```

| Part | Runs on | Job |
| --- | --- | --- |
| `SampleBufferEngine` (actor) | Its own `DispatchSerialQueue`, used as the actor's executor | The only code that touches the renderer and the synchronizer |
| `TrackDecoder` (one per song) | A detached task | Opens the reader, trims, applies gain, sends chunks. Never on the engine queue |
| `Mixer` (pure functions) | Called by the engine | Overlap, limiter. Unit tested |
| `PlaybackClock` | Any thread, `Mutex` | Song and position |
| `PlaybackController` | Main actor | Sends commands, reads `events` |

Apple asks for a single serial queue for all renderer work. Making that queue the actor's executor gives this and Swift 6 safety together.

```swift
actor SampleBufferEngine: AudioRendering {
    private let queue = DispatchSerialQueue(label: "imusic.engine", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private var renderer = AVSampleBufferAudioRenderer()       // replaced after failure or media reset
    private var sync = AVSampleBufferRenderSynchronizer()
    private var slots: [Slot] = []     // slots[0] is heard; the rest follow in order
    private var writeHead = CMTime.zero
    private var epoch = 0              // +1 on every full flush; older chunks are thrown away
    private var isEditing = false      // true while a partial flush is running
    private var wantsToPlay = false

    struct Slot {
        let item: PlayableItem
        var start: CMTime              // on the continuous timeline
        var framesSent: Int64 = 0
        var fifo: [PCMChunk] = []      // decoded, not sent
        var head: [PCMChunk] = []      // first 2 s kept, so Next starts at once
        var isFullyDecoded = false
        var decoder: Task<Void, Never>?
    }
}
```

## Decoder

```swift
// Inside one task. The reader and provider never leave it.
let asset = AVURLAsset(url: item.url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw TrackProblem.unsupported }
let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
    AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
    AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
    AVNumberOfChannelsKey: 2, AVSampleRateKey: runRate ])      // file rate, or 48 kHz with crossfade
let reader = try AVAssetReader(asset: asset)
reader.timeRange = CMTimeRange(start: max(target - preroll, .zero), duration: .positiveInfinity)
let provider = reader.outputProvider(for: output)              // iOS 26
try reader.start()
while let buffer = try await provider.next() {
    try Task.checkCancellation()
    // 1. Use the timestamp to drop frames before target + trimStart.
    // 2. Hold back trimEnd frames until the end is known.
    // 3. Multiply by gain. 4. Cut into chunks. 5. await engine.accept(chunk, for: item.id)
}
await engine.finished(item.id, epoch: epoch)
```

- `accept` waits when that song already has 4 s decoded and not sent. This is the back-pressure. With crossfade on, the limit is the overlap plus 4 s.
- On `AVError.operationInterrupted`, reopen at `firstFrame` of the next missing chunk. Two tries.
- Trims are counted at the file's rate. Scale them if the run rate differs.

## Buffer flow

```text
file -> reader -> trim, gain -> fifo (4 s) -> Mixer -> CMSampleBuffer -> renderer -> output
                                              ^ overlap with the next song's fifo
```

```swift
private func arm() {
    renderer.requestMediaDataWhenReady(on: queue) { [weak self] in
        self?.assumeIsolated { $0.feed() }
    }
}
private func feed() {
    guard !isEditing else { return park() }
    while renderer.isReadyForMoreMediaData {
        if CMTimeSubtract(writeHead, sync.currentTime()).seconds >= maxLead { return park() }
        switch nextMixedBlock() {
        case .block(let frames):                    // up to 1 s
            renderer.enqueue(makeSampleBuffer(frames, at: writeHead))
            writeHead = CMTimeAdd(writeHead, frames.duration)   // time scale 28,224,000
        case .waiting:  return park()               // accept(_:) calls arm() again
        case .allSent:  return park()
        }
    }
}
private func park() { renderer.stopRequestingMediaData() }      // a 1 s observer calls arm() at 75% lead
```

`.waiting` is not silence. If the heard position comes within 0.3 s of `writeHead`, set the rate to 0, send `.stalled`, and start again with 2 s decoded.

## How the next song is scheduled

1. `setUpcoming` gives the list. The engine opens decoders for the next song at once, and for more songs until the scheduled time covers `maxLead` plus one song.
2. When song N is fully decoded, its exact end is known: `end = start + framesSent / rate`.
3. Gapless: `slots[N+1].start = end`. The first block of N+1 is sent at that time. There is no timer and no second player.
4. Crossfade: the last `overlap` seconds of N are held in the fifo and never sent alone. At the end of N they are mixed with the first `overlap` seconds of N+1. `slots[N+1].start = end - overlap`.
5. Add a boundary observer at each song's start, or at the middle of the overlap. When it fires: remove it, drop `slots[0]`, update the clock, send `.itemFinished`, then `.itemStarted`.
6. The 1 s observer also compares the clock with `slots` and catches up if a boundary was missed.

## How a flush works

**Next, previous, seek, or playing another song: full flush**

```swift
private func restart(with items: [PlayableItem], at seconds: Double) {
    epoch += 1                                         // late chunks are now ignored
    sync.setRate(0, time: sync.currentTime())          // sound stops here
    renderer.stopRequestingMediaData()
    renderer.flush()
    removeBoundaryObservers()
    cancelDecoders(except: items.first?.id)            // keep the prepared song
    writeHead = .zero
    slots = makeSlots(items, firstOffset: seconds)     // for Next: fifo = head + fifo
    sync.setRate(0, time: .zero)
    arm()
    if wantsToPlay { sync.setRate(1, time: .zero) }    // delaysRateChange... = true waits for data
}
```

Set `sync.delaysRateChangeUntilHasSufficientMediaData = true` once, at creation. When skips come fast, only the last one starts a decoder: wait 80 ms after a skip before opening songs other than the first.

**The next song changed while the current one plays: partial flush**

```swift
func setUpcoming(_ items: [PlayableItem]) async {
    pendingUpcoming = items
    guard !isEditing else { return }                   // merged into the running edit
    isEditing = true; defer { isEditing = false; arm() }
    while let wanted = pendingUpcoming {
        pendingUpcoming = nil
        guard let i = firstSlotThatDiffers(from: wanted) else { continue }
        let cut = slots[i].start                       // the start of the overlap, if any
        if cut >= writeHead { replaceSlots(from: i, with: wanted); continue }   // nothing sent yet
        renderer.stopRequestingMediaData()
        let before = epoch
        let ok = await flush(from: cut)                // wraps flush(fromSourceTime:completionHandler:)
        guard epoch == before else { return }          // a skip, seek or stop ran while we waited
        if ok { writeHead = cut; replaceSlots(from: i, with: wanted) }
        else  { restart(with: [slots[0].item] + wanted, at: clockSeconds()) }    // short break
    }
}
```

The actor can run another command during the `await`, which is why `epoch` is compared before and after it. `stop()` must raise `epoch` too. With crossfade, the held tail of the current song is mixed again, so keep the clean tail until its boundary has passed.

**The system flushed the renderer:** on `AVSampleBufferAudioRendererWasFlushedAutomatically`, call `flush()`, then refill from `sync.currentTime()`. **Renderer `status == .failed`, or a media reset:** build a new renderer and synchronizer, add them, and restart at the last heard position. After a reset, stay paused.

## Tests and pass marks

The numbers are my proposal. "Local" is the iPhone speaker or wired headphones. Use a real iPhone, Release build, twice: once on iOS 26 and once on iOS 27.

| # | Test | Pass |
| --- | --- | --- |
| T1 | Join a+b for every format. Compare the recorded PCM with `full.wav` | FLAC, ALAC, WAV, AIFF: identical within 1 LSB at 16-bit, 0 frames missing or added. MP3 `lame`, MP3 `lavc`, M4A `apple`: total length exact, and the tone is in phase across the join within 1 frame. `noheader` MP3 and M4A `ffmpeg`: record the result, no pass mark |
| T2 | Listen to 20 joins of the tone, local. Optional: record by cable | No click or gap in 20 of 20 |
| T3 | Crossfade 6 s with pink noise, 44.1 to 48 kHz and back | Level in the overlap within 1.5 dB. No sample above 1.0. Joined album songs are not crossfaded |
| T4 | Two joined Music app songs, then a Music app song joined to a FLAC | Plays. Position, seek and join work as for files |
| T5 | 50 random seeks in FLAC and in VBR MP3 | Lands within 1 ms (FLAC) and 50 ms (MP3). Sound within 300 ms in 95% |
| T6 | 100 skips in 20 s, then wait | Last song plays, no older audio is heard, no crash. A single skip gives sound within 200 ms in 95% |
| T7 | "Replace next song" 50 times, 3 s or more before the join | The right song plays 50 of 50. The current song never breaks. Flush results are logged |
| T8 | One-hour album, screen locked, including Music app songs. Then pause 15 minutes, resume from the Lock Screen | 0 stops, 0 stalls, 0 failed decoders. Resumes at the same position within 0.5 s |
| T9 | Call accepted, call declined, Siri, alarm, unplug, Bluetooth off, switch speaker to headphones and back, Reset Media Services | Each matches the table in finding 11. After a route change, sound is back within 2 s at the right position |
| T10 | AirPlay 2 speaker: join, five short songs, pause, skip, edit, 30 minutes of 96 kHz FLAC | Lead passes 30 s, which shows the long buffer is active. No gaps. Pause and skip answer within 1.5 s. Memory stays under 200 MB. The title changes when the new song is heard, within 0.5 s |
| T11 | 192 kHz and 44.1 kHz files on a USB DAC | No pass mark. Write down the requested, reported and displayed rate |
| T12 | One hour of 24/96 FLAC, screen off | Average CPU under 5% of one core. Memory does not grow after 10 minutes |

## Decision rule

Run every test on A. Run T1, T2, T6, T8 and T9 on B. Run T2, T8 and T10 on C, so the fallbacks are measured and not assumed. A failed test gets at most three fix-and-retest rounds.

| Result on A | Ship |
| --- | --- |
| T1 to T10 and T12 pass | **A** everywhere |
| Only T10 fails | **A** locally, **C** on AirPlay, switched on route change with a short break. Crossfade is off on AirPlay |
| T2, T6, T7, T8 (stalls), T9 or T12 fails | **B**, with the same decoder and mixer. AirPlay works with the normal short buffer |
| T4 or T8 fails because of the reader | Keep the output. Read files with AVAudioFile. Play Music app songs on **C** |
| T1 fails only for `lavc` MP3 | Keep A. State the limit in the release notes |
| T1 fails for any other format, or T3 or T5 fails | The fault is in the shared decoder or mixer, so changing the output does not help. Fix it, or remove crossfade if only T3 fails |
| A and B both fail T8 or T9 | **C** everywhere. Remove crossfade and raising quiet songs from Settings and from the design |

"Almost" counts as a fail. If T8 or T9 fails on every output, stop and report: no player ships without them.

## Order of work

1. Fixtures, decoder, recording WAV, T1. This needs no renderer and settles finding 1 first.
2. Output A with one song, pause, seek: T5.
3. Joins, clock, boundaries: T2, T4.
4. Flush paths: T6, T7.
5. Session and background: T8, T9.
6. Crossfade: T3. Then AirPlay: T10. Then T11 and T12.
7. Outputs B and C, then fill in the decision table.

Only a real device can run these. In the simulator, only T1 and T3 mean anything.
