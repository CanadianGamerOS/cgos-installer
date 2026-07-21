# ProgressScreen - runs the actual destructive steps (partition, format,
# pacstrap, chroot config) as a background thread, updates a progress bar/log.

from textual import work
from textual.app import ComposeResult
from textual.screen import ModalScreen
from textual.widgets import Footer, Header, Label, ProgressBar, RichLog

from cgos_install.packages import DESKTOPS, FS, assemble_packages
from cgos_install.state import InstallState
from cgos_install.sysops import bluetooth, chroot, pacstrap
from cgos_install.sysops.exec import InstallError


class InstallProgressScreen(ModalScreen[bool]):
    """Runs after PartitioningScreen has already formatted+mounted
    everything - this screen only covers pacstrap onward."""

    def __init__(self, state: InstallState) -> None:
        super().__init__()
        self.state = state
        self._steps = self._build_steps()

    def _build_steps(self) -> list[tuple[str, object]]:
        steps = [
            ("Installing packages", self._step_pacstrap),
            ("Configuring initramfs", self._step_mkinitcpio),
            ("Setting hostname", lambda: chroot.set_hostname(self.state.mnt, self.state.hostname)),
            ("Setting locale", lambda: chroot.set_locale(self.state.mnt, self.state.locale)),
            ("Setting keymap", lambda: chroot.set_keymap(self.state.mnt, self.state.keymap)),
            ("Creating users", self._step_users),
            ("Installing bootloader", lambda: chroot.install_bootloader(self.state.mnt, self.state)),
            ("Enabling services", self._step_services),
        ]
        if self.state.use_bluetooth:
            steps.append(("Enabling bluetooth", lambda: bluetooth.enable_bluetooth(self.state.mnt)))
        return steps

    def compose(self) -> ComposeResult:
        yield Header()
        yield Label("Starting install...", id="status")
        yield ProgressBar(total=len(self._steps), id="progress")
        yield RichLog(id="log")
        yield Footer()

    def on_mount(self) -> None:
        self._install()

    @work(thread=True, exclusive=True)
    def _install(self) -> None:
        for label, action in self._steps:
            self.app.call_from_thread(self._report, label)
            try:
                action()
            except InstallError as exc:
                self.app.call_from_thread(self._fail, str(exc))
                return
            self.app.call_from_thread(self._advance)

        self.app.call_from_thread(self.dismiss, True)

    def _step_pacstrap(self) -> None:
        pacstrap.pacstrap(self.state.mnt, assemble_packages(self.state))

    def _step_mkinitcpio(self) -> None:
        hooks = FS[self.state.fs_key].get("hooks", [])
        chroot.configure_mkinitcpio(self.state.mnt, self.state.kernel_modules, hooks)

    def _step_users(self) -> None:
        chroot.set_passwords(self.state.mnt, self.state.username, self.state.rootpass, self.state.userpass)

    def _step_services(self) -> None:
        desktop = DESKTOPS.get(self.state.de_key, DESKTOPS["minimal"])
        chroot.enable_services(self.state.mnt, ["NetworkManager", *desktop.services])

    def _report(self, label: str) -> None:
        self.query_one("#status", Label).update(label)
        self.query_one("#log", RichLog).write(label)

    def _advance(self) -> None:
        self.query_one("#progress", ProgressBar).advance(1)

    def _fail(self, message: str) -> None:
        self.query_one("#log", RichLog).write(f"FAILED: {message}")
        self.dismiss(False)
