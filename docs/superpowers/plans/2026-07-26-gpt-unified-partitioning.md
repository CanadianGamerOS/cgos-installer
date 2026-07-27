# GPT-Unified Partitioning + Root/Boot Auto-Detection Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove the redundant "Select root partition" / "Select EFI partition" manual menu steps by unifying auto- and manual-mode partitioning to GPT and detecting root/boot roles from GPT partition type GUIDs, on both UEFI and BIOS firmware.

**Architecture:** `do_partition()` (auto mode) always builds a GPT table via `sgdisk`, varying only partition 1's role (`EFI System` on UEFI, `BIOS boot` on BIOS) and tagging the root partition with the distinct "Linux root (x86-64)" type code so it's unambiguous even when `/home` exists. A new `detect_root_boot()` (manual mode) reads those same type GUIDs back via `lsblk -pno NAME,PARTTYPE` to populate `ROOT_PART`/`BOOT_PART` without asking the user twice. `BOOT_PART` keeps one consistent meaning across both modes and both firmwares: "partition 1, whatever its firmware-appropriate role" — on BIOS that's the unformatted `bios_grub` partition, never mounted; on UEFI it's the real ESP, formatted FAT32 and mounted at `/boot`. This means `validate()` needs no changes at all — its existing `-z BOOT_PART` check already means the right thing either way.

**Tech Stack:** bash, `gum`, `sgdisk`/`cfdisk`/`lsblk`/`parted` (being dropped), the repo's homegrown `tests/` stub-and-assert harness (no pytest/bats).

## Global Constraints

- GPT type codes/GUIDs (verbatim, do not substitute others):
  - `EFI System`: sgdisk code `ef00`, GUID `c12a7328-f81f-11d2-ba4b-00a0c93ec93b`
  - `BIOS boot`: sgdisk code `ef02`, GUID `21686148-6449-6e6f-744e-656e64656e73`
  - `Linux root (x86-64)`: sgdisk code `8304`, GUID `4f68bce3-e8cd-4db1-96e7-fbcaf984b709`
  - `Linux filesystem` (unchanged, used for `/home`): sgdisk code `8300`
  - `Linux swap` (unchanged): sgdisk code `8200`
- `BOOT_PART` always means "partition 1, firmware-appropriate role" — never repurpose it to mean something else in only one code path.
- `parted` is being fully removed as a dependency once this lands — do not add new `parted` calls anywhere.
- Every task must leave `bash tests/run_all.sh` fully green (163 existing + new tests) before its commit — this repo doesn't tolerate a red suite between commits.
- Test doubles for external commands live in `tests/setup_stubs.sh`; extend the existing stub file, don't hand-write one-off fake binaries elsewhere.

---

### Task 1: Unify `do_partition()`/`do_format()`/`do_mount()` to GPT, with BIOS test coverage

These three functions must change together: `do_format`/`do_mount`'s BIOS branches only make sense once `do_partition` actually produces a `bios_grub` partition instead of an ext4 boot partition, and the only realistic way to verify a GPT `sgdisk` layout is the existing `unshare -rm` integration-test pattern (this codebase has never unit-tested `do_partition` directly — it requires real block-device nodes for the `[[ -b ... ]]` checks). This task also fixes the one existing test that hard-codes the old BIOS-has-a-formatted-boot-partition assumption (`tests/t_install_ns2.sh`), and adds the BIOS-auto scenario that's never been covered before.

**Files:**
- Modify: `lib/install.sh:159-226` (`do_partition`)
- Modify: `lib/install.sh:228-264` (`do_format`)
- Modify: `lib/install.sh:266-299` (`do_mount`)
- Modify: `tests/t_install_ns2.sh` (BIOS/manual scenario — remove now-wrong boot-format/mount assertions, add BIOS-boot-partition-untouched assertions)
- Create: `tests/t_install_ns3.sh` (new BIOS/auto scenario)
- Modify: `tests/run_all.sh:10-15` (wire in the new suite)

