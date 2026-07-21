# sgdisk/parted/wipefs calls. Only ever invoked from the Install step -
# nothing here runs while the user is still in the main menu.

import json
import subprocess

from cgos_install.sysops.exec import InstallError, run


def auto_partition(state) -> None:
    """Wipes state.disk and lays out partitions for the sizes/toggles
    already chosen at config time, then writes the resulting partition
    device names back onto state.{boot,swap,home,root}_part."""
    disk_path = state.disk
    run("wipe", ["wipefs", "-af", disk_path])
    run("zap", ["sgdisk", "-Z", disk_path])

    # (role, sgdisk -n/-t args) in creation order - partition numbers have
    # to increase in the order they're created.
    roles: list[tuple[str, list[str]]] = []
    if state.uefi:
        roles.append(("boot", ["-n", "1:0:+512M", "-t", "1:ef00"]))
    else:
        # No real ESP on BIOS - just a small bios_grub partition for GRUB.
        roles.append(("boot", ["-n", "1:0:+1M", "-t", "1:ef02"]))

    next_num = 2
    if state.use_swap:
        roles.append(("swap", ["-n", f"{next_num}:0:+{state.swap_gib}G", "-t", f"{next_num}:8200"]))
        next_num += 1
    if state.use_home:
        roles.append(("home", ["-n", f"{next_num}:0:+{state.home_gib}G", "-t", f"{next_num}:8300"]))
        next_num += 1
    roles.append(("root", ["-n", f"{next_num}:0:0", "-t", f"{next_num}:8300"]))

    for role, args in roles:
        run(f"part-{role}", ["sgdisk", *args, disk_path])

    run("partprobe", ["partprobe", disk_path])

    parts = list_partitions(disk_path)
    if len(parts) != len(roles):
        raise InstallError(
            "auto-partition",
            ["sgdisk", disk_path],
            f"expected {len(roles)} partitions, kernel sees {len(parts)}",
        )

    for (role, _args), part in zip(roles, parts):
        setattr(state, f"{role}_part", part["name"])


def run_cfdisk(disk_path: str) -> None:
    # No capture_output - cfdisk is an interactive TUI and needs the real
    # terminal, which is why partitioning.py only calls this inside
    # self.app.suspend().
    subprocess.run(["cfdisk", disk_path], check=True)


def list_partitions(disk_path: str) -> list[dict]:
    out = subprocess.run(
        ["lsblk", "-J", "-b", "-p", "-o",
            "NAME,SIZE,TYPE,MOUNTPOINT,FSTYPE,MODEL,RM,RO,PKNAME"],
        capture_output=True, text=True, check=True,
    ).stdout
    data = json.loads(out)
    for dev in data["blockdevices"]:
        if dev["name"] == disk_path:
            return [
                {"name": p["name"], "size": p["size"], "fstype": p.get("fstype") or ""}
                for p in dev.get("children", [])
            ]
    return []
