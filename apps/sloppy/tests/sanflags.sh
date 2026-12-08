# Sourced by the host tests that link -fsanitize=address,undefined.
# This host has libasan/libubsan only as RPM extractions (composefs /usr is
# read-only and GCC's linker script names /usr/lib64/libasan.so.8.0.0, absent),
# so point the linker at wrapper scripts when the real objects are missing.
# Tests needing the extra flags call `san_link_dir` and add its output to LDFLAGS.
san_link_dir()
{
    # Prefer the extracted Fedora objects: GCC's own libasan.so is a linker
    # script that points at the missing /usr/lib64 file.
    _san=${SANLIB:-/tmp/asanlib}
    if [ -e "$_san/libasan.so.8.0.0" ] && [ -e "$_san/libubsan.so.1.0.0" ]; then
        _w=$(mktemp -d "${TMPDIR:-/tmp}/sanwrap.XXXXXX")
        printf 'INPUT(%s/libasan.so.8.0.0)\n' "$_san" > "$_w/libasan.so"
        printf 'INPUT(%s/libubsan.so.1.0.0)\n' "$_san" > "$_w/libubsan.so"
        echo "-L$_w -Wl,-rpath,$_san"
        return 0
    fi
    # A distro GCC with its sanitizer runtime in the compiler's own directory
    # (Ubuntu) needs no wrappers: -fsanitize=... finds them.
    _cc=${CC:-cc}
    _a=$($_cc -print-file-name=libasan.so 2>/dev/null)
    _u=$($_cc -print-file-name=libubsan.so 2>/dev/null)
    [ -f "$_a" ] && [ -f "$_u" ] && return 0
    for lib in libasan.so.8.0.0 libubsan.so.1.0.0; do
        [ -e "/usr/lib64/$lib" ] && return 0
    done
    return 1
}
