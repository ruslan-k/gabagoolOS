#!/system/bin/sh
# M6 clean A/B gate: exactly one launcher+child, PCM free, /data budget, SF state.
# usage: m6-gaba-gate.sh <expect_sf:running|stopped> <boot_id> [run_token]
#
# Every check is read-only.  GATE_OK means a candidate may be started; nothing
# here starts, stops or reconfigures anything.
EXPECT=${1:?expect_sf}
BOOT=${2:?boot_id}
TOKEN=${3:-none}
# Test hook: point the reads at a fake tree.  Unset on the device.
P=${M6_PROC:-/proc}
D=${M6_DATA:-/data}
fail() { echo "GATE_FAIL $*"; exit 1; }

[ -f $P/sys/kernel/random/boot_id ] || fail "no_procfs"
[ "$(cat $P/sys/kernel/random/boot_id)" = "$BOOT" ] || fail "boot_id_changed"
[ "$(getprop sys.boot_completed)" = 1 ] || fail "boot_incomplete"
# Autostart must already be off: the gate never disarms it, it refuses to run.
[ -e $D/local/gabagool/disabled ] || fail "autostart_not_disabled"
[ -f $D/local/gabagool/enabled ] || fail "autostart_never_enabled"
[ "$(getprop init.svc.surfaceflinger)" = "$EXPECT" ] || fail "sf_not_$EXPECT"

avail=$(df $D | tail -n 1 | tr -s ' ' | cut -d' ' -f4)
case "$avail" in ''|*[!0-9]*) fail "data_df_unreadable";; esac
[ "$avail" -ge 524288 ] || fail "data_low_${avail}k"

# A load ceiling: on a healthy M6 this sits near zero.  Above it every timing
# measurement is noise, so refuse rather than produce a number to distrust.
load=$(cut -d' ' -f1 $P/loadavg)
MAXLOAD=${M6_MAX_LOAD:-8}
case "$load" in ''|*[!0-9.]*) fail "loadavg_unreadable";; esac
# Compare in hundredths: truncating to an integer lets 8.99 through as 8.
whole=${load%%.*}
frac=${load#"$whole"}; frac=${frac#.}
frac=$(printf '%-2s' "$frac" | tr ' ' 0 | cut -c1-2)
case "$whole$frac" in ''|*[!0-9]*) fail "loadavg_unreadable";; esac
# No base# prefix: dash (Ubuntu's /bin/sh, and the CI runner) does not have it.
hundredths=$(printf '%s' "$whole$frac" | sed 's/^0*//')
[ -n "$hundredths" ] || hundredths=0
[ "$hundredths" -le "$((MAXLOAD * 100))" ] || fail "loadavg_${load}_over_${MAXLOAD}"

# ps itself failing must not be read as "nothing running": capture first.
psout=$(ps 2>&1) || fail "ps_failed"
case "$psout" in *"bad pid"*|"") fail "ps_unusable";; esac
n=$(printf '%s\n' "$psout" | grep -c -E "m6-gaba-launch|/opt/gabagool/rockbox.m6")
[ "$n" -eq 0 ] || fail "player_already_running_$n"

# PCM must be closed and owned by nobody.
pcm=$(cat $P/asound/card0/pcm0p/sub0/status | head -n 1)
case "$pcm" in
    closed|"state: closed") ;;
    *) fail "pcm_$(echo "$pcm" | tr -d ' ')" ;;
esac

# No process may hold the PCM device before launch.
#
# One `ls -l <pid>/fd` per process, not one `readlink` per descriptor.  On this
# device a fork costs about a quarter second (SELinux source-type checks), so
# the per-fd version spawned 10k+ processes and never finished; `ls` prints
# every target in the directory in one go.
hold=""
unreadable=""
for p in $P/[0-9]*; do
    # A process whose fds we cannot read is not evidence of a free PCM: it
    # could be holding it.  Only "the process is already gone" is a free pass.
    if ! out=$(ls -l "$p/fd" 2>/dev/null); then
        [ -d "$p" ] || continue                 # exited between glob and here
        unreadable="$unreadable ${p#/proc/}"
        continue
    fi
    case "$out" in
        *pcmC0D0p*) hold="$hold ${p#/proc/}";;
    esac
done
if [ -n "$hold" ]; then
    # Any holder is a refusal.  There used to be an exemption for
    # surfaceflinger, on the argument that it "never holds PCM" -- that was an
    # assumption, never measured.  If it turns out SF does open the device on a
    # healthy device, this fails closed, which is the right direction for a
    # gate: no run, not a run on a busier device.
    names=""
    for pid in $hold; do
        names="$names $pid:$(cat "$P/$pid/comm" 2>/dev/null)"
    done
    fail "pcm_holder_present$names"
fi
[ -z "$unreadable" ] || fail "fd_unreadable$unreadable"

echo "GATE_OK sf=$EXPECT boot=$BOOT token=$TOKEN data_avail_kb=$avail load=$load pcm=closed"
