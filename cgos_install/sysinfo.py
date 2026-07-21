import os
from pathlib import Path
from zoneinfo import available_timezones
import json
import subprocess

def is_root() -> bool:
    return os.geteuid() == 0

def is_uefi() -> bool:
    return Path(os.environ.get("CGOS_UEFI_PATH","/sys/firmware/efi")).is_dir()

def list_disks() -> list[dict]:
    out = subprocess.run(
        ['lsblk',"-J", "-b", "-p", "-o",
            "NAME,SIZE,TYPE,MOUNTPOINT,FSTYPE,MODEL,RM,RO,PKNAME"],
        capture_output=True, text=True, check=True
    ).stdout
    data = json.loads(out)
    return [
        {"name": dev["name"], "size": dev["size"], "model": dev.get("model") or "Unknown"}
        for dev in data["blockdevices"] if dev["type"] == "disk"
    ]

def list_timezones() -> list[str]:
    return sorted(available_timezones())

_LEGACY_REGIONS = {"US", "Canada", "Brazil", "Mexico", "Chile", "Etc"}

def timezones_by_region() -> dict[str, list[str]]:
    out: dict[str, list[str]] = {}
    for z in list_timezones():
        region, sep, _ = z.partition("/")
        if not sep:
            if z == "UTC":
                out.setdefault("UTC", []).append(z)
            continue
        if region in _LEGACY_REGIONS:
            continue
        out.setdefault(region, []).append(z)
    return out

def detect_gpu() -> str:
    out = subprocess.run(["lspci"], capture_output=True, text=True, check=True).stdout
    for line in out.splitlines():
        if any(kw in line for kw in ("VGA", "3D", "Display")):
            _, sep, description = line.partition(": ")
            return description if sep else line
    return "Unknown GPU"

def check_network() -> bool:
    result = subprocess.run(
        ["ping", "-c", "1", "-W", "3", "archlinux.org"],
        capture_output=True,
    )
    return result.returncode == 0
