# run() wraps subprocess.run, raises InstallError(label, cmd, stderr) on failure.

import subprocess


class InstallError(Exception):
    def __init__(self, label: str, cmd: list[str], stderr: str) -> None:
        super().__init__(f"{label}: {' '.join(cmd)}\n{stderr}")
        self.label = label
        self.cmd = cmd
        self.stderr = stderr


def run(label: str, cmd: list[str], **kwargs) -> subprocess.CompletedProcess:
    result = subprocess.run(cmd, capture_output=True, text=True, **kwargs)
    if result.returncode != 0:
        raise InstallError(label, cmd, result.stderr)
    return result
