#!/system/bin/sh
# Magisk runs this at boot after /data is mounted. Start dropbear inside a
# chroot of the hosted root, on Wi-Fi, port 2222.
#
# The server must survive this script: Magisk reaps the process group when the
# service script exits, so a plain `(...) &` was killed a few seconds later and
# the unit silently lost ssh while still answering ping. setsid detaches it.

i=0
while [ "$i" -lt 120 ]; do
    IP=$(ifconfig wlan0 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p')
    [ -n "$IP" ] && break
    i=$((i + 1)); sleep 2
done

mkdir -p /data/local/br/sys /data/local/br/proc
mountpoint -q /data/local/br/sys  || mount -t sysfs sysfs /data/local/br/sys  2>/dev/null
mountpoint -q /data/local/br/proc || mount -t proc proc /data/local/br/proc 2>/dev/null

setsid sh /data/local/gabagool/start-sshd.sh >> /data/local/gabagool/logs/sshd-boot.log 2>&1 </dev/null &
exit 0
