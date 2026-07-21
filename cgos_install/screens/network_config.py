# Copy live-ISO connections / WiFi scan+connect (nmcli) / skip.

from textual.app import ComposeResult
from textual.containers import Center, Vertical
from textual.screen import ModalScreen
from textual.widgets import Footer, Label

from cgos_install.state import InstallState
from cgos_install.sysops import network
from cgos_install.sysops.exec import InstallError
from cgos_install.widgets.dialogs import ErrorModal, InfoModal, TextEntryScreen
from cgos_install.widgets.menu import OptionMenuScreen


class NetworkConfigScreen(ModalScreen[bool]):
    """Copy live-ISO NetworkManager connections to the target install, or
    scan+connect to WiFi live. Always resolves True (including on skip) -
    this never blocks the rest of the wizard."""

    def __init__(self, state: InstallState) -> None:
        super().__init__()
        self.state = state

    def compose(self) -> ComposeResult:
        yield Center(Vertical(Label("Network setup...")))
        yield Footer()

    def on_mount(self) -> None:
        self.run_worker(self._run())

    async def _run(self) -> None:
        choice = await self.app.push_screen_wait(
            OptionMenuScreen(
                "Network setup",
                [
                    ("Copy live-ISO connections", "copy",
                     "Reuses WiFi credentials already set up on this live USB"),
                    ("Scan for WiFi", "wifi", "Connect to a network now (iwctl/nmcli)"),
                    ("Skip", "skip", ""),
                ],
            )
        )

        if choice == "copy":
            network.copy_live_connections(self.state.mnt)
        elif choice == "wifi":
            await self._connect_wifi()

        self.dismiss(True)

    async def _connect_wifi(self) -> None:
        networks = network.scan_wifi()
        if not networks:
            await self.app.push_screen_wait(InfoModal("No WiFi networks found."))
            return

        chosen = await self.app.push_screen_wait(
            OptionMenuScreen(
                "Choose a network",
                [(n["ssid"], n, f"{n['security']} {n['signal']}".strip()) for n in networks],
            )
        )
        if chosen is None:
            return

        # nmcli marks open networks with "--", iwctl with "open" - "" covers
        # either backend returning nothing at all.
        password = None
        if chosen["security"].strip().lower() not in ("", "--", "open"):
            password = await self.app.push_screen_wait(
                TextEntryScreen(f"Password for {chosen['ssid']}")
            )

        try:
            network.connect_wifi(chosen["ssid"], password)
        except InstallError as exc:
            await self.app.push_screen_wait(ErrorModal(str(exc)))
