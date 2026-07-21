# nmcli/iwctl-driven WiFi scan/connect + copying live-ISO network configs.
# Arch's official live ISO ships iwd (iwctl), not NetworkManager - nmcli is
# only there if someone's customized the ISO to include it. Support both,
# preferring whichever is actually on PATH. iwctl output parsing here is
# untested against a real live ISO (no iwd available in dev) - verify
# against real `iwctl device list` / `iwctl station <dev> get-networks`
# output before trusting this on real hardware.

import re
import shutil
import subprocess
from pathlib import Path

from cgos_install.sysops.exec import InstallError, run

LIVE_NM_CONNECTIONS_DIR = Path("/etc/NetworkManager/system-connections")
LIVE_IWD_CONFIG_DIR = Path("/var/lib/iwd")

# Matches an `iwctl station <dev> get-networks` row: optional ">" (currently
# connected marker), SSID (may contain spaces), then one of iwd's fixed
# security labels, then whatever signal-strength glyphs follow (varies by
# iwd version - captured raw rather than assumed to be a specific charset).
_IWCTL_NETWORK_RE = re.compile(
    r"^\s*>?\s*(?P<ssid>.+?)\s+(?P<security>open|psk|8021x|wep)\b(?P<signal>.*)$",
    re.IGNORECASE,
)


def _iwctl_device() -> str | None:
    result = subprocess.run(["iwctl", "device", "list"], capture_output=True, text=True)
    if result.returncode != 0:
        return None
    for line in result.stdout.splitlines():
        stripped = line.strip()
        if not stripped or set(stripped) <= {"-"} or stripped.startswith(("Devices", "Name")):
            continue
        name = stripped.split()[0]
        if re.match(r"^[a-zA-Z0-9_.]+$", name):
            return name
    return None


def _scan_wifi_nmcli() -> list[dict]:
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


def _scan_wifi_iwctl() -> list[dict]:
    device = _iwctl_device()
    if not device:
        return []

    subprocess.run(["iwctl", "station", device, "scan"], capture_output=True, text=True)
    result = subprocess.run(
        ["iwctl", "station", device, "get-networks"], capture_output=True, text=True,
    )
    if result.returncode != 0:
        return []

    networks = []
    seen = set()
    for line in result.stdout.splitlines():
        match = _IWCTL_NETWORK_RE.match(line)
        if not match:
            continue
        ssid = match.group("ssid").strip()
        if not ssid or ssid in seen:
            continue
        seen.add(ssid)
        networks.append({
            "ssid": ssid,
            "signal": match.group("signal").strip(),
            "security": match.group("security").lower(),
        })
    return networks


def scan_wifi() -> list[dict]:
    # No check=True/run() in either backend - no WiFi adapter present is an
    # expected outcome (same reasoning as sysinfo.check_network()), not a
    # failure worth raising InstallError over.
    if shutil.which("iwctl"):
        return _scan_wifi_iwctl()
    if shutil.which("nmcli"):
        return _scan_wifi_nmcli()
    return []


def connect_wifi(ssid: str, password: str | None) -> None:
    if shutil.which("iwctl"):
        device = _iwctl_device()
        if not device:
            raise InstallError("wifi-connect", ["iwctl"], "no WiFi device found")
        cmd = ["iwctl"]
        if password:
            cmd += ["--passphrase", password]
        cmd += ["station", device, "connect", ssid]
        run("wifi-connect", cmd)
        return

    cmd = ["nmcli", "device", "wifi", "connect", ssid]
    if password:
        cmd += ["password", password]
    run("wifi-connect", cmd)


def copy_live_connections(mnt: str) -> None:
    if LIVE_NM_CONNECTIONS_DIR.is_dir():
        target = Path(mnt) / "etc/NetworkManager/system-connections"
        target.mkdir(parents=True, exist_ok=True)
        for conn in LIVE_NM_CONNECTIONS_DIR.glob("*.nmconnection"):
            shutil.copy2(conn, target / conn.name)

    if LIVE_IWD_CONFIG_DIR.is_dir():
        target = Path(mnt) / "var/lib/iwd"
        target.mkdir(parents=True, exist_ok=True)
        for conn in LIVE_IWD_CONFIG_DIR.glob("*.psk"):
            shutil.copy2(conn, target / conn.name)
