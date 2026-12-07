#!/bin/bash
# A synthetic card: a small vfat image with one file per format, each a sine of
# known frequency, duration and rate, so a decode can be judged rather than
# assumed.  Nothing here is user data and the launcher binds it read-only.
#
#   make-synth-card.sh [outdir]      -> <outdir>/synth.img and synth.tsv
set -eu
out=${1:-/tmp/synth}
mkdir -p "$out"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir -p "$work/Music"

# Each file gets its own duration so the time playback takes to reach its end
# names the format: a decoder that produced garbage would not land on it.
gen() { local name=$1 freq=$2 rate=$3 dur=$4; shift 4
    ffmpeg -hide_banner -loglevel error -f lavfi \
        -i "sine=frequency=$freq:sample_rate=$rate:duration=$dur" \
        -ac 2 -ar "$rate" "$@" "$work/Music/$name"; }

gen t1-mp3.mp3    440  44100 12 -c:a libmp3lame -b:a 192k
gen t2-flac.flac  554  44100 16 -c:a flac
gen t3-wav.wav    659  44100 20 -c:a pcm_s16le
gen t4-aac.m4a    880  44100 24 -c:a aac -b:a 192k
gen t5-vorbis.ogg 1046 44100 28 -c:a libvorbis -q:a 5
gen t6-opus.opus  1318 48000 32 -c:a libopus -b:a 128k
gen t7-alac.m4a   1760 44100 36 -c:a alac

# What each file should be, for the test to compare against.
: > "$out/synth.tsv"
for f in "$work"/Music/*; do
    d=$(ffprobe -hide_banner -loglevel error -show_entries format=duration -of csv=p=0 "$f")
    r=$(ffprobe -hide_banner -loglevel error -select_streams a:0 -show_entries stream=sample_rate,channels -of csv=p=0 "$f")
    printf '%s\t%.2fs\t%s\n' "$(basename "$f")" "$d" "$r" >> "$out/synth.tsv"
done

# 32 MB is plenty for ~2 MB of files and keeps the image quick to build.
rm -f "$out/synth.img"
mkfs.vfat -C -F 16 "$out/synth.img" 32768 >/dev/null
# The player keeps settings and its database in .gabagoolos-m6 on the card; the
# launcher binds the scratch over it in candidate mode, but only if it exists.
mmd -i "$out/synth.img" ::/.gabagoolos-m6
mcopy -i "$out/synth.img" -s "$work/Music" ::/ 2>/dev/null || \
    for f in "$work"/Music/*; do mcopy -i "$out/synth.img" "$f" "::/Music/"; done

# One image per format as well: a card with a single track plays that track by
# itself, which is how a decode gets attributed to a format without driving the
# UI.  4 MB each is enough for one 5 s file.
mkdir -p "$out/each"
for f in "$work"/Music/*; do
    img="$out/each/$(basename "${f%.*}").img"
    rm -f "$img"
    mkfs.vfat -C "$img" 4096 >/dev/null
    mmd -i "$img" ::/.gabagoolos-m6
    mmd -i "$img" ::/Music
    mcopy -i "$img" "$f" "::/Music/"
done

echo "synth.img: $(du -h "$out/synth.img" | cut -f1), $(ls "$work/Music" | wc -l) files"
echo "each/: $(ls "$out/each" | wc -l) single-format images"
cat "$out/synth.tsv"
