# arch-chroot phases. Remember: arch-chroot mounts a fresh tmpfs over
# <mnt>/tmp, so nothing staged there survives - use <mnt>/root/ instead.

import os

from cgos_install.sysops.exec import run


def run_in_chroot(mnt: str, cmd: list[str]) -> None:
    run("chroot", ["arch-chroot", mnt, *cmd])


def enable_services(mnt: str, services: list[str]) -> None:
    for service in services:
        run_in_chroot(mnt, ["systemctl", "enable", service])


def set_hostname(mnt: str, hostname: str) -> None:
    with open(f"{mnt}/etc/hostname", "w") as f:
        f.write(hostname + "\n")


def set_locale(mnt: str, locale: str) -> None:
    locale_gen = f"{mnt}/etc/locale.gen"
    with open(locale_gen) as f:
        lines = f.readlines()
    with open(locale_gen, "w") as f:
        for line in lines:
            uncommented = line.lstrip("#").lstrip()
            if uncommented.startswith(locale + " "):
                f.write(uncommented)
            else:
                f.write(line)

    with open(f"{mnt}/etc/locale.conf", "w") as f:
        f.write(f"LANG={locale}\n")

    run_in_chroot(mnt, ["locale-gen"])


def set_keymap(mnt: str, keymap: str) -> None:
    with open(f"{mnt}/etc/vconsole.conf", "w") as f:
        f.write(f"KEYMAP={keymap}\n")


def set_passwords(mnt: str, username: str, rootpass: str, userpass: str) -> None:
    run_in_chroot(mnt, ["useradd", "-m", "-G", "wheel", username])

    # chpasswd reads "user:pass" from stdin - never staged to a file, since
    # arch-chroot mounts a fresh tmpfs over <mnt>/tmp before this runs.
    run("root-password", ["arch-chroot", mnt, "chpasswd"], input=f"root:{rootpass}\n")
    run("user-password", ["arch-chroot", mnt, "chpasswd"], input=f"{username}:{userpass}\n")

    sudoers_path = f"{mnt}/etc/sudoers.d/wheel"
    with open(sudoers_path, "w") as f:
        f.write("%wheel ALL=(ALL:ALL) ALL\n")
    os.chmod(sudoers_path, 0o440)


def configure_mkinitcpio(mnt: str, modules: list[str], hooks: list[str]) -> None:
    """Merges GPU-driver modules (e.g. nvidia's early-KMS set) and
    filesystem-specific hooks (e.g. btrfs) into mkinitcpio.conf and
    regenerates the initramfs. pacman's post-install hook already
    generated a default initramfs when the linux package went in, but
    that happened before this config edit, so it won't have these baked
    in without an explicit re-run."""
    if not modules and not hooks:
        return

    path = f"{mnt}/etc/mkinitcpio.conf"
    with open(path) as f:
        lines = f.readlines()

    to_merge = {"MODULES=": modules, "HOOKS=": hooks}
    with open(path, "w") as f:
        for line in lines:
            for prefix, extra in to_merge.items():
                if extra and line.startswith(prefix):
                    existing = line.split("=", 1)[1].strip().strip("()").split()
                    merged = existing + [item for item in extra if item not in existing]
                    line = f"{prefix}({' '.join(merged)})\n"
                    break
            f.write(line)

    run_in_chroot(mnt, ["mkinitcpio", "-P"])


def _root_uuid(root_part: str) -> str:
    return run("blkid", ["blkid", "-s", "UUID", "-o", "value", root_part]).stdout.strip()


def _write_systemd_boot_entry(mnt: str, state) -> None:
    # boot_part is mounted at <mnt>/boot and *is* the ESP (see
    # sysops/disk.py's auto_partition / filesystem.mount_partitions) - not
    # the /boot + /efi split some distros use, so bootctl's "install to
    # /boot" default already lines up with this layout.
    options = f"root=UUID={_root_uuid(state.root_part)} rw"
    if state.kernel_params:
        options += " " + " ".join(state.kernel_params)

    entries_dir = f"{mnt}/boot/loader/entries"
    os.makedirs(entries_dir, exist_ok=True)
    with open(f"{entries_dir}/cgos.conf", "w") as f:
        f.write(
            "title   CGOS\n"
            "linux   /vmlinuz-linux\n"
            "initrd  /initramfs-linux.img\n"
            f"options {options}\n"
        )

    with open(f"{mnt}/boot/loader/loader.conf", "w") as f:
        f.write("default cgos\ntimeout 3\nconsole-mode max\n")


def install_bootloader(mnt: str, state) -> None:
    if state.bootloader == "systemd-boot":
        run_in_chroot(mnt, ["bootctl", "install"])
        _write_systemd_boot_entry(mnt, state)
    elif state.bootloader == "grub":
        cmd = ["grub-install", "--target", "x86_64-efi" if state.uefi else "i386-pc"]
        if state.uefi:
            cmd += ["--efi-directory", "/boot", "--bootloader-id", "CGOS"]
        else:
            cmd += [state.disk]
        run_in_chroot(mnt, cmd)
        run_in_chroot(mnt, ["grub-mkconfig", "-o", "/boot/grub/grub.cfg"])