**Interfaces:**
- Consumes: nothing new — same globals as today (`DISK`, `UEFI`, `SWAP_GIB`, `HOME_GIB`, `ROOT_GIB`, `FS_KEY`, `BOOTLOADER`, `MNT`).
- Produces: `BOOT_PART` now means "partition 1, firmware-appropriate role" for every later task (Task 2's `detect_root_boot()` must produce the same meaning in manual mode).

- [ ] **Step 1: Rewrite `do_partition()` — collapse the UEFI/BIOS branch to a single GPT path**

Replace `lib/install.sh:159-226` with:

```bash
do_partition() {
  local PP; PP=$(part_prefix)

  if [[ ${PART_MODE:-auto} == manual ]]; then
    return 0   # partitions already created and assigned in partition.sh
  fi

  DESTRUCTIVE_DONE=1
  wipefs -af "$DISK"
  sgdisk -Z "$DISK" 2>/dev/null || true

  local args=() n=2
  if $UEFI; then
    args+=(-n 1:0:+512M -t 1:ef00 -c 1:EFI)
  else
    args+=(-n 1:0:+2M -t 1:ef02 -c 1:bios_grub)
  fi
  BOOT_PART="${PP}1"

  if (( ${SWAP_GIB:-0} > 0 )); then
    args+=(-n "$n:0:+${SWAP_GIB}G" -t "$n:8200" -c "$n:swap")
    SWAP_PART="${PP}${n}"; (( n++ ))
  fi

  if [[ -n ${HOME_GIB:-} ]]; then
    args+=(-n "$n:0:+${ROOT_GIB:-30}G" -t "$n:8304" -c "$n:root")
    ROOT_PART="${PP}${n}"; (( n++ ))
    if (( HOME_GIB > 0 )); then
      args+=(-n "$n:0:+${HOME_GIB}G" -t "$n:8300" -c "$n:home")
    else
      args+=(-n "$n:0:0" -t "$n:8300" -c "$n:home")
    fi
    HOME_PART="${PP}${n}"
  else
    args+=(-n "$n:0:0" -t "$n:8304" -c "$n:root")
    ROOT_PART="${PP}${n}"
  fi

  sgdisk "${args[@]}" "$DISK" || return 1

  partprobe "$DISK"; sleep 1
  [[ -b $ROOT_PART && -b $BOOT_PART ]] || { echo "Partitions did not appear."; return 1; }
  return 0
}
```

Note what changed: no more `if $UEFI ... else ... fi` around a `sgdisk`-vs-`parted` choice — always `sgdisk`. Partition 1 is `ef00`/`EFI` on UEFI or `ef02`/`bios_grub` on BIOS, 2MiB (just large enough for GRUB's core image, never formatted). Root's type code changed from `8300` to `8304` ("Linux root (x86-64)") so Task 2's detection can find it unambiguously even when `/home` (still `8300`) exists.

- [ ] **Step 2: Rewrite `do_format()` — skip formatting the BIOS boot partition**

Replace `lib/install.sh:228-264` with:

```bash
do_format() {
  # Guard every mkfs target — in manual mode these come from user selection,
  # not from do_partition's own verified output.
  [[ -b $BOOT_PART && -b $ROOT_PART ]] || { echo "Not a block device: boot='$BOOT_PART' root='$ROOT_PART'"; return 1; }
  if [[ -n ${SWAP_PART:-} && ! -b $SWAP_PART ]]; then echo "Not a block device: swap='$SWAP_PART'"; return 1; fi
  if [[ -n ${HOME_PART:-} && ! -b $HOME_PART ]]; then echo "Not a block device: home='$HOME_PART'"; return 1; fi

  DESTRUCTIVE_DONE=1

  if $UEFI; then
    mkfs.fat -F32 -n EFI "$BOOT_PART" || return 1
  fi
  # BIOS: $BOOT_PART is the unformatted bios_grub partition — nothing to do here.

  case "$FS_KEY" in
    ext4)  mkfs.ext4 -qF -L root "$ROOT_PART" || return 1 ;;
    btrfs) mkfs.btrfs -qf -L root "$ROOT_PART" || return 1 ;;
    xfs)   mkfs.xfs -f -L root "$ROOT_PART" || return 1 ;;
    *)     echo "Unknown filesystem: '$FS_KEY'"; return 1 ;;
  esac

  if [[ -n ${SWAP_PART:-} ]]; then
    mkswap -L swap "$SWAP_PART" || return 1
    swapon "$SWAP_PART" || return 1
  fi

  if [[ -n ${HOME_PART:-} ]]; then
    case "$FS_KEY" in
      ext4)  mkfs.ext4 -qF -L home "$HOME_PART" || return 1 ;;
      btrfs) mkfs.btrfs -qf -L home "$HOME_PART" || return 1 ;;
      xfs)   mkfs.xfs -f -L home "$HOME_PART" || return 1 ;;
      *)     echo "Unknown filesystem: '$FS_KEY'"; return 1 ;;
    esac
  fi
  return 0
}
```

- [ ] **Step 3: Rewrite `do_mount()` — only mount boot on UEFI**

Replace `lib/install.sh:266-299` with:

```bash
do_mount() {
  local opts="noatime,compress=zstd:3,space_cache=v2"

  if [[ $FS_KEY == btrfs ]]; then
    mount "$ROOT_PART" "$MNT" || return 1
    btrfs subvolume create "$MNT/@" >/dev/null || return 1
    if [[ -z ${HOME_PART:-} ]]; then
      btrfs subvolume create "$MNT/@home" >/dev/null || return 1
    fi
    umount "$MNT"
    mount -o "$opts,subvol=@" "$ROOT_PART" "$MNT" || return 1
    if [[ -z ${HOME_PART:-} ]]; then
      mkdir -p "$MNT/home"
      mount -o "$opts,subvol=@home" "$ROOT_PART" "$MNT/home" || return 1
    fi
  else
    mount "$ROOT_PART" "$MNT" || return 1
  fi

  if [[ -n ${HOME_PART:-} ]]; then
    mkdir -p "$MNT/home"
    if [[ $FS_KEY == btrfs ]]; then
      mount -o "$opts" "$HOME_PART" "$MNT/home" || return 1
    else
      mount "$HOME_PART" "$MNT/home" || return 1
    fi
  fi

  if $UEFI; then
    mkdir -p "$MNT/boot"
    mount "$BOOT_PART" "$MNT/boot" || return 1
  fi
  # BIOS: $BOOT_PART (bios_grub) is never mounted — /boot lives inside root.

  mountpoint -q "$MNT" || return 1
  return 0
}
```

- [ ] **Step 4: Rewrite `tests/t_install_ns2.sh`'s assertions for the new BIOS/GPT reality**

This test's scenario setup (`PART_MODE=manual`, hand-assigned `ROOT_PART="$FD/sdb2"` `BOOT_PART="$FD/sdb1"`) doesn't need to change — it's still simulating "the user already ran cfdisk and partition roles are known." Only the assertions about what `do_format`/`do_mount` do with `$FD/sdb1` change, since it's now conceptually the `bios_grub` partition, not an ext4 boot partition.

In `tests/t_install_ns2.sh`, find this line (currently the boot-format assertion):

```bash
assert_contains "boot formatted ext4 (BIOS, no fat)"       "$calls" "mkfs.ext4 -qF -L boot $FD/sdb1"
```

Replace it with:

```bash
assert_not_contains "BIOS: bios_grub partition never formatted" "$calls" "mkfs.ext4 -qF -L boot $FD/sdb1"
assert_not_contains "BIOS: bios_grub partition never mounted"   "$calls" "mount $FD/sdb1"
```

Leave every other assertion in the file untouched (root-format, swap/home absence, grub-install, grub-mkconfig, network, users, etc. are all unaffected by this change).

- [ ] **Step 5: Run the existing suites to confirm nothing else broke**

Run: `cd tests && unshare -rm bash t_install_ns.sh && unshare -rm bash t_install_ns2.sh`
Expected: both suites print `PASS` for every assertion and end with `X passed, 0 failed` (71 for `ns`, 26 for `ns2` — same counts as before, since we replaced one assertion with two and both should pass).

- [ ] **Step 6: Write the new `tests/t_install_ns3.sh` — BIOS + auto-partitioning**

```bash
#!/usr/bin/env bash
# Scenario 3: BIOS + GRUB + GPT auto-partitioning. The bios_grub partition
# (ef02, 2MiB) must be created but never formatted or mounted; root gets
# the distinct "Linux root (x86-64)" type (8304) so manual-mode detection
# (added in a later task) can find it unambiguously.
TEST_NAME=install3
source "$(dirname "$(readlink -f "$0")")/common.sh"
set -uo pipefail
RM=/usr/bin/mount

$RM -t tmpfs tmpfs /mnt  || { echo "SKIP: tmpfs"; exit 2; }
$RM -t tmpfs tmpfs /root || { echo "SKIP: tmpfs /root"; exit 2; }
FE="$WORK/fakeetc"
mkdir -p "$FE"/{pacman.d,sudoers.d,NetworkManager/system-connections}
printf '#en_US.UTF-8 UTF-8\n' > "$FE/locale.gen"
printf '[options]\n#ParallelDownloads = 5\n' > "$FE/pacman.conf"
printf 'NAME=CGOS\n' > "$FE/os-release"
printf 'MODULES=()\n' > "$FE/mkinitcpio.conf"
: > "$FE/pacman.d/mirrorlist"; : > "$FE/hosts"
$RM --bind "$FE" /etc || { echo "SKIP: bind etc"; exit 2; }

BLK=$(ls /dev/nvme0n1 /dev/sda /dev/vda /dev/mmcblk0 /dev/loop0 2>/dev/null | head -1)
[[ -z $BLK ]] && { echo "SKIP: no blockdev"; exit 2; }
FD="$WORK/fakedev"; mkdir -p "$FD"
# do_partition computes BOOT_PART=${DISK}1 (bios_grub), ROOT_PART=${DISK}2 (no swap/home)
for n in "" 1 2; do touch "$FD/sdd$n"; $RM --bind "$BLK" "$FD/sdd$n" || exit 2; done

source /home/canadiangamer/gum/theme.sh
source /home/canadiangamer/gum/lib/packages.sh
UEFI=false BOOTLOADER=grub
DISK="$FD/sdd" PART_MODE=auto ROOT_PART="" BOOT_PART="" HOME_PART="" SWAP_PART=""
FS_KEY=ext4 DE_KEY=minimal GPU_KEY=vm
TIMEZONE=Europe/Berlin LOCALE=en_US.UTF-8 KEYMAP=de HOSTNAME_=biosauto
NET_MODE=skip WIFI_SSID="" WIFI_PASS=""
USER_NAMES=(solo) USER_PASSES=('pw$') USER_SUDO=(yes)
SWAP_GIB=0 HOME_GIB="" ROOT_GIB=30

run_install() { source /home/canadiangamer/gum/lib/install.sh; }
reset_logs
q yes "Drop to a shell"
run_install < /dev/null > "$WORK/install.out" 2>&1
assert_rc "BIOS auto-partition install completes" "$?" 0

calls=$(cat "$CALLS")
sgline=$(grep -- 'sgdisk -n' "$CALLS")
assert_contains "sgdisk: bios_grub 2MiB first, type ef02" "$sgline" "1:0:+2M -t 1:ef02"
assert_contains "sgdisk: root typed 8304 (Linux root x86-64)" "$sgline" "2:0:0 -t 2:8304"
assert_not_contains "bios_grub partition never formatted" "$calls" "mkfs.ext4 -qF -L boot"
assert_not_contains "bios_grub partition never formatted (fat)" "$calls" "mkfs.fat"
assert_not_contains "bios_grub partition never mounted" "$calls" "mount $FD/sdd1"
assert_contains "root formatted ext4" "$calls" "mkfs.ext4 -qF -L root $FD/sdd2"
assert_contains "grub-install BIOS target on disk" "$calls" "arch-chroot /mnt grub-install --target=i386-pc $FD/sdd"
assert_contains "grub-mkconfig ran" "$calls" "grub-mkconfig -o /boot/grub/grub.cfg"

finish
```

- [ ] **Step 7: Wire the new suite into `tests/run_all.sh`**

In `tests/run_all.sh:10-15`, currently:

```bash
if unshare -rm true 2>/dev/null; then
  unshare -rm bash t_install_ns.sh  || fail=1
  unshare -rm bash t_install_ns2.sh || fail=1
else
```

Change to:

```bash
if unshare -rm true 2>/dev/null; then
  unshare -rm bash t_install_ns.sh  || fail=1
  unshare -rm bash t_install_ns2.sh || fail=1
  unshare -rm bash t_install_ns3.sh || fail=1
else
```

- [ ] **Step 8: Run the full suite**

Run: `cd tests && bash run_all.sh`
Expected: every suite passes, including the new `install3` suite (9 assertions, 0 failed).

- [ ] **Step 9: Commit**

```bash
git add lib/install.sh tests/t_install_ns2.sh tests/t_install_ns3.sh tests/run_all.sh
git commit -m "$(cat <<'EOF'
Unify auto-partitioning to GPT; drop BIOS's separate boot partition

do_partition() always builds a GPT table now instead of branching to
parted/msdos on BIOS. BIOS gets a 2MiB bios_grub (ef02) partition
instead of a formatted/mounted ext4 boot partition - GRUB embeds its
core image there and /boot lives inside root, same as any BIOS+GPT
install. Root is now typed 8304 (Linux root x86-64) instead of the
generic 8300, so it can be found unambiguously later without asking
the user again.

Adds the BIOS+auto integration scenario that was never covered before
(only BIOS+manual and UEFI+auto existed), and fixes t_install_ns2.sh's
now-incorrect assumption that BIOS formats/mounts a real boot
partition.

Co-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 2: `detect_root_boot()` — GPT-type-based partition detection

**Files:**
- Modify: `tests/setup_stubs.sh:73-87` (extend the `lsblk` stub)
- Modify: `tests/t_unit.sh` (new test section)
- Modify: `lib/partition.sh` (new function; placed above the `while true; do` menu loop, i.e. before current line 32)

**Interfaces:**
- Consumes: `$DISK`, `$UEFI` (globals already set by the time this runs).
- Produces: `detect_root_boot [--quiet]` — a function callable from `lib/partition.sh` and `lib/filesystem.sh` (wired up in Task 3). Sets `BOOT_PART`/`ROOT_PART` globals on success (return 0); on failure (return 1) leaves them empty and — unless `--quiet` was passed — shows a `gum style` box naming exactly what's missing.

- [ ] **Step 1: Extend the `lsblk` stub to answer `-pno NAME,PARTTYPE` queries**

In `tests/setup_stubs.sh`, find the `lsblk` stub (currently lines 73-87):

```bash
cat > "$BIN/lsblk" <<'EOF'
#!/usr/bin/env bash
echo "lsblk $*" >> "$CALLS"
case "$*" in
  "-dpno NAME,SIZE,MODEL")
    echo "/dev/fakedisk 100G FakeDisk" ;;
  -pnro*)  # partition list: disk node first (real lsblk behavior), then parts
    d="${@: -1}"
    echo "$d 100G"
    echo "${d}1 512M vfat"
    echo "${d}2 99.5G" ;;
  *) echo "NAME SIZE"; echo "/dev/fakedisk 100G" ;;
