from __future__ import annotations

import json
import plistlib
import subprocess
import sys
import unittest
from pathlib import Path


REPOSITORY_ROOT = Path(__file__).resolve().parents[1]
SKILL_ROOT = REPOSITORY_ROOT
JINGYAN_SCRIPT = SKILL_ROOT / "scripts" / "jingyan.py"
PLUGIN_METADATA = (
    REPOSITORY_ROOT / ".agents" / "plugins" / "marketplace.json",
    REPOSITORY_ROOT / ".claude-plugin" / "marketplace.json",
    REPOSITORY_ROOT / ".codex-plugin" / "plugin.json",
    REPOSITORY_ROOT / ".claude-plugin" / "plugin.json",
    REPOSITORY_ROOT / ".workbuddy-plugin" / "plugin.json",
)


class RepositoryLayoutTests(unittest.TestCase):
    def test_repository_root_is_the_only_runtime_skill(self) -> None:
        manifests = sorted(
            path.relative_to(REPOSITORY_ROOT).as_posix()
            for path in REPOSITORY_ROOT.rglob("SKILL.md")
            if not self._is_generated_or_reference(path)
        )

        self.assertEqual(manifests, ["SKILL.md"])

    @staticmethod
    def _is_generated_or_reference(path: Path) -> bool:
        relative_parts = path.relative_to(REPOSITORY_ROOT).parts
        return (
            relative_parts[0] in {".build", "dist"}
            or relative_parts[:2] == ("docs", "superpowers")
        )

    def test_repository_has_no_plugin_distribution_metadata(self) -> None:
        present = [path.relative_to(REPOSITORY_ROOT).as_posix() for path in PLUGIN_METADATA if path.exists()]

        self.assertEqual(present, [])

    def test_root_skill_validates_through_real_cli(self) -> None:
        completed = subprocess.run(
            [
                sys.executable,
                "-B",
                str(JINGYAN_SCRIPT),
                "validate",
                str(SKILL_ROOT),
            ],
            text=True,
            capture_output=True,
            check=False,
        )

        self.assertEqual(completed.returncode, 0, completed.stderr)
        self.assertEqual(json.loads(completed.stdout)["name"], "jingyan")

    def test_root_skill_has_codex_ui_metadata(self) -> None:
        metadata = SKILL_ROOT / "agents" / "openai.yaml"

        self.assertTrue(metadata.is_file())
        contents = metadata.read_text(encoding="utf-8")
        self.assertIn('display_name: "Jingyan"', contents)
        self.assertIn("$jingyan", contents)

    def test_runtime_guides_use_the_same_jingyan_library_roots(self) -> None:
        for name in ("SKILL.md", "CAPTURE.md", "INSTALL.md", "README.md"):
            with self.subTest(document=name):
                contents = (SKILL_ROOT / name).read_text(encoding="utf-8")
                self.assertIn("~/.jingyan", contents)
                self.assertIn("docs/jingyan/", contents)
                self.assertNotIn(".experiences", contents)
                self.assertNotIn("docs/experiences", contents)

    def test_runtime_files_are_owned_by_the_root_skill(self) -> None:
        runtime_files = (
            SKILL_ROOT / "SKILL.md",
            SKILL_ROOT / "CAPTURE.md",
            SKILL_ROOT / "INSTALL.md",
            SKILL_ROOT / "agents" / "openai.yaml",
            SKILL_ROOT / "scripts" / "jingyan.py",
        )

        self.assertTrue(all(path.is_file() for path in runtime_files))

    def test_skill_defines_staged_correct_then_failure_retrieval(self) -> None:
        contents = (SKILL_ROOT / "SKILL.md").read_text(encoding="utf-8")
        required_headings = (
            "### First attempt: use proven Jingyan",
            "### No proven Jingyan: exclude failed routes",
            "### User-confirmed retry after an unsatisfactory result",
        )

        positions = [contents.index(heading) for heading in required_headings]

        self.assertEqual(positions, sorted(positions))
        self.assertIn("Never execute a failure Jingyan entry", contents)
        self.assertIn("ask the user whether to try another method", contents)
        self.assertIn("Correct pass", contents)
        self.assertIn("Failure pass", contents)
        self.assertIn("Do not run one combined content search", contents)
        self.assertNotIn("-g JINGYAN.md -g SKILL.md", contents)

    def test_capture_requires_failure_reason_and_uncertainty(self) -> None:
        contents = (SKILL_ROOT / "CAPTURE.md").read_text(encoding="utf-8")

        self.assertIn("`failure`: a verified failed route", contents)
        self.assertIn("## Why it failed", contents)
        self.assertIn("## Failure reason confidence", contents)
        self.assertIn("resolved_by: []", contents)
        self.assertIn("ask the user to judge", contents)

    def test_capture_supports_summarizing_current_failure_round(self) -> None:
        skill_contents = (SKILL_ROOT / "SKILL.md").read_text(encoding="utf-8")
        capture_contents = (SKILL_ROOT / "CAPTURE.md").read_text(encoding="utf-8")

        self.assertIn("summarize this attempt's failure experience", skill_contents)
        self.assertIn("## Summarize this attempt or round of failures", capture_contents)
        self.assertIn("Do not claim that a skipped route failed in the current round", capture_contents)

    def test_jingyan_resources_are_read_only_without_explicit_write_authorization(self) -> None:
        skill_contents = (SKILL_ROOT / "SKILL.md").read_text(encoding="utf-8")
        capture_contents = (SKILL_ROOT / "CAPTURE.md").read_text(encoding="utf-8")

        self.assertIn("Jingyan resources are read-only by default", skill_contents)
        self.assertIn(
            "Only an explicit request to summarize the current work into Jingyan authorizes creation",
            skill_contents,
        )
        self.assertIn(
            "A generic request to summarize authorizes only a response in the current conversation",
            skill_contents,
        )
        self.assertIn(
            "Success, failure, feedback, retry approval, and finding a matching resource do not authorize",
            skill_contents,
        )
        self.assertIn("Stop before writing unless the current request explicitly authorizes", capture_contents)

    def test_english_ui_uses_jingyan_as_the_resource_name(self) -> None:
        localization = (
            REPOSITORY_ROOT / "installer" / "macos" / "Resources" / "en.lproj"
            / "Localizable.strings"
        ).read_text(encoding="utf-8")

        self.assertIn('"library.type.jingyan" = "Jingyan";', localization)
        self.assertNotIn('"library.type.jingyan" = "Lesson";', localization)

    def test_readme_documents_failure_jingyan_in_both_languages(self) -> None:
        contents = (REPOSITORY_ROOT / "README.md").read_text(encoding="utf-8")

        self.assertIn("先搜索正确经验", contents)
        self.assertIn("`kind: failure`", contents)
        self.assertIn("Searches proven Jingyan entries first", contents)
        self.assertIn("failure-reason confidence", contents)

    def test_readme_documents_the_zip_import_export_contract_in_both_languages(self) -> None:
        contents = (REPOSITORY_ROOT / "README.md").read_text(encoding="utf-8")

        self.assertIn("导入入口始终选择一个 ZIP 文件", contents)
        self.assertIn("单个资源会解压为一个资源包文件夹", contents)
        self.assertIn("Import always accepts one ZIP file", contents)
        self.assertIn("one top-level package folder", contents)

    def test_macos_dmg_name_identifies_universal_architecture(self) -> None:
        contents = (
            REPOSITORY_ROOT / "installer" / "macos" / "scripts" / "build-dmg.sh"
        ).read_text(encoding="utf-8")

        self.assertIn('DMG="$REPO_ROOT/dist/Jingyan-$VERSION-macOS-universal.dmg"', contents)
        self.assertIn("Print :CFBundleShortVersionString", contents)
        self.assertIn("installer/macos/Resources/Info.plist", contents)
        self.assertNotIn("Jingyan-macOS-universal.dmg", contents)
        self.assertNotIn("Jingyan-macOS.dmg", contents)

    def test_macos_dmg_verifies_both_architectures_before_packaging(self) -> None:
        contents = (
            REPOSITORY_ROOT / "installer" / "macos" / "scripts" / "build-dmg.sh"
        ).read_text(encoding="utf-8")
        verification = 'lipo -archs "$APP/Contents/MacOS/JingyanInstallerApp"'

        self.assertIn(verification, contents)
        self.assertLess(contents.index('bash "$SCRIPT_DIR/build-app.sh"'), contents.index(verification))
        self.assertLess(contents.index(verification), contents.index("hdiutil create"))
        self.assertIn('[[ " $architectures " == *" arm64 "* && " $architectures " == *" x86_64 "* ]]', contents)

    def test_distribution_guides_use_universal_dmg_name(self) -> None:
        manifest = REPOSITORY_ROOT / "installer" / "macos" / "Resources" / "Info.plist"
        version = plistlib.loads(manifest.read_bytes())["CFBundleShortVersionString"]
        for name in ("README.md", "CONTRIBUTING.md", "INSTALL.md"):
            with self.subTest(document=name):
                contents = (REPOSITORY_ROOT / name).read_text(encoding="utf-8")
                self.assertIn(f"Jingyan-{version}-macOS-universal.dmg", contents)
                self.assertNotIn("Jingyan-macOS-universal.dmg", contents)
                self.assertNotIn("Jingyan-macOS.dmg", contents)


if __name__ == "__main__":
    unittest.main()
