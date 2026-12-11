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
    rm -rf "$1"; mkdir -p "$1/fs/data/local/br/opt/gabagool" "$1/fs/data/local/tmp" \
        "$1/fs/sys/class/power_supply/battery" "$1/bin"
    printf 'old-player' > "$1/fs/data/local/br/opt/gabagool/rockbox.m6"
    chmod 755 "$1/fs/data/local/br/opt/gabagool/rockbox.m6"
    printf 'new-player-bytes' > "$1/new.m6"
    printf 'FiiO M6\n' > "$1/model"; printf 'smdk7270\n' > "$1/board"
    printf '80\n' > "$1/fs/sys/class/power_supply/battery/capacity"
    printf 'Discharging\n' > "$1/fs/sys/class/power_supply/battery/status"
    printf '0\n' > "$1/uid"
    cat > "$1/bin/adb" <<'EOF'
#!/bin/sh
# A fake adb: $FAKE/fs is the device.  Paths starting with / are remapped there.
TARGET=/data/local/br/opt/gabagool/rockbox.m6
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
    # poison: a target whose read-back never matches, to exercise the restore path
    if [ -e "$FAKE/poison" ]; then
      case $inner in
        "sha1sum $TARGET")
          # poison the second target read only: the read-back after the rename
          n=$(( $(cat "$FAKE/poison_count" 2>/dev/null || echo 0) + 1 ))
          echo $n > "$FAKE/poison_count"
          if [ -e "$FAKE/poison" ] && [ $n -eq 2 ]; then
            rm -f "$FAKE/poison"
            echo "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef  $TARGET"; exit 0
          fi ;;
      esac
    fi
    case $inner in
      "chown 0:0 "*)
        [ -e "$FAKE/chown_fails" ] && { echo "chown: Operation not permitted" >&2; exit 1; }
        echo yes > "$FAKE/owned"; echo "chown" >> "$FAKE/calls"; exit 0 ;;
      "stat -c %u:%a "*)
        if [ -e "$FAKE/owned" ]; then echo "0:755"; else echo "1000:755"; fi; exit 0 ;;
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
    PATH="$d/bin:$PATH" FAKE="$d" ADB="$d/bin/adb" TMPDIR="$d" sh "$tool" "$@" 2>&1
}

args() { # dir extra...
    d=$1; shift
    printf '%s\n' --serial X --player "$d/new.m6" --sha256 "$(cat "$d/new.sha")" --root /data/local/br --target opt/gabagool/rockbox.m6 "$@"
}

tmp=$(mktemp -d); mktest "$tmp"
sha256sum "$tmp/new.m6" | cut -d' ' -f1 > "$tmp/new.sha"
new_sha=$(cat "$tmp/new.sha")
old_sha=$(sha1sum "$tmp/fs/data/local/br/opt/gabagool/rockbox.m6" | cut -d' ' -f1)
P="$tmp/fs/data/local/br/opt/gabagool/rockbox.m6"

# 1: dry run changes nothing
out=$(run "$tmp" $(args "$tmp"))
chk "dry run exits 0" "$?" "0"
chk "dry run keeps the old binary" "$(cat "$P")" "old-player"
chk "dry run says so" "$(echo "$out" | grep -c 'dry run')" "1"

# 2: a sha256 that does not match the file is refused before the device is read
out=$(run "$tmp" --serial X --player "$tmp/new.m6" --sha256 0000000000000000000000000000000000000000000000000000000000000000 --root /data/local/br --target opt/gabagool/rockbox.m6 --apply)
chk "bad sha256 refused" "$?" "1"
chk "bad sha256 leaves the player alone" "$(cat "$P")" "old-player"

# 3: paths that could escape the tree are refused as usage errors
out=$(run "$tmp" --serial X --player "$tmp/new.m6" --sha256 "$new_sha" --root /data/local/br --target ../../../etc/passwd --apply)
chk "traversal refused" "$?" "2"
out=$(run "$tmp" --serial X --player "$tmp/new.m6" --sha256 "$new_sha" --root / --target opt/gabagool/rockbox.m6 --apply)
chk "root outside /data refused" "$?" "2"
out=$(run "$tmp" --serial X --player "$tmp/new.m6" --sha256 "$new_sha" --root "/data/local/br;rm -rf /" --target opt/gabagool/rockbox.m6 --apply)
chk "shell metacharacters in root refused" "$?" "2"

# 4: wrong model refused, and it says which
printf 'HiBy R1\n' > "$tmp/model"
out=$(run "$tmp" $(args "$tmp") --apply)
chk "wrong model refused" "$?" "1"
chk "wrong model says which" "$(echo "$out" | grep -c "HiBy R1")" "1"
printf 'FiiO M6\n' > "$tmp/model"