esac
exit 0
EOF
```

Replace it with (adds a `-pno NAME,PARTTYPE` case; keeps every existing case unchanged):

```bash
cat > "$BIN/lsblk" <<'EOF'
#!/usr/bin/env bash
echo "lsblk $*" >> "$CALLS"
case "$*" in
  "-dpno NAME,SIZE,MODEL")
    echo "/dev/fakedisk 100G FakeDisk" ;;
  -pno\ NAME,PARTTYPE*)
    d="${@: -1}"
    if [[ -n ${LSBLK_PARTTYPES:-} && -f $LSBLK_PARTTYPES ]]; then
      echo "$d "
      cat "$LSBLK_PARTTYPES"
    else
      echo "$d "
      echo "${d}1 c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
      echo "${d}2 4f68bce3-e8cd-4db1-96e7-fbcaf984b709"
    fi ;;
  -pnro*)  # partition list: disk node first (real lsblk behavior), then parts
    d="${@: -1}"
    echo "$d 100G"
    echo "${d}1 512M vfat"
    echo "${d}2 99.5G" ;;
  *) echo "NAME SIZE"; echo "/dev/fakedisk 100G" ;;
esac
exit 0
EOF
```

`LSBLK_PARTTYPES`, when set to a file path, lets individual tests supply their own disk-row-less partition list (device path + PARTTYPE GUID per line) to simulate mis-typed disks — the default fixture (no env var set) simulates a correctly UEFI-typed 2-partition disk.

- [ ] **Step 2: Run stub regeneration to confirm the script itself is valid**

Run: `cd tests && bash setup_stubs.sh && bash bin/lsblk -pno NAME,PARTTYPE /dev/fakedisk`
Expected: prints
```
/dev/fakedisk 
/dev/fakedisk1 c12a7328-f81f-11d2-ba4b-00a0c93ec93b
/dev/fakedisk2 4f68bce3-e8cd-4db1-96e7-fbcaf984b709
```

- [ ] **Step 3: Write the failing unit tests in `tests/t_unit.sh`**

Append this section to the end of `tests/t_unit.sh`, immediately before the `finish` line:

```bash
echo "--- detect_root_boot"
# lib/partition.sh's while-loop tail requires a queued "← Back" to exit —
# same trick load_install/load_users already use elsewhere in this file.
load_partition() { source "$REPO/lib/partition.sh"; }
DISK=/dev/fakedisk

