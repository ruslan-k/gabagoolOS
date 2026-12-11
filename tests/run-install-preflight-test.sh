#!/bin/sh
# Fail-closed behaviour of m6-install-preflight.sh, driven by a fake adb.
set -e
cd "$(dirname "$0")/.."
script=$PWD/utils/m6-native/m6-install-preflight.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/preflight.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"

# The fake answers the exact command lines the script uses.  MODE picks one
# broken thing at a time so each failure has a single cause.
cat > "$work/bin/adb" <<'EOF'
#!/bin/sh
mode=${FAKE_MODE:-good}
case "$*" in
    *get-state*) echo device ;;
    *"getprop ro.product.model"*) [ "$mode" = model ] && echo "M6" || echo "FiiO M6" ;;
    *"getprop ro.product.device"*) echo smdk7270 ;;
    *"id -u"*) echo 0 ;;
    *PREPARED*) [ "$mode" = noprep ] && echo "" || echo PREPARED ;;
    *"boot-once"*) [ "$mode" = armed ] && echo "" || echo CLEAR ;;
    *ROLLBACK*) [ "$mode" = noroll ] && echo "" || echo "/storage/1234-5678/" ;;
    *"dumpsys battery"*) [ "$mode" = battery ] && echo "  level: 20" || echo "  level: 80" ;;
    *"df -k /cache"*) [ "$mode" = space ] && echo "Filesystem 1K-blocks Used Available" && echo "tmpfs 4096 100 3996" \
                                           || echo "Filesystem 1K-blocks Used Available" && echo "tmpfs 262144 100 262044" ;;
    *"du -sk /cache"*) [ "$mode" = tobog ] && echo "200000" || echo "20000" ;;
    *) echo "" ;;
esac
EOF
chmod +x "$work/bin/adb"

run() {   # run <label> <mode> <expect: ok|fail>
    out=$(PATH="$work/bin:$PATH" FAKE_MODE=$2 ADB=adb sh "$script" --device TEST123 2>&1) && rc=0 || rc=$?
    case $3 in
        ok)   [ $rc -eq 0 ] || { echo "FAIL $1: expected success, got rc=$rc"; echo "$out"; exit 1; } ;;
        fail) [ $rc -ne 0 ] || { echo "FAIL $1: expected failure, got success"; echo "$out"; exit 1; } ;;
    esac
    echo "$out" > "$work/out.$1"
}

run good good ok
grep -q "PREFLIGHT OK" "$work/out.good" || { echo "FAIL good: no OK line"; cat "$work/out.good"; exit 1; }

for pair in "model:wrong model" "battery:low battery" "noroll:missing rollback" "armed:armed marker" "space:little space" "noprep:missing prepared root" "tobog:archive-sized sizing"; do
    mode=${pair%%:*}; label=${pair#*:}
    run "$mode" "$mode" fail
    grep -q "PREFLIGHT FAILED" "$work/out.$mode" || { echo "FAIL $mode: no failure summary"; cat "$work/out.$mode"; exit 1; }
done

# --updating accepts the default marker of an already-installed unit.
out=$(PATH="$work/bin:$PATH" FAKE_MODE=good ADB=adb sh "$script" --device TEST123 --updating 2>&1) && rc=0 || rc=$?
[ $rc -eq 0 ] || { echo "FAIL --updating: rejected an installed unit"; echo "$out"; exit 1; }

# No serial: must refuse before touching adb at all.
out=$(PATH="$work/bin:$PATH" sh "$script" 2>&1) && rc=0 || rc=$?
[ $rc -ne 0 ] || { echo "FAIL no-serial: accepted a call without --device"; exit 1; }
echo "install-preflight-test: ok (good device passes, seven broken states fail closed)"
