"""Noninteractive Git execution and repository endpoint/path validation."""
from __future__ import annotations

import hashlib
import os
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import urlsplit
from typing import Any


def validate_path(path: Path, parent: Path) -> None:
    if parent not in path.parents:
        raise ValueError("unsafe repository path")
    for candidate in (path, *path.parents):
        if candidate == parent:
            break
        if candidate.is_symlink():
            raise ValueError("unsafe repository symlink")


def validate_tree(path: Path) -> None:
    mode = path.lstat().st_mode
    if stat.S_ISDIR(mode):
        for child in path.iterdir():
            validate_tree(child)
    elif not stat.S_ISREG(mode):
        raise ValueError("unsafe repository tree")


def validate_remote(remote: str, trusted_local_remotes: frozenset[str]) -> None:
    if remote in trusted_local_remotes and Path(remote).is_absolute():
        return
    if (not remote or remote.startswith("-") or "\\" in remote
            or any(character.isspace() or ord(character) < 32 or ord(character) == 127
                   for character in remote)):
        raise ValueError("invalid remote endpoint")
    if remote.startswith(("https://", "ssh://")):
        try:
            url = urlsplit(remote)
            valid = (url.hostname and not url.hostname.startswith("-") and not url.password
                     and not url.query and not url.fragment and url.path not in ("", "/")
                     and (url.scheme == "ssh" or url.username is None))
            _ = url.port
        except ValueError:
            valid = False
        if valid:
            return
        raise ValueError("credentials or invalid remote endpoint")
    parts = remote.split(":", 1)
    if ("://" in remote or len(parts) != 2 or not parts[1] or parts[1].startswith(("-", ":"))
            or "/" in parts[0] or parts[0].startswith("-") or parts[0].count("@") > 1
            or not parts[0].split("@")[-1] or parts[0].split("@")[-1].startswith("-")):
        raise ValueError("unsupported remote transport")


def validate_branch(branch: str) -> None:
    if (not branch or branch.startswith(("-", "/")) or branch.endswith(("/", "."))
            or any(value in branch for value in ("..", "@{", "//")) or branch == "@"
            or any(ord(value) <= 32 or ord(value) >= 127 or value in " ~^:?*[\\" for value in branch)
            or any(part.startswith(".") or part.endswith(".lock") for part in branch.split("/"))):
        raise ValueError("invalid repository branch")


def validate_package_name(name: str) -> None:
    if (not name or name.startswith((".", "-")) or any(value in name for value in "/\\:")
            or any(ord(value) < 32 or ord(value) == 127 for value in name)):
        raise ValueError("unsafe package name")


def tree_fingerprint(root: Path) -> str:
    digest = hashlib.sha256()

    def append(path: Path, relative: str) -> None:
        mode = path.lstat().st_mode
        if stat.S_ISDIR(mode):
            kind = "directory"
        elif stat.S_ISREG(mode):
            kind = "regularFile"
        else:
            raise ValueError("unsafe migration tree")
        digest.update(f"{kind}\0{relative}\0{stat.S_IMODE(mode)}\0".encode("utf-8"))
        if kind == "directory":
            for child in sorted(path.iterdir(), key=lambda item: item.name):
                append(child, relative + "/" + child.name if relative else child.name)
        else:
            content = path.read_bytes()
            digest.update(f"{len(content)}\0".encode("utf-8"))
            digest.update(content)

    append(root, "")
    return digest.hexdigest()


def selected_apple_git() -> Path | None:
    """Find the real toolchain Git without executing the installer-triggering /usr/bin shim."""
    try:
        developer_directory = subprocess.run(
            ["/usr/bin/xcode-select", "--print-path"], cwd="/", stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=True, text=True, timeout=3,
        ).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return None
    location = Path(developer_directory)
    if not location.is_absolute():
        return None
    executable = location / "usr/bin/git"
    return executable if shutil.which(str(executable)) else None