# 5: missing target refused
mv "$P" "$tmp/held"
out=$(run "$tmp" $(args "$tmp") --apply)
chk "missing target refused" "$?" "1"
mv "$tmp/held" "$P"

# 6: no battery reading is fail-closed, not a warning
mv "$tmp/fs/sys/class/power_supply/battery/capacity" "$tmp/cap.held"
out=$(run "$tmp" $(args "$tmp") --apply)
chk "no battery reading refused" "$?" "1"
printf '10\n' > "$tmp/fs/sys/class/power_supply/battery/capacity"

# 7: flat battery refused unless charging
out=$(run "$tmp" $(args "$tmp") --apply)
chk "flat battery refused" "$?" "1"
printf 'Charging\n' > "$tmp/fs/sys/class/power_supply/battery/status"
out=$(run "$tmp" $(args "$tmp"))
chk "10% but charging is allowed" "$?" "0"
printf '80\n' > "$tmp/fs/sys/class/power_supply/battery/capacity"
printf 'Discharging\n' > "$tmp/fs/sys/class/power_supply/battery/status"

# 8: the same artifact already installed is a no-op, not an error
out=$(run "$tmp" --serial X --player "$P" --sha256 "$(sha256sum "$P" | cut -d' ' -f1)" --root /data/local/br --target opt/gabagool/rockbox.m6 --apply)
chk "already installed exits 0" "$?" "0"
chk "already installed says so" "$(echo "$out" | grep -c ALREADY_INSTALLED)" "1"
chk "already installed wrote nothing" "$(ls "$tmp/fs/data/local/br/opt/gabagool" | grep -c 'bak-')" "0"

# 9: a read-back that matches neither binary restores the backup
echo once > "$tmp/poison"
out=$(run "$tmp" $(args "$tmp") --apply)
chk "poisoned read-back fails" "$?" "1"
chk "poisoned read-back says RESTORED" "$(echo "$out" | grep -c '^RESTORED:')" "1"
chk "poisoned read-back left the old binary" "$(cat "$P")" "old-player"
chk "poisoned read-back left the mode" "$(stat -c %a "$P")" "755"
rm -f "$tmp/poison"

# 10: the happy path, its backup, and the mode
rm -f "$tmp"/fs/data/local/br/opt/gabagool/rockbox.m6.bak-* "$tmp"/fs/data/local/tmp/m6-update-*
out=$(run "$tmp" $(args "$tmp") --apply)
chk "apply exits 0" "$?" "0"
chk "player replaced" "$(cat "$P")" "new-player-bytes"
chk "installed mode is 755" "$(stat -c %a "$P")" "755"
chk "one backup made" "$(ls "$tmp/fs/data/local/br/opt/gabagool" | grep -c 'rockbox.m6.bak-')" "1"
bakf=$(ls "$tmp/fs/data/local/br/opt/gabagool" | grep 'rockbox.m6.bak-' | head -n 1)
chk "backup holds the old bytes" "$(cat "$tmp/fs/data/local/br/opt/gabagool/$bakf")" "old-player"
chk "backup sha1 matches what was replaced" "$(sha1sum "$tmp/fs/data/local/br/opt/gabagool/$bakf" | cut -d' ' -f1)" "$old_sha"
chk "no staging left behind" "$(ls "$tmp/fs/data/local/br/opt/gabagool" | grep -c '\.new-')" "0"
chk "no temp left on the device" "$(ls "$tmp/fs/data/local/tmp" | grep -c 'm6-update-')" "0"


# 11: the owner/mode the launcher requires is set, and a chown failure aborts
rm -f "$tmp/owned" "$tmp/calls" "$tmp"/fs/data/local/br/opt/gabagool/rockbox.m6.bak-*
printf 'old-player' > "$P"; chmod 755 "$P"; rm -f "$tmp/owned"
touch "$tmp/chown_fails"
out=$(run "$tmp" $(args "$tmp") --apply)
chk "chown failure refused" "$?" "1"
chk "chown failure left the old binary" "$(cat "$P")" "old-player"
chk "chown failure left no staging" "$(ls "$tmp/fs/data/local/br/opt/gabagool" | grep -c '\.new-')" "0"
rm -f "$tmp/chown_fails"
out=$(run "$tmp" $(args "$tmp") --apply)
chk "chown was called on the staged file" "$(grep -c chown "$tmp/calls" 2>/dev/null)" "1"
chk "install with chown exits 0" "$?" "0"
chk "installed bytes correct after chown path" "$(cat "$P")" "new-player-bytes"

rm -rf "$tmp"
[ "$fail" = 0 ] && echo "all ok" || echo "FAILURES"
exit $fail
