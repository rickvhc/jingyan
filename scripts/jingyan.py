#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import sys
import tempfile
from contextlib import contextmanager
from hashlib import sha256
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterator


JINGYAN_KINDS = {"solution", "convention", "failure", "workflow", "template"}
FAILURE_REASON_CONFIDENCE_VALUES = {"confirmed", "probable", "unknown"}
SKILL_NAME_PATTERN = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*$")
CONFIG_VERSION = 1
DEFAULT_CAPTURE_LANGUAGE = "en"
LANGUAGE_TAG_PATTERN = re.compile(
    r"^[A-Za-z]{2,3}"
    r"(?:-[A-Za-z]{4})?"
    r"(?:-(?:[A-Za-z]{2}|[0-9]{3}))?"
    r"(?:-(?:[A-Za-z0-9]{5,8}|[0-9][A-Za-z0-9]{3}))*$"
)
TRANSIENT_NAMES = {".DS_Store", ".git", "__pycache__"}
JINGYAN_RUNTIME_ROOT_NAMES = {
    "CAPTURE.md",
    "INSTALL.md",
    "LICENSE",
    "SKILL.md",
    "agents",
    "assets",
    "references",
    "scripts",
}


@dataclass(frozen=True)
class ResourcePackage:
    kind: str
    name: str
    path: Path


@dataclass(frozen=True)
class InstallResult:
    status: str
    target: Path
    source_hash: str
    backup: Path | None = None


@dataclass(frozen=True)
class CaptureLanguageConfig:
    capture_language: str
    configured: bool
    path: Path


class InstallConflictError(ValueError):
    pass


def _read_frontmatter(manifest: Path) -> dict[str, str]:
    text = manifest.read_text(encoding="utf-8")
    lines = text.splitlines()
    if not lines or lines[0] != "---":
        raise ValueError(f"{manifest.name} must start with YAML front matter")

    try:
        closing_index = lines.index("---", 1)
    except ValueError as error:
        raise ValueError(f"{manifest.name} has unterminated YAML front matter") from error

    values: dict[str, str] = {}
    for line in lines[1:closing_index]:
        if not line or line[0].isspace() or line.lstrip().startswith("#"):
            continue
        if ":" not in line:
            raise ValueError(f"{manifest.name} has invalid front matter line: {line}")
        key, raw_value = line.split(":", 1)
        key = key.strip()
        value = raw_value.strip()
        if value.startswith(('"', "'")) and value.endswith(value[0]) and len(value) >= 2:
            value = value[1:-1]
        values[key] = value
    return values


def _required_scalar(frontmatter: dict[str, str], field: str, manifest: Path) -> str:
    value = frontmatter.get(field, "").strip()
    if not value or value.startswith("[") or value.startswith("{"):
        raise ValueError(f"{manifest.name} requires scalar {field}")
    return value


def validate_package(path: Path) -> ResourcePackage:
    package_path = Path(path)
    if not package_path.is_dir():
        raise ValueError(f"package path is not a directory: {package_path}")

    jingyan_manifest = package_path / "JINGYAN.md"
    skill_manifest = package_path / "SKILL.md"
    manifests = [manifest for manifest in (jingyan_manifest, skill_manifest) if manifest.is_file()]
    if len(manifests) != 1:
        raise ValueError("a resource package must contain exactly one root entrypoint")

    manifest = manifests[0]
    frontmatter = _read_frontmatter(manifest)
    if manifest.name == "SKILL.md":
        name = _required_scalar(frontmatter, "name", manifest)
        _required_scalar(frontmatter, "description", manifest)
        self_source = package_path.resolve() == Path(__file__).resolve().parents[1]
        if name != package_path.name and not self_source:
            raise ValueError("SKILL.md name must match its package directory")
        if not SKILL_NAME_PATTERN.fullmatch(name):
            raise ValueError("SKILL.md name must use lowercase letters, digits, and hyphens")
        return ResourcePackage(kind="skill", name=name, path=package_path)

    _required_scalar(frontmatter, "id", manifest)
    _required_scalar(frontmatter, "title", manifest)
    kind = _required_scalar(frontmatter, "kind", manifest)
    if kind not in JINGYAN_KINDS:
        raise ValueError(f"JINGYAN.md kind must be one of: {', '.join(sorted(JINGYAN_KINDS))}")
    if kind == "failure":
        _required_scalar(frontmatter, "failure_reason", manifest)
        confidence = _required_scalar(frontmatter, "failure_reason_confidence", manifest)
        if confidence not in FAILURE_REASON_CONFIDENCE_VALUES:
            supported = ", ".join(sorted(FAILURE_REASON_CONFIDENCE_VALUES))
            raise ValueError(f"JINGYAN.md has unsupported confidence; use one of: {supported}")
    return ResourcePackage(kind="jingyan", name=package_path.name, path=package_path)


