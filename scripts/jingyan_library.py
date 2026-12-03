"""Single personal library shared by CLI and application bridge."""
import os
import shutil
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path

from jingyan import _atomic_write_json, _exclusive_file_lock, _load_json_object, _open_lock_file
from jingyan_library_sync import LibraryError, LibrarySync
from jingyan_repository_git import validate_path


class PersonalLibrary:
    def __init__(self, home: Path, *, git=None, trusted_local_remotes=frozenset(), cancelled=None):
        if not home.is_absolute():
            raise ValueError("Absolute home required.")
        self.home = home.resolve()
        self.root = self.home / ".jingyan"
        self.checkout = self.root / ".library"
        self.config = self.root / ".library.json"
        self.lock = self.root / ".library.lock"
        self.sync = LibrarySync(self.checkout, git, trusted_local_remotes)
        self.cancelled = cancelled or (lambda: False)
        self.interruptible_lock = cancelled is not None and os.name == "posix"

    def checkpoint(self):
        if self.cancelled():
            raise LibraryError("operation_cancelled", "Operation cancelled before applying changes.")

    @contextmanager
    def management_lock(self):
        if not self.interruptible_lock:
            with _exclusive_file_lock(self.lock):
                self.checkpoint()
                yield
            return
        import fcntl

        with _open_lock_file(self.lock) as handle:
            while True:
                self.checkpoint()
                try:
                    fcntl.flock(handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                    break
                except BlockingIOError:
                    time.sleep(0.05)
            self.checkpoint()
            yield

    def settings(self):
        defaults = dict(version=1, check_on_startup=True, auto_update=False, auto_push=False,
                        approved_fingerprint=None)
        settings = dict(defaults, **_load_json_object(self.config, {}))
        if settings["version"] != 1 or any(type(settings[key]) is not bool for key in
                                          ("check_on_startup", "auto_update", "auto_push")):
            raise LibraryError("invalid_config", "Invalid personal library configuration.")
        return settings

    def snapshot(self, *, git_available=None):
        settings = self.settings()
        available = self.sync.available() if git_available is None else git_available
        needed = not self.checkout.exists()
        remote = dict(fetch_urls=[], push_urls=[], fingerprint=None, approved=False)
        status = dict(branch=None, head=None, dirty=False, ahead=0, behind=0, pending_commits=[],
                      remote_head=None, token=None)
        if available and not needed:
            self.sync.verify()
            remote = self.sync.remote(settings["approved_fingerprint"])
            status = self.sync.status(remote)
        policies = {key: settings[key] for key in ("check_on_startup", "auto_update", "auto_push")}
        if not remote["approved"]:
            policies.update(auto_update=False, auto_push=False)
        legacy = self.root.exists() and any(
            item.name != "jingyan" and not item.name.startswith(".")
            and not item.is_symlink()
            and any((item / name).is_file() for name in ("JINGYAN.md", "SKILL.md"))
            for item in self.root.iterdir())
        return dict(setup_needed=needed, git_available=available, checkout=str(self.checkout),
                    remote=remote, status=status, policies=policies, legacy_available=legacy)

    def setup(self, url=None):
        sources = self.root / ".sources.json"
        validate_path(sources, self.home)
        if _load_json_object(sources, {}).get("sources"):
            raise LibraryError("migration_needed", "Review existing multi-source libraries before setup.")
        if self.checkout.exists() and url is not None:
            self.sync.verify()
            if self.sync.remote(None)["fetch_urls"] != [self.sync.effective(url)]:
                raise LibraryError("setup_conflict", "Use connect to change an existing checkout.")
        if not self.checkout.exists():
            self.checkpoint()
            if url is None:
                self.sync.run("init", "--template=", str(self.checkout), directory=self.root)
            else:
                self.sync.effective(url)
                with tempfile.TemporaryDirectory(dir=self.root) as temporary:
                    clone = Path(temporary) / "checkout"
                    self.sync.run("init", "--template=", str(clone), directory=self.root)
                    clone_sync = LibrarySync(clone, self.sync.git, self.sync.trusted)
                    clone_sync.clone_branch(url)
                    self.checkpoint()
                    clone.rename(self.checkout)
        self.sync.verify()
        if not self.config.exists():
            _atomic_write_json(self.config, self.settings())
        return self.snapshot()

    def dispatch(self, operation: str, arguments: dict) -> dict:
        self.checkpoint()
        for path in (self.root, self.checkout, self.config, self.lock):
            validate_path(path, self.home)
        if operation == "snapshot" and not arguments:
            return self.snapshot()
        if operation in {"inspect", "startup"} and not arguments:
            with self.management_lock():
                state = self.inspect()
                return self.startup(state) if operation == "startup" else state
        operations = {"setup": self.setup, "configure": self.configure, "connect": self.connect,
                      "approve_remote": self.approve_remote, "check": self.check, "update": self.update,
                      "push_preview": self.push_preview, "push": self.push, "record": self.record,
                      "browse": self.browse, "preview": self.preview, "import": self.import_packages,
                      "migration_preview": self.migration_preview, "migrate": self.migrate}
        if operation not in operations:
            raise LibraryError("invalid_request", "Unknown operation or invalid arguments.")
        with self.management_lock():
            if operation not in {"setup", "browse", "preview"}:
                self.sync.verify()
                self.revoke_changed_remote()
            return operations[operation](**arguments)

    def inspect(self):
        available = self.sync.available()
        if self.checkout.exists() and available:
            self.sync.verify()
            self.revoke_changed_remote()
        return self.snapshot(git_available=available)

    def startup(self, state):
        """Check policy and perform all eligible startup transfers under the caller's single lock."""
        remote = state["remote"]
        if state["setup_needed"] or not remote["approved"] or not state["policies"]["check_on_startup"]:
            return dict(outcome="skipped", snapshot=state)
        fingerprint = remote["fingerprint"]
        checked = self.check(fingerprint)
        status = checked["status"]
        if not status["behind"]:
            return dict(outcome="up_to_date", snapshot=checked)
        if status["dirty"] or status["ahead"]:
            return dict(outcome="update_blocked", snapshot=checked)
        if not checked["policies"]["auto_update"] or not checked["remote"]["approved"]:
            return dict(outcome="update_available", snapshot=checked)
        updated = self.update(fingerprint, status["token"])
        return dict(outcome="updated", snapshot=updated)

    def revoke_changed_remote(self):
        settings = self.settings()
        if not settings["approved_fingerprint"]:
            return
        try:
            approved = self.sync.remote(settings["approved_fingerprint"])["approved"]
        except LibraryError:
            approved = False
        if not approved:
            settings.update(auto_update=False, auto_push=False, approved_fingerprint=None)
            _atomic_write_json(self.config, settings)

    def record(self, packages, action):
        return self._record(packages, action, allow_auto=True, before_stage=self.checkpoint)

    def _record(self, packages, action, allow_auto, before_stage=None):
        from jingyan_library_browse import checked_names, safe_package

        if action not in {"capture", "edit", "deletion", "import", "migration"}:
            raise LibraryError("invalid_request", "Unknown package action.")
        names = checked_names(packages)
        if self.sync.run("diff", "--cached", "--name-only", "-z"):
            raise LibraryError("staged_changes", "Commit or unstage existing staged changes first.")
        before = self.snapshot()
        for name in names:
            package = self.checkout / name
            if package.is_symlink():
                raise LibraryError("unsafe_package", "Unsafe package tree.")
            if package.exists():
                safe_package(package)
            elif action != "deletion" or not any(
                    self.sync.run("ls-files", "--", name + "/" + manifest)
                    for manifest in ("JINGYAN.md", "SKILL.md")):
                raise LibraryError("invalid_package", "Select an existing package or tracked deletion.")
        if before_stage:
            before_stage()
        try:
            self.sync.run("add", "-f", "-A", "--", *names)
            changes = self.sync.run("diff", "--cached", "--no-renames", "--name-status", "-z")
            if not changes:
                return dict(committed=False, unchanged=True, pushed=False, snapshot=before)
            fields = changes.rstrip("\0").split("\0")
            if any(path.split("/", 1)[0] not in names for path in fields[1::2]):
                raise LibraryError("staged_changes", "Unrelated staged changes detected.")
            deletion = "D" in fields[::2]
            self.sync.run("-c", "user.name=Jingyan", "-c", "user.email=jingyan@localhost",
                          "commit", "--only", "--no-gpg-sign", "-m", "Jingyan: " + action, "--", *names)
        except Exception:
            self.sync.run("reset", "-q", "--", *names, optional=True)
            raise
        result = dict(committed=True, pushed=False, snapshot=None, warning=None)
        try:
            after = self.snapshot()
            result["snapshot"] = after
            if (allow_auto and not self.cancelled() and before["policies"]["auto_push"]
                    and action not in {"deletion", "migration"}
                    and not deletion
                    and before["status"]["ahead"] == before["status"]["behind"] == 0
                    and before["remote"] == after["remote"] and not after["status"]["dirty"]):
                preview = self.push_preview()
                if (preview["pending_commits"] == [after["status"]["head"]]
                        and preview["fetch_urls"] == before["remote"]["fetch_urls"]
                        and preview["push_urls"] == before["remote"]["push_urls"]):
                    result.update(self.push(preview["token"], True))
        except LibraryError as error:
            if error.code != "operation_cancelled":
                result["warning"] = "committed_sync_incomplete"
        except Exception:
            result["warning"] = "committed_sync_incomplete"
        return result

    def browse(self, url):
        from jingyan_library_browse import ExternalPackages

        return ExternalPackages(self, url).listing()

    def preview(self, url, revision, package):
        from jingyan_library_browse import ExternalPackages

        return ExternalPackages(self, url).preview(revision, package)

    def import_packages(self, url, revision, packages, overwrite=None):
        from jingyan_library_browse import ExternalPackages

        return ExternalPackages(self, url).copy(revision, packages, overwrite or {})

    def migration_preview(self):
        from jingyan_library_browse import legacy_packages

        return dict(packages=legacy_packages(self))

    def migrate(self, packages, hashes):
        from jingyan_library_browse import migrate

        return migrate(self, packages, hashes)

    def configure(self, fingerprint=None, **changes):
        settings = self.settings()
        if not changes or any(key not in {"check_on_startup", "auto_update", "auto_push"}
                              or type(value) is not bool for key, value in changes.items()):
            raise LibraryError("invalid_request", "Invalid policy.")
        remote = self.sync.remote(settings["approved_fingerprint"])
        if any(changes.get(key) for key in ("auto_update", "auto_push")):
            if not remote["approved"]:
                raise LibraryError("approval_required", "Approve the current remote first.")
            if not fingerprint or fingerprint != remote["fingerprint"]:
                raise LibraryError("stale_remote", "Review the current destinations before enabling sync.")
        settings.update(changes)
        self.checkpoint()
        _atomic_write_json(self.config, settings)
        return self.snapshot()

    def connect(self, url):
        if url is not None:
            self.sync.effective(url)
        settings = self.settings()
        settings.update(approved_fingerprint=None, auto_update=False, auto_push=False)
        self.checkpoint()
        _atomic_write_json(self.config, settings)
        exists = "origin" in self.sync.run("remote").splitlines()
        if exists and url is None:
            self.sync.run("remote", "remove", "origin")
        elif exists:
            config = self.checkout / ".git/config"
            locked = config.with_name("config.lock")
            try:
                output = locked.open("xb")
            except FileExistsError:
                raise LibraryError("config_busy", "Git configuration is busy. Retry later.") from None
            try:
                with output, config.open("rb") as source:
                    shutil.copyfileobj(source, output)
                shutil.copymode(config, locked)
                options = ("config", "--file", str(locked))
                if self.sync.run(*options, "--get-all", "remote.origin.pushurl", optional=True):
                    self.sync.run(*options, "--unset-all", "remote.origin.pushurl")
                self.sync.run(*options, "--replace-all", "remote.origin.url", url)
                os.replace(locked, config)
            except BaseException:
                locked.unlink(missing_ok=True)
                raise
        elif url is not None:
            self.sync.run("remote", "add", "origin", url)
        return self.snapshot()

    def approve_remote(self, fingerprint):
        snapshot = self.snapshot()
        if not fingerprint or snapshot["remote"]["fingerprint"] != fingerprint:
            raise LibraryError("stale_remote", "The remote changed. Review the current destinations.")
        settings = self.settings()
        if settings["approved_fingerprint"] != fingerprint:
            settings.update(auto_update=False, auto_push=False)
        settings["approved_fingerprint"] = fingerprint
        self.checkpoint()
        _atomic_write_json(self.config, settings)
        return self.snapshot()

    def consent(self, fingerprint):
        snapshot = self.snapshot()
        if not fingerprint or fingerprint != snapshot["remote"]["fingerprint"]:
            raise LibraryError("stale_remote", "The remote changed. Review the current destinations.")
        if not snapshot["status"]["branch"]:
            raise LibraryError("invalid_branch", "Switch to a local branch first.")
        return snapshot

    def check(self, fingerprint):
        snapshot = self.consent(fingerprint)
        branch = snapshot["status"]["branch"]
        url = self.sync.single_url(snapshot, "fetch_urls")
        tip = self.sync.tip(url, branch)
        self.checkpoint()
        ref = "refs/remotes/origin/" + branch
        if tip:
            self.sync.run("fetch", "--no-write-fetch-head", "--no-tags", "--no-recurse-submodules",
                          "--", url, tip)
        self.revalidate(snapshot)
        self.checkpoint()
        old = snapshot["status"]["remote_head"]
        if tip:
            self.sync.run("update-ref", ref, tip, old or "0" * len(tip))
        elif old:
            self.sync.run("update-ref", "-d", ref, old)
        current = self.snapshot()
        fields = ("branch", "head", "dirty")
        if (current["remote"] != snapshot["remote"] or current["status"]["remote_head"] != tip
                or any(snapshot["status"][field] != current["status"][field] for field in fields)):
            self.revoke_changed_remote()
            raise LibraryError("stale_snapshot", "Library changed. Check again.")
        return current

    def revalidate(self, snapshot):
        current = self.snapshot()
        if (current["status"]["token"] != snapshot["status"]["token"]
                or current["remote"] != snapshot["remote"]):
            self.revoke_changed_remote()
            raise LibraryError("stale_snapshot", "Library changed. Check again.")

    def update(self, fingerprint, token):
        snapshot = self.consent(fingerprint)
        status = snapshot["status"]
        if not token or token != status["token"]:
            raise LibraryError("stale_snapshot", "Library changed. Check again.")
        if status["dirty"] or status["ahead"] or not status["remote_head"]:
            raise LibraryError("update_blocked", "Resolve local changes or divergent history first.")
        url = self.sync.single_url(snapshot, "fetch_urls")
        if self.sync.tip(url, status["branch"]) != status["remote_head"]:
            raise LibraryError("stale_snapshot", "The remote branch changed. Check again.")
        from jingyan_library_browse import tracked_files

        tracked_files(self.sync, self.checkout, status["remote_head"])
        head, target = status["head"], status["remote_head"]
        if head and self.sync.run("merge-base", head, target, optional=True) != head:
            raise LibraryError("update_blocked", "Resolve divergent history first.")
        branch = status["branch"]
        base = head or self.sync.run("hash-object", "-t", "tree", os.devnull)
        checkout_started = False
        try:
            with self.sync.branch_transaction(branch, head, target):
                self.revalidate(snapshot)
                self.checkpoint()
                checkout_started = True
                self.sync.run("read-tree", "-m", "-u", base, target)
        except Exception:
            if not checkout_started:
                raise
            self.reconcile_update(branch, head, base, target)
        try:
            return self.snapshot()
        except Exception:
            raise LibraryError("updated_status_unavailable",
                               "Update completed. Refresh status; do not repeat the update.") from None

    def reconcile_update(self, branch, head, base, target):
        reference = "refs/heads/" + branch
        recovery = LibraryError("update_recovery_required",
                                "Do not retry. Inspect the branch, staged changes and working files first.")
        try:
            refs = self.sync.run("for-each-ref", "--format=%(refname) %(objectname)", reference)
            observed = dict(line.split(" ", 1) for line in refs.splitlines()).get(reference)
            if observed == target:
                return
            if observed != head:
                raise recovery
            expected = head or "0" * len(target)
            with self.sync.branch_transaction(branch, expected, expected):
                if self.sync.run("symbolic-ref", "-q", "HEAD") != reference:
                    raise recovery
                indexed = self.sync.run("write-tree")
                prior_tree = self.sync.run("rev-parse", base + "^{tree}")
                if self.sync.run("diff", "--name-only", "-z"):
                    raise recovery
                if indexed != prior_tree:
                    if indexed != self.sync.run("rev-parse", target + "^{tree}"):
                        raise recovery
                    # Two-tree mode respects concurrent edits, index locks and untracked collisions.
                    self.sync.run("read-tree", "-m", "-u", target, base)
                if self.sync.run("status", "--porcelain", "-z", "--untracked-files=all"):
                    raise recovery
        except Exception:
            raise recovery from None
        raise LibraryError("update_aborted", "Update aborted; the original checkout is clean. Check again.")

    def push_preview(self):
        from jingyan_library_sync import digest

        snapshot = self.snapshot()
        status = snapshot["status"]
        branch, head = status["branch"], status["head"]
        if not branch or not head:
            raise LibraryError("push_blocked", "A committed local branch is required.")
        url = self.sync.single_url(snapshot, "push_urls")
        tip = self.sync.tip(url, branch)
        if tip:
            if self.sync.run("merge-base", head, tip, optional=True) != tip:
                raise LibraryError("push_blocked", "Push destination has unknown or divergent history.")
        pending = self.sync.run("rev-list", "--reverse", tip + ".." + head if tip else head).splitlines()
        preview = dict(fetch_urls=snapshot["remote"]["fetch_urls"], push_urls=[url], branch=branch,
                       head=head, remote_head=tip, pending_commits=pending)
        self.revalidate(snapshot)
        return dict(preview, token=digest(preview))

    def push(self, token, consent, remember=False):
        preview = self.push_preview()
        if consent is not True or not token or preview["token"] != token or type(remember) is not bool:
            raise LibraryError("stale_snapshot", "Review and confirm the current push preview.")
        reference = "refs/heads/" + preview["branch"]
        # Preview independently proves ancestry. The lease only enforces its exact server-side old tip.
        lease = "--force-with-lease=" + reference + ":" + (preview["remote_head"] or "")
        self.checkpoint()
        self.sync.run("push", lease, "--no-follow-tags", "--recurse-submodules=no",
                      "--", preview["push_urls"][0], preview["head"] + ":" + reference)
        try:
            remote = self.sync.remote(None)
            if (remote["fetch_urls"], remote["push_urls"]) != (preview["fetch_urls"], preview["push_urls"]):
                self.revoke_changed_remote()
                return dict(snapshot=self.snapshot(), pushed=True, warning="pushed_remote_changed")
            if preview["fetch_urls"] == preview["push_urls"]:
                self.sync.run("update-ref", "refs/remotes/origin/" + preview["branch"], preview["head"])
            if remember:
                from jingyan_library_sync import digest

                settings = self.settings()
                fingerprint = digest([preview["fetch_urls"], preview["push_urls"]])
                settings.update(approved_fingerprint=fingerprint, auto_push=True)
                _atomic_write_json(self.config, settings)
            return dict(snapshot=self.snapshot(), pushed=True, warning=None)
        except Exception:
            return dict(pushed=True, warning="pushed_status_unavailable", snapshot=None)
