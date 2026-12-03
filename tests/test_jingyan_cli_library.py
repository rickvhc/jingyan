import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


script = Path(__file__).resolve().parents[1] / "scripts" / "jingyan.py"


class LibraryCliTests(unittest.TestCase):
    def run_cli(self, *arguments):
        return subprocess.run(
            [sys.executable, "-B", str(script), *arguments],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=10,
        )

    def test_list_excludes_browse_and_supports_canonical_personal_checkout(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            library = home / ".jingyan"
            for relative in (".library/personal", "legacy", ".browse/cached", "jingyan"):
                package = library / relative
                package.mkdir(parents=True)
                if relative == "jingyan":
                    (package / "SKILL.md").write_text(
                        "---\nname: jingyan\ndescription: Management Skill\n---\n", encoding="utf-8",
                    )
                    continue
                (package / "JINGYAN.md").write_text(
                    f"---\nid: {package.name}\ntitle: A reusable example\nkind: solution\n---\n",
                    encoding="utf-8",
                )
            result = self.run_cli("list", "--home", temporary, "--json")
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(
                {package["name"] for package in json.loads(result.stdout)["packages"]},
                {"personal", "legacy"},
            )
            self.assertFalse((library / ".library.lock").exists())

    def test_project_option_cannot_treat_browsing_cache_as_project(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            project = home / ".jingyan/.browse/example/working"
            package = project / "docs/jingyan/cached"
            package.mkdir(parents=True)
            (package / "JINGYAN.md").write_text(
                "---\nid: cached\ntitle: Cached\nkind: solution\n---\n", encoding="utf-8",
            )
            alias = home / "alias"
            alias.symlink_to(project, target_is_directory=True)
            result = self.run_cli("list", "--home", temporary, "--project-root", str(alias), "--json")
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads(result.stdout)["packages"], [])

    def test_list_excludes_symlinked_packages_and_manifests(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            root = home / ".jingyan"
            cached = root / ".browse/example"
            cached.mkdir(parents=True)
            manifest = cached / "JINGYAN.md"
            manifest.write_text("---\nid: cached\ntitle: Cached\nkind: solution\n---\n", encoding="utf-8")
            (root / "linked-package").symlink_to(cached, target_is_directory=True)
            (root / "linked-manifest").mkdir()
            (root / "linked-manifest/JINGYAN.md").symlink_to(manifest)
            audited = """
import pathlib
import runpy
import sys

def require_no_linked_manifest_read(event, arguments):
    if event == "open" and isinstance(arguments[0], str):
        if any(name in arguments[0] for name in ("linked-package", "linked-manifest")):
            raise AssertionError("Discovery attempted to open a linked manifest")

sys.addaudithook(require_no_linked_manifest_read)
sys.argv.pop(0)
sys.path.insert(0, str(pathlib.Path(sys.argv[0]).parent))
runpy.run_path(sys.argv[0], run_name="__main__")
"""
            result = subprocess.run(
                [sys.executable, "-B", "-c", audited, str(script), "list", "--home", temporary, "--json"],
                capture_output=True, text=True, timeout=10,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads(result.stdout)["packages"], [])

    def test_malformed_migration_preview_does_not_trace_back(self):
        with tempfile.TemporaryDirectory() as temporary:
            setup = self.run_cli("library", "setup", "--home", temporary)
            self.assertEqual(setup.returncode, 0, setup.stderr)
            checkout = json.loads(setup.stdout)["checkout"]
            path = Path(temporary) / "preview.json"
            for packages in (1, None, [{"name": [], "hash": "value"}]):
                with self.subTest(packages=packages):
                    preview = dict(checkout=checkout, packages=packages)
                    path.write_text(json.dumps(preview), encoding="utf-8")
                    result = self.run_cli("library", "migrate", "--apply", "--package", "legacy",
                                          "--preview-file", str(path), "--home", temporary)
                    self.assertEqual(result.returncode, 1)
                    self.assertNotIn("Traceback", result.stderr)
                    self.assertIn("Malformed migration preview", result.stderr)

    def test_standalone_list_does_not_write_bytecode_or_metadata(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            runtime = root / "scripts"
            shutil.copytree(script.parent, runtime, ignore=shutil.ignore_patterns("__pycache__"))
            cache = root / "python-cache"
            result = subprocess.run(
                [sys.executable, "-X", f"pycache_prefix={cache}", str(runtime / script.name),
                 "list", "--home", temporary, "--json"],
                capture_output=True, text=True, timeout=10,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse((runtime / "__pycache__").exists())
            self.assertEqual(list(cache.rglob("jingyan*.pyc")), [])
            self.assertFalse((root / ".jingyan").exists())

    def test_noninteractive_missing_selection_fails_before_browse(self):
        for arguments in (("browse",), ("install",)):
            for url in ("https://example.invalid/library.git", "git@example.invalid:owner/library.git"):
                result = self.run_cli(*arguments, url)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("--package", result.stderr)

    def test_status_matches_bridge_after_local_setup(self):
        with tempfile.TemporaryDirectory() as temporary:
            setup = self.run_cli("library", "setup", "--home", temporary)
            self.assertEqual(setup.returncode, 0, setup.stderr)
            status = self.run_cli("library", "status", "--home", temporary)
            self.assertEqual(status.returncode, 0, status.stderr)
            bridge = subprocess.run(
                [sys.executable, "-I", "-S", "-B", str(script.with_name("jingyan_bridge.py"))],
                input=json.dumps(dict(version=1, home=temporary, operation="inspect", arguments={})),
                capture_output=True, text=True, check=True, timeout=10,
            )
            self.assertEqual(json.loads(status.stdout), json.loads(bridge.stdout)["result"])