def discover_packages(root: Path) -> list[ResourcePackage]:
    root_path = Path(root)
    if not root_path.is_dir():
        return []

    packages: list[ResourcePackage] = []
    for child in sorted(root_path.iterdir(), key=lambda item: item.name):
        if not child.is_dir() or child.name.startswith("."):
            continue
        try:
            packages.append(validate_package(child))
        except ValueError:
            continue
    return packages


def _load_json_object(path: Path, default: dict[str, Any]) -> dict[str, Any]:
    if not path.exists():
        return default
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise ValueError(f"cannot read valid JSON from {path}") from error
    if not isinstance(value, dict):
        raise ValueError(f"JSON root must be an object: {path}")
    return value


def _atomic_write_json(path: Path, value: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary_path: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            dir=path.parent,
            prefix=f"{path.name}.",
            suffix=".tmp",
            delete=False,
        ) as temporary:
            temporary_path = Path(temporary.name)
            json.dump(value, temporary, ensure_ascii=False, indent=2)
            temporary.write("\n")
            temporary.flush()
            os.fsync(temporary.fileno())
        os.replace(temporary_path, path)
    except Exception:
        if temporary_path is not None:
            temporary_path.unlink(missing_ok=True)
        raise


@contextmanager
def _exclusive_file_lock(path: Path) -> Iterator[None]:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a+b") as lock_file:
        if os.name == "nt":
            import msvcrt

            lock_file.seek(0)
            if not lock_file.read(1):
                lock_file.write(b"\0")
                lock_file.flush()
            lock_file.seek(0)
            msvcrt.locking(lock_file.fileno(), msvcrt.LK_LOCK, 1)
            try:
                yield
            finally:
                lock_file.seek(0)
                msvcrt.locking(lock_file.fileno(), msvcrt.LK_UNLCK, 1)
        else:
            import fcntl

            fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX)
            try:
                yield
            finally:
                fcntl.flock(lock_file.fileno(), fcntl.LOCK_UN)


def _registry_lock_path(registry_path: Path) -> Path:
    return registry_path.with_name(f"{registry_path.name}.lock")


def normalize_language_tag(language: str) -> str:
    if not isinstance(language, str):
        raise ValueError("capture language tag must be a string")
    stripped = language.strip()
    if not LANGUAGE_TAG_PATTERN.fullmatch(stripped):
        raise ValueError(f"invalid capture language tag: {language!r}")

    subtags = stripped.split("-")
    normalized = [subtags[0].lower()]
    for subtag in subtags[1:]:
        if len(subtag) == 4 and subtag.isalpha():
            normalized.append(subtag.title())
        elif len(subtag) == 2 and subtag.isalpha():
            normalized.append(subtag.upper())
        elif len(subtag) == 3 and subtag.isdigit():
            normalized.append(subtag)
        else:
            normalized.append(subtag.lower())
    return "-".join(normalized)


def _capture_config_path(library_root: Path) -> Path:
    return Path(library_root).expanduser().resolve() / ".config.json"


def _load_capture_config(path: Path) -> tuple[dict[str, Any], CaptureLanguageConfig]:
    if path.is_symlink():
        raise ValueError(f"capture configuration cannot be a symbolic link: {path}")

    config = _load_json_object(path, {"version": CONFIG_VERSION})
    if type(config.get("version")) is not int or config["version"] != CONFIG_VERSION:
        raise ValueError(f"unsupported capture configuration: {path}")

    if "capture_language" not in config:
        return config, CaptureLanguageConfig(
            capture_language=DEFAULT_CAPTURE_LANGUAGE,
            configured=False,
            path=path,
        )

    stored_language = config["capture_language"]
    normalized = normalize_language_tag(stored_language)
    if normalized != stored_language:
        raise ValueError(f"capture language tag is not normalized in {path}")
    return config, CaptureLanguageConfig(
        capture_language=stored_language,
        configured=True,
        path=path,
    )


