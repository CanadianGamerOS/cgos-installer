# mkfs.* calls per chosen filesystem, run during Install.

import os

from cgos_install.sysops.exec import run

MKFS = {
    "ext4": ["mkfs.ext4", "-F"],
    "btrfs": ["mkfs.btrfs", "-f"],
    "xfs": ["mkfs.xfs", "-f"],
    "vfat": ["mkfs.fat", "-F32"],
}


def format_partition(fs_key: str, partition: str) -> None:
    run(f"mkfs-{fs_key}", [*MKFS[fs_key], partition])


def mkswap(partition: str) -> None:
    run("mkswap", ["mkswap", partition])
    run("swapon", ["swapon", partition])


def mount_partitions(state) -> None:
    """Mounts state.root_part at state.mnt, then boot/home under it. Order
    matters - root has to be mounted before anything nested under it."""
    os.makedirs(state.mnt, exist_ok=True)
    run("mount-root", ["mount", state.root_part, state.mnt])

    boot_target = f"{state.mnt}/boot"
    os.makedirs(boot_target, exist_ok=True)
    run("mount-boot", ["mount", state.boot_part, boot_target])

    if state.use_home:
        home_target = f"{state.mnt}/home"
        os.makedirs(home_target, exist_ok=True)
        run("mount-home", ["mount", state.home_part, home_target])
