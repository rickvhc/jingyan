"""Browse Git blobs as data; import selected packages in one local transaction."""
from contextlib import contextmanager
import re
import shutil
import tempfile
import unicodedata
import uuid
from pathlib import Path, PureWindowsPath

from jingyan import _atomic_write_json, _read_frontmatter, validate_package
from jingyan_library_sync import LibraryError, LibrarySync, digest
from jingyan_repository_git import tree_fingerprint, validate_package_name, validate_path, validate_tree


def invalid():
    return LibraryError("unsafe_package", "Unsafe or invalid package contents.")


def safe_part(part):
    normal = unicodedata.normalize("NFKC", part).casefold()
    if (not part or normal in {".", "..", ".git", ".gitmodules", "git~1", ".git~1"}
            or any(unicodedata.category(char).startswith("C") for char in part)
            or any(char in '<>:"\\|?*' for char in part) or part.endswith((".", " "))
            or PureWindowsPath(part).is_reserved()):
        raise invalid()


def checked_names(names):
    if not isinstance(names, list) or not names or len(set(names)) != len(names):
        raise invalid()
    for name in names:
        validate_package_name(name)
        safe_part(name)
    return names


def safe_package(package):
    validate_tree(package)
    for child in package.rglob("*"):
        safe_part(child.name)
    return validate_package(package)


def tracked_files(sync, repository, revision):
    listing = sync.run("ls-tree", "-r", "-l", "-z", revision, directory=repository)
    files = {}
    total = 0
    aliases = {}
    for entry in listing.rstrip("\0").split("\0") if listing else []:
        header, name = entry.split("\t", 1)
        mode, kind, object_id, size = header.split()
        if (mode not in {"100644", "100755"} or kind != "blob"
                or not re.fullmatch("[a-f0-9]{40,64}", object_id)):
            raise invalid()
        parts = name.split("/")
        for index, part in enumerate(parts):
            safe_part(part)
            path = "/".join(parts[:index + 1])
            alias = unicodedata.normalize("NFC", path).casefold()
            if aliases.setdefault(alias, path) != path:
                raise invalid()
        total += int(size)
        if int(size) > 32 * 1024 ** 2 or total > 256 * 1024 ** 2 or len(files) >= 10000:
            raise LibraryError("browse_limit", "Repository exceeds supported package size.")
        files[name] = (mode, object_id)
    return files


def install_selected(library, prepared, expected, action):
    if set(expected) - set(prepared):
        raise invalid()
    with tempfile.TemporaryDirectory(dir=library.root) as temporary:
        saved = Path(temporary)
        installed = []
        replaced = []
        try:
            for name, source in prepared.items():
                dest = library.checkout / name
                validate_path(dest, library.home)
                if dest.exists():
                    safe_package(dest)
                    if not expected.get(name) or tree_fingerprint(dest) != expected[name]:
                        raise LibraryError("import_conflict", "Review the current destination hash.")
                    if not installed and action != "migration":
                        library.checkpoint()
                    dest.rename(saved / name)
                    replaced.append(name)
                elif name in expected:
                    raise LibraryError("stale_snapshot", "The selected destination changed.")
                elif not installed and action != "migration":
                    library.checkpoint()
                source.rename(dest)
                installed.append(name)
            return library._record(list(prepared), action, allow_auto=not replaced)
        except BaseException:
            for name in reversed(installed):
                (library.checkout / name).rename(prepared[name])
            for name in reversed(replaced):
                (saved / name).rename(library.checkout / name)
            raise


