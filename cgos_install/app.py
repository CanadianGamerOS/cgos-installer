from textual.app import App

from cgos_install.screens.main_menu import MainMenuScreen
from cgos_install.state import InstallState


class CGOS_InstallerApp(App):
    def on_mount(self) -> None:
        self.push_screen(MainMenuScreen(InstallState()))


def run() -> None:
    CGOS_InstallerApp().run()
