"""Personal checkout Git operations. Only user/system config may configure executable helpers."""
import hashlib
import json
import os
import re
import subprocess
from contextlib import contextmanager
from threading import Timer
from urllib.parse import urlsplit

from jingyan_repository_git import GitCommand, validate_branch, validate_remote


class LibraryError(ValueError):
    def __init__(self, code, message):
        super().__init__(message)
        self.code = code


def digest(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True).encode()).hexdigest()


class LibrarySync:
    def __init__(self, checkout, git, trusted):
        self.checkout = checkout
        self.trusted = trusted
        self.git = git if git is not None else GitCommand(bool(trusted))

    def available(self):
        return self.git.available()

    def run(self, *arguments, directory=None, optional=False):
        try:
            location = directory or self.checkout
            prefix = []
            commands_with_filters = {"reset", "merge", "read-tree", "add", "commit", "status", "diff"}
            if any(argument in commands_with_filters for argument in arguments):
                names = self.git.run(["config", "-z", "--name-only", "--list"], location)
                drivers = {name.rsplit(".", 1)[0] for name in names.split("\0")
                           if name.startswith("filter.") and name.count(".") >= 2}
                for driver in sorted(drivers):
                    for attribute in ("clean=", "smudge=", "process=", "required=false"):
                        prefix.extend(["-c", driver + "." + attribute])
            return self.git.run(prefix + list(arguments), location, optional)
        except ValueError as error:
            if "timed out" in str(error):
                raise LibraryError("git_timeout", "Git timed out. Check the network and retry.") from None
            raise LibraryError("git_failed", "Check Git, the remote and your credentials.") from None

    def verify(self):
        metadata = self.checkout / ".git"
        if not metadata.is_dir() or metadata.is_symlink() or (metadata / "config").is_symlink():
            raise LibraryError("invalid_checkout", "The personal library is not a standalone Git checkout.")
        local = self.run("config", "--local", "--no-includes", "-z", "--name-only", "--list")
        allowed = re.compile(r"(core\.(repositoryformatversion|filemode|bare|logallrefupdates|ignorecase|"
                             r"precomposeunicode|autocrlf|symlinks)|"
                             r"remote\.[^.]+\.(url|pushurl|fetch|tagopt)|"
                             r"branch\..+\.(remote|merge)|user\.(email|name)|extensions\.objectformat)")
        if any(not allowed.fullmatch(key) for key in local.split("\0") if key):
            raise LibraryError("unsafe_config", "Review unsupported repository-local Git configuration.")
        if self.run("rev-parse", "--show-toplevel") != str(self.checkout.resolve()):
            raise LibraryError("invalid_checkout", "Invalid personal checkout.")

    @contextmanager
    def branch_transaction(self, branch, old, new):
        """Hold Git's checked-out branch/HEAD locks until the safe two-tree checkout finishes."""
        reference = "refs/heads/" + branch
        error = LibraryError("stale_snapshot", "Branch changed or busy. Check again.")
        with subprocess.Popen(self.git.command(["update-ref", "--stdin"]), cwd=self.checkout,
                              env=self.git.environment(), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, **self.git.process_options()) as process:
            timer = Timer(self.git.timeout * 3, self.git.terminate, args=(process,))
            timer.start()

            def exchange(command, expected):
                try:
                    process.stdin.write(command.encode("ascii"))
                    process.stdin.flush()
                    if process.stdout.readline() != expected:
                        raise error
                except OSError:
                    raise error from None

            try:
                exchange("start\n", b"start: ok\n")
                exchange(f"update {reference} {new} {old or '0' * len(new)}\nprepare\n", b"prepare: ok\n")
                yield
                exchange("commit\n", b"commit: ok\n")
            finally:
                process.stdin.close()
                try:
                    process.wait(timeout=self.git.timeout)
                except subprocess.TimeoutExpired:
                    self.git.terminate(process)
                finally:
                    timer.cancel()
                    timer.join()

    def endpoint(self, url):
        try:
            validate_remote(url, self.trusted)
            if url not in self.trusted:
                if "://" in url:
                    parts = urlsplit(url)
                    if parts.password is not None or (parts.username and not re.fullmatch(
                            r"[a-zA-Z0-9_][a-zA-Z0-9_.-]*", parts.username)):
                        raise ValueError()
                    host, path = parts.hostname or "", parts.path[1:]
                else:
                    match = re.fullmatch(r"(?:[a-zA-Z0-9_][a-zA-Z0-9_.-]*@)?([a-zA-Z0-9.-]+):(.+)", url)
                    if not match or re.match(r"^[a-zA-Z]:[/\\\\]", url):
                        raise ValueError()
                    host, path = match.groups()
                if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9.:-]*", host):
                    raise ValueError()
                if not path or any(not re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9._+-]*", segment)
                                   for segment in path.rstrip("/").split("/")):
                    raise ValueError()
        except (ValueError, TypeError):
            raise LibraryError("invalid_remote", "Invalid or credential-bearing remote URL.") from None
        return url

    def clone_branch(self, url):
        from jingyan_library_browse import tracked_files

        self.verify()
        self.effective(url)
        self.run("remote", "add", "origin", url)
        advertised = self.run("ls-remote", "--symref", "--", url, "HEAD")
        if not advertised:
            if self.run("ls-remote", "--heads", "--", url):
                raise LibraryError("invalid_branch", "The remote has no usable default branch.")
            return
        reference = next((line[5:].split("\t")[0] for line in advertised.splitlines()
                          if line.startswith("ref: refs/heads/") and line.endswith("\tHEAD")), None)
        if reference is None:
            raise LibraryError("invalid_branch", "The remote has no usable default branch.")
        branch = reference[len("refs/heads/"):]
        validate_branch(branch)
        tracking = "refs/remotes/origin/" + branch
        self.run("fetch", "--no-tags", "--no-recurse-submodules", "--", url, reference + ":" + tracking)
        self.run("symbolic-ref", "HEAD", reference)
        tracked_files(self, self.checkout, tracking)
        self.run("reset", "--hard", tracking)
        self.run("config", "--local", "branch." + branch + ".remote", "origin")
        self.run("config", "--local", "branch." + branch + ".merge", reference)

    def blob(self, directory, object_id, destination):
        import subprocess

        with destination.open("xb") as output:
            try:
                subprocess.run(self.git.command(["cat-file", "blob", object_id]), cwd=directory,
                               env=self.git.environment(), stdin=subprocess.DEVNULL, stdout=output,
                               stderr=subprocess.DEVNULL, timeout=self.git.timeout, check=True)
            except (OSError, subprocess.SubprocessError):
                raise LibraryError("git_failed", "Could not read a tracked file.") from None

    def effective(self, url, directory=None):
        self.endpoint(url)
        location = directory or (self.checkout if self.checkout.exists() else self.checkout.parent)
        resolved = self.run("ls-remote", "--get-url", "--", url, directory=location)
        return self.endpoint(resolved)

    def single_url(self, snapshot, key):
        urls = snapshot["remote"][key]
        if len(urls) != 1 or self.effective(urls[0]) != urls[0]:
            raise LibraryError("unsupported_remote", "Exactly one stable destination is required.")
        if key == "push_urls":
            rules = self.run("config", "-z", "--get-regexp", r"^url\..*\.pushinsteadof$", optional=True)
            for rule in rules.rstrip("\0").split("\0") if rules else []:
                key_name, prefix = rule.split("\n", 1)
                replacement = key_name[len("url."):-len(".pushinsteadof")]
                if urls[0].startswith(prefix) and replacement != prefix:
                    raise LibraryError("unsupported_remote", "Review the effective Git push destination.")
        return urls[0]

    def tip(self, url, branch):
        reference = "refs/heads/" + branch
        listing = self.run("ls-remote", "--refs", "--", url, reference)
        if not listing:
            return None
        parts = listing.split()
        if len(parts) != 2 or parts[1] != reference or not re.fullmatch(r"[0-9a-f]{40,64}", parts[0]):
            raise LibraryError("invalid_remote", "Invalid remote branch response.")
        return parts[0]

    def remote(self, approved):
        if "origin" not in self.run("remote").splitlines():
            return dict(fetch_urls=[], push_urls=[], fingerprint=None, approved=False)
        fetch = self.run("remote", "get-url", "--all", "origin").splitlines()
        push = self.run("remote", "get-url", "--push", "--all", "origin").splitlines()
        for url in fetch + push:
            self.endpoint(url)
        fingerprint = digest([fetch, push])
        return dict(fetch_urls=fetch, push_urls=push, fingerprint=fingerprint,
                    approved=approved == fingerprint)

    def status(self, remote):
        branch = self.run("symbolic-ref", "--short", "-q", "HEAD", optional=True) or None
        if branch:
            validate_branch(branch)
        head = self.run("rev-parse", "--verify", "HEAD", optional=True) or None
        remote_head = None
        if branch and remote["fetch_urls"]:
            remote_head = self.run("rev-parse", "--verify", "refs/remotes/origin/" + branch,
                                   optional=True) or None
        dirty = bool(self.run("status", "--porcelain", "-z", "--untracked-files=all"))
        pending = []
        behind = 0
        if head and remote["fetch_urls"]:
            selection = remote_head + ".." + head if remote_head else head
            pending = self.run("rev-list", "--reverse", selection).splitlines()
        if remote_head:
            selection = head + ".." + remote_head if head else remote_head
            behind = int(self.run("rev-list", "--count", selection))
        status = dict(branch=branch, head=head, dirty=dirty, ahead=len(pending), behind=behind,
                      pending_commits=pending, remote_head=remote_head)
        return dict(status, token=digest([remote["fingerprint"], status]))
