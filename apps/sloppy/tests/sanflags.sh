# Sourced by the host tests that link -fsanitize=address,undefined.
# This host has libasan/libubsan only as RPM extractions (composefs /usr is
# read-only and GCC's linker script names /usr/lib64/libasan.so.8.0.0, absent),
# so point the linker at wrapper scripts when the real objects are missing.
# Tests needing the extra flags call `san_link_dir` and add its output to LDFLAGS.
san_link_dir()
{
    for lib in libasan.so.8.0.0 libubsan.so.1.0.0; do
        [ -e "/usr/lib64/$lib" ] && return 0
    done
    _san=${SANLIB:-/tmp/asanlib}
    [ -e "$_san/libasan.so.8.0.0" ] && [ -e "$_san/libubsan.so.1.0.0" ] || return 0
    _w=$(mktemp -d "${TMPDIR:-/tmp}/sanwrap.XXXXXX")
    printf 'INPUT(%s/libasan.so.8.0.0)\n' "$_san" > "$_w/libasan.so"
    printf 'INPUT(%s/libubsan.so.1.0.0)\n' "$_san" > "$_w/libubsan.so"
    echo "-L$_w -Wl,-rpath,$_san"
}
