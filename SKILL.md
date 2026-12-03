---
name: jingyan
description: Use when doing technical troubleshooting, installation, configuration, design, coding, or code review, or when asked to search, reuse, capture, compare, update, promote, sync, or install Jingyan packages or Skills.
---

# Jingyan

Before technical work, search reusable local Jingyan entries, then apply matches without changing their sources. Keep Jingyan packages and Skill packages as direct siblings within their selected resource root.

## Locate resources

Discover global resources using the installed Skill's helper:

```text
python3 <jingyan-skill-root>/scripts/jingyan.py list --json
```

The result includes the personal checkout `~/.jingyan/.library` and flat legacy packages in `~/.jingyan/` pending migration. Use the returned paths and qualified identities. The management Skill and `.browse` cache are not domain resources. Ordinary resource search is filesystem-only and read-only: do not run Git, initialize, clone, check, update, or push while searching.

Use only these global and current-project roots:

1. `~/.jingyan/` on macOS/Linux or `%USERPROFILE%\.jingyan\` on Windows is the global container; the helper returns package paths from its single personal checkout and visible legacy packages.
2. `<project-root>/docs/jingyan/`, where the Git root is the project root when available, supplies narrower project constraints.

Never search projects recorded in `.projects.json`; that registry is for status/UI only. Use the helper's direct, non-hidden packages and regular entrypoints; don't follow package or manifest links. For ordinary current-project discovery, pass the project root to the cache-aware listing and use the entries tagged `source_id: project`:

```text
python3 <jingyan-skill-root>/scripts/jingyan.py list --project-root <project-root> --json
```

Search and reuse never grant write or upload permission. For requested library setup, browsing and import, checking, updating, pushing, or migration, read [references/repositories.md](references/repositories.md). The CLI works without the App.

Separately from searching, when the current project contains a valid package, register it for App status. This local UI-index step updates only `.projects.json` and its lock; it does not change resources or run Git:

```text
python3 <jingyan-skill-root>/scripts/jingyan.py register-project <project-root>
```

## Search before work

1. Extract the original error or identifier, operating system, versions, framework, language, goal, operation, file, command, protocol, and useful synonyms from the task.
2. Use the helper's returned package paths to enumerate their direct entry manifests without searching their bodies. Keep Jingyan and Skill paths separate; do not independently scan unlisted roots.

3. Ignore the global `jingyan/SKILL.md` management package during ordinary domain searches. Include it only when managing the Jingyan system itself.

### First attempt: use proven Jingyan

**Correct pass.** Treat Skills and Jingyan entries with `kind: solution`, `convention`, `workflow`, or `template` as proven reusable resources. For each enumerated `JINGYAN.md`, inspect only its frontmatter `kind` first; content-search only manifests with one of those four proven kinds. Content-search every enumerated `SKILL.md`. Do not content-search or open a `kind: failure` manifest in this pass. Do not run one combined content search across proven and failure manifests.

Run the correct pass across the personal library and visible legacy packages first, then the current project root. Start with the matching global proven Jingyan entry as the default route, then apply any matching project resource as a narrower constraint. Rank an exact error or explicit identifier first, then combined environment/version/goal matches, then technology-only matches. Current project instructions always win.

Open only matching proven manifests. Read attached code, templates, configuration, scripts, or assets only when needed for the current task. Label results as `[项目经验]`, `[项目 Skill]`, `[全局经验]`, or `[全局 Skill]`. If both types match, use the Skill for the repeatable workflow and the Jingyan entry for background, limits, and reusable artifacts.

If a proven resource matches, use it and do not open failure entries for the first attempt. A failure Jingyan entry is not extra implementation guidance and must not be blended into a working route. Never execute a failure Jingyan entry.

### No proven Jingyan: exclude failed routes

**Failure pass.** Only when the correct pass has no match, content-search the previously enumerated Jingyan entries whose frontmatter is `kind: failure`, using the same task terms. Open a matching failure entry only to extract its applicable conditions, failed route, observed result, failure reason, reason confidence, and exclusion boundary. Never copy its steps as a proposed solution.

Build an explicit skip list from failure entries whose conditions match the current task, then design a new route that avoids them. Do not turn a failure into a universal prohibition when its platform, version, environment, or other conditions do not match. If no proven or failure Jingyan entry matches, state that and solve normally.

If a failure reason is marked probable, unknown, conflicting, or is otherwise not convincing, show the evidence and candidate reason to the user and ask the user to judge. Do not present an uncertain cause as fact.

### User-confirmed retry after an unsatisfactory result

When a proven Jingyan entry was used but the user says the result is unsatisfactory, stop before trying another route and ask the user whether to try another method. Run the failure pass only after the user explicitly confirms the retry.

For the confirmed retry, treat the rejected current route and every applicable failure entry as exclusions. Explain why each route should be skipped, distinguish verified reasons from uncertain ones, ask the user to judge any uncertain failure reason, and choose a materially different route. Failure entries remain exclusion evidence even after a proven solution is later found.

Treat search and reuse as read-only. Do not merge, overwrite, rename, move, delete, or backfill any resource. Do not execute a discovered script merely because it exists; inspect it and run it only when the current task authorizes the relevant action and its safety is understood.

## Apply coding conventions

Before writing, modifying, or reviewing code, search for the current language plus `convention`, the operation (`implementation` or `review`), and applicable framework terms.

Apply rules in this order:

1. System, developer, and current user instructions, plus applicable `AGENTS.md` or equivalent project instructions.
2. Current-project convention Jingyan entries and convention Skills.
3. Global convention Jingyan entries and convention Skills.

Use the narrower applicable rule when project and global conventions differ. Reading a convention does not authorize copying formatter, linter, editor, example, or check-script files into the project; do that only when the user asks to apply those files.

## Keep resources read-only unless explicitly authorized

Jingyan resources are read-only by default. Only an explicit request to summarize the current work into Jingyan authorizes creation. Requests such as "summarize this attempt's failure experience" or "summarize this round of failures" explicitly refer to reusable Jingyan and authorize new failure entries. Only an explicit request to update an unmistakably identified existing Jingyan resource authorizes changing it.

A generic request to summarize authorizes only a response in the current conversation. Success, failure, feedback, retry approval, and finding a matching resource do not authorize creating or updating Jingyan. Do not infer permission from the usefulness of a result, and do not persist anything after finishing ordinary work.

Read [CAPTURE.md](CAPTURE.md) completely when the user explicitly asks to summarize work into Jingyan, update an identified entry, compare resources, or promote an entry. Comparison remains read-only. Promotion authorizes creating the requested Skill but does not authorize changing its source Jingyan entry. Resolve the record-language rules only after creation or update has been explicitly authorized.

Read [INSTALL.md](INSTALL.md) completely when the user asks to publish, install, update an installation, inspect installation status, or restore an installation backup. Creating or promoting a Skill does not authorize installing it.
