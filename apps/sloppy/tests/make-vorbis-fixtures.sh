#!/bin/sh
# Build the two Vorbis fixtures the cross-page and consumer tests share.
# Both used to build one of them and assume the other, which made each test
# depend on the order the suite happened to run them in.
set -e
cd "$(dirname "$0")/../../.."

for tool in ffmpeg python3; do
    command -v "$tool" >/dev/null 2>&1 || { echo "skip: $tool is not installed"; exit 77; }
done

FIXTURE=/tmp/vorbis-big.ogg
CROSS=/tmp/vorbis-cross.ogg

if [ ! -f "$FIXTURE" ]; then
    long_title=$(python3 -c 'print("LongTitle " * 200)')
    ffmpeg -hide_banner -loglevel error -f lavfi -i "sine=frequency=440:duration=3" \
        -c:a libvorbis -metadata title="$long_title" -metadata ARTIST=A -y "$FIXTURE" \
        || { echo "skip: this ffmpeg cannot encode libvorbis"; exit 77; }
fi
[ -f "$CROSS" ] || python3 apps/sloppy/tests/ogg_split_comment.py "$FIXTURE" "$CROSS" --cut 3000 --cross >/dev/null
[ -f "$CROSS" ] || { echo "skip: could not build $CROSS"; exit 77; }
echo "$FIXTURE $CROSS"
