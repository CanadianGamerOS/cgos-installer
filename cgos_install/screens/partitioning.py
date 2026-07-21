# Runs during Install, not from the main menu. Auto: sizes already chosen
# at config time, just executes. Manual: cfdisk via App.suspend(), then
# per-role partition assignment (ask "which partition is X?" per role,
# not bash's partition-count-based branching).

from textual.app import ComposeResult
from textual.screen import ModalScreen
from textual.widgets import Footer, Label

from cgos_install.state import InstallState
from cgos_install.sysops import disk, filesystem
from cgos_install.sysops.exec import InstallError
from cgos_install.widgets.dialogs import ErrorModal
from cgos_install.widgets.menu import OptionMenuScreen

# (prompt, state attr, skippable)
ROLES = [
    ("boot", "boot_part", False),
    ("root", "root_part", False),
    ("swap (or skip)", "swap_part", True),
    ("home (or skip)", "home_part", True),
]


class PartitioningScreen(ModalScreen[bool]):
    """Resolves True/False for whether partitioning succeeded, so
    install_progress.py knows whether to continue to pacstrap."""

    def __init__(self, state: InstallState) -> None:
        super().__init__()
        self.state = state

    def compose(self) -> ComposeResult:
        yield Label("Partitioning...")
        yield Footer()

    async def on_mount(self) -> None:
        self.run_worker(self._run())

    async def _run(self) -> None:
        try:
            if self.state.manual_partition:
                await self._run_manual()
            else:
                self._run_auto()
            self._format_and_mount()
        except InstallError as exc:
            await self.app.push_screen_wait(ErrorModal(str(exc)))
            self.dismiss(False)
            return
        self.dismiss(True)

    def _run_auto(self) -> None:
        disk.auto_partition(self.state)

    async def _run_manual(self) -> None:
        with self.app.suspend():
            disk.run_cfdisk(self.state.disk)
        await self._assign_roles()

    async def _assign_roles(self) -> None:
        partitions = disk.list_partitions(self.state.disk)
        base_options = [(p["name"], p["name"], p.get("fstype", "")) for p in partitions]

        for role, attr, skippable in ROLES:
            options = [*base_options, ("Skip", None, "")] if skippable else base_options
            choice = await self.app.push_screen_wait(
                OptionMenuScreen(f"Which partition is {role}?", options)
            )
            if choice is not None:
                setattr(self.state, attr, choice)

    def _format_and_mount(self) -> None:
        if self.state.uefi:
            filesystem.format_partition("vfat", self.state.boot_part)
        # BIOS bios_grub partition is left raw - grub-install writes to it
        # directly, it never gets a filesystem.

        filesystem.format_partition(self.state.fs_key, self.state.root_part)

        if self.state.use_swap and self.state.swap_part:
            filesystem.mkswap(self.state.swap_part)

        if self.state.use_home and self.state.home_part:
            filesystem.format_partition(self.state.fs_key, self.state.home_part)

        filesystem.mount_partitions(self.state)
