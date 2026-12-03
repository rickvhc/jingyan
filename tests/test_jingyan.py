from __future__ import annotations

import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest.mock import patch


REPOSITORY_ROOT = Path(__file__).resolve().parents[1]
JINGYAN_SKILL_ROOT = REPOSITORY_ROOT
JINGYAN_SCRIPT = JINGYAN_SKILL_ROOT / "scripts" / "jingyan.py"

# Match the import path of the executable now that the runtime has focused sibling modules.
sys.path.insert(0, str(JINGYAN_SCRIPT.parent))

module_spec = importlib.util.spec_from_file_location("jingyan_runtime", JINGYAN_SCRIPT)
if module_spec is None or module_spec.loader is None:
    raise RuntimeError(f"cannot load Jingyan runtime: {JINGYAN_SCRIPT}")
jingyan_module = importlib.util.module_from_spec(module_spec)
sys.modules[module_spec.name] = jingyan_module
module_spec.loader.exec_module(jingyan_module)

InstallConflictError = jingyan_module.InstallConflictError
get_capture_language = jingyan_module.get_capture_language
discover_packages = jingyan_module.discover_packages
install_skill = jingyan_module.install_skill
normalize_language_tag = jingyan_module.normalize_language_tag
register_project = jingyan_module.register_project
reset_capture_language = jingyan_module.reset_capture_language
resolve_target_root = jingyan_module.resolve_target_root
set_capture_language = jingyan_module.set_capture_language
validate_package = jingyan_module.validate_package


VALID_JINGYAN = """\
---
id: 6bf96ee7-388f-4b33-a629-b92902202c58
title: Python conventions
kind: convention
---

# Python conventions
"""

VALID_SKILL = """\
---
name: reusable-workflow
description: Use when a reusable workflow is needed.
---

# Reusable workflow
"""


def create_skill(root: Path, script: str = "print('v1')\n") -> Path:
    source = root / "reusable-workflow"
    source.mkdir(parents=True)
    (source / "SKILL.md").write_text(VALID_SKILL, encoding="utf-8")
    scripts = source / "scripts"
    scripts.mkdir()
    (scripts / "run.py").write_text(script, encoding="utf-8")
    transient = source / "__pycache__"
    transient.mkdir()
    (transient / "run.cpython-314.pyc").write_bytes(b"transient")
    (source / ".DS_Store").write_bytes(b"transient")
    return source


