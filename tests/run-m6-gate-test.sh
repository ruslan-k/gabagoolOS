#!/bin/sh
# Branches of the M6 A/B gate, exercised on the host with stubs.
#
# The gate is the thing that decides whether a candidate build may be started
# on the device at all, so each refusal has to be provable without a device.
# It reads /proc, getprop, df and ps; those are replaced here, and the real
# script runs unchanged against them.
set -u
cd "$(dirname "$0")/.." || exit 1
gate=utils/m6-hosted/m6-gaba-gate.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0

# A fake world.  Each case overrides one knob.
make_world() {
    rm -rf "$tmp/w"; mkdir -p "$tmp/w/proc/sys/kernel/random" "$tmp/w/proc/asound/card0/pcm0p/sub0" \
        "$tmp/w/data" "$tmp/w/bin" "$tmp/w/proc/1/fd" "$tmp/w/proc/2/fd"
    echo "$1" > "$tmp/w/proc/sys/kernel/random/boot_id"
    echo "${2:-closed}" > "$tmp/w/proc/asound/card0/pcm0p/sub0/status"
    echo "${3:-0.00 0.10 0.05 1/100 123}" > "$tmp/w/proc/loadavg"
    mkdir -p "$tmp/w/data/local/gabagool"; : > "$tmp/w/data/local/gabagool/disabled"; : > "$tmp/w/data/local/gabagool/enabled"
    printf 'init\n' > "$tmp/w/proc/1/comm"
    printf 'surfaceflinger\n' > "$tmp/w/proc/2/comm"

    cat > "$tmp/w/bin/getprop" <<EOF
#!/bin/sh
case "\$1" in
  sys.boot_completed) echo ${BOOT_DONE:-1};;
  init.svc.surfaceflinger) echo ${SF:-running};;
esac
EOF
    cat > "$tmp/w/bin/df" <<EOF
#!/bin/sh
echo "Filesystem 1K-blocks Used Available Use% Mounted"
echo "/dev/block/dm-0 24000000 100 20000000 3% /data"
EOF
    cat > "$tmp/w/bin/ps" <<EOF
#!/bin/sh
echo "USER PID PPID"
echo "root 1 0 /init"
EOF
    chmod +x "$tmp/w/bin/"*
}

run_gate() {
    PATH="$tmp/w/bin:$PATH" M6_PROC="$tmp/w/proc" M6_DATA="$tmp/w/data" sh "$gate" "$@"
}

expect() {   # expect <exit:0|1> <what-must-be-said> <gate args...>
    want_rc=$1; want=$2; shift 2
    out=$(run_gate "$@" 2>&1); rc=$?
    if [ "$want_rc" = 0 ]; then
        if [ "$rc" = 0 ] && printf '%s' "$out" | grep -q "GATE_OK"; then
            echo "ok: gate admits: $out"
        else
            echo "FAIL: expected GATE_OK, got rc=$rc: $out"; fail=1
        fi
    else
        if [ "$rc" != 0 ] && printf '%s' "$out" | grep -q "GATE_FAIL $want"; then
            echo "ok: refuses $want"
        else
            echo "FAIL: expected GATE_FAIL $want, got rc=$rc: $out"; fail=1
        fi
    fi
}

make_world good; expect 0 "GATE_OK" running "$(cat "$tmp/w/proc/sys/kernel/random/boot_id")" t
make_world good
echo "wrong-boot" > "$tmp/w/proc/sys/kernel/random/boot_id"
expect 1 boot_id_changed running good t
make_world good; rm -f "$tmp/w/data/local/gabagool/disabled"
expect 1 autostart_not_disabled running "$(cat "$tmp/w/proc/sys/kernel/random/boot_id")" t
make_world good; echo "busy" > "$tmp/w/proc/asound/card0/pcm0p/sub0/status"
expect 1 pcm_ running "$(cat "$tmp/w/proc/sys/kernel/random/boot_id")" t
make_world good; echo "250.0 200.0 100.0 1/100 1" > "$tmp/w/proc/loadavg"
expect 1 loadavg_250 running "$(cat "$tmp/w/proc/sys/kernel/random/boot_id")" t
make_world good
cat > "$tmp/w/bin/ps" <<'EOF'
#!/bin/sh
echo "root 999 1 /opt/gabagool/rockbox.m6"
EOF
chmod +x "$tmp/w/bin/ps"
expect 1 player_already_running running "$(cat "$tmp/w/proc/sys/kernel/random/boot_id")" t

# 8.99 must not truncate to 8 and pass
make_world good; echo "8.99 8.00 7.00 1/100 1" > "$tmp/w/proc/loadavg"
expect 1 loadavg_8.99_over_8 running "$(cat "$tmp/w/proc/sys/kernel/random/boot_id")" t

# a broken ps is not "no player running"
make_world good
printf '#!/bin/sh\necho "bad pid abc" >&2\nexit 1\n' > "$tmp/w/bin/ps"
chmod +x "$tmp/w/bin/ps"
expect 1 ps_ running "$(cat "$tmp/w/proc/sys/kernel/random/boot_id")" t

# a PID whose fds cannot be read blocks the gate rather than being skipped
make_world good
mkdir -p "$tmp/w/proc/4242/fd"; echo "someone" > "$tmp/w/proc/4242/comm"
chmod 000 "$tmp/w/proc/4242/fd"
expect 1 fd_unreadable running "$(cat "$tmp/w/proc/sys/kernel/random/boot_id")" t
chmod 755 "$tmp/w/proc/4242/fd"

exit $fail
