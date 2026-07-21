# pacstrap call.

from cgos_install.sysops.exec import run


def pacstrap(mnt: str, packages: list[str]) -> None:
    """Runs pacstrap. Caller assembles `packages` from packages.py's
    BASE/NETWORK/TOOLS plus state.de_pkgs/gpu_pkgs/extra_pkgs plus
    FS[state.fs_key]/BOOTLOADER[state.bootloader]'s package lists - this
    function just runs the command, it doesn't decide what goes in it."""
    run("pacstrap", ["pacstrap", mnt, *packages])
