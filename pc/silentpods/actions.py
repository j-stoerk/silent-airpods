"""Things a phrase can do besides typing. Use an action as the phrase's whole output, for example
    Spiele Lieblingssongs auf Spotify => {spotify:liked}"""

from __future__ import annotations

import os
import subprocess
import threading
from pathlib import Path
from typing import Callable

SPOTIFY_ERRORS = {
    2: "Spotify did not open. Is the desktop app installed?",
    3: "Spotify opened, but its Liked Songs play button was not found.",
}


def play_liked_songs() -> str | None:
    """Starts Liked Songs in the Spotify desktop app. Returns an error message, or None if it worked."""
    powershell = Path(os.environ.get("SystemRoot", r"C:\Windows")) / "System32/WindowsPowerShell/v1.0/powershell.exe"
    script = Path(__file__).with_name("spotify_liked.ps1")
    try:
        code = subprocess.run(
            [str(powershell), "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(script)],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=70,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        ).returncode
    except (OSError, subprocess.TimeoutExpired) as e:
        return f"Could not start Spotify ({e})."
    return None if code == 0 else SPOTIFY_ERRORS.get(code, f"Could not start Spotify (code {code}).")


ACTIONS: dict[str, Callable[[], "str | None"]] = {"{spotify:liked}": play_liked_songs}


def is_action(output: str) -> bool:
    return output.strip().lower() in ACTIONS


def run(output: str, on_error: Callable[[str], None]) -> None:
    """Runs the action in the background so recognition never waits for it."""
    action = ACTIONS[output.strip().lower()]

    def work() -> None:
        error = action()
        if error:
            on_error(error)

    threading.Thread(target=work, name="action", daemon=True).start()
