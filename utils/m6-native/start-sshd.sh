#!/system/bin/sh
# Start dropbear inside a chroot of the hosted root, on Wi-Fi, port 2222.
# Idempotent: kills only a previous *server*, never the caller.
set -u
BR=/data/local/br
DK=$BR/etc/dropbear

mkdir -p "$DK" && chmod 700 "$DK"

# The chroot needs proc and sys or dropbear has no /proc and the player no
# battery: after a restart both were gone and every reader inside the chroot
# failed with ENOENT while the host still looked healthy.
mountpoint -q "$BR/proc" || mount -t proc proc "$BR/proc"
mountpoint -q "$BR/sys"  || mount -t sysfs sysfs "$BR/sys"
# /dev must be the real one, bind-mounted.  A /dev built with mknod inside
# the root carries the right major/minor but a different inode, and the
# vendor HCI driver refuses it with EACCES even as root with mode 0666,
# which reads as a permissions problem and is not one.
mountpoint -q "$BR/dev"  || mount --bind /dev "$BR/dev"
mountpoint -q "$BR/data" || mount --bind /data "$BR/data"

# kill a previous server by its exact pidfile, never by name matching: this
# script's own shell matches "*dropbear*" and killing it aborts the start.
if [ -f /data/local/gabagool/dropbear.pid ]; then
    old=$(cat /data/local/gabagool/dropbear.pid 2>/dev/null)
    [ -n "${old:-}" ] && kill "$old" 2>/dev/null
    sleep 1
fi

# A server orphaned by an earlier launch keeps port 2222 and, more damaging,
# keeps its own broken mount namespace: new connections reached it instead of
# the fresh server. Match only the real binary, never the command line.
for p in /proc/[0-9]*; do
    e=$(readlink "$p/exe" 2>/dev/null)
    case "$e" in
        *dropbear*) kill -9 "${p#/proc/}" 2>/dev/null ;;
    esac
done
sleep 1

IP=$(ifconfig wlan0 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p')
[ -n "$IP" ] || IP=0.0.0.0

# -R writes the missing hostkey into $DK, which is inside the chroot.
chroot "$BR" /usr/sbin/dropbear -F -E -R -p "$IP:2222" \
    >/data/local/gabagool/logs/dropbear.log 2>&1 &
echo $! > /data/local/gabagool/dropbear.pid
sleep 4

echo "pid=$(cat /data/local/gabagool/dropbear.pid) ip=$IP listen=$(netstat -ln 2>/dev/null | grep -c 2222)"
tail -2 /data/local/gabagool/logs/dropbear.log
