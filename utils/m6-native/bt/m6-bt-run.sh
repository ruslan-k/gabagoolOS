#!/system/bin/sh
# Recreate the HCI node (it does not survive a boot), then run the whole chain.
set -u
B=/data/local/br
P=$(ps | grep '[l]ibc\.so' | sed 's/^[^ ]* *//' | cut -d' ' -f1 | head -1)
[ -z "${P:-}" ] && { echo "NO PLAYER"; exit 1; }
R=/proc/$P/root
D=$R/data/mnt/sd_0/.gabagoolos-m6/sloppy
echo "player=$P"

# The M6 HCI node is a kernel char device; the Linux root has a tmpfs /dev that
# starts empty, so it has to be made every boot.
mknod "$R/dev/scsc_h4_0" c 246 0 2>/dev/null
chmod 666 "$R/dev/scsc_h4_0"

# FIFO where the player can actually see it.
rm -f /data/m6-candidate-data/m6-bt-pcm
mknod /data/m6-candidate-data/m6-bt-pcm p
chmod 666 /data/m6-candidate-data/m6-bt-pcm

# /run is read-only; /usr/data is the writable one both sides share.
cp /data/local/tmp/a2dp_source_demo "$R/usr/data/m6-bt-a2dp" 2>/dev/null
chmod 755 "$R/usr/data/m6-bt-a2dp"

echo "starting bt stack..."
( sleep 4; printf b; sleep 55 ) | setsid chroot "$R" /usr/data/m6-bt-a2dp > /data/local/tmp/bt2.log 2>&1 &
BP=$!
sleep 10

i=0
while [ $i -lt 30 ]; do
  i=$((i+1))
  grep -q 'library read finished' $D/sloppy.log 2>/dev/null && break
  sleep 1
done

printf 'play 0\n' > $D/cmd.tmp.$$ && mv $D/cmd.tmp.$$ $D/cmd
sleep 22

echo "play:  $(grep 'cmd: play' $D/sloppy.log | tail -1 | sed 's/.*cmd/cmd/')"
echo "audio: $(head -1 /proc/asound/card0/pcm0p/sub0/status)"
echo "--- bt ---"
grep -iE 'PCM tap attached|Stream started|pairing complete|SBC|scsc|POWER' /data/local/tmp/bt2.log | head -8
echo "--- tap ---"
grep 'bt-tap:' $D/sloppy.log | head -2

kill -INT $BP 2>/dev/null
sleep 2