class PackageDiscoveryTests(unittest.TestCase):
    def test_validate_package_accepts_only_jingyan_manifest(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            jingyan = root / "python-conventions"
            jingyan.mkdir()
            (jingyan / "JINGYAN.md").write_text(VALID_JINGYAN, encoding="utf-8")

            try:
                validated = validate_package(jingyan)
            except ValueError as error:
                self.fail(f"JINGYAN.md should be accepted: {error}")

            self.assertEqual(validated.kind, "jingyan")

            legacy = root / "legacy-jingyan"
            legacy.mkdir()
            (legacy / "EXPERIENCE.md").write_text(VALID_JINGYAN, encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "exactly one"):
                validate_package(legacy)

    def test_discover_packages_reads_only_direct_non_hidden_children(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            jingyan = root / "python-conventions"
            jingyan.mkdir()
            (jingyan / "JINGYAN.md").write_text(VALID_JINGYAN, encoding="utf-8")

            skill = root / "reusable-workflow"
            skill.mkdir()
            (skill / "SKILL.md").write_text(VALID_SKILL, encoding="utf-8")

            hidden = root / ".hidden"
            hidden.mkdir()
            (hidden / "JINGYAN.md").write_text(VALID_JINGYAN, encoding="utf-8")

            nested = root / "category" / "nested-jingyan"
            nested.mkdir(parents=True)
            (nested / "JINGYAN.md").write_text(VALID_JINGYAN, encoding="utf-8")
            (root / "README.md").write_text("not a package", encoding="utf-8")

            packages = discover_packages(root)

            self.assertEqual(
                [(package.kind, package.name, package.path) for package in packages],
                [
                    ("jingyan", "python-conventions", jingyan),
                    ("skill", "reusable-workflow", skill),
                ],
            )

    def test_validate_package_rejects_both_entrypoints(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            package = Path(directory) / "ambiguous"
            package.mkdir()
            (package / "JINGYAN.md").write_text(VALID_JINGYAN, encoding="utf-8")
            (package / "SKILL.md").write_text(VALID_SKILL, encoding="utf-8")

            with self.assertRaisesRegex(ValueError, "exactly one"):
                validate_package(package)

    def test_validate_skill_requires_matching_name_and_description(self) -> None:
        invalid_manifests = {
            "missing-description": """\
---
name: missing-description
---
""",
            "wrong-name": """\
---
name: another-name
description: Use when testing a mismatch.
---
""",
        }

        for package_name, manifest in invalid_manifests.items():
            with self.subTest(package_name=package_name):
                with tempfile.TemporaryDirectory() as directory:
                    package = Path(directory) / package_name
                    package.mkdir()
                    (package / "SKILL.md").write_text(manifest, encoding="utf-8")

                    with self.assertRaises(ValueError):
                        validate_package(package)

    def test_validate_jingyan_requires_id_title_and_kind(self) -> None:
        invalid_fields = {
            "id": """\
---
title: Missing id
kind: solution
---
""",
            "title": """\
---
id: stable-id
kind: workflow
---
""",
            "kind": """\
---
id: stable-id
title: Invalid kind
kind: note
---
""",
        }

        for field, manifest in invalid_fields.items():
            with self.subTest(field=field):
                with tempfile.TemporaryDirectory() as directory:
                    package = Path(directory) / "jingyan-package"
                    package.mkdir()
                    (package / "JINGYAN.md").write_text(manifest, encoding="utf-8")

                    with self.assertRaisesRegex(ValueError, field):
                        validate_package(package)

    def test_validate_jingyan_accepts_failure_kind(self) -> None:
        manifest = """\
---
id: 18b3991f-b436-4499-8d10-54da94f3e532
title: Route rejected after verification
kind: failure
failure_reason: The requested mode is rejected by the API.
failure_reason_confidence: confirmed
---

# Route rejected after verification
"""

        with tempfile.TemporaryDirectory() as directory:
            package = Path(directory) / "failed-route"
            package.mkdir()
            (package / "JINGYAN.md").write_text(manifest, encoding="utf-8")

            validated = validate_package(package)

            self.assertEqual(validated.kind, "jingyan")

    def test_validate_failure_requires_reason_and_confidence(self) -> None:
        invalid_fields = {
            "failure_reason": """\
---
id: stable-failure-id
title: Missing failure reason
kind: failure
failure_reason_confidence: confirmed
---
""",
            "failure_reason_confidence": """\
---
id: stable-failure-id
title: Missing failure confidence
kind: failure
failure_reason: The API rejected the route.
---
""",
            "unsupported confidence": """\
---
id: stable-failure-id
title: Invalid failure confidence
kind: failure
failure_reason: The API rejected the route.
failure_reason_confidence: maybe
---
""",
        }

        for expected_error, manifest in invalid_fields.items():
            with self.subTest(expected_error=expected_error):
                with tempfile.TemporaryDirectory() as directory:
                    package = Path(directory) / "failed-route"
                    package.mkdir()
                    (package / "JINGYAN.md").write_text(manifest, encoding="utf-8")

                    with self.assertRaisesRegex(ValueError, expected_error):
                        validate_package(package)


class ProjectRegistrationTests(unittest.TestCase):
    def test_register_project_skips_projects_without_valid_packages(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            project = root / "empty-project"
            project.mkdir()
            library = root / "library"
            library.mkdir()
            now = datetime(2026, 8, 7, 10, 30, tzinfo=timezone(timedelta(hours=8)))

            status = register_project(project, library, now)

            self.assertEqual(status, "skipped")
            self.assertFalse((library / ".projects.json").exists())

    def test_register_project_adds_one_canonical_path(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            project = root / "sample-project"
            package = project / "docs" / "jingyan" / "python-conventions"
            package.mkdir(parents=True)
            (package / "JINGYAN.md").write_text(VALID_JINGYAN, encoding="utf-8")
            library = root / "library"
            library.mkdir()
            now = datetime(2026, 8, 7, 10, 30, tzinfo=timezone(timedelta(hours=8)))

            status = register_project(project / ".", library, now)

            self.assertEqual(status, "registered")
            self.assertEqual(
                json.loads((library / ".projects.json").read_text(encoding="utf-8")),
                {
                    "version": 1,
                    "projects": [
                        {
                            "name": "sample-project",
                            "root": str(project.resolve()),
                            "jingyan": "docs/jingyan",
                            "last_seen_at": "2026-08-07T10:30:00+08:00",
                        }
                    ],
                },
            )
            self.assertEqual(list(library.glob(".projects.json.*.tmp")), [])

    def test_register_project_refreshes_last_seen_without_duplicate(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            project = root / "sample-project"
            package = project / "docs" / "jingyan" / "reusable-workflow"
            package.mkdir(parents=True)
            (package / "SKILL.md").write_text(VALID_SKILL, encoding="utf-8")
            library = root / "library"
            library.mkdir()
            registry = {
                "version": 1,
                "projects": [
                    {
                        "name": "missing-peer",
                        "root": str((root / "missing-peer").resolve()),
                        "jingyan": "docs/jingyan",
                        "last_seen_at": "2026-08-01T09:00:00+08:00",
                    }
                ],
            }
            (library / ".projects.json").write_text(
                json.dumps(registry),
                encoding="utf-8",
            )
            first = datetime(2026, 8, 7, 10, 30, tzinfo=timezone(timedelta(hours=8)))
            second = datetime(2026, 8, 7, 11, 45, tzinfo=timezone(timedelta(hours=8)))

            self.assertEqual(register_project(project, library, first), "registered")
            status = register_project(project, library, second)

            self.assertEqual(status, "refreshed")
            saved = json.loads((library / ".projects.json").read_text(encoding="utf-8"))
            self.assertEqual(len(saved["projects"]), 2)
            self.assertEqual(saved["projects"][0]["name"], "missing-peer")
            current = [entry for entry in saved["projects"] if entry["root"] == str(project.resolve())]
            self.assertEqual(len(current), 1)
            self.assertEqual(current[0]["last_seen_at"], "2026-08-07T11:45:00+08:00")


class CaptureLanguageConfigurationTests(unittest.TestCase):
    def test_missing_config_uses_unconfigured_english_without_creating_file(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            library = Path(directory) / "library"

            state = get_capture_language(library)

            self.assertEqual(state.capture_language, "en")
            self.assertFalse(state.configured)
            self.assertEqual(state.path, library.resolve() / ".config.json")
            self.assertFalse(state.path.exists())

    def test_normalize_language_tag_canonicalizes_common_bcp47_forms(self) -> None:
        cases = {
            "en": "en",
            "EN": "en",
            "zh-cn": "zh-CN",
            "pt-br": "pt-BR",
            "sr-latn": "sr-Latn",
            "es-419": "es-419",
            "de-ch-1901": "de-CH-1901",
            "sl-rozaj-biske": "sl-rozaj-biske",
        }

        for value, expected in cases.items():
            with self.subTest(value=value):
                self.assertEqual(normalize_language_tag(value), expected)

    def test_set_language_normalizes_tag_and_preserves_unknown_fields(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            library = Path(directory) / "library"
            library.mkdir()
            config = library / ".config.json"
            config.write_text(
                '{"version": 1, "future": {"enabled": true}}\n',
                encoding="utf-8",
            )

            state = set_capture_language(library, "zh-cn")

            self.assertEqual(state.capture_language, "zh-CN")
            self.assertTrue(state.configured)
            self.assertEqual(
                json.loads(config.read_text(encoding="utf-8")),
                {
                    "version": 1,
                    "capture_language": "zh-CN",
                    "future": {"enabled": True},
                },
            )

    def test_reset_language_preserves_other_configuration(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            library = Path(directory) / "library"
            set_capture_language(library, "ja")
            config = library / ".config.json"
            stored = json.loads(config.read_text(encoding="utf-8"))
            stored["future"] = 7
            config.write_text(json.dumps(stored), encoding="utf-8")

            state = reset_capture_language(library)

            self.assertEqual(state.capture_language, "en")
            self.assertFalse(state.configured)
            self.assertEqual(
                json.loads(config.read_text(encoding="utf-8")),
                {"version": 1, "future": 7},
            )

    def test_invalid_language_does_not_create_or_modify_config(self) -> None:
        invalid_values = (
            "",
            " ",
            "english!",
            "e",
            "en_US",
            "en--US",
            "en-12",
            "en-US-Latn",
            "en-US-GB",
            "en-Latn-Cyrl",
        )

        for value in invalid_values:
            with self.subTest(value=value):
                with tempfile.TemporaryDirectory() as directory:
                    library = Path(directory) / "library"
                    with self.assertRaisesRegex(ValueError, "language tag"):
                        set_capture_language(library, value)
                    self.assertFalse((library / ".config.json").exists())

    def test_invalid_existing_config_is_never_overwritten(self) -> None:
        invalid_documents = (
            b"not-json\n",
            b"[]\n",
            b'{"version": 2, "capture_language": "en"}\n',
            b'{"version": 1, "capture_language": null}\n',
            b'{"version": 1, "capture_language": 7}\n',
            b'{"version": 1, "capture_language": "zh-cn"}\n',
        )

        for original in invalid_documents:
            with self.subTest(original=original):
                with tempfile.TemporaryDirectory() as directory:
                    library = Path(directory) / "library"
                    library.mkdir()
                    config = library / ".config.json"
                    config.write_bytes(original)

                    with self.assertRaises(ValueError):
                        set_capture_language(library, "en")

                    self.assertEqual(config.read_bytes(), original)

    def test_config_symlink_is_rejected_without_touching_target(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            library = root / "library"
            library.mkdir()
            target = root / "outside.json"
            original = b'{"version": 1, "capture_language": "en"}\n'
            target.write_bytes(original)
            (library / ".config.json").symlink_to(target)

            with self.assertRaisesRegex(ValueError, "symbolic link"):
                get_capture_language(library)
            with self.assertRaisesRegex(ValueError, "symbolic link"):
                set_capture_language(library, "zh-CN")
            with self.assertRaisesRegex(ValueError, "symbolic link"):
                reset_capture_language(library)

            self.assertEqual(target.read_bytes(), original)


class SkillInstallationTests(unittest.TestCase):
    def _install(
        self,
        source: Path,
        root: Path,
        *,
        force: bool = False,
        now: datetime | None = None,
    ):
        return install_skill(
            source=source,
            agent="custom",
            scope="user",
            library_root=root / "library",
            home=root / "home",
            project_root=None,
            custom_root=root / "custom-skills",
            force=force,
            now=now or datetime(2026, 8, 7, 10, 30, tzinfo=timezone.utc),
        )

    def test_resolve_target_roots_for_supported_agents(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            home = root / "home"
            project = root / "project"
            custom = root / "portable-skills"

            self.assertEqual(
                resolve_target_root("codex", "user", home, None, None),
                home.resolve() / ".agents" / "skills",
            )
            self.assertEqual(
                resolve_target_root("codex", "project", home, project, None),
                project.resolve() / ".agents" / "skills",
            )
            self.assertEqual(
                resolve_target_root("claude-code", "user", home, None, None),
                home.resolve() / ".claude" / "skills",
            )
            self.assertEqual(
                resolve_target_root("claude-code", "project", home, project, None),
                project.resolve() / ".claude" / "skills",
            )
            self.assertEqual(
                resolve_target_root("workbuddy", "user", home, None, None),
                home.resolve() / ".workbuddy" / "skills",
            )
            self.assertEqual(
                resolve_target_root("workbuddy", "project", home, project, None),
                project.resolve() / ".agents" / "skills",
            )
            self.assertEqual(
                resolve_target_root("codebuddy", "user", home, None, None),
                home.resolve() / ".codebuddy" / "skills",
            )
            self.assertEqual(
                resolve_target_root("codebuddy", "project", home, project, None),
                project.resolve() / ".codebuddy" / "skills",
            )
            self.assertEqual(
                resolve_target_root("custom", "user", home, None, custom),
                custom.resolve(),
            )
            with self.assertRaisesRegex(ValueError, "custom root"):
                resolve_target_root("custom", "user", home, None, None)
            with self.assertRaisesRegex(ValueError, "project root"):
                resolve_target_root("codex", "project", home, None, None)

    def test_install_copies_skill_and_records_hash(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")

            result = self._install(source, root)

            target = root / "custom-skills" / "reusable-workflow"
            self.assertEqual(result.status, "installed")
            self.assertEqual(result.target, target.resolve())
            self.assertEqual((target / "scripts" / "run.py").read_text(encoding="utf-8"), "print('v1')\n")
            self.assertFalse((target / "__pycache__").exists())
            self.assertFalse((target / ".DS_Store").exists())
            records = json.loads((root / "library" / ".installations.json").read_text(encoding="utf-8"))
            self.assertEqual(records["version"], 1)
            self.assertEqual(len(records["installations"]), 1)
            record = records["installations"][0]
            self.assertEqual(record["agent"], "custom")
            self.assertEqual(record["scope"], "user")
            self.assertEqual(record["target"], str(target.resolve()))
            self.assertEqual(record["source"], str(source.resolve()))
            self.assertEqual(record["source_hash"], result.source_hash)
            self.assertEqual(record["installed_at"], "2026-08-07T10:30:00+00:00")

    def test_install_from_repository_root_publishes_only_runtime_files(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            result = self._install(JINGYAN_SKILL_ROOT, root)

            installed_files = {
                path.relative_to(result.target).as_posix()
                for path in result.target.rglob("*")
                if path.is_file()
            }
            self.assertEqual(
                installed_files,
                {
                    "CAPTURE.md",
                    "INSTALL.md",
                    "LICENSE",
                    "SKILL.md",
                    "agents/openai.yaml",
                    "scripts/jingyan",
                    "scripts/jingyan.py",
                    "scripts/jingyan_bridge.py",
                    "scripts/jingyan_cli_library.py",
                    "scripts/jingyan_library.py",
                    "scripts/jingyan_library_browse.py",
                    "scripts/jingyan_library_sync.py",
                    "scripts/jingyan_repository_git.py",
                    "references/repositories.md",
                },
            )

            self.assertEqual(
                (result.target / "LICENSE").read_bytes(),
                (JINGYAN_SKILL_ROOT / "LICENSE").read_bytes(),
            )

    def test_install_preserves_arbitrary_attachments_for_other_skills(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")
            (source / "template.txt").write_text("runtime attachment\n", encoding="utf-8")

            result = self._install(source, root)

            self.assertEqual(
                (result.target / "template.txt").read_text(encoding="utf-8"),
                "runtime attachment\n",
            )

    def test_identical_install_is_idempotent(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")
            first = self._install(source, root)

            second = self._install(
                source,
                root,
                now=datetime(2026, 8, 7, 11, 30, tzinfo=timezone.utc),
            )

            self.assertEqual(first.status, "installed")
            self.assertEqual(second.status, "unchanged")
            self.assertIsNone(second.backup)
            self.assertEqual(list((root / "custom-skills").glob("*.backup-*")), [])
            records = json.loads((root / "library" / ".installations.json").read_text(encoding="utf-8"))
            self.assertEqual(len(records["installations"]), 1)
            self.assertEqual(records["installations"][0]["installed_at"], "2026-08-07T11:30:00+00:00")

    def test_identical_install_detects_extra_target_files(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")
            first = self._install(source, root)
            extra = first.target / "README.md"
            extra.write_text("local target note\n", encoding="utf-8")

            with self.assertRaisesRegex(InstallConflictError, "different content"):
                self._install(source, root)

            self.assertEqual(extra.read_text(encoding="utf-8"), "local target note\n")

    def test_unchanged_install_rechecks_source_after_target_hash(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")
            first = self._install(source, root)
            real_tree_hash = jingyan_module._tree_hash
            changed = False

            def hash_then_change_source(path: Path) -> str:
                nonlocal changed
                result = real_tree_hash(path)
                if Path(path).resolve() == first.target and not changed:
                    (source / "scripts" / "run.py").write_text("print('v2')\n", encoding="utf-8")
                    changed = True
                return result

            with patch.object(jingyan_module, "_tree_hash", side_effect=hash_then_change_source):
                with self.assertRaisesRegex(ValueError, "source changed"):
                    self._install(source, root)

    def test_unchanged_install_rechecks_target_before_recording(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")
            first = self._install(source, root)
            real_tree_hash = jingyan_module._tree_hash
            changed = False

            def hash_then_change_target(path: Path) -> str:
                nonlocal changed
                result = real_tree_hash(path)
                if Path(path).resolve() == first.target and not changed:
                    (first.target / "local.txt").write_text("concurrent edit\n", encoding="utf-8")
                    changed = True
                return result

            with patch.object(jingyan_module, "_tree_hash", side_effect=hash_then_change_target):
                with self.assertRaisesRegex(InstallConflictError, "target changed"):
                    self._install(source, root)

    def test_different_target_refuses_without_force(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")
            self._install(source, root)
            target_script = root / "custom-skills" / "reusable-workflow" / "scripts" / "run.py"
            target_script.write_text("print('locally modified')\n", encoding="utf-8")
            record_before = (root / "library" / ".installations.json").read_bytes()

            with self.assertRaisesRegex(InstallConflictError, "different content"):
                self._install(
                    source,
                    root,
                    now=datetime(2026, 8, 7, 12, 30, tzinfo=timezone.utc),
                )

            self.assertEqual(target_script.read_text(encoding="utf-8"), "print('locally modified')\n")
            self.assertEqual((root / "library" / ".installations.json").read_bytes(), record_before)
            self.assertEqual(list((root / "custom-skills").glob("*.backup-*")), [])

    def test_forced_update_creates_backup_and_updates_record(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")
            first = self._install(source, root)
            (source / "scripts" / "run.py").write_text("print('v2')\n", encoding="utf-8")

            updated = self._install(
                source,
                root,
                force=True,
                now=datetime(2026, 8, 7, 12, 30, tzinfo=timezone.utc),
            )

            self.assertEqual(updated.status, "updated")
            self.assertIsNotNone(updated.backup)
            assert updated.backup is not None
            self.assertTrue(updated.backup.name.startswith(".reusable-workflow.backup-"))
            self.assertEqual(
                (updated.backup / "scripts" / "run.py").read_text(encoding="utf-8"),
                "print('v1')\n",
            )
            self.assertEqual(
                (updated.target / "scripts" / "run.py").read_text(encoding="utf-8"),
                "print('v2')\n",
            )
            self.assertNotEqual(updated.source_hash, first.source_hash)
            records = json.loads((root / "library" / ".installations.json").read_text(encoding="utf-8"))
            self.assertEqual(len(records["installations"]), 1)
            self.assertEqual(records["installations"][0]["source_hash"], updated.source_hash)
            self.assertEqual(records["installations"][0]["installed_at"], "2026-08-07T12:30:00+00:00")

    def test_install_rejects_jingyan_package(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "sources" / "python-conventions"
            source.mkdir(parents=True)
            (source / "JINGYAN.md").write_text(VALID_JINGYAN, encoding="utf-8")

            with self.assertRaisesRegex(ValueError, "Skill"):
                self._install(source, root)

            self.assertFalse((root / "custom-skills").exists())
            self.assertFalse((root / "library" / ".installations.json").exists())

    def test_install_refuses_symlink_target_without_touching_destination(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")
            external = root / "external-target"
            external.mkdir()
            sentinel = external / "keep.txt"
            sentinel.write_text("do not replace\n", encoding="utf-8")
            custom_root = root / "custom-skills"
            custom_root.mkdir()
            target_link = custom_root / "reusable-workflow"
            target_link.symlink_to(external, target_is_directory=True)

            with self.assertRaisesRegex(ValueError, "symbolic link"):
                self._install(source, root, force=True)

            self.assertTrue(target_link.is_symlink())
            self.assertEqual(sentinel.read_text(encoding="utf-8"), "do not replace\n")
            self.assertFalse((root / "library" / ".installations.json").exists())

    def test_install_rejects_source_and_target_path_overlap(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)

            source_with_inner_target = create_skill(root / "inner-case")
            with self.subTest(case="target-inside-source"):
                with patch.object(jingyan_module, "_copy_tree", side_effect=AssertionError("copy reached")):
                    with self.assertRaisesRegex(ValueError, "overlap"):
                        install_skill(
                            source=source_with_inner_target,
                            agent="custom",
                            scope="user",
                            library_root=root / "inner-library",
                            home=root / "home",
                            project_root=None,
                            custom_root=source_with_inner_target / "deployments",
                            force=False,
                            now=datetime(2026, 8, 7, 10, 30, tzinfo=timezone.utc),
                        )

            outer_target_root = root / "outer-target"
            source_inside_target = create_skill(outer_target_root / "reusable-workflow" / "nested")
            with self.subTest(case="source-inside-target"):
                with patch.object(jingyan_module, "_copy_tree", side_effect=AssertionError("copy reached")):
                    with self.assertRaisesRegex(ValueError, "overlap"):
                        install_skill(
                            source=source_inside_target,
                            agent="custom",
                            scope="user",
                            library_root=root / "outer-library",
                            home=root / "home",
                            project_root=None,
                            custom_root=outer_target_root,
                            force=True,
                            now=datetime(2026, 8, 7, 10, 30, tzinfo=timezone.utc),
                        )

    def test_install_refuses_target_that_appears_during_staging(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")
            target = root / "custom-skills" / "reusable-workflow"
            real_copy_tree = jingyan_module._copy_tree

            def copy_then_create_target(copy_source: Path, staging: Path) -> None:
                real_copy_tree(copy_source, staging)
                target.mkdir()
                (target / "keep.txt").write_text("concurrent target\n", encoding="utf-8")

            with patch.object(jingyan_module, "_copy_tree", side_effect=copy_then_create_target):
                with self.assertRaisesRegex(InstallConflictError, "appeared during installation"):
                    self._install(source, root)

            self.assertEqual((target / "keep.txt").read_text(encoding="utf-8"), "concurrent target\n")
            self.assertEqual(list((root / "custom-skills").glob("*.backup-*")), [])
            self.assertFalse((root / "library" / ".installations.json").exists())

    def test_install_refuses_staging_content_that_does_not_match_source_hash(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")
            real_copy_tree = jingyan_module._copy_tree

            def copy_then_change_staging(copy_source: Path, staging: Path) -> None:
                real_copy_tree(copy_source, staging)
                (staging / "scripts" / "run.py").write_text("changed during copy\n", encoding="utf-8")

            with patch.object(jingyan_module, "_copy_tree", side_effect=copy_then_change_staging):
                with self.assertRaisesRegex(ValueError, "changed during staging"):
                    self._install(source, root)

            self.assertFalse((root / "custom-skills" / "reusable-workflow").exists())
            self.assertFalse((root / "library" / ".installations.json").exists())


class CliIntegrationTests(unittest.TestCase):
    def _run_cli(self, root: Path, *arguments: str) -> subprocess.CompletedProcess[str]:
        environment = os.environ.copy()
        environment["HOME"] = str(root / "home")
        return subprocess.run(
            [sys.executable, str(JINGYAN_SCRIPT), *arguments],
            cwd=root,
            env=environment,
            text=True,
            capture_output=True,
            check=False,
        )

    def test_cli_config_show_does_not_create_missing_config(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            library = root / "custom-library"

            result = self._run_cli(
                root,
                "config",
                "show",
                "--library-root",
                str(library),
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(
                json.loads(result.stdout),
                {
                    "capture_language": "en",
                    "configured": False,
                    "path": str((library / ".config.json").resolve()),
                },
            )
            self.assertFalse((library / ".config.json").exists())

    def test_cli_config_set_show_and_reset_language(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            library = root / "custom-library"

            set_result = self._run_cli(
                root,
                "config",
                "set-language",
                "zh-cn",
                "--library-root",
                str(library),
            )
            show_result = self._run_cli(
                root,
                "config",
                "show",
                "--library-root",
                str(library),
            )
            reset_result = self._run_cli(
                root,
                "config",
                "reset-language",
                "--library-root",
                str(library),
            )

            self.assertEqual(set_result.returncode, 0, set_result.stderr)
            self.assertEqual(
                json.loads(set_result.stdout),
                {
                    "capture_language": "zh-CN",
                    "configured": True,
                    "path": str((library / ".config.json").resolve()),
                },
            )
            self.assertEqual(show_result.returncode, 0, show_result.stderr)
            self.assertTrue(json.loads(show_result.stdout)["configured"])
            self.assertEqual(reset_result.returncode, 0, reset_result.stderr)
            self.assertEqual(
                json.loads(reset_result.stdout),
                {
                    "capture_language": "en",
                    "configured": False,
                    "path": str((library / ".config.json").resolve()),
                },
            )

    def test_cli_config_set_rejects_invalid_language_without_writing(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            library = root / "custom-library"

            result = self._run_cli(
                root,
                "config",
                "set-language",
                "not_a_tag",
                "--library-root",
                str(library),
            )

            self.assertEqual(result.returncode, 1)
            self.assertIn("invalid capture language tag", result.stderr)
            self.assertFalse((library / ".config.json").exists())

    def test_concurrent_config_updates_leave_one_complete_value(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            library = root / "library"
            environment = os.environ.copy()
            languages = ("en", "zh-cn", "pt-br", "sr-latn", "ja", "de", "fr", "es-419")
            expected = {normalize_language_tag(language) for language in languages}
            processes = [
                subprocess.Popen(
                    [
                        sys.executable,
                        str(JINGYAN_SCRIPT),
                        "config",
                        "set-language",
                        language,
                        "--library-root",
                        str(library),
                    ],
                    cwd=root,
                    env=environment,
                    text=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                )
                for language in languages
            ]

            completed = [
                process.communicate(timeout=30) + (process.returncode,)
                for process in processes
            ]

            self.assertTrue(
                all(returncode == 0 for _, _, returncode in completed),
                completed,
            )
            stored = json.loads((library / ".config.json").read_text(encoding="utf-8"))
            self.assertEqual(stored["version"], 1)
            self.assertIn(stored["capture_language"], expected)
            self.assertEqual(list(library.glob(".config.json.*.tmp")), [])

    def test_cli_validate_reports_package_as_json(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")

            result = self._run_cli(root, "validate", str(source))

            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(
                json.loads(result.stdout),
                {
                    "kind": "skill",
                    "name": "reusable-workflow",
                    "path": str(source.resolve()),
                    "status": "valid",
                },
            )

    def test_cli_list_json_reads_flat_global_library(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            library = root / "home" / ".jingyan"
            jingyan = library / "python-conventions"
            jingyan.mkdir(parents=True)
            (jingyan / "JINGYAN.md").write_text(VALID_JINGYAN, encoding="utf-8")
            skill = library / "reusable-workflow"
            skill.mkdir()
            (skill / "SKILL.md").write_text(VALID_SKILL, encoding="utf-8")

            result = self._run_cli(root, "list", "--json")

            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(
                json.loads(result.stdout),
                {
                    "packages": [
                        {
                            "kind": "jingyan",
                            "name": "python-conventions",
                            "path": str(jingyan.resolve()),
                            "id": "global:python-conventions",
                            "source_id": "global",
                        },
                        {
                            "kind": "skill",
                            "name": "reusable-workflow",
                            "path": str(skill.resolve()),
                            "id": "global:reusable-workflow",
                            "source_id": "global",
                        },
                    ],
                    "root": str(library.resolve()),
                },
            )

    def test_cli_register_project_writes_global_registry(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            project = root / "project"
            package = project / "docs" / "jingyan" / "python-conventions"
            package.mkdir(parents=True)
            (package / "JINGYAN.md").write_text(VALID_JINGYAN, encoding="utf-8")

            result = self._run_cli(root, "register-project", str(project))

            self.assertEqual(result.returncode, 0, result.stderr)
            payload = json.loads(result.stdout)
            self.assertEqual(payload, {"project": str(project.resolve()), "status": "registered"})
            registry = root / "home" / ".jingyan" / ".projects.json"
            self.assertEqual(json.loads(registry.read_text(encoding="utf-8"))["projects"][0]["root"], str(project.resolve()))

    def test_cli_install_custom_root_copies_and_records(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")
            custom_root = root / "custom-skills"

            result = self._run_cli(
                root,
                "install",
                str(source),
                "--agent",
                "custom",
                "--target-root",
                str(custom_root),
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            payload = json.loads(result.stdout)
            self.assertEqual(payload["status"], "installed")
            self.assertEqual(payload["target"], str((custom_root / "reusable-workflow").resolve()))
            self.assertEqual(len(payload["source_hash"]), 64)
            self.assertIsNone(payload["backup"])
            self.assertTrue((custom_root / "reusable-workflow" / "SKILL.md").is_file())
            records = root / "home" / ".jingyan" / ".installations.json"
            self.assertEqual(json.loads(records.read_text(encoding="utf-8"))["installations"][0]["target"], payload["target"])

    def test_self_install_excludes_every_undeclared_root_entry(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "jingyan"
            source.mkdir()
            (source / "SKILL.md").write_text(
                VALID_SKILL.replace("reusable-workflow", "jingyan"),
                encoding="utf-8",
            )
            (source / "CAPTURE.md").write_text("capture\n", encoding="utf-8")
            (source / "INSTALL.md").write_text("install\n", encoding="utf-8")
            license_contents = "MIT License\nCopyright (c) Test contributors\n"
            (source / "LICENSE").write_text(license_contents, encoding="utf-8")
            scripts = source / "scripts"
            scripts.mkdir()
            (scripts / "jingyan.py").write_bytes(JINGYAN_SCRIPT.read_bytes())
            repository_helpers = (
                "jingyan", "jingyan_bridge.py", "jingyan_cli_library.py", "jingyan_library.py",
                "jingyan_library_browse.py", "jingyan_library_sync.py", "jingyan_repository_git.py",
            )
            for name in repository_helpers:
                (scripts / name).write_bytes((JINGYAN_SCRIPT.parent / name).read_bytes())
            agents = source / "agents"
            agents.mkdir()
            (agents / "openai.yaml").write_text("interface: {}\n", encoding="utf-8")
            (source / ".env").write_text("SECRET=do-not-copy\n", encoding="utf-8")
            (source / "release-notes.txt").write_text("repository only\n", encoding="utf-8")
            plugin = source / ".codex-plugin"
            plugin.mkdir()
            (plugin / "plugin.json").write_text("{}\n", encoding="utf-8")
            custom_root = root / "skills"

            completed = subprocess.run(
                [
                    sys.executable,
                    "-B",
                    str(scripts / "jingyan.py"),
                    "install",
                    str(source),
                    "--agent",
                    "custom",
                    "--target-root",
                    str(custom_root),
                    "--library-root",
                    str(root / "library"),
                ],
                text=True,
                env=dict(os.environ, HOME=str(root / "home")),
                capture_output=True,
                check=False,
            )

            self.assertEqual(completed.returncode, 0, completed.stderr)
            target = custom_root / "jingyan"
            installed_files = {
                path.relative_to(target).as_posix()
                for path in target.rglob("*")
                if path.is_file()
            }
            self.assertEqual(
                installed_files,
                {
                    "CAPTURE.md",
                    "INSTALL.md",
                    "LICENSE",
                    "SKILL.md",
                    "agents/openai.yaml",
                    "scripts/jingyan",
                    "scripts/jingyan.py",
                    "scripts/jingyan_bridge.py",
                    "scripts/jingyan_cli_library.py",
                    "scripts/jingyan_library.py",
                    "scripts/jingyan_library_browse.py",
                    "scripts/jingyan_library_sync.py",
                    "scripts/jingyan_repository_git.py",
                },
            )
            self.assertEqual((target / "LICENSE").read_text(encoding="utf-8"), license_contents)

    def test_concurrent_cli_installs_preserve_every_record(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")
            assets = source / "assets"
            assets.mkdir()
            (assets / "payload.bin").write_bytes(b"x" * (1024 * 1024))
            library = root / "library"
            environment = os.environ.copy()
            environment["HOME"] = str(root / "home")
            processes = []
            expected_targets = set()
            for index in range(8):
                custom_root = root / f"custom-{index}"
                expected_targets.add(str((custom_root / "reusable-workflow").resolve()))
                processes.append(
                    subprocess.Popen(
                        [
                            sys.executable,
                            str(JINGYAN_SCRIPT),
                            "install",
                            str(source),
                            "--agent",
                            "custom",
                            "--target-root",
                            str(custom_root),
                            "--library-root",
                            str(library),
                        ],
                        cwd=root,
                        env=environment,
                        text=True,
                        stdout=subprocess.PIPE,
                        stderr=subprocess.PIPE,
                    )
                )

            completed = [process.communicate(timeout=30) + (process.returncode,) for process in processes]

            self.assertTrue(all(returncode == 0 for _, _, returncode in completed), completed)
            records = json.loads((library / ".installations.json").read_text(encoding="utf-8"))
            actual_targets = {entry["target"] for entry in records["installations"]}
            self.assertEqual(actual_targets, expected_targets)

    def test_concurrent_project_registration_preserves_every_project(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            library = root / "library"
            library.mkdir()
            seed_projects = [
                {
                    "name": f"seed-{index}",
                    "root": str((root / f"seed-{index}").resolve()),
                    "jingyan": "docs/jingyan",
                    "last_seen_at": "2026-08-01T09:00:00+08:00",
                }
                for index in range(1000)
            ]
            (library / ".projects.json").write_text(
                json.dumps({"version": 1, "projects": seed_projects}),
                encoding="utf-8",
            )
            environment = os.environ.copy()
            processes = []
            expected_roots = set()
            for index in range(8):
                project = root / f"project-{index}"
                package = project / "docs" / "jingyan" / "python-conventions"
                package.mkdir(parents=True)
                (package / "JINGYAN.md").write_text(VALID_JINGYAN, encoding="utf-8")
                expected_roots.add(str(project.resolve()))
                processes.append(
                    subprocess.Popen(
                        [
                            sys.executable,
                            str(JINGYAN_SCRIPT),
                            "register-project",
                            str(project),
                            "--library-root",
                            str(library),
                        ],
                        cwd=root,
                        env=environment,
                        text=True,
                        stdout=subprocess.PIPE,
                        stderr=subprocess.PIPE,
                    )
                )

            completed = [process.communicate(timeout=30) + (process.returncode,) for process in processes]

            self.assertTrue(all(returncode == 0 for _, _, returncode in completed), completed)
            registry = json.loads((library / ".projects.json").read_text(encoding="utf-8"))
            actual_roots = {entry["root"] for entry in registry["projects"]}
            self.assertTrue(expected_roots.issubset(actual_roots))
            self.assertEqual(len(registry["projects"]), len(seed_projects) + len(expected_roots))

    def test_cli_install_workbuddy_user_scope_copies_and_records(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")

            result = self._run_cli(
                root,
                "install",
                str(source),
                "--agent",
                "workbuddy",
                "--scope",
                "user",
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            target = root / "home" / ".workbuddy" / "skills" / "reusable-workflow"
            self.assertTrue((target / "SKILL.md").is_file())
            records = json.loads(
                (root / "home" / ".jingyan" / ".installations.json").read_text(
                    encoding="utf-8"
                )
            )
            self.assertEqual(records["installations"][0]["agent"], "workbuddy")
            self.assertEqual(records["installations"][0]["target"], str(target.resolve()))

    def test_cli_install_conflict_returns_nonzero_without_overwrite(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = create_skill(root / "sources")
            custom_root = root / "custom-skills"
            target = create_skill(custom_root, script="print('target edit')\n")

            result = self._run_cli(
                root,
                "install",
                str(source),
                "--agent",
                "custom",
                "--target-root",
                str(custom_root),
            )

            self.assertEqual(result.returncode, 1)
            self.assertIn("different content", result.stderr)
            self.assertEqual(
                (target / "scripts" / "run.py").read_text(encoding="utf-8"),
                "print('target edit')\n",
            )
            self.assertEqual(list(custom_root.glob("*.backup-*")), [])


if __name__ == "__main__":
    unittest.main()
