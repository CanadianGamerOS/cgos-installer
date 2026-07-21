# nmcli-driven WiFi scan/connect + copying live-ISO NetworkManager connections.

import shutil
import subprocess
from pathlib import Path

from cgos_install.sysops.exec import run

LIVE_CONNECTIONS_DIR = Path("/etc/NetworkManager/system-connections")


def scan_wifi() -> list[dict]:
    # No check=True/run() here - no WiFi adapter present is an expected
    # outcome (same reasoning as sysinfo.check_network()), not a failure
    # worth raising InstallError over.
    result = subprocess.run(
        ["nmcli", "-t", "-f", "SSID,SIGNAL,SECURITY", "device", "wifi", "list"],
        capture_output=True, text=True,
    )
    if result.returncode != 0:
        return []

    networks = []
    seen = set()
    for line in result.stdout.splitlines():
        if not line.strip():
            continue
        ssid, signal, security = (line.split(":", 2) + ["", "", ""])[:3]
        if not ssid or ssid in seen:
            continue
        seen.add(ssid)
        networks.append({"ssid": ssid, "signal": signal, "security": security})
    return networks


def connect_wifi(ssid: str, password: str | None) -> None:
    cmd = ["nmcli", "device", "wifi", "connect", ssid]
    if password:
        cmd += ["password", password]
    run("wifi-connect", cmd)


def copy_live_connections(mnt: str) -> None:
    target = Path(mnt) / "etc/NetworkManager/system-connections"
    target.mkdir(parents=True, exist_ok=True)
    if not LIVE_CONNECTIONS_DIR.is_dir():
        return
    for conn in LIVE_CONNECTIONS_DIR.glob("*.nmconnection"):
        shutil.copy2(conn, target / conn.name)
