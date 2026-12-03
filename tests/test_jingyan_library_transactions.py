"""Offline end-to-end tests with a local transport explicitly injected by tests."""
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from jingyan import main as cli_main
from jingyan_library import PersonalLibrary
from jingyan_repository_git import GitCommand


def git(directory, *arguments):
    result = subprocess.run(["git", "-c", "user.name=Tester", "-c", "user.email=t@example.org",
                             "-C", str(directory), *arguments], check=True, text=True, capture_output=True)
    return result.stdout.strip()


def package(parent, name):
    child = parent / name
    child.mkdir(parents=True)
    (child / "SKILL.md").write_text("---\nname: " + name + "\ndescription: Example\n---\nText\n")
    (child / "attachment.txt").write_text("attachment")
    return child


class TransactionTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name).resolve()
        self.home = root / "home"
        self.home.mkdir()
        environment = patch.dict(os.environ, HOME=str(self.home), GIT_CONFIG_NOSYSTEM="1")
        environment.start()
        self.addCleanup(environment.stop)
        self.upstream = root / "upstream"
        self.upstream.mkdir()
        git(self.upstream, "init", "-b", "topic")
        package(self.upstream / "packages", "example")
        (self.upstream / "LICENSE").write_text("Repository license")
        git(self.upstream, "add", ".")
        git(self.upstream, "commit", "-m", "initial")
        self.url = str(root / "remote.git")
        git(root, "clone", "--bare", str(self.upstream), self.url)
        git(self.upstream, "remote", "add", "origin", self.url)
        self.library = PersonalLibrary(self.home, trusted_local_remotes=frozenset({self.url}))

    def call(self, operation, **arguments):
        return self.library.dispatch(operation, arguments)

    def cli(self, *arguments):
        stdout, stderr = io.StringIO(), io.StringIO()
        with (patch("jingyan_cli_library.PersonalLibrary", return_value=self.library),
              patch("sys.stdin.isatty", return_value=False),
              redirect_stdout(stdout), redirect_stderr(stderr)):
            status = cli_main([*arguments, "--home", str(self.home)])
        return status, stdout.getvalue(), stderr.getvalue()

    def test_disconnect_removes_only_origin_preserves_files_history_and_revokes_automation(self):
        ready = self.call("setup", url=self.url)
        fingerprint = ready["remote"]["fingerprint"]
        self.call("approve_remote", fingerprint=fingerprint)
        self.call("configure", fingerprint=fingerprint, auto_update=True, auto_push=True)
        checkout = self.library.checkout
        git(checkout, "remote", "add", "other", "https://example.invalid/other.git")
        original_head = git(checkout, "rev-parse", "HEAD")
        original_files = {path.relative_to(checkout): path.read_bytes() for path in checkout.rglob("*")
                          if path.is_file() and ".git" not in path.relative_to(checkout).parts}
        (checkout / "uncommitted.txt").write_text("keep this local edit", encoding="utf-8")
        snapshot = self.call("connect", url=None)
        self.assertEqual(git(checkout, "remote"), "other")
        self.assertEqual(git(checkout, "rev-parse", "HEAD"), original_head)
        self.assertTrue((checkout / ".git").is_dir())
        for path, content in original_files.items():
            self.assertEqual((checkout / path).read_bytes(), content)
        self.assertEqual((checkout / "uncommitted.txt").read_text(), "keep this local edit")
        self.assertEqual(snapshot["remote"]["fetch_urls"], [])
        self.assertEqual(snapshot["policies"],
                         dict(check_on_startup=True, auto_update=False, auto_push=False))
        self.assertIsNone(self.library.settings()["approved_fingerprint"])
        self.assertEqual(git(Path(self.url), "rev-parse", "HEAD"), original_head)
        with patch.object(self.library, "check", side_effect=AssertionError("No remote to check")):
            self.assertEqual(self.call("startup")["outcome"], "skipped")

    def test_cli_preserves_ssh_and_https_urls_and_imports_only_selected_full_package(self):
        self.call("setup")
        package(self.upstream / "packages", "unselected")
        git(self.upstream, "add", ".")
        git(self.upstream, "commit", "-m", "Add second package")
        git(self.upstream, "push", "origin", "topic")
        urls = ("https://example.test/owner/library.git", "git@example.test:owner/library.git")
        for url in urls:
            git(self.home, "config", "--global", "--add", f"url.{self.url}.insteadOf", url)
        for url in urls:
            status, stdout, stderr = self.cli("list", url, "--json")
            self.assertEqual(status, 0, stderr)
            listing = json.loads(stdout)
            self.assertEqual(listing["url"], url)
            self.assertEqual([item["path"] for item in listing["packages"]],
                             ["packages/example", "packages/unselected"])
        url = urls[-1]
        arguments = ("install", url, "--package", "packages/example", "--revision", listing["revision"])
        status, stdout, stderr = self.cli(*arguments)
        self.assertEqual(status, 0, stderr)
        self.assertTrue(json.loads(stdout)["committed"])
        self.assertIn('"license": "LICENSE"', stderr)
        checkout = self.library.checkout
        imported = checkout / "example"
        self.assertEqual((imported / "attachment.txt").read_text(), "attachment")
        self.assertEqual(json.loads((imported / ".jingyan-provenance.json").read_text())["source_url"], url)
        self.assertFalse((checkout / "unselected").exists())
        self.assertFalse((self.home / ".agents").exists())
        status, _, stderr = self.cli(*arguments)
        self.assertEqual(status, 1)
        self.assertIn("--overwrite", stderr)
        status, _, stderr = self.cli(*arguments, "--overwrite", "example=old-hash")
        self.assertEqual(status, 1)
        self.assertIn("Destination changed", stderr)

    def test_cli_policy_enable_requires_reviewed_fingerprint_and_independent_switches(self):
        self.call("setup")
        remote = self.call("connect", url=self.url)["remote"]
        fingerprint = remote["fingerprint"]
        self.assertEqual(self.cli("library", "approve", "--fingerprint", fingerprint)[0], 0)
        self.assertEqual(self.cli("library", "configure", "--auto-push", "on")[0], 1)
        self.assertEqual(self.cli("library", "configure", "--auto-push", "on", "--fingerprint", "old")[0], 1)
        status, stdout, stderr = self.cli("library", "configure", "--auto-push", "on",
                                          "--fingerprint", fingerprint)
        self.assertEqual(status, 0, stderr)
        self.assertEqual(json.loads(stdout)["policies"],
                         dict(check_on_startup=True, auto_update=False, auto_push=True))

    @unittest.skipUnless(os.name == "posix", "Fixture probes the POSIX management lock")
    def test_cli_startup_keeps_policy_check_and_update_under_one_management_lock(self):
        import fcntl

        ready = self.call("setup", url=self.url)
        fingerprint = ready["remote"]["fingerprint"]
        self.call("approve_remote", fingerprint=fingerprint)
        self.call("configure", fingerprint=fingerprint, auto_update=True)
        older_head = ready["status"]["head"]
        (self.upstream / "README").write_text("new content")
        git(self.upstream, "add", ".")
        git(self.upstream, "commit", "-m", "Change upstream")
        git(self.upstream, "push", "origin", "topic")

        def confirm_locked(operation):
            def operation_with_lock(*arguments):
                with self.library.lock.open("r+b") as competing_writer:
                    with self.assertRaises(BlockingIOError):
                        fcntl.flock(competing_writer, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return operation(*arguments)
            return operation_with_lock

        self.call("configure", check_on_startup=False)
        with patch.object(self.library, "check", side_effect=AssertionError("Startup check is off")):
            status, stdout, stderr = self.cli("library", "startup")
        self.assertEqual(status, 0, stderr)
        self.assertEqual(json.loads(stdout).get("outcome"), "skipped")
        self.call("configure", check_on_startup=True, auto_update=False)
        with patch.object(self.library, "update", side_effect=AssertionError("Auto-update is off")):
            status, stdout, stderr = self.cli("library", "startup")
        self.assertEqual(status, 0, stderr)
        self.assertEqual(json.loads(stdout)["outcome"], "update_available")
        self.assertEqual(json.loads(stdout)["snapshot"]["status"]["head"], older_head)
        self.call("configure", fingerprint=fingerprint, auto_update=True)
        with patch.object(self.library, "management_lock", wraps=self.library.management_lock) as lock, \
                patch.object(self.library, "check", side_effect=confirm_locked(self.library.check)), \
                patch.object(self.library, "update", side_effect=confirm_locked(self.library.update)):
            status, stdout, stderr = self.cli("library", "startup")
        lock.assert_called_once_with()
        self.assertEqual(status, 0, stderr)
        applied = json.loads(stdout)
        self.assertEqual(applied["outcome"], "updated")
        self.assertNotEqual(applied["snapshot"]["status"]["head"], older_head)

    def test_clone_fetch_update_and_explicit_push(self):
        ready = self.call("setup", url=self.url)
        self.assertEqual(ready["status"]["branch"], "topic")
        fingerprint = ready["remote"]["fingerprint"]
        (self.upstream / "README").write_text("revision 2")
        git(self.upstream, "add", ".")
        git(self.upstream, "commit", "-m", "second")
        git(self.upstream, "push", "origin", "topic")
        checked = self.call("check", fingerprint=fingerprint)["status"]
        self.assertEqual(checked["head"], ready["status"]["head"])
        self.assertEqual(checked["behind"], 1)
        self.call("update", token=checked["token"], fingerprint=fingerprint)
        package(self.library.checkout, "new-package")
        result = self.call("record", action="capture", packages=["new-package"])
        self.assertTrue(result["committed"])
        preview = self.call("push_preview")
        self.assertEqual(len(preview["pending_commits"]), 1)
        receipt = self.call("push", token=preview["token"], consent=True)
        self.assertEqual(set(receipt), {"pushed", "snapshot", "warning"})
        self.assertTrue(receipt["pushed"])
        self.assertIsNone(receipt["warning"])
        self.assertEqual(git(self.library.checkout, "rev-parse", "HEAD"),
                         git(Path(self.url), "rev-parse", "topic"))

    def test_external_import_requires_hash_to_overwrite(self):
        self.call("setup")
        listing = self.call("browse", url=self.url)
        entry = listing["packages"][0]
        self.assertEqual(entry["path"], "packages/example")
        selection = dict(url=self.url, revision=listing["revision"], packages=[entry["path"]])
        preview = self.call("preview", url=self.url, revision=listing["revision"], package=entry["path"])
        self.assertIn("Text", preview["text"])
        self.assertTrue(self.call("import", **selection)["committed"])
        destination = self.library.checkout / "example"
        self.assertEqual((destination / "attachment.txt").read_text(), "attachment")
        self.assertIn(self.url, (destination / ".jingyan-provenance.json").read_text())
        self.assertEqual((destination / "LICENSE").read_text(), "Repository license")
        with self.assertRaises(ValueError):
            self.call("import", **selection)
        refreshed = self.call("browse", url=self.url)["packages"][0]
        self.assertTrue(refreshed["destination_hash"])

    def test_reject_remote_path_tricks_before_contact(self):
        self.call("setup")
        for url in ("C:/local/repo", "ssh://user:@example.org/repo", "https://example.org/%2e%2e/repo",
                    "https://example.org/a//b", "ssh://host/~/.ssh/socket", "git@host:../repo"):
            with self.subTest(url=url), self.assertRaises(ValueError):
                self.call("connect", url=url)

    def test_ignored_attachments_are_included_only_in_selected_commit(self):
        self.call("setup")
        repo = self.library.checkout
        package(repo, "chosen")
        (repo / "chosen" / ".gitignore").write_text("attachment.txt\n")
        package(repo, "unselected")
        self.call("record", packages=["chosen"], action="capture")
        self.assertIn("chosen/attachment.txt", git(repo, "ls-tree", "-r", "--name-only", "HEAD"))
        self.assertNotIn("unselected", git(repo, "ls-tree", "-r", "--name-only", "HEAD"))

    def test_repository_local_commands_are_refused_and_user_helper_survives(self):
        self.call("setup")
        git(self.home, "config", "--global", "credential.helper", "safe-helper")
        helpers = self.library.sync.run("config", "--get-all", "credential.helper").splitlines()
        self.assertIn("safe-helper", helpers)
        git(self.library.checkout, "config", "credential.helper", "untrusted")
        with self.assertRaisesRegex(ValueError, "unsupported repository-local"):
            self.call("snapshot")

    def test_browse_pre_setup_does_not_create_checkout(self):
        listing = self.call("browse", url=self.url)
        self.assertEqual(listing["packages"][0]["name"], "example")
        self.assertFalse(self.library.checkout.exists())
        self.assertTrue(self.call("snapshot")["setup_needed"])

    def test_mutation_revokes_changed_endpoint_even_when_restored(self):
        ready = self.call("setup", url=self.url)
        self.call("approve_remote", fingerprint=ready["remote"]["fingerprint"])
        self.call("configure", auto_push=True, fingerprint=ready["remote"]["fingerprint"])
        git(self.library.checkout, "remote", "set-url", "--push", "origin", "https://example.org/new.git")
        self.call("configure", check_on_startup=False)
        git(self.library.checkout, "remote", "set-url", "--push", "origin", self.url)
        snapshot = self.call("snapshot")
        self.assertFalse(snapshot["remote"]["approved"])
        self.assertFalse(snapshot["policies"]["auto_push"])

    def test_downloaded_attributes_cannot_activate_configured_filter(self):
        (self.upstream / ".gitattributes").write_text("*.txt filter=example\n")
        git(self.upstream, "add", ".gitattributes")
        git(self.upstream, "commit", "-m", "attributes")
        git(self.upstream, "push", "origin", "topic")
        git(self.home, "config", "--global", "filter.example.smudge", "false")
        git(self.home, "config", "--global", "filter.example.required", "true")
        self.call("setup", url=self.url)
        attachment = self.library.checkout / "packages/example/attachment.txt"
        self.assertEqual(attachment.read_text(), "attachment")

    def test_reject_dirty_or_divergent_update(self):
        ready = self.call("setup", url=self.url)
        key = ready["remote"]["fingerprint"]
        work = self.library.checkout
        (work / "dirt").write_text("keep")
        status = self.call("check", fingerprint=key)["status"]
        with self.assertRaises(ValueError):
            self.call("update", token=status["token"], fingerprint=key)
        (work / "dirt").unlink()
        git(work, "commit", "--allow-empty", "-m", "local")
        git(self.upstream, "commit", "--allow-empty", "-m", "remote")
        git(self.upstream, "push", "origin", "topic")
        divergent = self.call("check", fingerprint=key)["status"]
        self.assertEqual((divergent["ahead"], divergent["behind"]), (1, 1))
        with self.assertRaises(ValueError):
            self.call("update", token=divergent["token"], fingerprint=key)

    def test_missing_git_snapshot_and_legacy_registry_protection(self):
        library = self.library
        with patch.object(library.sync, "available", return_value=False):
            self.assertFalse(self.call("snapshot")["git_available"])
        library.root.mkdir()
        (library.root / ".sources.json").write_text('{"sources":[{"id":"old"}]}')
        with self.assertRaisesRegex(ValueError, "multi-source"):
            self.call("setup")
        self.assertFalse(library.checkout.exists())

    @unittest.skipUnless(os.name == "posix", "Fixture uses executable shims")
    def test_git_version_failure_is_actionable_with_or_without_checkout(self):
        missing = self.home / "missing-git"
        unavailable = self.home / "unavailable-git"
        unavailable.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
        unavailable.chmod(0o700)
        for checkout_exists in (False, True):
            if checkout_exists:
                self.call("setup")
            for executable in (missing, unavailable):
                with self.subTest(checkout_exists=checkout_exists, executable=executable.name):
                    library = PersonalLibrary(self.home, git=GitCommand(executable=executable))
                    state = library.dispatch("inspect", {})
                    self.assertEqual(state["setup_needed"], not checkout_exists)
                    self.assertFalse(state["git_available"])
                    self.assertEqual(library.dispatch("startup", {}),
                                     {"outcome": "skipped", "snapshot": state})

    def test_startup_can_preview_and_apply_first_commit_to_unborn_branch(self):
        self.call("setup")
        branch = git(self.upstream, "branch", "--show-current")
        git(self.library.checkout, "symbolic-ref", "HEAD", "refs/heads/" + branch)
        connected = self.call("connect", url=self.url)
        fingerprint = connected["remote"]["fingerprint"]
        self.call("approve_remote", fingerprint=fingerprint)
        checked = self.call("startup")
        self.assertEqual(checked["outcome"], "update_available")
        self.assertEqual(checked["snapshot"]["status"]["behind"], 1)
        self.assertIsNone(checked["snapshot"]["status"]["head"])
        self.assertFalse((self.library.checkout / "packages").exists())
        self.call("configure", auto_update=True, fingerprint=fingerprint)
        updated = self.call("startup")
        self.assertEqual(updated["outcome"], "updated")
        self.assertEqual(updated["snapshot"]["status"]["head"], git(self.upstream, "rev-parse", "HEAD"))
        self.assertEqual(updated["snapshot"]["status"]["behind"], 0)
        attachment = self.library.checkout / "packages/example/attachment.txt"
        self.assertEqual(attachment.read_text(), "attachment")

    def test_replace_import_never_auto_pushes(self):
        ready = self.call("setup", url=self.url)
        key = ready["remote"]["fingerprint"]
        self.call("approve_remote", fingerprint=key)
        self.call("configure", auto_push=True, fingerprint=ready["remote"]["fingerprint"])
        listing = self.call("browse", url=self.url)
        selection = dict(url=self.url, revision=listing["revision"], packages=["packages/example"])
        self.assertTrue(self.call("import", **selection)["pushed"])
        destination = self.library.checkout / "example"
        (destination / "attachment.txt").write_text("locally modified")
        old_tip = git(Path(self.url), "rev-parse", "topic")
        overwrite = {"example": self.call("browse", url=self.url)["packages"][0]["destination_hash"]}
        selection["revision"] = self.call("browse", url=self.url)["revision"]
        result = self.call("import", **selection, overwrite=overwrite)
        self.assertFalse(result["pushed"])
        self.assertEqual(old_tip, git(Path(self.url), "rev-parse", "topic"))

    def test_staged_data_rolls_back_import_and_durable_commit_survives_status_failure(self):
        self.call("setup")
        checkout = self.library.checkout
        listing = self.call("browse", url=self.url)
        arguments = dict(url=self.url, revision=listing["revision"], packages=["packages/example"])
        (checkout / "unrelated").write_text("already staged")
        git(checkout, "add", "unrelated")
        with self.assertRaisesRegex(ValueError, "unstage"):
            self.call("import", **arguments)
        self.assertFalse((checkout / "example").exists())
        self.assertEqual(git(checkout, "diff", "--cached", "--name-only"), "unrelated")
        git(checkout, "rm", "--cached", "unrelated")
        snapshot = self.library.snapshot

        def fail_after_commit():
            if git(checkout, "log", "--all", "--format=%H"):
                raise ValueError("simulated verification failure")
            return snapshot()

        with patch.object(self.library, "snapshot", side_effect=fail_after_commit):
            result = self.call("import", **arguments)
        self.assertTrue(result["committed"])
        self.assertEqual(result["warning"], "committed_sync_incomplete")
        self.assertTrue((checkout / "example/attachment.txt").exists())
        self.assertIn("example/attachment.txt", git(checkout, "ls-tree", "-r", "--name-only", "HEAD"))

    def test_stale_preview_pending_history_and_renamed_file_never_auto_push(self):
        ready = self.call("setup", url=self.url)
        self.call("approve_remote", fingerprint=ready["remote"]["fingerprint"])
        self.call("configure", auto_push=True, fingerprint=ready["remote"]["fingerprint"])
        checkout = self.library.checkout
        selected = package(checkout, "chosen")
        self.assertTrue(self.call("record", packages=["chosen"], action="capture")["pushed"])
        (selected / "attachment.txt").rename(selected / "renamed.txt")
        renamed = self.call("record", packages=["chosen"], action="edit")
        self.assertFalse(renamed["pushed"])
        preview = self.call("push_preview")
        (selected / "new.txt").write_text("more")
        result = self.call("record", packages=["chosen"], action="edit")
        self.assertFalse(result["pushed"])
        with self.assertRaisesRegex(ValueError, "confirm"):
            self.call("push", token=preview["token"], consent=True)
        import shutil

        shutil.rmtree(selected)
        self.assertFalse(self.call("record", packages=["chosen"], action="deletion")["pushed"])

    def test_cache_symlink_cannot_be_materialized(self):
        (self.upstream / "packages/example/link").symlink_to("../example/attachment.txt")
        git(self.upstream, "add", "packages")
        git(self.upstream, "commit", "-m", "link")
        git(self.upstream, "push", "origin", "topic")
        with self.assertRaises(ValueError):
            self.call("browse", url=self.url)
        self.assertFalse(self.library.checkout.exists())

    def test_effective_remote_and_multiple_destinations(self):
        self.call("setup", url=self.url)
        checkout = self.library.checkout
        git(self.home, "config", "--global", "url.https://example.org/rewritten/.insteadOf",
            "https://alias.example.org/")
        git(checkout, "remote", "set-url", "origin", "https://alias.example.org/project.git")
        git(checkout, "config", "--add", "remote.origin.pushurl", self.url)
        git(checkout, "config", "--add", "remote.origin.pushurl", "https://example.org/extra.git")
        snapshot = self.call("snapshot")
        self.assertEqual(snapshot["remote"]["fetch_urls"], ["https://example.org/rewritten/project.git"])
        self.assertEqual(snapshot["remote"]["push_urls"], [self.url, "https://example.org/extra.git"])
        with self.assertRaisesRegex(ValueError, "Exactly one"):
            self.call("push_preview")

    def test_setup_does_not_silently_ignore_different_remote(self):
        self.call("setup")
        with self.assertRaisesRegex(ValueError, "existing"):
            self.call("setup", url=self.url)
        self.assertEqual(self.call("snapshot")["remote"]["fetch_urls"], [])

    def test_cache_conditional_rewrite_uses_actual_git_directory(self):
        self.call("setup")
        config = self.home / "conditional"
        git(self.home, "config", "--file", str(config), "url.file:///unsupported/.insteadOf", self.url)
        pattern = str(self.library.root / ".browse") + "/"
        git(self.home, "config", "--global", "includeIf.gitdir:" + pattern + ".path", str(config))
        with self.assertRaisesRegex(ValueError, "credential-bearing"):
            self.call("browse", url=self.url)

    def test_remote_changed_during_push_never_inherits_remembered_approval(self):
        self.call("setup", url=self.url)
        checkout = self.library.checkout
        package(checkout, "selected")
        self.call("record", packages=["selected"], action="capture")
        preview = self.call("push_preview")
        run = self.library.sync.run

        def change_remote_after_push(*arguments, **options):
            result = run(*arguments, **options)
            if arguments[0] == "push":
                git(checkout, "remote", "set-url", "--push", "origin", "https://example.org/new.git")
            return result

        with patch.object(self.library.sync, "run", side_effect=change_remote_after_push):
            result = self.call("push", token=preview["token"], consent=True, remember=True)
        self.assertFalse(result["snapshot"]["remote"]["approved"])
        self.assertFalse(result["snapshot"]["policies"]["auto_push"])
        self.assertTrue(result["pushed"])
        self.assertEqual(result["warning"], "pushed_remote_changed")

    def test_migration_backup_and_selected_names(self):
        self.call("setup")
        package(self.library.root, "legacy")
        package(self.library.root, "jingyan")
        entries = self.call("migration_preview")["packages"]
        self.assertEqual([item["name"] for item in entries], ["legacy"])
        result = self.call("migrate", packages=["legacy"], hashes={"legacy": entries[0]["hash"]})
        self.assertTrue(result["committed"])
        self.assertTrue((Path(result["backup"]) / "legacy" / "SKILL.md").is_file())
        self.assertTrue((self.library.checkout / "legacy" / "SKILL.md").is_file())

    def test_review_legacy_library_package(self):
        source = self.library.root / "library"
        source.mkdir(parents=True)
        manifest = "---\nid: demo\ntitle: Demo\nkind: solution\n---\n"
        (source / "JINGYAN.md").write_text(manifest)
        self.assertTrue(self.call("snapshot")["legacy_available"])
        self.call("setup")
        entry, = self.call("migration_preview")["packages"]
        receipt = self.call("migrate", packages=["library"], hashes={"library": entry["hash"]})
        for parent in (self.library.root / ".library", Path(receipt["backup"])):
            self.assertEqual((parent / "library/JINGYAN.md").read_text(), manifest)

    def test_review_inspect_revokes_persistently(self):
        ready = self.call("setup", url=self.url)
        self.call("approve_remote", fingerprint=ready["remote"]["fingerprint"])
        self.call("configure", auto_push=True, auto_update=True, fingerprint=ready["remote"]["fingerprint"])
        git(self.library.checkout, "remote", "set-url", "origin", "https://example.org/new.git")
        self.assertFalse(self.call("inspect")["remote"]["approved"])
        git(self.library.checkout, "remote", "set-url", "origin", self.url)
        reopened = PersonalLibrary(self.home, trusted_local_remotes={self.url})
        policies = reopened.dispatch("snapshot", {})["policies"]
        self.assertFalse(policies["auto_push"] or policies["auto_update"])

    def test_review_failed_connect_preserves_config_and_refs(self):
        ready = self.call("setup", url=self.url)
        repo = self.library.checkout
        git(repo, "config", "remote.origin.pushurl", self.url)
        self.call("approve_remote", fingerprint=ready["remote"]["fingerprint"])
        self.call("configure", auto_push=True, fingerprint=ready["remote"]["fingerprint"])
        config = (repo / ".git/config").read_bytes()
        refs = git(repo, "show-ref")
        run = self.library.sync.run

        def reject_write(*args, **kwargs):
            if "https://example.org/new.git" in args and args[0] != "ls-remote":
                raise ValueError("simulated configuration failure")
            return run(*args, **kwargs)

        with patch.object(self.library.sync, "run", side_effect=reject_write):
            with self.assertRaises(ValueError):
                self.call("connect", url="https://example.org/new.git")
        self.assertEqual((repo / ".git/config").read_bytes(), config)
        self.assertEqual(git(repo, "show-ref"), refs)
        self.assertFalse(self.call("snapshot")["remote"]["approved"])

    def test_review_origin_changed_during_check(self):
        ready = self.call("setup", url=self.url)
        run = self.library.sync.run

        def switch_after_fetch(*args, **kwargs):
            result = run(*args, **kwargs)
            if args[0] == "fetch":
                git(self.library.checkout, "remote", "set-url", "origin", "https://example.org/new.git")
            return result

        with patch.object(self.library.sync, "run", side_effect=switch_after_fetch):
            with self.assertRaises(ValueError):
                self.call("check", fingerprint=ready["remote"]["fingerprint"])

    def test_review_branch_changed_during_update(self):
        import jingyan_library_browse

        ready = self.call("setup", url=self.url)
        fingerprint = ready["remote"]["fingerprint"]
        git(self.upstream, "commit", "--allow-empty", "-m", "new tip")
        git(self.upstream, "push", "origin", "topic")
        checked = self.call("check", fingerprint=fingerprint)["status"]
        tracked = jingyan_library_browse.tracked_files

        def switch_after_validation(*args):
            result = tracked(*args)
            git(self.library.checkout, "switch", "-c", "other")
            return result

        with patch.object(jingyan_library_browse, "tracked_files", side_effect=switch_after_validation):
            with self.assertRaises(ValueError):
                self.call("update", fingerprint=fingerprint, token=checked["token"])
        self.assertEqual(git(self.library.checkout, "rev-parse", "other"), checked["head"])

    def review_push_race(self, mode):
        self.call("setup", url=self.url)
        repo = self.library.checkout
        server = Path(self.url)
        first = git(repo, "rev-parse", "HEAD")
        git(repo, "commit", "--allow-empty", "-m", "reviewed")
        git(repo, "push", "origin", "topic")
        git(repo, "commit", "--allow-empty", "-m", "outgoing")
        reference = "refs/heads/topic"
        if mode == "create":
            git(server, "update-ref", "-d", reference)
        preview = self.call("push_preview")
        run = self.library.sync.run

        def change_server(*args, **kwargs):
            if args[0] == "push":
                if mode == "delete":
                    git(server, "update-ref", "-d", reference)
                else:
                    git(server, "update-ref", reference, first)
            return run(*args, **kwargs)

        with patch.object(self.library.sync, "run", side_effect=change_server):
            with self.assertRaises(ValueError):
                self.call("push", token=preview["token"], consent=True)
        refs = git(server, "for-each-ref", "--format=%(objectname)", reference)
        self.assertEqual(refs, "" if mode == "delete" else first)

    def test_review_push_rewind(self):
        self.review_push_race("rewind")

    def test_review_push_delete(self):
        self.review_push_race("delete")

    def test_review_push_create(self):
        self.review_push_race("create")

    def test_review_divergent_push_never_invokes_push(self):
        self.call("setup", url=self.url)
        git(self.library.checkout, "commit", "--allow-empty", "-m", "outgoing")
        preview = self.call("push_preview")
        git(self.upstream, "commit", "--allow-empty", "-m", "divergent")
        git(self.upstream, "push", "origin", "topic")
        with patch.object(self.library.sync, "run", wraps=self.library.sync.run) as run:
            with self.assertRaises(ValueError):
                self.call("push", token=preview["token"], consent=True)
        self.assertNotIn("push", [call.args[0] for call in run.call_args_list])

    def review_root_import(self, filename, manifest, expected):
        self.call("setup")
        (self.upstream / filename).write_text(manifest)
        invalid = self.upstream / "invalid"
        invalid.mkdir()
        (invalid / "SKILL.md").write_text("malformed")
        git(self.upstream, "add", ".")
        git(self.upstream, "commit", "-m", "root package")
        git(self.upstream, "push", "origin", "topic")
        listing = self.call("browse", url=self.url)
        entries = {item["path"]: item for item in listing["packages"]}
        self.assertEqual(entries["."]["name"], expected)
        self.assertNotIn("invalid", entries)
        self.call("import", url=self.url, revision=listing["revision"], packages=["."])
        destination = self.library.checkout / expected
        self.assertEqual((destination / filename).read_text(), manifest)
        self.assertEqual((destination / "packages/example/attachment.txt").read_text(), "attachment")

    def test_review_root_skill(self):
        self.review_root_import("SKILL.md", "---\nname: useful\ndescription: Example\n---\n", "useful")

    def test_review_root_jingyan(self):
        manifest = "---\nid: demo\ntitle: Demo\nkind: solution\n---\n"
        self.review_root_import("JINGYAN.md", manifest, "remote")

    def test_review_branch_locked_during_worktree_update(self):
        fingerprint = self.call("setup", url=self.url)["remote"]["fingerprint"]
        (self.upstream / "new-file").write_text("new content")
        git(self.upstream, "add", "new-file")
        git(self.upstream, "commit", "-m", "update")
        git(self.upstream, "push", "origin", "topic")
        checked = self.call("check", fingerprint=fingerprint)["status"]
        checkout = self.library.checkout
        git(checkout, "branch", "other")
        run = self.library.sync.run
        attempts = []

        def change_branch_at_mutation(*args, **kwargs):
            if args[0] in {"merge", "read-tree"}:
                attempts.append(True)
                with self.assertRaises(subprocess.CalledProcessError):
                    git(checkout, "switch", "other")
            return run(*args, **kwargs)

        with patch.object(self.library.sync, "run", side_effect=change_branch_at_mutation):
            self.call("update", fingerprint=fingerprint, token=checked["token"])
        self.assertTrue(attempts)
        self.assertEqual(git(checkout, "rev-parse", "other"), checked["head"])
        self.assertEqual((checkout / "new-file").read_text(), "new content")

    def test_review_head_change_during_check_preserves_work(self):
        ready = self.call("setup", url=self.url)
        checkout = self.library.checkout
        git(self.upstream, "commit", "--allow-empty", "-m", "incoming")
        git(self.upstream, "push", "origin", "topic")
        run = self.library.sync.run

        def local_commit(*args, **kwargs):
            result = run(*args, **kwargs)
            if args[0] == "fetch":
                git(checkout, "commit", "--allow-empty", "-m", "terminal work")
            return result

        with patch.object(self.library.sync, "run", side_effect=local_commit):
            with self.assertRaises(ValueError):
                self.call("check", fingerprint=ready["remote"]["fingerprint"])
        self.assertEqual(git(checkout, "log", "-1", "--format=%s"), "terminal work")
        self.assertEqual(git(checkout, "rev-parse", "origin/topic"), ready["status"]["head"])

    def transaction_outcome(self, outcome):
        from contextlib import contextmanager

        from jingyan_library_sync import LibraryError

        checkout = self.library.checkout
        key = self.call("setup", url=self.url)["remote"]["fingerprint"]
        (self.upstream / "incoming").write_text("remote")
        git(self.upstream, "add", "incoming")
        git(self.upstream, "commit", "-m", "incoming")
        git(self.upstream, "push", "origin", "topic")
        before = self.call("check", fingerprint=key)["status"]
        original = self.library.sync.branch_transaction

        @contextmanager
        def lose_reply(branch, old, new):
            with original(branch, old, new):
                yield
                if new == before["remote_head"] and outcome != "committed":
                    if outcome == "edited":
                        (checkout / "incoming").write_text("terminal edit")
                    raise OSError("aborted before commit")
            if new == before["remote_head"]:
                raise OSError("lost acknowledgement")

        with patch.object(self.library.sync, "branch_transaction", side_effect=lose_reply):
            if outcome == "committed":
                result = self.call("update", fingerprint=key, token=before["token"])
                self.assertEqual(result["status"]["head"], before["remote_head"])
                self.assertFalse(result["status"]["dirty"])
                return
            with self.assertRaises(LibraryError) as failure:
                self.call("update", fingerprint=key, token=before["token"])
        self.assertEqual(git(checkout, "rev-parse", "HEAD"), before["head"])
        if outcome == "edited":
            self.assertEqual(failure.exception.code, "update_recovery_required")
            self.assertEqual((checkout / "incoming").read_text(), "terminal edit")
        else:
            self.assertEqual(failure.exception.code, "update_aborted")
            self.assertFalse((checkout / "incoming").exists())
            self.assertEqual(git(checkout, "status", "--porcelain"), "")

    def test_transaction_confirmed_abort(self):
        self.transaction_outcome("aborted")

    def test_transaction_lost_commit_ack(self):
        self.transaction_outcome("committed")

    def test_transaction_abort_preserves_terminal_edit(self):
        self.transaction_outcome("edited")

    def test_cancellation_before_staging(self):
        self.call("setup", url=self.url)
        checkout = self.library.checkout
        head = git(checkout, "rev-parse", "HEAD")
        package(checkout, "pending")
        from jingyan_library_browse import safe_package

        def validate_then_cancel(source):
            result = safe_package(source)
            self.library.cancelled = lambda: True
            return result

        with patch("jingyan_library_browse.safe_package", side_effect=validate_then_cancel):
            with self.assertRaisesRegex(ValueError, "cancelled"):
                self.call("record", packages=["pending"], action="capture")
        self.assertEqual(git(checkout, "rev-parse", "HEAD"), head)
        self.assertEqual(git(checkout, "diff", "--cached", "--name-only"), "")

    def test_policy_enable_requires_the_reviewed_fingerprint(self):
        old = self.call("setup", url=self.url)["remote"]["fingerprint"]
        self.call("approve_remote", fingerprint=old)
        other = self.call("connect", url="https://example.invalid/other.git")["remote"]["fingerprint"]
        self.call("approve_remote", fingerprint=other)
        for policy in ("auto_push", "auto_update"):
            for arguments in ({policy: True}, {policy: True, "fingerprint": old}):
                with self.assertRaises(ValueError):
                    self.call("configure", **arguments)
            self.assertFalse(self.call("snapshot")["policies"][policy])
            self.assertTrue(self.call("configure", **{policy: True}, fingerprint=other)["policies"][policy])

    def test_cancellation_between_blobs_cleans_materialized_files(self):
        from jingyan_library_sync import LibrarySync

        self.call("setup")
        listing = self.call("browse", url=self.url)
        original = LibrarySync.blob
        written = []

        def cancel_after_blob(sync, repo, blob, dest):
            original(sync, repo, blob, dest)
            self.assertTrue(dest.is_file())
            written.append(dest)
            self.library.cancelled = lambda: True

        with patch.object(LibrarySync, "blob", cancel_after_blob):
            with self.assertRaisesRegex(ValueError, "cancelled"):
                self.call("import", url=self.url, revision=listing["revision"],
                          packages=["packages/example"])
        self.assertEqual(len(written), 1)
        self.assertFalse(written[0].exists())
        self.assertFalse((self.library.checkout / "example").exists())

    def test_cancellation_during_commit_and_explicit_push_keeps_receipts(self):
        ready = self.call("setup", url=self.url)
        self.call("approve_remote", fingerprint=ready["remote"]["fingerprint"])
        self.call("configure", auto_push=True, fingerprint=ready["remote"]["fingerprint"])
        package(self.library.checkout, "selected")
        run = self.library.sync.run
        mutations = []

        def cancel_during_mutation(*args, **kwargs):
            for operation in ("commit", "push"):
                if operation in args:
                    mutations.append(operation)
                    self.library.cancelled = lambda: True
            return run(*args, **kwargs)

        with patch.object(self.library.sync, "run", side_effect=cancel_during_mutation):
            receipt = self.call("record", packages=["selected"], action="capture")
            self.assertTrue(receipt["committed"])
            self.assertFalse(receipt["pushed"])
            self.assertIsNone(receipt["warning"])
            self.library.cancelled = lambda: False
            preview = self.call("push_preview")
            sent = self.call("push", token=preview["token"], consent=True)
            self.assertTrue(sent["pushed"])
            self.assertIsNone(sent["warning"])
        self.assertEqual(mutations, ["commit", "push"])

    @unittest.skipUnless(os.name == "posix", "Native bridge uses the POSIX lock")
    def test_cancellation_real_sigterm_while_waiting_for_lock(self):
        import fcntl
        import json

        scripts = Path(__file__).resolve().parents[1] / "scripts"
        program = """
import fcntl, os, signal, sys
sys.path.insert(0, sys.argv[1])
import jingyan_bridge
original = fcntl.flock
def notify_on_contention(fd, flags):
    try:
        return original(fd, flags)
    except BlockingIOError:
        os.kill(os.getpid(), signal.SIGTERM)
        raise
fcntl.flock = notify_on_contention
jingyan_bridge.main()
"""
        self.library.root.mkdir()
        with self.library.lock.open("ab") as held:
            fcntl.flock(held, fcntl.LOCK_EX)
            request = dict(version=1, home=str(self.home), operation="setup", arguments={})
            reply = subprocess.run([sys.executable, "-I", "-B", "-c", program, str(scripts)],
                                   input=json.dumps(request), capture_output=True, text=True,
                                   timeout=5, check=True)
        self.assertEqual(json.loads(reply.stdout)["error"]["code"], "operation_cancelled")
        self.assertFalse(self.library.checkout.exists())
