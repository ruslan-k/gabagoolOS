# Building the Rockbox simulator on this host

The host is Fedora Atomic/Bazzite: `/usr` is composefs and read-only, so
`dnf install` and `rpm-ostree install` are not options for a one-off build
(the latter also wants a reboot).

SDL2's runtime is present; only the development headers are not. They can be
extracted into a scratch tree instead of installed:

```sh
mkdir -p /tmp/sdlrpm && dnf download --destdir /tmp/sdlrpm sdl2-compat-devel
mkdir -p /tmp/sdlroot && cd /tmp/sdlroot
rpm2cpio /tmp/sdlrpm/sdl2-compat-devel-*.fc45.x86_64.rpm | cpio -idm --quiet

# configure looks for sdl2-config and sdl2.pc, which that package does not ship
mkdir -p /tmp/sdlroot/usr/bin
cat > /tmp/sdlroot/usr/bin/sdl2-config <<'EOF'
#!/bin/sh
prefix=/tmp/sdlroot/usr
case "$1" in
  --cflags) echo "-I$prefix/include/SDL2 -D_REENTRANT";;
  --libs)   echo "-L$prefix/lib64 -lSDL2";;
  --version) echo "2.32.74";;
  *) exit 1;;
esac
EOF
chmod +x /tmp/sdlroot/usr/bin/sdl2-config
cp /tmp/sdlroot/usr/lib64/pkgconfig/sdl2-compat.pc /tmp/sdlroot/usr/lib64/pkgconfig/sdl2.pc
```

Then, outside the source tree:

```sh
mkdir -p /tmp/simr1 && cd /tmp/simr1
PATH=/tmp/sdlroot/usr/bin:$PATH \
PKG_CONFIG_PATH=/tmp/sdlroot/usr/lib64/pkgconfig \
  <repo>/tools/configure --target=hibyr1 --type=s
```

`--type=s` is what selects the simulator; without it `hibyr1` configures for the
device and asks for `mipsel-rockbox-linux-gnu-gcc`.

## What still blocks the build

`make` in that directory fails for three reasons unrelated to each other, none
of them art:

1. `apps/lang/english.lng` and the other compiled language files are missing, so
   `LANG_TOUCHSCREEN_CALIBRATE`, `LANG_CLEAR_BACKDROP` and friends are
   undeclared in `apps/main.c`, `apps/menus/display_menu.c`, `theme_menu.c`.
   The `.lang` sources are there; the generation step has not run.
2. ~~`sloppy.c` includes `m6_display.h` with no guard~~ -- fixed in `9eb36d0`.
   Nothing in the file used any symbol from it; the M6 binary is byte-identical
   after removing it.
3. ~~`apps/main.c` redefines `write`~~ -- fixed in `adf20b9`. `gaba_mark()` is
   now compiled only for `LCD_FIIO_M6 && !SIMULATOR`. M6 output unchanged
   (`d989e531e8819685`) and still carries the `GABA_MARK` string.

So configuring the simulator is a solved problem now (above); producing a
working simulator build is a separate piece of work, and should be done
deliberately rather than as a side effect of an art test.