def get_capture_language(library_root: Path) -> CaptureLanguageConfig:
    path = _capture_config_path(library_root)
    _, state = _load_capture_config(path)
    return state


def set_capture_language(library_root: Path, language: str) -> CaptureLanguageConfig:
    normalized = normalize_language_tag(language)
    path = _capture_config_path(library_root)
    with _exclusive_file_lock(_registry_lock_path(path)):
        config, _ = _load_capture_config(path)
        config["capture_language"] = normalized
        _atomic_write_json(path, config)
    return CaptureLanguageConfig(
        capture_language=normalized,
        configured=True,
        path=path,
    )


def reset_capture_language(library_root: Path) -> CaptureLanguageConfig:
    path = _capture_config_path(library_root)
    if path.is_symlink():
        raise ValueError(f"capture configuration cannot be a symbolic link: {path}")
    if not path.exists():
        return CaptureLanguageConfig(
            capture_language=DEFAULT_CAPTURE_LANGUAGE,
            configured=False,
            path=path,
        )

    with _exclusive_file_lock(_registry_lock_path(path)):
        config, _ = _load_capture_config(path)
        config.pop("capture_language", None)
        _atomic_write_json(path, config)
    return CaptureLanguageConfig(
        capture_language=DEFAULT_CAPTURE_LANGUAGE,
        configured=False,
        path=path,
    )


def register_project(project_root: Path, library_root: Path, now: datetime) -> str:
    canonical_project = Path(project_root).expanduser().resolve()
    if not discover_packages(canonical_project / "docs" / "jingyan"):
        return "skipped"
    if now.tzinfo is None or now.utcoffset() is None:
        raise ValueError("now must be timezone-aware")

    registry_path = Path(library_root).expanduser() / ".projects.json"
    with _exclusive_file_lock(_registry_lock_path(registry_path)):
        registry = _load_json_object(registry_path, {"version": 1, "projects": []})
        projects = registry.get("projects")
        if registry.get("version") != 1 or not isinstance(projects, list):
            raise ValueError(f"unsupported project registry: {registry_path}")

        canonical_root = str(canonical_project)
        timestamp = now.isoformat(timespec="seconds")
        updated_projects: list[dict[str, Any]] = []
        found = False
        for entry in projects:
            if not isinstance(entry, dict) or not isinstance(entry.get("root"), str):
                raise ValueError(f"invalid project registry entry: {registry_path}")
            entry_root = str(Path(entry["root"]).expanduser().resolve())
            if entry_root == canonical_root:
                if found:
                    continue
                updated_projects.append(
                    {
                        "name": canonical_project.name,
                        "root": canonical_root,
                        "jingyan": "docs/jingyan",
                        "last_seen_at": timestamp,
                    }
                )
                found = True
            else:
                updated_projects.append(entry)

        if not found:
            updated_projects.append(
                {
                    "name": canonical_project.name,
                    "root": canonical_root,
                    "jingyan": "docs/jingyan",
                    "last_seen_at": timestamp,
                }
            )

        _atomic_write_json(registry_path, {"version": 1, "projects": updated_projects})
        return "refreshed" if found else "registered"


def resolve_target_root(
    agent: str,
    scope: str,
    home: Path,
    project_root: Path | None,
    custom_root: Path | None,
) -> Path:
    if scope not in {"user", "project"}:
        raise ValueError("scope must be user or project")
    if agent == "custom":
        if custom_root is None:
            raise ValueError("custom root is required for a custom Agent")
        return Path(custom_root).expanduser().resolve()
    if agent not in {"codex", "claude-code", "workbuddy", "codebuddy"}:
        raise ValueError(f"unsupported Agent: {agent}")

    if scope == "project":
        if project_root is None:
            raise ValueError("project root is required for project scope")
        base = Path(project_root).expanduser().resolve()
    else:
        base = Path(home).expanduser().resolve()

    relative_roots = {
        "codex": Path(".agents/skills"),
        "claude-code": Path(".claude/skills"),
        "workbuddy": (
            Path(".workbuddy/skills") if scope == "user" else Path(".agents/skills")
        ),
        "codebuddy": Path(".codebuddy/skills"),
    }
    return base / relative_roots[agent]


