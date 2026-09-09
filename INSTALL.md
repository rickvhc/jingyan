# Publish and Install Skills

Read this file only for publication, installation, installation status, update, or recovery.

## Preserve source ownership

The Jingyan repository root is the canonical development source. It is a pure Skill, not a Plugin or marketplace:

```text
SKILL.md
CAPTURE.md
INSTALL.md
agents/openai.yaml
scripts/jingyan.py
```

Treat `~/.jingyan/<skill-name>/` and `<project>/docs/jingyan/<skill-name>/` as other possible sources of truth. Treat Agent Skill directories as deployment copies. Modify a source first, validate it, then reinstall; never edit a deployment copy as the canonical source.

When Jingyan publishes itself, the installer uses an explicit runtime allowlist: the three root Markdown files plus `agents/`, `assets/`, `references/`, and `scripts/`. Repository documentation, tests, licenses, Git files, unexpected root files, caches, and bytecode do not enter deployment copies. Other Skills keep their arbitrary safe attachments; the Jingyan-only allowlist does not apply to them. Do not create or install Plugin manifests for Jingyan. An installed Jingyan package must appear only as a Skill.

## Recommended macOS graphical installation

For a new macOS user, prefer the self-contained `Jingyan-macOS-universal.dmg` release artifact over terminal commands. This universal build supports both Apple Silicon (`arm64`) and Intel (`x86_64`) Macs. Direct the user to the repository's **Releases** page, the latest release, and its expanded **Assets** list; have them compare the DMG's SHA-256 checksum with the release notes when one is published. The user opens the DMG, drags **Jingyan** to **Applications**, opens it, leaves Codex selected, reviews the exact status and paths, and clicks **Install** or **Update**. The app requires macOS 13 or later and does not require Python, Git, network access, administrator privileges, or Plugin registration.

The app always publishes the bundled runtime allowlist to `~/.jingyan/jingyan`, then installs selected user-scope Agent copies from that validated library. Codex is selected by default. Claude Code, WorkBuddy, and CodeBuddy are preselected only when their user homes already exist; a user may explicitly select an undetected Agent to authorize creating its Skill root. After any valid Agent installation is detected, the app opens the Jingyan manager and keeps installation controls in Settings. The manager reads the global library and projects registered in `.projects.json`, renders Jingyan and Skill packages read-only, imports only complete validated packages without overwriting a same-named package, and moves deletions to the library's hidden Trash directory. The graphical installer does not support project-scope Agent installation, custom roots, uninstall, or restoration in its first version.

The displayed **Install** or **Update** action is explicit authorization for only the listed targets. Different valid target content is moved to a reported timestamped backup before replacement. Symlink targets, regular-file targets, invalid Skill directories, and corrupt installation registries block installation instead of being overwritten.

Release notes must state the artifact's actual signing, notarization, and checksum status; the filename alone proves none of them. Developer ID signed and notarized release builds open normally. Locally built artifacts are ad-hoc signed and may trigger macOS developer-verification warnings. Tell users to inspect and trust the source before using Control-click **Open** or **System Settings → Privacy & Security → Open Anyway**; never recommend disabling Gatekeeper globally.

## Validate and inspect first

Validate the source package and inspect its complete runtime file list, scripts, commands, network behavior, and write effects. Display the source, target Agent, scope, target path, and whether the target is absent, identical, or different.

```text
python3 <jingyan-skill-root>/scripts/jingyan.py validate <source-skill>
```

Creating or promoting a Skill does not authorize installation. A request to install authorizes a new copy; it does not authorize overwriting different target content unless the user explicitly authorizes the update.

## Publish the runtime-only Skill

From the repository root, publish only the runtime into the flat personal library:

```text
python3 scripts/jingyan.py install . --agent custom --target-root ~/.jingyan --library-root ~/.jingyan
```

The result is `~/.jingyan/jingyan`. Use it as the source for Agent installations so every Agent receives identical runtime files.

Publishing and Agent installation do not create `~/.jingyan/.config.json` or choose a record language. On the first ordinary Jingyan capture, the Agent follows `CAPTURE.md` to ask once, with English as the default, and persists the answer through `scripts/jingyan.py config set-language`. Users can later inspect or change the shared cross-Agent preference with `config show`, `config set-language <language-tag>`, or `config reset-language`.

## Resolve Agent targets

| Agent | User scope | Project scope |
|---|---|---|
| Codex | `~/.agents/skills/` | `<project>/.agents/skills/` |
| Claude Code | `~/.claude/skills/` | `<project>/.claude/skills/` |
| WorkBuddy | `~/.workbuddy/skills/` | `<project>/.agents/skills/` |
| CodeBuddy | `~/.codebuddy/skills/` | `<project>/.codebuddy/skills/` |
| Custom compatible Agent | User-provided root | User-provided root |

Install into an Agent only when the user requests that Agent or its user configuration already exists. Do not create unrelated Agent homes merely because the resolver supports them.

## Install standalone copies

Use the deterministic helper from the published runtime:

```text
# Codex, Claude Code, WorkBuddy, or CodeBuddy
python3 ~/.jingyan/jingyan/scripts/jingyan.py install ~/.jingyan/jingyan --agent <codex|claude-code|workbuddy|codebuddy> --scope <user|project> [--project-root <project>]

# Custom compatible Agent
python3 ~/.jingyan/jingyan/scripts/jingyan.py install ~/.jingyan/jingyan --agent custom --target-root <skill-root>
```

The helper rejects overlapping source and target paths, validates a stable source snapshot, hashes deterministic file content, stages a copy beside the target, rechecks both source and target immediately before committing, and atomically moves the staged copy into place.

- Missing target: install it.
- Identical target: leave files unchanged and refresh its record.
- Different target: refuse without changing files or metadata.
- Explicitly authorized update: rerun with `--force`; keep the prior target in the reported timestamped backup.

Do not pass `--force` based only on a general install request. Show the conflict and obtain explicit update authorization first.

## Install from GitHub

A standard Agent Skill is a directory containing `SKILL.md`; a `.skill` archive is not required. Codex's built-in `$skill-installer` can install repository path `.` under the name `jingyan`. Other agents may clone the repository and use the helper above.

Regardless of transport, install Jingyan as a Skill directory. Do not register the repository as a Plugin marketplace and do not add Plugin metadata solely for UI visibility.

## Track and recover

Record successful and identical installations in `~/.jingyan/.installations.json` with the Skill name, Agent, scope, target, canonical source, source hash, and installation time. Cross-process lock files serialize read-modify-write transactions for `.installations.json` and `.projects.json`; do not edit or remove those locks while a Jingyan operation is running. The registries support status display only; installed copies remain reproducible from their sources.

For recovery, verify the reported backup and target paths, preserve any newer target work, then restore the backup only with user authorization. Validate the restored Skill afterward and update installation metadata by reinstalling from the chosen canonical source.
