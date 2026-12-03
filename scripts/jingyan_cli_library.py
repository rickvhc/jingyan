"""Terminal presentation for the shared personal library."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

from jingyan import _print_json, discover_packages
from jingyan_library import PersonalLibrary


def add_home(parser):
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--home", type=Path)
    group.add_argument("--library-root", type=Path, help="compatibility spelling for HOME/.jingyan")


def add_commands(commands):
    browse = commands.add_parser("browse", help="review packages in an external Git repository")
    browse.add_argument("source")
    browse.add_argument("--json", action="store_true", dest="as_json")
    add_home(browse)
    library = commands.add_parser("library", help="manage the single personal Git checkout")
    operations = library.add_subparsers(dest="operation", required=True)
    for operation in ("status", "setup", "connect", "configure", "approve", "check", "update",
                      "push", "record", "migrate", "startup"):
        parser = operations.add_parser(operation)
        add_home(parser)
        if operation in ("setup", "connect"):
            parser.add_argument("url", nargs="?")
        if operation == "connect":
            parser.add_argument("--remove", action="store_true")
        if operation in ("configure", "approve", "check", "update"):
            parser.add_argument("--fingerprint", required=operation in ("approve", "update"))
        if operation == "configure":
            for policy in ("check-on-startup", "auto-update", "auto-push"):
                parser.add_argument("--" + policy, choices=("on", "off"))
        if operation in ("update", "push"):
            parser.add_argument("--token", required=operation == "update")
        if operation == "push":
            parser.add_argument("--confirm", action="store_true")
            parser.add_argument("--remember", action="store_true")
        if operation == "record":
            parser.add_argument("packages", nargs="+")
            parser.add_argument("--action", default="capture",
                                choices=("capture", "edit", "deletion", "import", "migration"))
        if operation == "migrate":
            parser.add_argument("--apply", action="store_true")
            parser.add_argument("--preview-file", type=Path)
            parser.add_argument("--package", action="append", dest="packages")


def personal_home(arguments):
    if arguments.library_root is not None:
        root = arguments.library_root.expanduser().absolute()
        if root.name != ".jingyan":
            raise ValueError("Use --home HOME, or --library-root HOME/.jingyan for library operations.")
        return root.parent
    return (arguments.home or Path.home()).expanduser().absolute()


def remote_address(value):
    # Classification only; endpoint validity/credentials are checked by the core.
    if "://" in value:
        return True
    return bool(re.match(r"^[^/\\:]+:.+", value) and not re.match(r"^[A-Za-z]:[/\\]", value))


def list_packages(arguments):
    if arguments.root and remote_address(arguments.root):
        result = PersonalLibrary(personal_home(arguments)).dispatch("browse", {"url": arguments.root})
        display_browse(result, arguments.as_json)
        return
    root = (Path(arguments.root) if arguments.root else arguments.library_root
            or (personal_home(arguments) / ".jingyan")).expanduser().absolute()
    roots = [("global", root)]
    if arguments.root is None:
        roots.insert(0, ("personal", root / ".library"))
        if arguments.project_root is not None:
            project = arguments.project_root.expanduser().absolute()
            roots.append(("project", project / "docs" / "jingyan"))
    packages = []
    for source, directory in roots:
        if directory.is_symlink() or directory.parent.is_symlink():
            continue
        if arguments.root is None and (
            {".browse", ".repositories", ".git"} & set(directory.resolve().parts)
            or source == "project" and ".library" in directory.resolve().parts
        ):
            continue
        for package in discover_packages(directory):
            if package.kind == "skill" and package.name == "jingyan":
                continue
            payload = {"kind": package.kind, "name": package.name, "path": str(package.path.resolve())}
            if arguments.root is None:
                payload.update(source_id=source, id=source + ":" + package.name)
            packages.append(payload)
    if arguments.as_json:
        _print_json({"root": str(root.resolve()), "packages": packages})
    else:
        for package in packages:
            name, path = (terminal_text(package[field], multiline=False) for field in ("name", "path"))
            print(f"{package['kind']}\t{name}\t{path}")


def display_browse(result, as_json):
    if as_json:
        _print_json(result)
    else:
        print(terminal_text(f"{result['url']} @ {result['revision']}", multiline=False))
        for number, entry in enumerate(result["packages"], 1):
            summary = f"{number}. {entry['path']} [{entry['type']}] {entry['title']} — {entry['summary']}"
            print(terminal_text(summary, multiline=False))


def review_prompt(message):
    print(message, end="", file=sys.stderr, flush=True)
    try:
        return input().strip()
    except EOFError:
        return ""


def selection_indices(value, count):
    indices = []
    for item in value.split(","):
        match = re.fullmatch(r"(\d+)(?:\s*-\s*(\d+))?", item.strip())
        if not match:
            raise ValueError("Select package numbers, for example 1,3-5.")
        start = int(match[1])
        end = int(match[2] or match[1])
        if not 1 <= start <= end <= count:
            raise ValueError("Package selection is out of range.")
        indices.extend(range(start - 1, end))
    return list(dict.fromkeys(indices))


def external_command(arguments):
    interactive = sys.stdin.isatty()
    selections = getattr(arguments, "packages", None)
    as_json = getattr(arguments, "as_json", False)
    if not interactive and not selections and not as_json:
        raise ValueError("Use list URL --json or install URL --package PATH in non-interactive mode.")
    library = PersonalLibrary(personal_home(arguments))
    url = arguments.source
    result = library.dispatch("browse", {"url": url})
    revision = result["revision"]
    if as_json:
        display_browse(result, True)
        return
    reviewed_revision = getattr(arguments, "revision", None)
    if reviewed_revision and reviewed_revision != revision:
        raise ValueError("Source revision changed. Review the new listing before importing.")
    entries = result["packages"]
    if not selections:
        display_browse(result, False)
        sys.stdout.flush()
        while entries:
            response = review_prompt("Select packages (1,3-5), preview N, or Enter to cancel: ")
            if not response:
                return
            if response.startswith("preview "):
                indices = selection_indices(response.split(maxsplit=1)[1], len(entries))
                for index in indices:
                    preview = library.dispatch("preview", dict(url=url, revision=revision,
                                                               package=entries[index]["path"]))
                    print(terminal_text(preview["text"]))
                continue
            selections = [entries[index]["path"] for index in selection_indices(response, len(entries))]
            break
        if not selections:
            return
    indexed = {entry["path"]: entry for entry in entries}
    if len(set(selections)) != len(selections) or any(path not in indexed for path in selections):
        raise ValueError("Select each exact package path once, as shown in the repository listing.")
    overwrites = {}
    for reviewed in getattr(arguments, "overwrite", None) or []:
        name, delimiter, digest = reviewed.partition("=")
        if not delimiter or not name or not digest or name in overwrites:
            raise ValueError("Use --overwrite NAME=DESTINATION_HASH once per selected conflict.")
        overwrites[name] = digest
    selected = {indexed[path]["name"]: indexed[path] for path in selections}
    if len(selected) != len(selections):
        raise ValueError("Selected paths have the same destination package name; choose only one.")
    if not set(overwrites) <= selected.keys():
        raise ValueError("Only selected package conflicts can be overwritten.")
    for name, entry in selected.items():
        digest = entry["destination_hash"]
        details = dict(path=entry["path"], revision=revision, license=entry["license"],
                       author=entry["author"], destination=str(library.checkout / name), conflict=digest)
        print(json.dumps(details, ensure_ascii=True), file=sys.stderr)
        if name in overwrites and (not digest or overwrites[name] != digest):
            raise ValueError("Destination changed. Review its current conflict hash before replacing.")
        if digest and name not in overwrites:
            if not interactive:
                raise ValueError("Conflict; supply the reviewed --overwrite NAME=DESTINATION_HASH.")
            if review_prompt(f"Replace {name}? [y/N] ").lower() != "y":
                return
            overwrites[name] = digest
    if interactive and review_prompt("Import only these packages into your library? [y/N] ").lower() != "y":
        return
    if library.dispatch("snapshot", {})["setup_needed"]:
        raise ValueError("Set up the personal checkout with library setup before importing.")
    _print_json(library.dispatch("import", dict(url=url, revision=revision, packages=selections,
                                               overwrite=overwrites)))


def terminal_text(value, multiline=True):
    allowed = "\n\t" if multiline else ""
    return "".join(character if character in allowed or character.isprintable() else "�"
                   for character in value)


def library_command(arguments):
    service = PersonalLibrary(personal_home(arguments))
    dispatch = service.dispatch
    operation = arguments.operation
    if operation == "setup":
        return dispatch("setup", {"url": arguments.url} if arguments.url is not None else {})
    if operation == "startup":
        return dispatch("startup", {})
    snapshot = dispatch("inspect", {})
    if operation == "status":
        return snapshot
    if operation == "connect":
        if bool(arguments.url) == arguments.remove:
            raise ValueError("Specify a repository URL or --remove.")
        return dispatch("connect", {"url": arguments.url})
    if operation == "configure":
        changes = {}
        for policy in ("check_on_startup", "auto_update", "auto_push"):
            value = getattr(arguments, policy)
            if value is not None:
                changes[policy] = value == "on"
        if not changes:
            raise ValueError("Specify at least one policy to configure.")
        if arguments.fingerprint is not None:
            changes["fingerprint"] = arguments.fingerprint
        return dispatch("configure", changes)
    if operation == "approve":
        return dispatch("approve_remote", {"fingerprint": arguments.fingerprint})
    if operation == "check":
        fingerprint = arguments.fingerprint
        if fingerprint is None:
            if not sys.stdin.isatty():
                raise ValueError("Review library status and supply --fingerprint.")
            print(json.dumps(snapshot["remote"], ensure_ascii=True), file=sys.stderr)
            answer = review_prompt("Check the displayed remote without updating working files? [y/N] ")
            if answer.lower() != "y":
                return snapshot
            fingerprint = snapshot["remote"]["fingerprint"]
        return dispatch("check", {"fingerprint": fingerprint})
    if operation == "update":
        return dispatch("update", {"fingerprint": arguments.fingerprint, "token": arguments.token})
    if operation == "push":
        if arguments.token:
            if not arguments.confirm:
                raise ValueError("Upload requires the reviewed --token and --confirm.")
            return dispatch("push", dict(token=arguments.token, consent=True, remember=arguments.remember))
        if arguments.confirm or arguments.remember:
            raise ValueError("First preview the upload; then pass the reviewed --token with --confirm.")
        return dispatch("push_preview", {})
    if operation == "record":
        return dispatch("record", dict(packages=arguments.packages, action=arguments.action))
    return migration_command(arguments, service)


def migration_command(arguments, service):
    preview_file = arguments.preview_file
    if arguments.apply:
        if preview_file is None or not arguments.packages:
            raise ValueError("Migration requires --preview-file and explicit --package selections.")
        preview_file = preview_file.expanduser()
        if preview_file.is_symlink() or not preview_file.is_file():
            raise ValueError("Migration preview must be a regular file.")
        preview = json.loads(preview_file.read_text(encoding="utf-8"))
        if not isinstance(preview, dict) or not isinstance(preview.get("packages"), list):
            raise ValueError("Malformed migration preview.")
        if preview.get("checkout") != str(service.checkout):
            raise ValueError("The migration preview belongs to a different library.")
        hashes = {}
        for item in preview["packages"]:
            if (not isinstance(item, dict) or not isinstance(item.get("name"), str)
                    or not isinstance(item.get("hash"), str) or not item["name"]
                    or not item["hash"] or item["name"] in hashes):
                raise ValueError("Malformed migration preview.")
            hashes[item["name"]] = item["hash"]
        if any(name not in hashes for name in arguments.packages):
            raise ValueError("Only select packages from the reviewed preview.")
        return service.dispatch("migrate", dict(packages=arguments.packages,
                                                hashes={name: hashes[name] for name in arguments.packages}))
    if arguments.packages:
        raise ValueError("--package selects packages only with --apply.")
    result = dict(service.dispatch("migration_preview", {}), checkout=str(service.checkout))
    if preview_file is not None:
        from jingyan import writable_destination_locks

        preview_file = preview_file.expanduser()
        with writable_destination_locks([preview_file], service.root, service.home):
            with preview_file.open("x", encoding="utf-8") as output:
                json.dump(result, output, ensure_ascii=False, indent=2)
    return result
