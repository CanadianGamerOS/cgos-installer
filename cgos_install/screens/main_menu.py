# Top-level menu screen - lists configurable steps (disk, system info, users,
# DE, bluetooth, wifi, packages), loops until "Install" is chosen. Nothing
# destructive runs before that.

from textual.app import ComposeResult
from textual.screen import Screen
from textual.widgets import Footer, Header, Label, ListItem, ListView

from cgos_install.packages import BOOTLOADER, DESKTOPS, FS, GPU
from cgos_install.screens.install_progress import InstallProgressScreen
from cgos_install.screens.network_config import NetworkConfigScreen
from cgos_install.screens.partitioning import PartitioningScreen
from cgos_install.state import InstallState
from cgos_install.sysinfo import is_uefi, list_disks, timezones_by_region
from cgos_install.widgets.dialogs import ConfirmModal, ErrorModal, InfoModal, PasswordReviewScreen, TextEntryScreen
from cgos_install.widgets.menu import OptionMenuScreen

STEPS = [
    ("disk", "Disk partitioning"),
    ("sysinfo", "System info (hostname, timezone, locale, keymap)"),
    ("users", "Users (root + primary user)"),
    ("de", "Desktop environment / GPU driver / display manager"),
    ("bluetooth", "Bluetooth"),
    ("wifi", "WiFi"),
    ("packages", "Additional packages"),
    ("install", "Install"),
]


class MainMenuScreen(Screen):
    def __init__(self, state: InstallState) -> None:
        super().__init__()
        self.state = state

    def compose(self) -> ComposeResult:
        yield Header()
        yield ListView(*(ListItem(Label(label), id=key) for key, label in STEPS))
        yield Footer()

    def on_mount(self) -> None:
        self.state.uefi = is_uefi()

    def on_list_view_selected(self, event: ListView.Selected) -> None:
        handler = getattr(self, f"_handle_{event.item.id}", None)
        if handler is not None:
            # push_screen_wait requires a worker context, so this can't just
            # be `await`ed directly from a plain async event handler.
            self.run_worker(handler(), exclusive=True)

    async def _handle_disk(self) -> None:
        disks = list_disks()
        if not disks:
            await self.app.push_screen_wait(ErrorModal("No disks found."))
            return

        disk = await self.app.push_screen_wait(
            OptionMenuScreen(
                "Choose the target disk",
                [
                    (f"{d['name']} ({d['size'] // (1024 ** 3)} GiB)", d["name"], d["model"])
                    for d in disks
                ],
            )
        )
        if disk is None:
            return
        self.state.disk = disk

        fs_key = await self.app.push_screen_wait(
            OptionMenuScreen(
                "Choose a filesystem",
                [(key, key, ", ".join(cfg["packages"])) for key, cfg in FS.items()],
            )
        )
        if fs_key is not None:
            self.state.fs_key = fs_key

        bootloader = await self.app.push_screen_wait(
            OptionMenuScreen(
                "Choose a bootloader",
                [(key, key, ", ".join(cfg["packages"])) for key, cfg in BOOTLOADER.items()],
            )
        )
        if bootloader is not None:
            self.state.bootloader = bootloader

        partition_mode = await self.app.push_screen_wait(
            OptionMenuScreen(
                "Partitioning mode",
                [
                    ("Use a best-effort default partition layout", False,
                     "Auto-partitions the whole disk with the sizes/toggles chosen above"),
                    ("Manual Partitioning", True,
                     "Launches cfdisk, then asks which partition is which"),
                ],
            )
        )
        if partition_mode is not None:
            self.state.manual_partition = partition_mode

    async def _handle_sysinfo(self) -> None:
        hostname = await self.app.push_screen_wait(TextEntryScreen("Hostname"))
        if hostname:
            self.state.hostname = hostname

        regions = timezones_by_region()
        region = await self.app.push_screen_wait(
            OptionMenuScreen(
                "Timezone region",
                [(r, r, f"{len(zones)} zones") for r, zones in sorted(regions.items())],
            )
        )
        if region is not None:
            city = await self.app.push_screen_wait(
                OptionMenuScreen(
                    f"Timezone in {region}",
                    [(z, z, "") for z in regions[region]],
                )
            )
            if city is not None:
                self.state.tz = city

        locale = await self.app.push_screen_wait(TextEntryScreen("Locale (e.g. en_US.UTF-8)"))
        if locale:
            self.state.locale = locale

        keymap = await self.app.push_screen_wait(TextEntryScreen("Keymap (e.g. us)"))
        if keymap:
            self.state.keymap = keymap

    async def _handle_users(self) -> None:
        username = await self.app.push_screen_wait(TextEntryScreen("Username"))
        if username:
            self.state.username = username

        rootpass = await self.app.push_screen_wait(PasswordReviewScreen("Root password"))
        if rootpass is not None:
            self.state.rootpass = rootpass

        userpass = await self.app.push_screen_wait(
            PasswordReviewScreen(f"Password for {self.state.username}")
        )
        if userpass is not None:
            self.state.userpass = userpass

    async def _handle_de(self) -> None:
        de_key = await self.app.push_screen_wait(
            OptionMenuScreen(
                "Desktop environment",
                [(d.label, d.key, ", ".join(d.packages) or "No packages") for d in DESKTOPS.values()],
            )
        )
        if de_key is not None:
            self.state.de_key = de_key
            self.state.de_pkgs = DESKTOPS[de_key].packages

        gpu_key = await self.app.push_screen_wait(
            OptionMenuScreen(
                "GPU driver",
                [(g.key, g.key, ", ".join(g.packages)) for g in GPU.values()],
            )
        )
        if gpu_key is not None:
            self.state.gpu_pkgs = GPU[gpu_key].packages
            self.state.kernel_params = GPU[gpu_key].kernel_params
            self.state.kernel_modules = GPU[gpu_key].modules

    async def _handle_bluetooth(self) -> None:
        enable = await self.app.push_screen_wait(ConfirmModal("Enable Bluetooth support?"))
        self.state.use_bluetooth = enable

    async def _handle_wifi(self) -> None:
        await self.app.push_screen_wait(NetworkConfigScreen(self.state))

    async def _handle_packages(self) -> None:
        extra = await self.app.push_screen_wait(
            TextEntryScreen("Extra packages (comma-separated, optional)")
        )
        if extra:
            self.state.extra_pkgs = [p.strip() for p in extra.split(",") if p.strip()]

    async def _handle_install(self) -> None:
        if not self.state.disk:
            await self.app.push_screen_wait(ErrorModal("Choose a disk first (Disk partitioning step)."))
            return

        confirmed = await self.app.push_screen_wait(
            ConfirmModal(f"This will ERASE ALL DATA on {self.state.disk}. Continue?")
        )
        if not confirmed:
            return

        partitioned = await self.app.push_screen_wait(PartitioningScreen(self.state))
        if not partitioned:
            return

        installed = await self.app.push_screen_wait(InstallProgressScreen(self.state))
        if installed:
            await self.app.push_screen_wait(InfoModal("Install complete."))
