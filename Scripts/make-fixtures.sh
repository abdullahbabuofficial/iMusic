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

# The same sine as mp3.mp3, from the real LAME encoder: iOS reads its padding data in another way. Needs lame.
ff -f lavfi -i "sine=frequency=294:sample_rate=44100:duration=12" -ac 2 -c:a pcm_s16le "$OUT/.sine.wav"
lame --quiet -b 128 --tt "LAME Made" --ta "Test Artist" --tl "Formats" --tn 8 "$OUT/.sine.wav" "$OUT/lame.mp3"
rm "$OUT/.sine.wav"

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
song .broken.flac 600 12 44100 "Broken Song" "Test Artist" "Broken Album" 1 Rock -c:a flac -sample_fmt s16
# Cut right after the headers, then random bytes, so no sound can be decoded
python3 - "$OUT/.broken.flac" "$OUT/damaged.flac" <<'PY'
import os, sys
data = open(sys.argv[1], "rb").read()
end, last = 4, False
while not last:
    last = bool(data[end] & 0x80)
    end += 4 + int.from_bytes(data[end + 1:end + 4], "big")
open(sys.argv[2], "wb").write(data[:end] + os.urandom(20000))
PY
rm "$OUT/.broken.flac"
# Unsupported type
printf 'not audio' > "$OUT/old.wma"
# Gapless pair: one tone cut in two. Any gap or click at the join is measurable
ff -f lavfi -i "sine=frequency=441:sample_rate=44100:duration=20" -ac 2 -c:a pcm_s16le "$OUT/.whole.wav"
ff -i "$OUT/.whole.wav" -af "atrim=end_sample=441000" -c:a flac -metadata title="Join A" -metadata album="Gapless" -metadata track=1 "$OUT/join-a.flac"
ff -i "$OUT/.whole.wav" -af "atrim=start_sample=441000,asetpts=PTS-STARTPTS" -c:a flac -metadata title="Join B" -metadata album="Gapless" -metadata track=2 "$OUT/join-b.flac"
rm "$OUT/.whole.wav"