class ExternalPackages:
    def __init__(self, library, url):
        self.library = library
        self.url = library.sync.endpoint(url)
        self.cache = library.root / ".browse" / digest(url)
        validate_path(self.cache, library.home)
        self.sync = LibrarySync(self.cache, library.sync.git, library.sync.trusted)

    def refresh(self):
        self.library.sync.effective(self.url)
        self.library.checkpoint()
        self.cache.parent.mkdir(parents=True, exist_ok=True)
        if not self.cache.exists():
            with tempfile.TemporaryDirectory(dir=self.cache.parent) as temporary:
                checkout = Path(temporary) / "cache"
                self.sync.run("init", "--template=", str(checkout), directory=self.cache.parent)
                checkout.rename(self.cache)
        self.sync.verify()
        self.sync.effective(self.url)
        self.library.checkpoint()
        self.sync.run("fetch", "--no-tags", "--no-recurse-submodules", "--", self.url, "HEAD")
        commit = self.sync.run("rev-parse", "--verify", "FETCH_HEAD^{commit}")
        tracked_files(self.sync, self.cache, commit)
        self.library.checkpoint()
        self.sync.run("update-ref", "refs/jingyan/browse", commit)
        return commit

    @contextmanager
    def tree(self, revision):
        self.sync.verify()
        current = self.sync.run("rev-parse", "--verify", "refs/jingyan/browse")
        if not revision or current != revision:
            raise LibraryError("stale_snapshot", "Refresh and review the external repository.")
        with tempfile.TemporaryDirectory(dir=self.cache.parent) as temporary:
            root = Path(temporary) / "source"
            root.mkdir()
            for name, (mode, object_id) in tracked_files(self.sync, self.cache, revision).items():
                self.library.checkpoint()
                dest = root / name
                dest.parent.mkdir(parents=True, exist_ok=True)
                self.sync.blob(self.cache, object_id, dest)
                if mode == "100755":
                    dest.chmod(0o755)
            self.library.checkpoint()
            yield root

    def packages(self, root, revision):
        entries = {}
        for manifest in sorted(root.rglob("*.md")):
            self.library.checkpoint()
            if manifest.name not in {"SKILL.md", "JINGYAN.md"}:
                continue
            source = manifest.parent
            relative = source.relative_to(root)
            if len(relative.parts) > 1 and relative.parts[:-1] not in {("packages",), ("docs", "jingyan")}:
                continue
            try:
                metadata = _read_frontmatter(manifest)
                name = source.name
                if source == root:
                    basename = self.url.rstrip("/").rsplit("/", 1)[-1].rsplit(":", 1)[-1]
                    name = metadata.get("name") or basename.removesuffix(".git")
                checked_names([name])
                if source == root and manifest.name == "SKILL.md":
                    if (source / "JINGYAN.md").exists():
                        continue
                    with tempfile.TemporaryDirectory(dir=root.parent) as temporary:
                        alias = Path(temporary) / name
                        alias.mkdir()
                        shutil.copyfile(manifest, alias / manifest.name)
                        resource = validate_package(alias)
                else:
                    resource = validate_package(source)
            except ValueError:
                # Tree safety was verified before materialization; invalid metadata is not a package.
                continue
            dest = self.library.checkout / name
            validate_path(dest, self.library.home)
            fingerprint = tree_fingerprint(dest) if dest.exists() else None
            author = metadata.get("author") or self.sync.run("show", "-s", "--format=%an", revision)
            license_file = self.license_file(source) or self.license_file(root)
            license_name = metadata.get("license") or (license_file.name if license_file else "")
            path = relative.as_posix()
            entries[path] = dict(name=name, path=path, type=resource.kind,
                                 title=metadata.get("title", name),
                                 summary=metadata.get("description") or metadata.get("summary", ""),
                                 author=author, license=license_name, revision=revision,
                                 destination_hash=fingerprint, manifest=manifest.name)
        return entries

    @staticmethod
    def license_file(directory):
        return next((file for file in sorted(directory.iterdir()) if file.is_file()
                     and re.fullmatch(r"(license|licence|copying)(\.[a-z]+)?", file.name, re.I)), None)

    def listing(self):
        revision = self.refresh()
        with self.tree(revision) as root:
            packages = list(self.packages(root, revision).values())
            return dict(url=self.url, revision=revision, packages=packages)

    def preview(self, revision, package):
        with self.tree(revision) as root:
            entry = self.packages(root, revision).get(package)
            if not entry:
                raise invalid()
            return dict(entry, text=(root / package / entry["manifest"]).read_text(encoding="utf-8"))

    def copy(self, revision, packages, overwrite):
        if not isinstance(packages, list) or not packages or len(set(packages)) != len(packages):
            raise invalid()
        with self.tree(revision) as root, tempfile.TemporaryDirectory(dir=self.library.root) as temporary:
            entries = self.packages(root, revision)
            prepared = {}
            for path in packages:
                self.library.checkpoint()
                entry = entries.get(path)
                if not entry or entry["name"] in prepared:
                    raise invalid()
                source = root / path
                name = entry["name"]
                dest = Path(temporary) / name
                shutil.copytree(source, dest)
                if not self.license_file(dest) and (license_file := self.license_file(root)):
                    shutil.copyfile(license_file, dest / license_file.name)
                provenance = dict(source_url=self.url, source_path=path, source_commit=revision,
                                  author=entry["author"], license=entry["license"])
                _atomic_write_json(dest / ".jingyan-provenance.json", provenance)
                safe_package(dest)
                prepared[name] = dest
            return install_selected(self.library, prepared, overwrite, "import")


def legacy_packages(library):
    entries = []
    for source in sorted(library.root.iterdir()):
        if (source.name.startswith(".") or source.name == "jingyan" or source.is_symlink()
                or not source.is_dir()
                or not any((source / name).exists() for name in ("JINGYAN.md", "SKILL.md"))):
            continue
        resource = safe_package(source)
        dest = library.checkout / source.name
        entries.append(dict(name=source.name, type=resource.kind, hash=tree_fingerprint(source),
                            conflict=dest.exists() or dest.is_symlink()))
    return entries


def migrate(library, packages, hashes):
    names = checked_names(packages)
    entries = {entry["name"]: entry for entry in legacy_packages(library)}
    if not isinstance(hashes, dict) or any(
            name not in entries or entries[name]["conflict"] or entries[name]["hash"] != hashes.get(name)
            for name in names):
        raise LibraryError("migration_conflict", "Legacy source or destination changed. Review again.")
    backup = library.root / ".migration-backups" / uuid.uuid4().hex
    validate_path(backup, library.home)
    with tempfile.TemporaryDirectory(dir=library.root) as temporary:
        prepared = {}
        moved = []
        try:
            for name in names:
                library.checkpoint()
                source = library.root / name
                destination = Path(temporary) / name
                shutil.copytree(source, destination)
                if (tree_fingerprint(destination) != hashes[name]
                        or tree_fingerprint(source) != hashes[name]):
                    raise LibraryError("stale_snapshot", "The legacy package changed.")
                prepared[name] = destination
            library.checkpoint()
            backup.mkdir(parents=True)
            for name in names:
                source = library.root / name
                if tree_fingerprint(source) != hashes[name]:
                    raise LibraryError("stale_snapshot", "The legacy package changed.")
                source.rename(backup / name)
                moved.append(name)
            return dict(install_selected(library, prepared, {}, "migration"), backup=str(backup))
        except BaseException:
            for name in reversed(moved):
                (backup / name).rename(library.root / name)
            raise
