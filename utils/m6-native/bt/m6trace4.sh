#!/system/bin/sh
# Trace ONLY while audio is genuinely RUNNING. Verify first, then attach.
set -u
P=$(ps | grep '[l]ibc\.so' | sed 's/^[^ ]* *//' | cut -d' ' -f1 | head -1)
R=/proc/$P/root
D=$R/data/mnt/sd_0/.gabagoolos-m6/sloppy
echo "player=$P"

# Ask twice with different syntax; the candidate honours this file.
printf 'play 0\n' > $D/cmd.tmp.$$ && mv $D/cmd.tmp.$$ $D/cmd
sleep 6
ST=$(head -1 /proc/asound/card0/pcm0p/sub0/status)
echo "after play: $ST"

if [ "${ST#state: }" != "RUNNING" ]; then
  echo "audio not running -- trying next track"
  printf 'play 1\n' > $D/cmd.tmp.$$ && mv $D/cmd.tmp.$$ $D/cmd
  sleep 6
  ST=$(head -1 /proc/asound/card0/pcm0p/sub0/status)
  echo "after play 1: $ST"
fi

if [ "${ST#state: }" != "RUNNING" ]; then
  echo "GIVING UP: no audio to trace"
  exit 3
fi

echo "tracing with audio live..."
/data/local/tmp/strace -f -p $P -e trace=ioctl,write -o /sdcard/trace4.txt &
TPID=$!
sleep 10
kill -INT $TPID 2>/dev/null
sleep 2

echo "--- threads that made ioctl ---"
grep -E 'ioctl\(' /sdcard/trace4.txt | cut -d' ' -f1 | sort | uniq -c | head
echo "--- fds used in ioctl ---"
grep -oE 'ioctl\([0-9]+' /sdcard/trace4.txt | sort | uniq -c | head
