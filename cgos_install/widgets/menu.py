# OptionMenuScreen - generic single-select list. Reused for disk/filesystem/
# DE/GPU/bootloader/keymap/timezone-region/timezone-city/partition-role pickers.

from typing import Any

from textual.app import ComposeResult
from textual.binding import Binding
from textual.screen import ModalScreen
from textual.widgets import Footer, Label, ListItem, ListView, Static


class OptionMenuScreen(ModalScreen[Any]):
    """Push with `await self.push_screen_wait(OptionMenuScreen(prompt, options))`.
    `options` is a list of (label, value, description) triples; resolves to the
    chosen value, or None if cancelled - every call site already checks for
    that (it's how the "Skip" entries in partitioning.py's role picker work)."""

    BINDINGS = [Binding("escape", "cancel", "Cancel")]

    def __init__(self, prompt: str, options: list[tuple[str, Any, str]]) -> None:
        super().__init__()
        self.prompt = prompt
        self.options = options

    def compose(self) -> ComposeResult:
        yield Label(self.prompt)
        yield ListView(*(ListItem(Label(label)) for label, _, _ in self.options))
        yield Static("", id="hint")
        yield Footer()

    def on_list_view_highlighted(self, event: ListView.Highlighted) -> None:
        if event.item is not None:
            self.query_one("#hint", Static).update(self.options[event.list_view.index][2])

    def on_list_view_selected(self, event: ListView.Selected) -> None:
        self.dismiss(self.options[event.list_view.index][1])

    def action_cancel(self) -> None:
        self.dismiss(None)
