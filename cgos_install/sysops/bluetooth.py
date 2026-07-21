# Enables the bluetooth service on the not-yet-booted install. Pairing needs
# a running system, so it's out of scope here regardless of what the old
# header comment suggested.

from cgos_install.sysops.chroot import run_in_chroot


def enable_bluetooth(mnt: str) -> None:
    run_in_chroot(mnt, ["systemctl", "enable", "bluetooth"])
