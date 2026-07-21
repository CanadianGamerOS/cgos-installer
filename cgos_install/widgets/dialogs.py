# ConfirmModal / ErrorModal / InfoModal, TextEntryScreen, and the
# password entry + review flow.

from textual.app import ComposeResult
from textual.binding import Binding
from textual.containers import Vertical
from textual.screen import ModalScreen
from textual.widgets import Button, Footer, Input, Label


class ConfirmModal(ModalScreen[bool]):
    """Push with `await self.push_screen_wait(ConfirmModal(message))`. Resolves True/False."""

    BINDINGS = [Binding("escape", "cancel", "Cancel")]

    def __init__(self, message: str) -> None:
        super().__init__()
        self.message = message

    def compose(self) -> ComposeResult:
        yield Vertical(
            Label(self.message),
            Button("Yes", id="yes"),
            Button("No", id="no"),
        )
        yield Footer()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        self.dismiss(event.button.id == "yes")

    def action_cancel(self) -> None:
        self.dismiss(False)


class ErrorModal(ModalScreen[None]):
    """Push with `await self.push_screen_wait(ErrorModal(message))`. Single OK button."""

    BINDINGS = [Binding("escape", "cancel", "Cancel")]

    def __init__(self, message: str) -> None:
        super().__init__()
        self.message = message

    def compose(self) -> ComposeResult:
        yield Vertical(
            Label(self.message, classes="error"),
            Button("OK", id="ok"),
        )
        yield Footer()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        self.dismiss(None)

    def action_cancel(self) -> None:
        self.dismiss(None)


class InfoModal(ModalScreen[None]):
    """Push with `await self.push_screen_wait(InfoModal(message))`. Single OK button."""

    BINDINGS = [Binding("escape", "cancel", "Cancel")]

    def __init__(self, message: str) -> None:
        super().__init__()
        self.message = message

    def compose(self) -> ComposeResult:
        yield Vertical(
            Label(self.message),
            Button("OK", id="ok"),
        )
        yield Footer()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        self.dismiss(None)

    def action_cancel(self) -> None:
        self.dismiss(None)


class TextEntryScreen(ModalScreen[str]):
    """Push with `await self.push_screen_wait(TextEntryScreen(prompt))`. Resolves
    entered text, or "" if cancelled - existing call sites already treat an
    empty/falsy result as "leave the field unchanged"."""

    BINDINGS = [Binding("escape", "cancel", "Cancel")]

    def __init__(self, prompt: str) -> None:
        super().__init__()
        self.prompt = prompt

    def compose(self) -> ComposeResult:
        yield Vertical(
            Label(self.prompt),
            Input(id="entry"),
            Button("OK", id="ok"),
        )
        yield Footer()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        self.dismiss(self.query_one("#entry", Input).value)

    def on_input_submitted(self, event: Input.Submitted) -> None:
        self.dismiss(event.value)

    def action_cancel(self) -> None:
        self.dismiss("")


class PasswordReviewScreen(ModalScreen[str | None]):
    """Two masked entries; resolves the password if they match, else None.
    (Replaces the old bash script's separate double-entry-then-review steps
    with one screen.)"""

    BINDINGS = [Binding("escape", "cancel", "Cancel")]

    def __init__(self, prompt: str) -> None:
        super().__init__()
        self.prompt = prompt

    def compose(self) -> ComposeResult:
        yield Vertical(
            Label(self.prompt),
            Input(password=True, id="pw1", placeholder="Password"),
            Input(password=True, id="pw2", placeholder="Confirm password"),
            Label("", id="mismatch_warning"),
            Button("OK", id="ok"),
        )
        yield Footer()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "ok":
            self._submit()

    def on_input_submitted(self, event: Input.Submitted) -> None:
        self._submit()

    def _submit(self) -> None:
        pw1 = self.query_one("#pw1", Input).value
        pw2 = self.query_one("#pw2", Input).value

        warning = self.query_one("#mismatch_warning", Label)

        if not pw1 or not pw2:
            warning.update("Please enter both passwords")
            return
        if pw1 != pw2:
            warning.update("Passwords doesn't match")
            return

        warning.update("")
        self.dismiss(pw1)

    def action_cancel(self) -> None:
        self.dismiss(None)
