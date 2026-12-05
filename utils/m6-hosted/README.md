# FiiO M6 hosted GabagoolOS

> Historical Android-hosted experiment; **not** the current native startup path. For the installed internal-Linux build and its recovery ZIP, use the [M6 installation/rollback guide](../m6-native/INSTALL.md). The older status notes below describe that experiment only.

This is a Linux player under stock Android, **not** a replacement kernel. Android mounts the encrypted `/data` and SD card; Magisk runs `service.sh` from `/data/adb/service.d/90-gabagool.sh`. Do not flash boot/recovery slots.

Build the static ARM launcher with the existing Buildroot compiler:

```sh
/home/ruslan/m6-build/output/host/bin/arm-buildroot-linux-musleabihf-gcc -O2 -static -marm -mcpu=cortex-a53 -mfloat-abi=hard -o m6-gaba-launch m6_gaba_launch.c
```

The launcher is installed at `/data/local/br/m6-gaba-launch`; `supervisor.sh` and `start-player.sh` at `/data/local/gabagool/`; the Rockbox build at `/data/local/br/opt/gabagool/rockbox.m6`. The launcher opens only the brightness and backlight-power nodes as root, passes fds 70/71 to the capless player, and keeps `/sys` read-only. This avoids granting the player broad `system` group or DAC privileges. Run `utils/m6-hosted/test-backlight.c` with the target build's `autoconf.h` on the host to exercise both fds.

Only the Magisk hook starts the supervisor: the installed `org.gabagool.hosted/.BootReceiver` is disabled with `pm disable --user 0` to avoid a second player. Do not re-enable that receiver while the Magisk hook is active.

`enabled` opts in; `disabled` fails closed after a player error. The supervisor waits for `sys.boot_completed=1` and then 30 seconds, records the boot ID in `state/starting`, and admits one launch per boot. A power-off while the player is live leaves matching `starting`/`ready` markers; the next boot accepts that prior success rather than disabling itself. On a failure before `ready`, Android remains bootable. Preserve the prior executable and scripts outside `service.d` before replacing them; an executable backup *inside* `service.d` would itself run.

Verify with a **new** `/proc/sys/kernel/random/boot_id`, one `launcher pid=` line in `logs/player.log`, `state/ready` containing that boot ID, no `disabled` flag, a live `libc.so ./opt/gabagool/rockbox.m6` process, and real screen/audio checks. Frame counters and `SETUP` PCM alone do not prove visible UI or music. A physical cold boot reached DECON, but Android/SurfaceFlinger waking while the player presented caused `ENOENT` and the fail-closed `disabled` flag; the exact failing display subcall and an independent Linux kernel boot are still unproven. Do not re-arm unattended autostart until the wake conflict is resolved.
