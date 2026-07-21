from dataclasses import dataclass, field

@dataclass
class InstallState:
    disk: str = ""
    boot_part: str = ""
    root_part: str = ""
    swap_part: str = ""
    home_part: str = ""
    rootpass: str = ""
    userpass: str = ""
    gpu_pkgs: list[str] = field(default_factory=list)
    de_pkgs: list[str] = field(default_factory=list)
    extra_pkgs: list[str] = field(default_factory=list)
    kernel_params: list[str] = field(default_factory=list)
    kernel_modules: list[str] = field(default_factory=list)
    fs_key: str = "ext4"
    manual_partition: bool = False
    hostname: str="cgos"
    username: str="cgos"
    tz: str="UTC"
    locale: str="en_US.UTF-8"
    keymap: str="us"
    de_key: str= "minimal"
    uefi: bool = False
    use_swap: bool = False
    use_home: bool = False
    use_bluetooth: bool = False
    swap_gib: int = 0
    home_gib: int = 0
    bootloader: str= "systemd-boot"
    mnt: str="/mnt"
