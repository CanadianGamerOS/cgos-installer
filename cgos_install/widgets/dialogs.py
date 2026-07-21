# ConfirmModal / ErrorModal / InfoModal, TextEntryScreen, and the
# password entry + review flow.

from textual.app import ComposeResult
from textual.containers import Vertical
from textual.screen import ModalScreen
from textual.widgets import Button, Input, Label


class ConfirmModal(ModalScreen[bool]):
    """Push with `await self.push_screen_wait(ConfirmModal(message))`. Resolves True/False."""

    def __init__(self, message: str) -> None:
        super().__init__()
        self.message = message

    def compose(self) -> ComposeResult:
        yield Vertical(
            Label(self.message),
            Button("Yes", id="yes", variant="success"),
            Button("No", id="no", variant="error"),
        )

    def on_button_pressed(self, event: Button.Pressed) -> None:
        # TODO: self.dismiss(event.button.id == "yes")
        self.dismiss(event.button.id =="yes")


class ErrorModal(ModalScreen[None]):
    """Push with `await self.push_screen_wait(ErrorModal(message))`. Single OK button."""

    def __init__(self, message: str) -> None:
        super().__init__()
        self.message = message

    def compose(self) -> ComposeResult:
        yield Vertical(
            Label(self.message, classes="error"),
            Button("OK", id="ok"),
        )

    def on_button_pressed(self, event: Button.Pressed) -> None:
        # TODO: self.dismiss(None)
        self.dismiss(None)


class InfoModal(ModalScreen[None]):
    """Push with `await self.push_screen_wait(InfoModal(message))`. Single OK button."""

    def __init__(self, message: str) -> None:
        super().__init__()
        self.message = message

    def compose(self) -> ComposeResult:
        yield Vertical(
            Label(self.message),
            Button("OK", id="ok"),
        )

    def on_button_pressed(self, event: Button.Pressed) -> None:
        # TODO: self.dismiss(None)
        self.dismiss(None)


class TextEntryScreen(ModalScreen[str]):
    """Push with `await self.push_screen_wait(TextEntryScreen(prompt))`. Resolves entered text."""

    def __init__(self, prompt: str) -> None:
        super().__init__()
        self.prompt = prompt

    def compose(self) -> ComposeResult:
        yield Vertical(
            Label(self.prompt),
            Input(id="entry"),
            Button("OK", id="ok"),
        )

    def on_button_pressed(self, event: Button.Pressed) -> None:
        # TODO: self.dismiss(self.query_one("#entry", Input).value)
        self.dismiss(self.query_one("#entry",Input).value)


class PasswordReviewScreen(ModalScreen[str | None]):
    """Two masked entries; resolves the password if they match, else None.
    (Replaces the old bash script's separate double-entry-then-review steps
    with one screen.)"""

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

    def on_button_pressed(self, event: Button.Pressed) -> None:
        # TODO: compare #pw1/#pw2 values; self.dismiss(pw) if they match,
        # otherwise set #mismatch_warning text and don't dismiss.
        if event.button.id != "ok":
            return
        pw1 = self.query_one("#pw1",Input).value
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

