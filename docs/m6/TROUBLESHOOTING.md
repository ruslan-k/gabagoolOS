# Troubleshooting and FAQ

**The player exits immediately after the launcher starts it.**
It refuses to run without a FAT32 card at `/data/mnt/sd_0`, and it wants the
gate markers of the current build on that card. Check the last line of
`/data/m6-candidate-session.log`: it carries the verdict and the artifact hash
of every run.

**`adb push` fails into `/data/local/br/...`.**
That tree belongs to root; `adb shell` runs as `shell`. Push to
`/data/local/tmp` and `su -c "cp ... && chmod 755 ..."`.

**`sha256sum: not found`.**
The Android side has `sha1sum` and `md5sum` only. Hash on the host and compare
`sha1sum` on the device, or use the hash the launcher records.

**`preflight` says the battery is unknown.**
`dumpsys battery` needs the Android battery service; when the unit is booted
into Linux the preflight falls back to
`/sys/class/power_supply/battery/capacity`.

**The library is rescanned once after an update.**
Expected: the tag database magic changed to `0x54434811` with the
original-release-year feature. Settings and playlists are untouched.

**A corrupt file stops playback.**
Observed with a corrupt Ogg: the track ends, the player returns to a stopped
state and stays alive - no hang, no crash. Start another track and it plays.

**Is this an official FiiO firmware?**
No. It is an independent community port; see [NOTICE](../../NOTICE.md) and the
credits in the [README](../../README.md).

**Does it replace the stock firmware?**
No. The stock Android stays in place; the port adds a Linux environment and a
selector that can be turned off from the recovery menu.

## The card looks mounted but is not the image you just wrote

`losetup` keeps an old association alive if anything still has it mounted, and
the backing file then shows as `(deleted)`:

```
/sys/block/loop5/loop/backing_file: /data/local/tmp/long.img (deleted)
/dev/block/loop5 /data/local/tmp/long vfat ro ...
```

Pushing a new image over `/data/local/tmp/long.img` and mounting `/dev/block/loop5`
again gives you `Device or resource busy`, and any mount that does succeed still
reads the *old* bytes. Unmount every mount point that names the loop device,
`losetup -d` it, confirm `losetup -a` no longer lists it, and only then attach
the new image. Check with `cat /data/mnt/sd_0/<file you just wrote>`.