class GitCommand:
    def __init__(self, local_transport: bool = False, executable: Path | None = None,
                 timeout: float = 30, windows: bool | None = None) -> None:
        self.local_transport = local_transport
        self.windows = os.name == "nt" if windows is None else windows
        if executable is None:
            executable = Path(shutil.which("git") or "git") if self.windows else Path("/usr/bin/git")
        if sys.platform == "darwin" and not self.windows and executable == Path("/usr/bin/git"):
            executable = selected_apple_git()
        self.executable = executable
        self.timeout = timeout

    def available(self) -> bool:
        if self.executable is None or not shutil.which(str(self.executable)):
            return False
        neutral_directory = Path(Path(sys.executable).anchor)
        try:
            output = self.run(["--version"], neutral_directory, time_limit=3, read_limit=256)
        except ValueError:
            return False
        return output.startswith("git version ")

    def environment(self) -> dict[str, str]:
        environment = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
        askpass = "" if self.windows else "/usr/bin/false"
        environment.update({
            "GIT_TERMINAL_PROMPT": "0", "GIT_OPTIONAL_LOCKS": "0", "GIT_NO_REPLACE_OBJECTS": "1",
            "GIT_LITERAL_PATHSPECS": "1", "GIT_ASKPASS": askpass, "SSH_ASKPASS": askpass, "LC_ALL": "C",
        })
        return environment

    def command(self, arguments: list[str]) -> list[str]:
        if self.executable is None:
            raise ValueError("Git unavailable")
        null_path = "NUL" if self.windows else "/dev/null"
        configuration = [
            "core.hooksPath=" + null_path, "commit.gpgSign=false", "core.fsmonitor=false",
            "credential.interactive=false", "http.followRedirects=false",
            "protocol.allow=never", "protocol.https.allow=always", "protocol.ssh.allow=always",
            "fetch.recurseSubmodules=false", "submodule.recurse=false",
            "push.followTags=false", "push.recurseSubmodules=no",
            "protocol.file.allow=" + ("always" if self.local_transport else "never"),
        ]
        command = [str(self.executable)]
        for value in configuration:
            command.extend(["-c", value])
        command.extend(arguments)
        return command

    def process_options(self) -> dict[str, Any]:
        if self.windows:
            flags = getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0x200)
            flags |= getattr(subprocess, "CREATE_NO_WINDOW", 0x8000000)
            return {"creationflags": flags}
        return {"start_new_session": True}

    def terminate(self, process: subprocess.Popen) -> None:
        if self.windows:
            try:
                subprocess.run(
                    ["taskkill", "/PID", str(process.pid), "/T", "/F"], stdin=subprocess.DEVNULL,
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5, check=False,
                    creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0x8000000),
                )
            except (OSError, subprocess.TimeoutExpired):
                pass
        else:
            try:
                os.killpg(process.pid, signal.SIGTERM)
            except OSError:
                if process.poll() is None:
                    process.terminate()
        try:
            process.wait(timeout=1)
        except subprocess.TimeoutExpired:
            if not self.windows:
                try:
                    os.killpg(process.pid, signal.SIGKILL)
                except OSError:
                    pass
            if process.poll() is None:
                process.kill()
            process.wait(timeout=1)

    def run(self, arguments: list[str], directory: Path, allow_failure: bool = False,
            *, time_limit: float | None = None, read_limit: int = -1) -> str:
        # Regular output files cannot keep the parent waiting on inherited pipes after Git exits.
        with tempfile.TemporaryFile() as output, tempfile.TemporaryFile() as errors:
            try:
                process = subprocess.Popen(
                    self.command(arguments), cwd=directory, env=self.environment(),
                    stdin=subprocess.DEVNULL,
                    stdout=output, stderr=errors, **self.process_options(),
                )
            except OSError as error:
                raise ValueError("Git unavailable") from error
            try:
                process.wait(timeout=self.timeout if time_limit is None else min(time_limit, self.timeout))
            except subprocess.TimeoutExpired as error:
                try:
                    self.terminate(process)
                except (OSError, subprocess.TimeoutExpired):
                    pass
                raise ValueError("Git command timed out") from error
            if process.returncode:
                if allow_failure:
                    return ""
                # Git stderr may contain credential diagnostics; expose the command label only.
                raise ValueError("Git failed: " + arguments[0])
            output.seek(0)
            return output.read(read_limit).decode("utf-8", errors="replace").strip("\n")
