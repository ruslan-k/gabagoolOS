#!/bin/sh
# Run on M6 after staging the test-only ARM binary under /run.
set -eu
[ "$#" -eq 2 ] || { echo 'usage: run-namespace-probe.sh device|parent-kill sha256' >&2; exit 2; }
mode=$1 hash=$2
case "$mode" in device|parent-kill) ;; *) exit 2;; esac
probe=/run/m6-lifecycle-probe.stage
log=/run/m6-namespace-probe-$mode.log
[ "$(sha256sum "$probe" | cut -d ' ' -f1)" = "$hash" ]
: > "$log"
p= c= child_start=
cleanup() {
    if [ -n "$p" ]; then kill -KILL "$p" 2>/dev/null || :; wait "$p" 2>/dev/null || :; fi
    if [ -n "$c" ] && [ -r "/proc/$c/stat" ] &&
       [ "$(awk '{print $22}' "/proc/$c/stat")" = "$child_start" ]; then
        kill -KILL "$c" 2>/dev/null || :
    fi
}
trap cleanup 0
"$probe" --"$mode" >"$log" 2>&1 & p=$!
[ "$p" -gt 1 ]
i=0
while [ "$i" -lt 5 ]; do
    grep -q '^M6_PROBE_READY ' "$log" && break
    sleep 1; i=$((i+1))
done
c=$(sed -n 's/^M6_PROBE_READY parent=[0-9][0-9]* child=\([0-9][0-9]*\) child_ns=1 pdeath=SIGKILL$/\1/p' "$log")
[ -n "$c" ] && [ "$c" -gt 1 ]
grep -q "^M6_PROBE_READY parent=$p child=$c child_ns=1 pdeath=SIGKILL$" "$log"
[ "$(awk '/^PPid:/ {print $2}' "/proc/$c/status")" = "$p" ]
child_start=$(awk '{print $22}' "/proc/$c/stat")
echo "M6_PROBE_SIGNAL mode=$mode parent=$p child=$c"
case "$mode" in device) kill -TERM "$p";; parent-kill) kill -KILL "$p";; esac
if wait "$p"; then rc=0; else rc=$?; fi
p=
case "$mode:$rc" in device:0|parent-kill:137) ;; *) echo "M6_PROBE_BAD_PARENT_STATUS rc=$rc"; exit 1;; esac
i=0
while [ "$i" -lt 5 ]; do
    [ ! -e "/proc/$c/status" ] && break
    sleep 1; i=$((i+1))
done
[ ! -e "/proc/$c/status" ] || { echo M6_PROBE_CHILD_REMAINS; exit 1; }
c=
cat "$log"
echo "M6_DRIVER_PASS mode=$mode parent_rc=$rc child_absent=yes"
rm -f "$log"