def _is_transient(path: Path) -> bool:
    return path.name in TRANSIENT_NAMES or path.suffix in {".pyc", ".pyo"}


def _is_jingyan_self_source(root: Path) -> bool:
    return root.resolve() == Path(__file__).resolve().parents[1]


def _iter_tree_files(root: Path, directory: Path | None = None) -> Iterator[Path]:
    current = root if directory is None else directory
    for child in sorted(current.iterdir(), key=lambda item: item.name):
        if (
            current == root
            and _is_jingyan_self_source(root)
            and child.name not in JINGYAN_RUNTIME_ROOT_NAMES
        ):
            continue
        if _is_transient(child):
            continue
        if child.is_symlink():
            raise ValueError(f"Skill packages cannot contain symbolic links: {child}")
        if child.is_dir():
            yield from _iter_tree_files(root, child)
        elif child.is_file():
            yield child
        else:
            raise ValueError(f"unsupported file type in Skill package: {child}")


def _tree_hash(root: Path) -> str:
    digest = sha256()
    for file_path in _iter_tree_files(root):
        relative_path = file_path.relative_to(root).as_posix().encode("utf-8")
        digest.update(relative_path)
        digest.update(b"\0")
        with file_path.open("rb") as source:
            for chunk in iter(lambda: source.read(1024 * 1024), b""):
                digest.update(chunk)
        digest.update(b"\0")
    return digest.hexdigest()


def _copy_tree(source: Path, destination: Path) -> None:
    destination.mkdir(parents=True, exist_ok=True)
    for source_file in _iter_tree_files(source):
        relative_path = source_file.relative_to(source)
        destination_file = destination / relative_path
        destination_file.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source_file, destination_file)


