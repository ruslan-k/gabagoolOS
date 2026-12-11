# Bluetooth backend: licence position

The M6 Bluetooth backend is **not part of the GPL release**. No licence
question has to be settled for `rockbox.m6`.

## What ships in a release

`dist/v1.x-m6*.tar.gz` contains exactly three entries:

```
rockbox.m6
MANIFEST.txt
SHA256SUMS
```

`m6-bt-a2dp` is not among them. The only trace of Bluetooth inside
`rockbox.m6` is the path string `/usr/data/m6-bt-a2dp`, which the supervisor
runs with `execv`. Verified on the built binary: one occurrence of that
string, no BTstack or A2DP symbols, no linked backend code.

So the player and the backend are separate programs that talk over a FIFO
and a `fork`/`exec`. There is no combined work, no shared address space, and
no BTstack object code inside the GPL binary.

## The backend's own licence

BTstack is copyright BlueKitchen GmbH, under a BSD-3-Clause variant with an
extra clause 4:

> Any redistribution, use, or modification is done solely for personal
> benefit and not for any commercial purpose or for monetary gain.

That clause is not compatible with redistributing the backend as part of a
public release, so **the backend is not redistributed**. It stays a local
build produced by `utils/m6-btstack/build.sh` from a checkout the user
supplies; the script applies patches and links, and the resulting
`a2dp_source_demo` is a personal build.

That is what `utils/m6-btstack/README.md` already says in its first line:
"working test path, not integrated into the player and not a production
feature."

## What this means for users

- Installing a release gives a player with no Bluetooth, and no BTstack
  file on disk.
- Building the backend from `utils/m6-btstack/` is the user's own act,
  under BlueKitchen's terms.
- The release notes must say Bluetooth is a local build, not a shipped
  feature, while this remains true.

## Reopen condition

If the backend is ever to ship alongside the player, BlueKitchen must grant
an explicit licence for redistribution, or the backend must be replaced with
one whose licence permits it. Until then the split stays.
