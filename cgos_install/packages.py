# DE/GPU/bootloader/filesystem package tables. Static curated lists (no
# interactive cgos/extra/core repo browser) - decided.

from dataclasses import dataclass, field

BASE = ["base", "base-devel", "linux", "linux-firmware", "linux-headers", "systemd", "cgos-defaults", "fastfetch-cgos"]

NETWORK = ["networkmanager", "iwd", "wireless_regdb", "openssh"]

TOOLS = ["vim", "nano", "git", "sudo", "man-db", "man-pages", "wget", "curl"]

@dataclass(frozen=True)
class Desktop:
    key: str
    label: str
    packages: list[str]
    services: list[str] = field(default_factory=list)
    session: str | None = None

DESKTOPS = {
       "minimal": Desktop("minimal","Minimal (TTY only)",[]),
       "plasma": Desktop( "plasma", "KDE Plasma", ["plasma-meta", "konsole", "polkit-kde-agent", "kitty", "dolphin", "sddm", "xorg-xwayland"], services=["sddm"],session="plasma"),
       "hyprland": Desktop( "hyprland", "Hyprland",
                           ["hyprland", "waybar", "kitty", "wofi", "xdg-desktop-portal-hyprland", "polkit-kde-agent", "qt5-wayland", "qt6-wayland", "sddm"],
                           services=["sddm"], 
                           session="hyprland",),
}


@dataclass(frozen=True)
class GpuDriver:
    key: str
    packages: list[str]
    modules: list[str] = field(default_factory=list)      # for mkinitcpio MODULES=
    kernel_params: list[str] = field(default_factory=list)

GPU = {
    "nvidia": GpuDriver(
        "nvidia",
        ["nvidia-dkms", "nvidia-utils", "lib32-nvidia-utils", "nvidia-settings"],
        modules=["nvidia", "nvidia_modeset", "nvidia_uvm", "nvidia_drm"],
        kernel_params=["nvidia_drm.modeset=1"],
    ),
    "amd": GpuDriver("amd", ["mesa", "lib32-mesa", "vulkan-radeon",
                             "lib32-vulkan-radeon", "libva-mesa-driver"],
                     modules=["amdgpu"]),
    "intel": GpuDriver("intel", ["mesa", "lib32-mesa", "vulkan-intel",
                                 "lib32-vulkan-intel", "intel-media-driver"],
                       modules=["i915"]),
    "vm": GpuDriver("vm", ["mesa", "xf86-video-vmware", "qemu-guest-agent"]),
}


FS = {
    "ext4":  {"packages": ["e2fsprogs"]},
    "btrfs": {"packages": ["btrfs-progs"], "hooks": ["btrfs"]},
    "xfs":   {"packages": ["xfsprogs"]},
}

BOOTLOADER = {
    "systemd-boot": {"packages": ["efibootmgr"]},
    "grub": {"packages": ["grub", "efibootmgr", "os-prober"]},
}


def assemble_packages(state) -> list[str]:
    """Full pacstrap package list for the given InstallState. de_pkgs/
    gpu_pkgs are already resolved onto state by main_menu's DE/GPU pickers -
    this just adds the fs/bootloader packages those pickers don't cover."""
    pkgs = [*BASE, *NETWORK, *TOOLS, *state.de_pkgs, *state.gpu_pkgs, *state.extra_pkgs]
    pkgs += FS[state.fs_key]["packages"]
    pkgs += BOOTLOADER[state.bootloader]["packages"]
    return sorted(set(pkgs))








