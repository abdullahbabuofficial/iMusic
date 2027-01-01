import Foundation
import Testing
@testable import iMusicCore

/// The start of real MP3 files made with ffmpeg 6.1 and libmp3lame: the tag, the first frame and the
/// first bytes of the next. `length` is how many samples went in, and how many ffmpeg gets back out.
///
///     ffmpeg -f lavfi -i "sine=frequency=300:sample_rate=RATE:duration=3" -ac CHANNELS \
///            -af atrim=end_sample=LENGTH -c:a libmp3lame -b:a BITRATE song.mp3
struct MP3Sample: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var version: MP3Header.Version
    var sampleRate, channels: Int
    var length: Int64
    var base64: String

    var data: Data { Data(base64Encoded: base64.filter { !$0.isWhitespace }) ?? Data() }

    static let all = [
        MP3Sample(testDescription: "MPEG 1, stereo", version: .mpeg1, sampleRate: 44_100, channels: 2, length: 44_444, base64: """
            SUQzBAAAAAAAI1RTU0UAAAAPAAADTGF2ZjYwLjE2LjEwMQAAAAAAAAAAAAAA//tQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAASW
            5mbwAAAA8AAAAoAAAhdwAMDBISGBgYHx8lJSUrKzExMTg4Pj4+RERKSkpRUVdXV11dY2NjampwcHB2dnx8fIODiYmJj4+VlZWcnKKioqiorq6u
            tbW7u7vBwcfHx87O1NTU2trg4ODn5+3t7fPz+fn5//8AAAAATGF2YzYwLjMxAAAAAAAAAAAAAAAAJAQkAAAAAAAAIXeFaGzXAAAAAAAAAAAAAA
            AAAAAAAP/7UGQAAAGa
            """),
        MP3Sample(testDescription: "MPEG 1, mono", version: .mpeg1, sampleRate: 48_000, channels: 1, length: 50_001, base64: """
            SUQzBAAAAAAAI1RTU0UAAAAPAAADTGF2ZjYwLjE2LjEwMQAAAAAAAAAAAAAA//tUwAAAAAAAAAAAAAAAAAAAAAAASW5mbwAAAA8AAAAtAAAaEA
            AMDBISFxcdHSIiIigoLi4zMzk5Pj4+RERJSU9PVFRUWlpfX2VlampwcHB1dXt7gICGhoaLi5GRl5ecnKKioqenra2ysri4uL29w8PIyM7O09PT
            2dne3uTk6enp7+/09Pr6//8AAAAATGF2YzYwLjMxAAAAAAAAAAAAAAAAJATvAAAAAAAAGhAbQfg1AAAAAAAAAAAAAAAAAAAA//s0xAAABpg=
            """),
        MP3Sample(testDescription: "MPEG 2, stereo", version: .mpeg2, sampleRate: 22_050, channels: 2, length: 23_456, base64: """
            SUQzBAAAAAAAI1RTU0UAAAAPAAADTGF2ZjYwLjE2LjEwMQAAAAAAAAAAAAAA//NwAAAAAAAAAAAAAAAAAAAAAAAAWGluZwAAAA8AAAArAAAQdA
            APDxcXHh4iIiInJy0tMjIyNzc8PEBAQEVFSkpPT09TU1hYXl5eZWVpaXFxcXh4fHyDg4OJiY+PlJSUmpqhoaenp62tsrK4uLi/v8XFy8vL0tLW
            1t3d3eHh6Oju7u709Pz8//8AAAAATGF2YzYwLjMxAAAAAAAAAAAAAAAAJALgAAAAAAAAEHRWSi07AAAAAAD/8zBkAAW4HQ==
            """),
        MP3Sample(testDescription: "MPEG 2, mono", version: .mpeg2, sampleRate: 24_000, channels: 1, length: 30_303, base64: """
            SUQzBAAAAAAAI1RTU0UAAAAPAAADTGF2ZjYwLjE2LjEwMQAAAAAAAAAAAAAA//OEwAAAAAAAAAAAAEluZm8AAAAPAAAANwAAEDgAEBQUGRkdHS
            IiJioqLy8zMzg4PEFBRUVJSU5OUlJXW1tgYGRkaWltcXF2dnp6f3+Dg4iMjJGRlZWZmZ6ioqenq6uwsLS0uL29wcHGxsrKz9PT2Njc3ODg5eXp
            7u7y8vf3+/v/AAAAAExhdmM2MC4zMQAAAAAAAAAAAAAAACQDIQAAAAAAABA4+DSXKwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA//M0xAAMuEo=
            """),
        MP3Sample(testDescription: "MPEG 2.5, stereo", version: .mpeg25, sampleRate: 8_000, channels: 2, length: 9_999, base64: """
            SUQzBAAAAAAAI1RTU0UAAAAPAAADTGF2ZjYwLjE2LjEwMQAAAAAAAAAAAAAA/+M4AAAAAAAAAAAAAAAAAAAAAAAASW5mbwAAAA8AAAAUAAAMGA
            AdHR0dKSkpKSk1NTU1NUFBQUFBTU1NTU1ZWVlZWWVlZWVlcXFxcXF9fX19fYiIiIiIlJSUlJSgoKCgoKysrKysuLi4uLjExMTExNDQ0NDQ3Nzc
            3Nzo6Ojo6PT09PT0//////8AAAAATGF2YzYwLjMxAAAAAAAAAAAAAAAAJAOxAAAAAAAADBjfmhzJAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
            AAAAAAAAAAAAAAAAAA/+MoZAAIPAE=
            """),
        MP3Sample(testDescription: "MPEG 2.5, mono", version: .mpeg25, sampleRate: 11_025, channels: 1, length: 12_345, base64: """
            SUQzBAAAAAAAI1RTU0UAAAAPAAADTGF2ZjYwLjE2LjEwMQAAAAAAAAAAAAAA/+NAwAAAAAAAAAAAAEluZm8AAAAPAAAAGAAACpwAHR0dHScnJy
            cxMTExOzs7O0REREROTk5OWFhYWFhiYmJibGxsbHZ2dnZ/f39/iYmJiZOTk5OTnZ2dnaenp6exsbGxu7u7u8TExMTOzs7OztjY2Nji4uLi7Ozs
            7Pb29vb/////AAAAAExhdmM2MC4zMQAAAAAAAAAAAAAAACQDhwAAAAAAAAqcIAs3QAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
            AAAAAAAP/jIMQAEIhm
            """),
    ]
}