UEFI=true
q "← Back"
reset_logs
( load_partition > /dev/null 2>&1; declare -p BOOT_PART ROOT_PART ) > "$WORK/detect1.out" 2>&1
source "$WORK/detect1.out"
assert_eq "UEFI: BOOT_PART detected from EFI System GUID"  "${BOOT_PART:-}" "/dev/fakedisk1"
assert_eq "UEFI: ROOT_PART detected from root GUID"        "${ROOT_PART:-}" "/dev/fakedisk2"

FIXTURE="$WORK/parttypes-bios.txt"
printf '/dev/fakedisk1 21686148-6449-6e6f-744e-656e64656e73\n/dev/fakedisk2 4f68bce3-e8cd-4db1-96e7-fbcaf984b709\n' > "$FIXTURE"
UEFI=false
q "← Back"
reset_logs
( LSBLK_PARTTYPES="$FIXTURE" load_partition > /dev/null 2>&1; declare -p BOOT_PART ROOT_PART ) > "$WORK/detect2.out" 2>&1
source "$WORK/detect2.out"
assert_eq "BIOS: BOOT_PART detected from BIOS boot GUID"   "${BOOT_PART:-}" "/dev/fakedisk1"
assert_eq "BIOS: ROOT_PART detected from root GUID"        "${ROOT_PART:-}" "/dev/fakedisk2"