def _next_backup_path(target: Path, now: datetime) -> Path:
    timestamp = now.astimezone(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    candidate = target.with_name(f".{target.name}.backup-{timestamp}")
    counter = 2
    while candidate.exists():
        candidate = target.with_name(f".{target.name}.backup-{timestamp}-{counter}")
        counter += 1
    return candidate


def _prepare_installation_records(path: Path, record: dict[str, str]) -> dict[str, Any]:
    registry = _load_json_object(path, {"version": 1, "installations": []})
    installations = registry.get("installations")
    if registry.get("version") != 1 or not isinstance(installations, list):
        raise ValueError(f"unsupported installation registry: {path}")

    target = record["target"]
    preserved: list[dict[str, Any]] = []
    for entry in installations:
        if not isinstance(entry, dict) or not isinstance(entry.get("target"), str):
            raise ValueError(f"invalid installation registry entry: {path}")
        if str(Path(entry["target"]).expanduser().resolve()) != target:
            preserved.append(entry)
    preserved.append(record)
    return {"version": 1, "installations": preserved}


def _paths_overlap(first: Path, second: Path) -> bool:
    return first == second or first in second.parents or second in first.parents


def install_skill(
    source: Path,
    agent: str,
    scope: str,
    library_root: Path,
    home: Path,
    project_root: Path | None,
    custom_root: Path | None,
    force: bool,
    now: datetime,
) -> InstallResult:
    package = validate_package(Path(source).expanduser().resolve())
    if package.kind != "skill":
        raise ValueError("only a Skill package can be installed")
    if now.tzinfo is None or now.utcoffset() is None:
        raise ValueError("now must be timezone-aware")

    source_path = package.path.resolve()
    target_root = resolve_target_root(agent, scope, home, project_root, custom_root)
    target = target_root / package.name
    if target.is_symlink():
        raise ValueError(f"installation target cannot be a symbolic link: {target}")
    if _paths_overlap(source_path, target):
        raise ValueError("Skill source and installation target paths cannot overlap")

    registry_path = (Path(library_root).expanduser() / ".installations.json").resolve()
    if source_path == registry_path or source_path in registry_path.parents:
        raise ValueError("installation registry cannot be stored inside the Skill source")

    target_root.mkdir(parents=True, exist_ok=True)
    with _exclusive_file_lock(_registry_lock_path(registry_path)):
        target_existed = target.exists()
        if target_existed and not target.is_dir():
            raise InstallConflictError(f"installation target is not a directory: {target}")
        if target.is_symlink():
            raise ValueError(f"installation target cannot be a symbolic link: {target}")

        source_hash_before = _tree_hash(source_path)
        staging = Path(tempfile.mkdtemp(prefix=f".{package.name}.install-", dir=target_root))
        backup: Path | None = None
        try:
            _copy_tree(source_path, staging)
            staging_hash = _tree_hash(staging)
            if staging_hash != source_hash_before or _tree_hash(source_path) != staging_hash:
                raise ValueError("Skill source changed during staging; retry the installation")
            source_hash = staging_hash

            if not target_existed and (target.is_symlink() or target.exists()):
                raise InstallConflictError(f"installation target appeared during installation: {target}")
            if target_existed and (target.is_symlink() or not target.is_dir()):
                raise InstallConflictError(f"installation target changed during installation: {target}")

            target_hash = _tree_hash(target) if target_existed else None
            record = {
                "name": package.name,
                "agent": agent,
                "scope": scope,
                "target": str(target),
                "source": str(source_path),
                "source_hash": source_hash,
                "installed_at": now.isoformat(timespec="seconds"),
            }
            updated_registry = _prepare_installation_records(registry_path, record)

            if target_hash == source_hash:
                if _tree_hash(source_path) != source_hash:
                    raise ValueError("Skill source changed during installation; retry the installation")
                if target.is_symlink() or not target.is_dir() or _tree_hash(target) != source_hash:
                    raise InstallConflictError(f"installation target changed during installation: {target}")
                _atomic_write_json(registry_path, updated_registry)
                return InstallResult(status="unchanged", target=target, source_hash=source_hash)

            if target_existed and not force:
                raise InstallConflictError(f"installation target has different content: {target}")

            if _tree_hash(source_path) != source_hash:
                raise ValueError("Skill source changed during installation; retry the installation")
            if target_existed:
                if target.is_symlink() or not target.is_dir() or _tree_hash(target) != target_hash:
                    raise InstallConflictError(f"installation target changed during installation: {target}")
                backup = _next_backup_path(target, now)
                os.replace(target, backup)
                try:
                    os.replace(staging, target)
                except Exception:
                    os.replace(backup, target)
                    backup = None
                    raise
                status = "updated"
            else:
                if target.is_symlink() or target.exists():
                    raise InstallConflictError(f"installation target appeared during installation: {target}")
                os.replace(staging, target)
                status = "installed"

            _atomic_write_json(registry_path, updated_registry)
            return InstallResult(
                status=status,
                target=target,
                source_hash=source_hash,
                backup=backup,
            )
        finally:
            if staging.exists():
                shutil.rmtree(staging)


def _default_library_root() -> Path:
    return Path.home() / ".jingyan"


def _find_project_root(start: Path) -> Path:
    current = start.expanduser().resolve()
    for candidate in (current, *current.parents):
        if (candidate / ".git").exists():
            return candidate
    return current


def _print_json(value: dict[str, Any]) -> None:
    print(json.dumps(value, ensure_ascii=False, sort_keys=True))


def _capture_language_payload(state: CaptureLanguageConfig) -> dict[str, Any]:
    return {
        "capture_language": state.capture_language,
        "configured": state.configured,
        "path": str(state.path),
    }


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Configure, validate, register, list, and install flat Jingyan resources.",
    )
    commands = parser.add_subparsers(dest="command", required=True)

    config_parser = commands.add_parser(
        "config",
        help="inspect or change Jingyan configuration",
    )
    config_commands = config_parser.add_subparsers(
        dest="config_command",
        required=True,
    )
    config_show_parser = config_commands.add_parser(
        "show",
        help="show the effective capture language",
    )
    config_show_parser.add_argument("--library-root", type=Path)
    config_set_parser = config_commands.add_parser(
        "set-language",
        help="set the language for new Jingyan records",
    )
    config_set_parser.add_argument("language")
    config_set_parser.add_argument("--library-root", type=Path)
    config_reset_parser = config_commands.add_parser(
        "reset-language",
        help="reset the capture language to the unconfigured English fallback",
    )
    config_reset_parser.add_argument("--library-root", type=Path)

    validate_parser = commands.add_parser("validate", help="validate one resource package")
    validate_parser.add_argument("path", type=Path)

    list_parser = commands.add_parser("list", help="list valid direct resource packages")
    list_parser.add_argument("root", type=Path, nargs="?")
    list_parser.add_argument("--json", action="store_true", dest="as_json")

    register_parser = commands.add_parser(
        "register-project",
        help="register a project that contains valid docs/jingyan packages",
    )
    register_parser.add_argument("project_root", type=Path, nargs="?")
    register_parser.add_argument("--library-root", type=Path)

    install_parser = commands.add_parser("install", help="copy a validated Skill to an Agent root")
    install_parser.add_argument("source", type=Path)
    install_parser.add_argument(
        "--agent",
        required=True,
        choices=("codex", "claude-code", "workbuddy", "codebuddy", "custom"),
    )
    install_parser.add_argument("--scope", choices=("user", "project"), default="user")
    install_parser.add_argument("--project-root", type=Path)
    install_parser.add_argument("--target-root", type=Path)
    install_parser.add_argument("--library-root", type=Path)
    install_parser.add_argument("--force", action="store_true")
    return parser


