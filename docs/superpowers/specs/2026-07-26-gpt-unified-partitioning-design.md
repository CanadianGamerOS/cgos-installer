# GPT-unified partitioning & auto-detected root/boot

## Problem

`lib/filesystem.sh` has explicit "Select root partition" and "Select EFI partition"
menu items that call `pick_part()` to set `ROOT_PART`/`BOOT_PART`. These are
redundant in both partitioning modes:

- **Auto mode**: `do_partition()` (in `lib/install.sh`) computes `ROOT_PART`/
  `BOOT_PART` itself from the freshly-created partition table. Whatever the user
  picked in the Filesystem menu is silently overwritten the moment the install
  actually runs `do_partition`.
- **Manual mode**: the user just finished laying out partitions in `cfdisk`;
  re-selecting which one is root/boot from a list is a second, avoidable step.

Goal: drop both menu items and have the installer figure out root/boot on its
own in manual mode (auto mode already does).

## Approach: unify all partitioning to GPT, detect roles by GPT partition type

Currently `do_partition()` branches on `$UEFI`: GPT via `sgdisk` for UEFI, MBR
via `parted` for BIOS. MBR has no per-partition-role type system beyond the
legacy "bootable" flag, so there's no reliable way to distinguish a root
partition from, say, `/home` without asking the user. GPT has that system
built in (the type GUIDs used by `sgdisk`/`cfdisk`/systemd's Discoverable
Partitions Spec), and GRUB fully supports BIOS boot from a GPT disk via a
dedicated `bios_grub` partition. So: always partition as GPT, and use GPT
partition types as the single source of truth for which partition is which,
on both firmware types.

### 1. Auto-partition (`do_partition`, `lib/install.sh`)

Remove the `$UEFI` branch that currently selects `sgdisk` vs. `parted`/msdos.
Always build a GPT table with `sgdisk`. Partition 1's role is the only thing
that varies by firmware:

| Firmware | Partition 1                          | Size  | Formatted? |
|----------|---------------------------------------|-------|------------|
| UEFI     | `EFI System` (`ef00`)                 | 512M  | yes, FAT32 |
| BIOS     | `BIOS boot` (`ef02`)                   | 2MiB  | no — raw, GRUB embeds core.img here |

Root partition's type code changes from the current generic `8300` ("Linux
filesystem") to **`8304`** ("Linux root (x86-64)"). This is what makes root
unambiguously detectable later regardless of whether `/home` (still generic
`8300`) exists. Swap stays `8200`. Sizing/ordering logic (swap → root → home,
GiB inputs from `filesystem.sh`) is unchanged — only the type codes and the
firmware branch collapse.

### 2. Manual-mode detection (`lib/partition.sh`)

New `detect_root_boot()`:

- `BOOT_PART` = the partition typed `EFI System` (GUID
  `c12a7328-f81f-11d2-ba4b-00a0c93ec93b`), read via
  `lsblk -no NAME,PARTTYPE "$DISK"`. **UEFI only** — see below for BIOS.
- `ROOT_PART` = the partition typed `Linux root (x86-64)` (GUID
  `4f68bce3-e8cd-4db1-96e7-fbcaf984b709`).
- If either lookup comes up empty (disk still MBR, or the user never set the
  type in `cfdisk`), show an inline warning naming exactly what's missing
  ("no EFI System partition found" / "no Linux root (x86-64) partition
  found") and drop back to the partitioning menu — never let an incomplete
  detection silently reach `validate()`.

Runs automatically:
- immediately after `cfdisk` returns in `partition.sh`'s manual-mode branch, and
- every time the Filesystem & Mounts menu loop redraws in manual mode,

so it stays current as the user assigns `/home`/swap afterward. The manual-mode
info message (currently just "now assign partitions under Filesystem &
Mounts") gets rewritten to say: create a GPT table, and set each partition's
type by name in `cfdisk` (`EFI System`, `Linux root (x86-64)`, plus whatever
generic/swap types for home/swap — those two stay manually picked via the
existing `pick_part()` flow in `filesystem.sh`, unchanged).

`filesystem.sh`'s menu loop drops the "Select root partition" and "Select EFI
partition" entries entirely; the header line that already shows
`root: ${ROOT_PART:-unset}` continues to reflect whatever detection last set.

### 3. Format/mount (`lib/install.sh`)

BIOS no longer has a partition mounted at `/boot` — it lives inside the root
filesystem, same as any GRUB/BIOS install without a separate boot partition.

- `do_format()`: drop the BIOS `else` branch that currently does
  `mkfs.ext4 -qF -L boot "$BOOT_PART"`. The `bios_grub` partition is never
  formatted.
- `do_mount()`: drop the unconditional `mount "$BOOT_PART" "$MNT/boot"` for
  BIOS; only run it when `$UEFI`.
- `do_bootloader()`: unchanged. `grub-install --target=i386-pc "$DISK"`
  already auto-locates the `bios_grub` partition on a GPT table on its own —
  no new plumbing needed here.

### 4. Validation (`validate()`, `lib/install.sh`)

Manual mode currently requires `BOOT_PART` unconditionally. Change to: require
`BOOT_PART` only when `$UEFI`; when BIOS, require that `detect_root_boot()`
most recently ran successfully (i.e. the `bios_grub` partition was found on
the disk) rather than requiring a mounted boot partition that no longer
exists.

### 5. Dependency cleanup

`parted` becomes unused — auto mode no longer builds an msdos table, and
manual mode is `cfdisk`-only. Drop it from `PKGBUILD`'s `depends`.

## Testing

- **Rewrite `t_install_ns2.sh`** (BIOS/GRUB/manual scenario): swap the fake
  disk's layout for a GPT `bios_grub` + root layout; assert no `mkfs`/`mount`
  ever targets the bios_grub partition; keep the existing root-format,
  grub-install, and grub-mkconfig assertions.
- **New unit tests** for `detect_root_boot()` in `t_unit.sh`: mock `lsblk`
  `PARTTYPE` output for (a) a correctly-typed disk (both EFI System and Linux
  root (x86-64) present) and (b) a disk missing the root type, asserting the
  named-missing-item warning.
- **New integration scenario: BIOS + auto-partition.** Neither existing
  install-flow test covers this combination today (`t_install_ns.sh` is
  UEFI-auto, `t_install_ns2.sh` was BIOS-*manual*) — this rewrite would
  otherwise ship the new `sgdisk`-based BIOS auto path with *less* coverage
  than the code it replaces. Add a third `t_install_ns*.sh`-style scenario
  driving `do_partition()` in auto mode with `UEFI=false`, asserting the
  `bios_grub` (`ef02`) partition is created before root and never formatted.

## Out of scope

- `/home` and swap stay manually picked via `pick_part()` in
  `filesystem.sh` — no change to that flow or its GPT types.
- No change to `lib/pacstrap.sh` (already dead code, unrelated).
- No change to the `tests/common.sh` hardcoded `REPO` path issue (tracked
  separately in memory, not part of this work).