FIXTURE2="$WORK/parttypes-missing-root.txt"
printf '/dev/fakedisk1 c12a7328-f81f-11d2-ba4b-00a0c93ec93b\n/dev/fakedisk2 0fc63daf-8483-4772-8e79-3d69d8477de4\n' > "$FIXTURE2"
UEFI=true
BOOT_PART="" ROOT_PART=""
reset_logs
out=$(LSBLK_PARTTYPES="$FIXTURE2" detect_root_boot --quiet 2>&1)
rc=$?
assert_rc "missing root type: detect_root_boot fails" "$rc" 1
assert_eq "missing root type: ROOT_PART stays empty" "${ROOT_PART:-}" ""

finish
```

Note: `load_partition` sources the whole `lib/partition.sh` file, which still ends in an interactive `while true` menu loop — the queued `q "← Back"` immediately exits that loop via the scripted `gum choose` stub, leaving `detect_root_boot`'s side effects (the globals it set) intact in the current shell, the same trick `t_unit.sh` already uses for `lib/install.sh` and `lib/users.sh` (see the file's existing `load_install`/`load_users` helpers).

- [ ] **Step 4: Run to verify the tests fail (function doesn't exist yet)**

Run: `cd tests && bash setup_stubs.sh && bash t_unit.sh 2>&1 | tail -20`
Expected: `FAIL` lines under `--- detect_root_boot` (command not found / empty `BOOT_PART`/`ROOT_PART`), since `detect_root_boot` doesn't exist in `lib/partition.sh` yet.

- [ ] **Step 5: Implement `detect_root_boot()` in `lib/partition.sh`**

Add this function near the top of `lib/partition.sh`, above the existing `select_disk()`:

```bash
detect_root_boot() {   # $1 = --quiet to suppress gum output on success/failure
  local quiet=${1:-}
  local esp=c12a7328-f81f-11d2-ba4b-00a0c93ec93b
  local bios_boot=21686148-6449-6e6f-744e-656e64656e73
  local root=4f68bce3-e8cd-4db1-96e7-fbcaf984b709
  local want_boot=$esp boot_label="EFI System"
  $UEFI || { want_boot=$bios_boot; boot_label="BIOS boot"; }

  local dev type
  BOOT_PART="" ROOT_PART=""
  while read -r dev type; do
    [[ -z $dev ]] && continue
    case "${type,,}" in
      "$want_boot") BOOT_PART=$dev ;;
      "$root")      ROOT_PART=$dev ;;
    esac
  done < <(lsblk -pno NAME,PARTTYPE "$DISK" | tail -n +2)

  local missing=()
  [[ -z $BOOT_PART ]] && missing+=("no $boot_label partition found")
  [[ -z $ROOT_PART ]] && missing+=("no Linux root (x86-64) partition found")

  if (( ${#missing[@]} )); then
    if [[ $quiet != --quiet ]]; then
      gum style --foreground "$DANGER" --border normal --border-foreground "$DANGER" \
        --padding "1 2" --width 56 "${missing[@]}"
    fi
    return 1
  fi

  if [[ $quiet != --quiet ]]; then
    gum style --foreground "$MUTED" "Detected: boot=$BOOT_PART  root=$ROOT_PART"
    sleep 1
  fi
  return 0
}
```

- [ ] **Step 6: Run to verify the tests pass**

Run: `cd tests && bash t_unit.sh 2>&1 | tail -20`
Expected: all `--- detect_root_boot` assertions `PASS`, final line unchanged in form (`== unit: N passed, 0 failed ==` with N = old count + 5).

- [ ] **Step 7: Run the full suite to confirm no regressions**

Run: `cd tests && bash run_all.sh`
Expected: every suite green.

- [ ] **Step 8: Commit**

```bash
git add tests/setup_stubs.sh tests/t_unit.sh lib/partition.sh
git commit -m "$(cat <<'EOF'
Add detect_root_boot(): find root/boot by GPT partition type

Reads back the same GPT type GUIDs do_partition() now writes (EFI
System / BIOS boot / Linux root x86-64) via lsblk PARTTYPE, so manual
mode can learn ROOT_PART/BOOT_PART without a dedicated picker. Not
wired into the menus yet - that's the next commit.

Co-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 3: Wire detection into the menus; remove the manual root/boot pickers

**Files:**
- Modify: `lib/partition.sh` (manual/cfdisk branch — currently around line 55-60)
- Modify: `lib/filesystem.sh` (remove `set_root`/`set_efi` and their menu entries; call detection on every loop redraw in manual mode)
- Modify: `tests/t_menu.sh` (extend the scripted walk to cover manual partitioning end-to-end)

**Interfaces:**
- Consumes: `detect_root_boot [--quiet]` from Task 2.
- Produces: nothing new consumed by later tasks — this is the user-facing change the whole project exists to deliver.

- [ ] **Step 1: Extend `tests/t_menu.sh`'s scripted queue to exercise manual partitioning (write the failing test first)**

`gum.sh` re-detects `$UEFI` itself from the real `/sys/firmware/efi` the moment it's sourced (`lib/partition.sh`'s `detect_root_boot` never gets a chance to see a pre-set override), so whichever machine runs this suite could be either firmware type — the fixture must supply the *right* GUID for partition 1 no matter which, computed by checking the same condition `gum.sh` checks. Add this fixture setup in `tests/t_menu.sh`, right after `KEYS=...` near the top:

```bash
FIXTURE="$WORK/parttypes.txt"
if [[ -d /sys/firmware/efi ]]; then
  printf '/dev/fakedisk1 c12a7328-f81f-11d2-ba4b-00a0c93ec93b\n/dev/fakedisk2 4f68bce3-e8cd-4db1-96e7-fbcaf984b709\n' > "$FIXTURE"
else
  printf '/dev/fakedisk1 21686148-6449-6e6f-744e-656e64656e73\n/dev/fakedisk2 4f68bce3-e8cd-4db1-96e7-fbcaf984b709\n' > "$FIXTURE"
fi
export LSBLK_PARTTYPES="$FIXTURE"
```

Partition 1 always gets whichever GUID matches this machine's real firmware, partition 2 is always root — so `BOOT_PART`/`ROOT_PART` end up `/dev/fakedisk1`/`/dev/fakedisk2` either way, and the assertions below don't need to branch on firmware at all.

Then, the queue currently drives `"Disk Partitioning"` → `"Select disk"` → pick → `"Auto partition (wipes disk)"` → `"← Back"`. Change that section to drive manual mode instead, since that's the path being changed. Replace:

```bash
  "Disk Partitioning" \
  "Select disk" \
  "/dev/fakedisk 100G FakeDisk" \
  "Auto partition (wipes disk)" \
  "← Back" \
  "Filesystem & Mounts" \
```

with:

```bash
  "Disk Partitioning" \
  "Select disk" \
  "/dev/fakedisk 100G FakeDisk" \
  "Manual (cfdisk)" \
  "← Back" \
  "Filesystem & Mounts" \
```

In the `bash -c` block further down, add `ROOT_PART BOOT_PART` to the existing `declare -p` list so the values get captured:

```bash
    declare -p DISK PART_MODE FS_KEY DE_KEY GPU_KEY TIMEZONE LOCALE KEYMAP \
      HOSTNAME_ USER_NAMES USER_PASSES USER_SUDO SWAP_GIB BOOTLOADER ROOT_PART BOOT_PART 2>>"$1"
```

And change the two assertions further down that check auto-mode results:

```bash
assert_eq "DISK set by partition menu"        "${DISK:-}"      "/dev/fakedisk"
assert_eq "auto partition sets PART_MODE"     "${PART_MODE:-}" "auto"
```

to:

```bash
assert_eq "DISK set by partition menu"        "${DISK:-}"      "/dev/fakedisk"
assert_eq "manual (cfdisk) sets PART_MODE"    "${PART_MODE:-}" "manual"
assert_eq "manual mode: ROOT_PART auto-detected"  "${ROOT_PART:-}"  "/dev/fakedisk2"
assert_eq "manual mode: BOOT_PART auto-detected"  "${BOOT_PART:-}"  "/dev/fakedisk1"
```

- [ ] **Step 2: Run to verify it fails**

Run: `cd tests && bash setup_stubs.sh && bash t_menu.sh 2>&1 | tail -15`
Expected: `FAIL` on `manual (cfdisk) sets PART_MODE` and the two detection assertions, since `lib/partition.sh` doesn't call `detect_root_boot` after `cfdisk` yet, and `lib/filesystem.sh` still has the old pickers.

- [ ] **Step 3: Wire `detect_root_boot` into the manual/cfdisk branch of `lib/partition.sh`**

Find the `"Manual (cfdisk)")` case arm (around line 55-60):

```bash
        "Manual (cfdisk)")
          cfdisk "$DISK"
          PART_MODE=manual
          gum style --foreground "$MUTED" "Manual mode — now assign partitions under 'Filesystem & Mounts'."
          sleep 2
          ;;
```

Replace with:

```bash
        "Manual (cfdisk)")
          cfdisk "$DISK"
          PART_MODE=manual
          gum style --foreground "$MUTED" --border normal --border-foreground "$BLUE_MID" \
            --padding "1 2" --width 62 \
            "Manual mode — GPT only." "" \
            "Set each partition's type by name in cfdisk:" \
            "  EFI System            — the boot/ESP partition (UEFI)" \
            "  BIOS boot             — 2MiB unformatted (BIOS/GRUB)" \
            "  Linux root (x86-64)   — your root partition" \
            "Home/swap are assigned separately below."
          detect_root_boot
          ;;
```

- [ ] **Step 4: Remove the dead pickers and add live re-detection to `lib/filesystem.sh`**

In `lib/filesystem.sh`, delete the `set_root()` function (lines 17-21) and the `set_efi()` function (lines 23-28) entirely:

```bash
set_root() {
  local p; p=$(pick_part "Root partition (/)") || return 1
  [[ -z $p ]] && return 1
  ROOT_PART=$p
}

set_efi() {
  [[ -d /sys/firmware/efi ]] || { gum style --foreground "$MUTED" "BIOS boot — no EFI partition needed."; sleep 1.5; return; }
  local p; p=$(pick_part "EFI system partition") || return 1
  [[ -z $p ]] && return 1
  BOOT_PART=$p
}
```

Then find the menu loop (currently around lines 76-97):

```bash
while true; do
  choice=$(gum choose \
    --header "Filesystem & Mounts — root: ${ROOT_PART:-unset}  fs: ${FS_KEY:-unset}" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    "Select root partition" \
    "Select EFI partition" \
    "Choose filesystem" \
    "Separate /home partition" \
    "Swap" \
    "← Back")

  case "$choice" in
    "Select root partition")    set_root ;;
    "Select EFI partition")     set_efi ;;
    "Choose filesystem")        set_fs ;;
    "Separate /home partition") set_home ;;
    "Swap")                     set_swap ;;
    "← Back"|"")                return 0 ;;
  esac
done
```

Replace with:

```bash
while true; do
  [[ ${PART_MODE:-auto} == manual ]] && detect_root_boot --quiet
  choice=$(gum choose \
    --header "Filesystem & Mounts — root: ${ROOT_PART:-unset}  boot: ${BOOT_PART:-unset}  fs: ${FS_KEY:-unset}" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    "Choose filesystem" \
    "Separate /home partition" \
    "Swap" \
    "← Back")

  case "$choice" in
    "Choose filesystem")        set_fs ;;
    "Separate /home partition") set_home ;;
    "Swap")                     set_swap ;;
    "← Back"|"")                return 0 ;;
  esac
done
```

`pick_part()` itself stays — `set_home`/`set_swap` still call it in manual mode.

- [ ] **Step 5: Run to verify the tests pass**

Run: `cd tests && bash t_menu.sh 2>&1 | tail -20`
Expected: all assertions `PASS`, including the three new/changed ones from Step 1.

- [ ] **Step 6: Run the full suite**

Run: `cd tests && bash run_all.sh`
Expected: everything green.

- [ ] **Step 7: Commit**

```bash
git add lib/partition.sh lib/filesystem.sh tests/t_menu.sh
git commit -m "$(cat <<'EOF'
Auto-detect root/boot partitions in manual mode; drop the pickers

"Select root partition" and "Select EFI partition" in Filesystem &
Mounts were redundant: auto mode always overwrote them anyway, and in
manual mode the user had just finished laying out partitions in
cfdisk. detect_root_boot() (added in the previous commit) now runs
right after cfdisk exits and again on every Filesystem & Mounts redraw,
reading partition roles back from the GPT types the user set in
cfdisk instead of asking a second time.

Co-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 4: Drop the now-unused `parted` dependency

**Files:**
- Modify: `PKGBUILD:9-11`

**Interfaces:**
- Consumes: nothing (verification-only task).
- Produces: nothing consumed by other tasks — this is the last task.

- [ ] **Step 1: Confirm `parted` really is unused**

Run: `grep -rn '\bparted\b' lib/ gum.sh`
Expected: no output (Task 1 removed the only caller in `do_partition`'s old BIOS branch).

- [ ] **Step 2: Remove it from `PKGBUILD`**

In `PKGBUILD`, currently:

```
depends=('bash' 'gum' 'arch-install-scripts' 'parted' 'gptfdisk'
         'dosfstools' 'e2fsprogs' 'util-linux' 'pciutils' 'kbd'
         'networkmanager')
```

Change to:

```
depends=('bash' 'gum' 'arch-install-scripts' 'gptfdisk'
         'dosfstools' 'e2fsprogs' 'util-linux' 'pciutils' 'kbd'
         'networkmanager')
```

- [ ] **Step 3: Bump `pkgrel`**

`PKGBUILD` currently has `pkgrel=3` on line 4 — bump to `pkgrel=4` (packaging content changed; `pkgver` itself doesn't need to change since this isn't a new upstream version).

- [ ] **Step 4: Run the full suite one last time**

Run: `cd tests && bash run_all.sh`
Expected: every suite green — this confirms the whole feature end-to-end with no leftover `parted` dependency.

- [ ] **Step 5: Commit**

```bash
git add PKGBUILD
git commit -m "$(cat <<'EOF'
Drop parted dependency now that partitioning is GPT-only via sgdisk

EOF
)"
```