def _run_command(arguments: argparse.Namespace) -> None:
    if arguments.command == "config":
        library_root = arguments.library_root or _default_library_root()
        if arguments.config_command == "show":
            state = get_capture_language(library_root)
        elif arguments.config_command == "set-language":
            state = set_capture_language(library_root, arguments.language)
        elif arguments.config_command == "reset-language":
            state = reset_capture_language(library_root)
        else:
            raise ValueError(f"unsupported config command: {arguments.config_command}")
        _print_json(_capture_language_payload(state))
        return

    if arguments.command == "validate":
        package = validate_package(arguments.path.expanduser().resolve())
        _print_json(
            {
                "kind": package.kind,
                "name": package.name,
                "path": str(package.path.resolve()),
                "status": "valid",
            }
        )
        return

    if arguments.command == "list":
        root = (arguments.root or _default_library_root()).expanduser().resolve()
        packages = discover_packages(root)
        if arguments.as_json:
            _print_json(
                {
                    "packages": [
                        {
                            "kind": package.kind,
                            "name": package.name,
                            "path": str(package.path.resolve()),
                        }
                        for package in packages
                    ],
                    "root": str(root),
                }
            )
        else:
            for package in packages:
                print(f"{package.kind}\t{package.name}\t{package.path.resolve()}")
        return

    if arguments.command == "register-project":
        project = (
            arguments.project_root.expanduser().resolve()
            if arguments.project_root is not None
            else _find_project_root(Path.cwd())
        )
        library_root = arguments.library_root or _default_library_root()
        status = register_project(project, library_root, datetime.now().astimezone())
        _print_json({"project": str(project), "status": status})
        return

    if arguments.command == "install":
        if arguments.agent == "custom" and arguments.target_root is None:
            raise ValueError("--target-root is required for a custom Agent")
        if arguments.agent != "custom" and arguments.target_root is not None:
            raise ValueError("--target-root is only valid for a custom Agent")
        project_root = arguments.project_root
        if arguments.scope == "project" and project_root is None:
            project_root = _find_project_root(Path.cwd())
        result = install_skill(
            source=arguments.source,
            agent=arguments.agent,
            scope=arguments.scope,
            library_root=arguments.library_root or _default_library_root(),
            home=Path.home(),
            project_root=project_root,
            custom_root=arguments.target_root,
            force=arguments.force,
            now=datetime.now().astimezone(),
        )
        _print_json(
            {
                "backup": str(result.backup) if result.backup is not None else None,
                "source_hash": result.source_hash,
                "status": result.status,
                "target": str(result.target),
            }
        )
        return

    raise ValueError(f"unsupported command: {arguments.command}")


def main(argv: list[str] | None = None) -> int:
    parser = _build_parser()
    arguments = parser.parse_args(argv)
    try:
        _run_command(arguments)
    except (OSError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
