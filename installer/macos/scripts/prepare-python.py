"""Prepare a verified private interpreter for each macOS process architecture."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import posixpath
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unicodedata
from pathlib import Path, PurePosixPath
from urllib.request import urlopen


def verify_archive(path, entry):
    if path.is_symlink() or not path.is_file() or path.stat().st_size != entry["size"]:
        raise ValueError(f"Invalid archive type or size: {entry['filename']}")
    digest = hashlib.sha256()
    with path.open("rb") as archive:
        for chunk in iter(lambda: archive.read(1024 * 1024), b""):
            digest.update(chunk)
    if digest.hexdigest() != entry["sha256"]:
        raise ValueError(f"Invalid archive SHA-256: {entry['filename']}")


def cached_archive(entry, cache, offline):
    path = cache / entry["filename"]
    if path.exists() or path.is_symlink():
        verify_archive(path, entry)
        return path
    if offline:
        raise ValueError(f"Missing cached archive: {entry['filename']}")
    with tempfile.TemporaryDirectory(prefix="download-", dir=cache) as temporary:
        staged = Path(temporary) / "archive"
        with urlopen(entry["url"], timeout=45) as response, staged.open("xb") as output:
            remaining = entry["size"] + 1
            while remaining:
                block = response.read(min(remaining, 1024 * 1024))
                if not block:
                    break
                output.write(block)
                remaining -= len(block)
        verify_archive(staged, entry)
        os.replace(staged, path)
    return path


def validate_members(members):
    paths = {}

    def canonical(path):
        return unicodedata.normalize("NFD", path.as_posix()).casefold()

    for member in members:
        path = PurePosixPath(member.name)
        canonical_name = canonical(path)
        if (not path.parts or path.parts[0] != "python" or ".." in path.parts
                or member.name != path.as_posix() or canonical_name in paths
                or (len(path.parts) == 1 and not member.isdir())
                or not (member.isdir() or member.isreg() or member.issym())):
            raise ValueError(f"Unsafe runtime member: {member.name}")
        paths[canonical_name] = member
        if member.issym():
            target_name = posixpath.join(path.parent.as_posix(), member.linkname)
            target = PurePosixPath(posixpath.normpath(target_name))
            if (".." in PurePosixPath(member.linkname).parts
                    or not target.parts or target.parts[0] != "python"):
                raise ValueError(f"Unsafe runtime link: {member.name}")
    for member in members:
        path = PurePosixPath(member.name)
        for parent in path.parents:
            ancestor = paths.get(canonical(parent))
            if ancestor is not None and not ancestor.isdir():
                raise ValueError(f"Runtime member nested under non-directory: {path}")


def extract_runtime(archive_path, destination):
    with tarfile.open(archive_path, "r:gz") as archive:
        members = archive.getmembers()
        validate_members(members)
        for member in members:
            path = destination.joinpath(*PurePosixPath(member.name).parts[1:])
            if member.isdir():
                path.mkdir(parents=True, exist_ok=True)
                continue
            path.parent.mkdir(parents=True, exist_ok=True)
            if member.issym():
                path.symlink_to(member.linkname)
                continue
            with archive.extractfile(member) as source, path.open("xb") as output:
                shutil.copyfileobj(source, output)
            path.chmod(member.mode & 0o777)


def extract_notices(archive_path, destination):
    destination.mkdir()
    with tarfile.open(archive_path, "r:gz") as archive:
        for member in archive:
            parts = PurePosixPath(member.name).parts
            if len(parts) != 2 or not member.isreg() or parts[-1] in (".", ".."):
                continue
            name = parts[-1]
            notice = name in ("LICENSE", "python-licenses.rst")
            license_text = name.startswith("LICENSE.") and name.endswith(".txt")
            if notice or license_text:
                with archive.extractfile(member) as source, (destination / name).open("xb") as output:
                    shutil.copyfileobj(source, output)
    if not all((destination / name).is_file() for name in ("LICENSE", "python-licenses.rst")):
        raise ValueError("Missing required upstream notices.")


def verify_binary(path, architecture):
    architectures = subprocess.check_output(["lipo", "-archs", str(path)], text=True).strip()
    if architectures != architecture:
        raise ValueError(f"Unexpected runtime architecture: {architectures}")
    details = subprocess.check_output(["xcrun", "vtool", "-show-build", str(path)], text=True)
    versions = [line.split()[1] for line in details.splitlines() if line.strip().startswith("minos ")]
    if not versions and "LC_VERSION_MIN_MACOSX" in details:
        versions = [line.split()[1] for line in details.splitlines() if line.strip().startswith("version ")]
    if not versions or any(tuple(int(part) for part in version.split(".")) > (13, 0, 0)
                           for version in versions):
        raise ValueError(f"Unsupported runtime minimum OS: {architecture}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--offline", action="store_true")
    arguments = parser.parse_args()
    manifest = Path(__file__).with_name("python-runtime.json")
    metadata = json.loads(manifest.read_text(encoding="utf-8"))
    try:
        arguments.cache.mkdir(parents=True, exist_ok=True)
        paths = {name: cached_archive(entry, arguments.cache, arguments.offline)
                 for name, entry in metadata.items()}
        arguments.output.mkdir(parents=True)
        for architecture in ("arm64", "x86_64"):
            destination = arguments.output / architecture
            extract_runtime(paths[architecture], destination)
            verify_binary(destination / "bin/python3.12", architecture)
        extract_notices(paths["notices"], arguments.output / "Notices")
        shutil.copyfile(manifest, arguments.output / "Notices/python-runtime.json")
    except (ValueError, OSError, tarfile.TarError, subprocess.CalledProcessError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
