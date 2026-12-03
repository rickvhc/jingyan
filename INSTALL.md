# Publish and Install Skills

Read this file only for publication, installation, installation status, update, or recovery.

## Preserve source ownership

The Jingyan repository root is the canonical development source. It is a pure Skill, not a Plugin or marketplace:

```text
SKILL.md
CAPTURE.md
INSTALL.md
LICENSE
agents/openai.yaml
scripts/jingyan
scripts/jingyan.py
scripts/jingyan_bridge.py
scripts/jingyan_cli_library.py
scripts/jingyan_library.py
scripts/jingyan_library_browse.py
scripts/jingyan_library_sync.py
scripts/jingyan_repository_git.py
references/repositories.md
```

Treat `~/.jingyan/.library/<skill-name>/`, flat legacy packages pending migration, and `<project>/docs/jingyan/<skill-name>/` as possible sources. Agent Skill directories are deployment copies. Modify and validate the canonical source first, then redeploy. An external browse preview is not an installed Skill. See [library operations](references/repositories.md).

When Jingyan publishes itself, the installer uses an explicit runtime allowlist: the three root Markdown files, `LICENSE`, and `agents/`, `assets/`, `references/`, and `scripts/`. Repository-only documentation, tests, Git files, unexpected root files, caches, and bytecode do not enter deployment copies. Other Skills keep their arbitrary safe attachments; the Jingyan-only allowlist does not apply to them. Do not create or install Plugin manifests for Jingyan. An installed Jingyan package must appear only as a Skill.

## Recommended macOS graphical installation

For a new macOS user, prefer the self-contained `Jingyan-<version>-macOS-universal.dmg` release artifact (currently `Jingyan-0.2.0-macOS-universal.dmg`) over terminal commands. This universal build supports both Apple Silicon (`arm64`) and Intel (`x86_64`) Macs. Direct the user to the repository's **Releases** page, the latest stable release, and its expanded **Assets** list; have them compare the DMG's SHA-256 checksum with the release notes when one is published. The user opens the DMG, drags **Jingyan** to **Applications**, opens it, leaves Codex selected, reviews the exact status and paths, and clicks **Install** or **Update**. The app requires macOS 13 or later. Skill installation itself needs no Python, Git, network access, administrator privileges, or Plugin registration; repository operations require Git, while remote operations and app update checks/downloads need network access.

The app publishes the Skill runtime to `~/.jingyan/jingyan`, then installs selected user-scope Agent copies. Codex is selected by default; other supported Agents are preselected only when their homes exist. The manager shows the personal checkout, flat legacy resources, and registered projects. It can browse other Git repositories and import selected complete packages into the personal checkout, without installing them into Agents. The App embeds private Apple Silicon and Intel Python runtimes and never downloads Python at launch. Git is required for repository operations, not for Skill deployment. The App does not support project-scope Agent deployment, custom roots, uninstall, or restoration.

Settings → App Updates enables automatic checks by default (once per launch, at most once every 24 hours)
and offers manual checks through the localized app menu. Checks do not download anything automatically.
Only matching versioned universal DMGs are offered. Explicit downloads support progress/cancellation,
never overwrite existing files, verify size and GitHub SHA-256 when provided, and preserve Gatekeeper
quarantine. Errors do not imply up-to-date status. Open a verified DMG explicitly and install manually;
the checker does not replace/restart the app, update Skill copies, or sync libraries. Current artifacts
are ad-hoc signed and not notarized; HTTPS and a digest do not establish publisher authenticity.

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
python3 scripts/jingyan.py deploy . --agent custom --target-root ~/.jingyan --library-root ~/.jingyan
```

The result is `~/.jingyan/jingyan`. Use it as the source for Agent installations so every Agent receives identical runtime files.

The management Skill is separate from packages in `~/.jingyan/.library`; do not migrate it or put the library container under Git. The standalone CLI works without the App and needs Python 3.9+; Git is needed for library management. Optionally add `$HOME/.jingyan/jingyan/scripts` to PATH to run `jingyan` on macOS or Unix. On Windows or without a PATH change, use `python3 <jingyan-skill-root>/scripts/jingyan.py`. Deployment neither sets up a checkout, synchronizes, nor grants upload permission. `install PATH --agent AGENT` remains a compatibility alias for `deploy PATH --agent AGENT`; `install URL --package PATH` imports into your library.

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
python3 ~/.jingyan/jingyan/scripts/jingyan.py deploy ~/.jingyan/jingyan --agent <codex|claude-code|workbuddy|codebuddy> --scope <user|project> [--project-root <project>]

# Custom compatible Agent
python3 ~/.jingyan/jingyan/scripts/jingyan.py deploy ~/.jingyan/jingyan --agent custom --target-root <skill-root>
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
