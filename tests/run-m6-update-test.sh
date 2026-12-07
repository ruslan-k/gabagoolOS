#!/bin/sh
# Host test for utils/m6-native/m6-update.sh: a fake `adb` with a fake device
# tree under $FAKE/fs.  No real device is touched.
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
tool="$repo/utils/m6-native/m6-update.sh"
fail=0
chk() { # name got want
    if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi
}

mktest() { # dir
    rm -rf "$1"; mkdir -p "$1/fs/data/local/br/opt/gabagool" "$1/fs/sys/class/power_supply/battery" "$1/bin"
    printf 'old-player' > "$1/fs/data/local/br/opt/gabagool/rockbox.m6"
    printf 'new-player-bytes' > "$1/new.m6"
    printf 'FiiO M6\n' > "$1/model"; printf 'smdk7270\n' > "$1/board"
    printf '80\n' > "$1/fs/sys/class/power_supply/battery/capacity"
    printf 'Discharging\n' > "$1/fs/sys/class/power_supply/battery/status"
    printf '0\n' > "$1/uid"
    cat > "$1/bin/adb" <<'EOF'
#!/bin/sh
[ "$1" = "-s" ] && shift 2
case $1 in
  get-state) echo device ;;
  push) mkdir -p "$(dirname "$FAKE/fs$3")"; cp "$2" "$FAKE/fs$3" ;;
  shell)
    shift; cmd="$*"
    case $cmd in
      "su -c "*) inner=${cmd#su -c }; inner=$(printf %s "$inner" | sed "s/^'//; s/'\$//") ;;
      *) inner=$cmd ;;
    esac
    case $inner in
      "getprop ro.product.model") cat "$FAKE/model"; exit 0 ;;
      "getprop ro.product.device") cat "$FAKE/board"; exit 0 ;;
      "id -u") cat "$FAKE/uid"; exit 0 ;;
    esac
    mapped=$(printf %s "$inner" | sed "s| /| $FAKE/fs/|g; s|^/|$FAKE/fs/|")
    sh -c "$mapped"
    ;;
esac
EOF
    chmod +x "$1/bin/adb"
}

run() { # dir args...
    d=$1; shift
    PATH="$d/bin:$PATH" FAKE="$d" ADB="$d/bin/adb" sh "$tool" "$@" 2>&1
}

tmp=$(mktemp -d); mktest "$tmp"
new_sha=$(sha256sum "$tmp/new.m6" | cut -d' ' -f1)
old_sha=$(sha1sum "$tmp/fs/data/local/br/opt/gabagool/rockbox.m6" | cut -d' ' -f1)

# 1: dry run changes nothing
out=$(run "$tmp" --serial X --player "$tmp/new.m6" --sha256 "$new_sha" --root /data/local/br --target opt/gabagool/rockbox.m6)
chk "dry run exits 0" "$?" "0"
chk "dry run keeps the old binary" "$(cat "$tmp/fs/data/local/br/opt/gabagool/rockbox.m6")" "old-player"
chk "dry run says so" "$(echo "$out" | grep -c 'dry run')" "1"

# 2: wrong sha256 refused before touching the device
out=$(run "$tmp" --serial X --player "$tmp/new.m6" --sha256 0000000000000000000000000000000000000000000000000000000000000000 --root /data/local/br --target opt/gabagool/rockbox.m6 --apply)
chk "bad sha256 refused" "$?" "1"
chk "bad sha256 leaves the player alone" "$(cat "$tmp/fs/data/local/br/opt/gabagool/rockbox.m6")" "old-player"

# 3: wrong model refused
printf 'HiBy R1\n' > "$tmp/model"
out=$(run "$tmp" --serial X --player "$tmp/new.m6" --sha256 "$new_sha" --root /data/local/br --target opt/gabagool/rockbox.m6 --apply)
chk "wrong model refused" "$?" "1"
chk "wrong model says which" "$(echo "$out" | grep -c "HiBy R1")" "1"
printf 'FiiO M6\n' > "$tmp/model"

# 4: missing target refused
mv "$tmp/fs/data/local/br/opt/gabagool/rockbox.m6" "$tmp/held"
out=$(run "$tmp" --serial X --player "$tmp/new.m6" --sha256 "$new_sha" --root /data/local/br --target opt/gabagool/rockbox.m6 --apply)
chk "missing target refused" "$?" "1"
mv "$tmp/held" "$tmp/fs/data/local/br/opt/gabagool/rockbox.m6"

# 5: flat battery refused
printf '10\n' > "$tmp/fs/sys/class/power_supply/battery/capacity"
out=$(run "$tmp" --serial X --player "$tmp/new.m6" --sha256 "$new_sha" --root /data/local/br --target opt/gabagool/rockbox.m6 --apply)
chk "flat battery refused" "$?" "1"
printf '10\n' > "$tmp/fs/sys/class/power_supply/battery/capacity"
printf 'Charging\n' > "$tmp/fs/sys/class/power_supply/battery/status"
out=$(run "$tmp" --serial X --player "$tmp/new.m6" --sha256 "$new_sha" --root /data/local/br --target opt/gabagool/rockbox.m6)
chk "10% but charging is allowed" "$?" "0"
printf '80\n' > "$tmp/fs/sys/class/power_supply/battery/capacity"
printf 'Discharging\n' > "$tmp/fs/sys/class/power_supply/battery/status"

# 6: the happy path, and its backup
out=$(run "$tmp" --serial X --player "$tmp/new.m6" --sha256 "$new_sha" --root /data/local/br --target opt/gabagool/rockbox.m6 --apply)
chk "apply exits 0" "$?" "0"
chk "player replaced" "$(cat "$tmp/fs/data/local/br/opt/gabagool/rockbox.m6")" "new-player-bytes"
bak=$(ls "$tmp/fs/data/local/br/opt/gabagool/" | grep -c 'rockbox.m6.bak-')
chk "one backup made" "$bak" "1"
bakf=$(ls "$tmp/fs/data/local/br/opt/gabagool/" | grep 'rockbox.m6.bak-' | head -n 1)
chk "backup holds the old bytes" "$(cat "$tmp/fs/data/local/br/opt/gabagool/$bakf")" "old-player"
chk "backup sha1 matches what was replaced" "$(sha1sum "$tmp/fs/data/local/br/opt/gabagool/$bakf" | cut -d' ' -f1)" "$old_sha"

rm -rf "$tmp" "$tmp.keep"
[ "$fail" = 0 ] && echo "all ok" || echo "FAILURES"
exit $fail
