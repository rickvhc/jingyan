# Capture, Update, and Promote Resources

Read this file only for capture, comparison, update, or promotion work.

Stop before writing unless the current request explicitly authorizes one of these operations:

- Summarizing the current work into Jingyan authorizes creating new entries from that work. An explicit request to summarize this attempt's or this round's failure experience counts. A generic summary request does not.
- Updating an unmistakably identified Jingyan entry authorizes only that update.
- Promoting an identified Jingyan entry authorizes creating the requested Skill, but not changing the source entry.

Comparison, search, reuse, successful completion, a failed attempt, user feedback, and approval to retry are read-only. They never authorize creation or update by themselves.

## Choose the scope

Use `<project-root>/docs/jingyan/` for project-specific resources and the configured personal library for global resources. If the user has not selected a scope, ask once whether to save a global or project resource. Outside a project, offer only global scope. Do not repeat the question after the user selects a scope.

After global capture is explicitly authorized, read [references/repositories.md](references/repositories.md) and run `python3 <jingyan-skill-root>/scripts/jingyan.py library status`. If setup is needed, `library setup` initializes a local-only checkout without network access; clone from a URL only if requested. Use the returned `checkout` (`~/.jingyan/.library`), not the container, browse cache or legacy flat paths. Do not silently create another checkout or bypass a setup error.

For project scope, retain the selected project root. Do not initialize, stage, commit, or push the project's business Git repository. A path resolving inside the browse cache is never a capture destination.

Keep every package as a direct child of its resource root. Do not add `jingyan/`, `skills/`, or category nesting around user resources. A package must contain exactly one root entrypoint:

- `JINGYAN.md` identifies a Jingyan entry.
- `SKILL.md` identifies a Skill.

Do not create empty `assets/`, `references/`, `scripts/`, or other organizational directories. Put simple attachments at the package root; add a subdirectory only when retained code or a standard template naturally requires it.

## Choose the record language

Resolve the natural language of Jingyan content before creating or updating it. The global preference is stored in `~/.jingyan/.config.json`; use the Jingyan runtime to read or change it rather than editing the JSON directly.

For a new Jingyan entry, apply this order:

1. If the user explicitly selects a language in the current request, use it for this record only. Do not read, initialize, or change the global preference; if it was unconfigured, the next ordinary capture must still prompt.
2. Otherwise run `python3 <jingyan-skill-root>/scripts/jingyan.py config show`. If `configured` is `true`, use its `capture_language` without asking again.
3. If `configured` is `false`, ask once: `Which language should Jingyan use for new records? English (default), 中文, or another language tag?`
4. Persist the answer with `python3 <jingyan-skill-root>/scripts/jingyan.py config set-language <language-tag>`, then create the Jingyan entry in that language.

If a non-interactive context cannot ask, use the effective English fallback returned by `config show` without claiming it is configured and without writing `.config.json`.

For an existing Jingyan entry, preserve the document's current language. Ignore the new-record preference unless the user explicitly requests translation; translation is a material content update and requires the same explicit authorization as any other update.

Use the selected language for the title, section headings, and explanatory prose. Keep frontmatter field names, fixed enum values, code, commands, paths, API identifiers, exact errors, and logs in their technical form. The frontmatter `languages` list describes programming or technical languages, not the prose language. `keywords` may include a few cross-language synonyms for retrieval, but do not duplicate the whole document in multiple languages by default.

## Create a Jingyan entry

Create only when the current request explicitly asks to summarize the current work into Jingyan. Do not offer or perform capture automatically after ordinary work.

Create a positive Jingyan entry only after the solution, workflow, or template has reasonable verification. For a convention, record its authority and precise scope. A failure entry requires evidence that the route or result failed; its root-cause confidence may remain explicit rather than being overstated. Choose one kind:

- `solution`: a verified solution to a technical problem.
- `convention`: coding, naming, formatting, or review rules.
- `workflow`: a repeatable build, release, migration, or debugging process.
- `template`: a reusable application, component, or configuration skeleton.
- `failure`: a verified failed route retained only to prevent repeating it under matching conditions.

Use a stable ID and this metadata shape; include empty lists rather than inventing values:

```markdown
---
id: <new-stable-uuid>
title: <clear title>
created_at: <YYYY-MM-DD>
updated_at: <YYYY-MM-DD>
kind: <solution|convention|workflow|template>
platforms: []
technologies: []
languages: []
applies_to: []
keywords: []
derived_skills: []
related_jingyans: []
---

# <Title>

## When to use
## Rules or shortest path
## What is included
## Steps
## Verification
## Known limitations
## Sources
```

For Chinese records, use the semantic equivalent:

```markdown
# <标题>

## 适用场景
## 规则或最短路径
## 包含内容
## 使用步骤
## 验证方法
## 已知限制
## 经验来源
```

For another configured language, translate these semantic headings naturally rather than retaining English or Chinese headings mechanically.

Keep reliable conclusions, applicability, the shortest working path, verification, and valuable failure reasons. Do not copy the conversation transcript. Preserve original errors when they materially improve exact retrieval.

For `kind: failure`, use this metadata and body shape instead. Keep the record after a correct solution is found; add its stable ID to `resolved_by` rather than deleting or converting the failure.

```markdown
---
id: <new-stable-uuid>
title: <failed route and context>
created_at: <YYYY-MM-DD>
updated_at: <YYYY-MM-DD>
kind: failure
failure_reason: <concise causal reason or explicit unknown>
failure_reason_confidence: <confirmed|probable|unknown>
platforms: []
technologies: []
languages: []
applies_to: []
keywords: []
derived_skills: []
related_jingyans: []
resolved_by: []
---

# <Title>

## When this failure applies
## Failed route
## Observed failure
## Why it failed
## Failure reason confidence
## Do not retry when
## Safer alternative
## Verification and evidence
## Sources
```

The failure reason is the most important reusable content. Separate the observed failure from the causal explanation and retain exact errors when useful. `confirmed` requires evidence that distinguishes the cause from mere correlation. Use `probable` when evidence supports the explanation but does not prove it, and `unknown` when only the failed result is verified.

When the reason is `probable`, `unknown`, conflicting, or otherwise uncertain, present the evidence and candidate explanations and ask the user to judge. Record the user's judgment or preserve the uncertainty; never turn a guess into a confirmed cause. Do not capture an unverified idea, a one-off typo, or an abandoned attempt as a failure entry merely because it did not immediately work.

## Summarize this attempt or round of failures

When the user asks to summarize this attempt's failure experience or this round of failures, treat the request as authorization to create new failure records from the current work, subject to scope selection, comparison, safety, and validation rules. It does not authorize changing a matching existing record.

Review the routes actually attempted in the requested attempt or round. Group attempts only when they share the same applicable conditions and causal explanation; create separate records for materially different causes or exclusion boundaries. For each record, preserve the attempted route, observable result, evidence, why it failed, and reason confidence. Ask the user to judge uncertain candidate causes before presenting them as conclusions.

Do not claim that a skipped route failed in the current round when it was excluded from an older failure entry and was not actually attempted. Link the older record when useful. Do not include the eventual successful route as a failure, copy the conversation transcript, or inflate ordinary exploration into reusable failure evidence.

Assemble a new package in a hidden sibling staging directory, validate it, and atomically rename it to a previously nonexistent final directory. Never overwrite an existing package as part of creation.

After validating and saving a global package, run `library record <package-name> --action capture` (or `--action edit` for an authorized update). Report the returned local commit and whether upload succeeded or remains pending. The checkout's Git `origin` supplies the destinations; a changed endpoint revokes prior automatic transfer consent. Pending history, deletions and migration need separate upload review. `library push` previews the actual destination and pending commits; after explicit authorization for that preview, run `library push --token <reviewed-token> --confirm`. A check or update never authorizes upload. Do not automatically run Git commits in the business project.

If a receipt says `committed: true` or `pushed: true` despite a warning, the action is already durable. Preserve saved files and migration backups, report the result, and refresh status. Do not repeat the action or restore originals automatically. Creating or promoting a Skill still does not authorize deploying it.

## Retain only safe reusable files

Keep the smallest useful set of templates, components, configuration, initialization or validation scripts, examples, and required static assets.

Exclude secrets, tokens, credentials, private keys, accounts, personal information, `.git`, `DerivedData`, `node_modules`, virtual environments, dependency caches, build products, downloads, large unrelated binaries, unrelated business code, and third-party assets that cannot be redistributed. Inspect retained scripts; saving a script never authorizes later execution.

## Compare before writing

Search project and global manifests before creating or promoting. Compare candidates across goal, environment, versions, constraints, core path, convention scope, and reusable outputs.

- Clearly different: create a new package and add a relationship only when useful.
- Clearly the same: recommend updating the existing package, then wait for explicit authorization.
- Uncertain identity: show matching points and differences, then wait for the user to choose update or new creation.
- User still chooses new: create a separate package and record an appropriate relationship.

Never interpret similarity as permission to merge, overwrite, rename, move, or delete.

## Update only with explicit authorization

Require the user to identify or unmistakably select the existing resource and authorize its update. Preserve a Jingyan entry's `id` and a Skill's `name`. Update `updated_at` for a Jingyan entry, retain still-valid constraints and evidence, and show material changes. Stage and validate replacement content before atomically applying it; keep a recoverable backup when replacing multiple files.

## Capture language conventions

For Python or another language convention, set `kind: convention`, list the language and technology, distinguish `implementation` from `review` in `applies_to`, and state the rule source and scope. Include formatter, linter, editor, example, or check-script files only when they are part of the requested reusable convention package.

When applying conventions later, current instructions and project instructions win, then project convention resources, then global convention resources.

## Promote a Jingyan entry to a Skill

Promote only when the Jingyan entry has clear triggering conditions, repeatable steps, and a stable output.

1. Search project and global resources for similar Skills and follow the comparison rules above.
2. Create the Skill as a direct sibling in the same scope as its source Jingyan entry.
3. Give the directory and front matter the same lowercase hyphenated `name`. Use only `name` and a trigger-focused `description` in front matter.
4. Make the Skill self-contained. Copy every required instruction, script, template, and asset into its package; never depend on a sibling Jingyan entry by relative path.
5. Validate with `python3 <jingyan-skill-root>/scripts/jingyan.py validate <skill-package>` and any available official Agent Skills validator.
6. Add the new Skill name to the source Jingyan entry's `derived_skills` only when the user separately authorizes updating that source entry. Otherwise leave the source unchanged.
7. Stop after creation and validation. Ask separately whether to install; promotion is not installation authorization.

After saving the first valid project resource, run `register-project` for that project. The registry must not be used to search peer projects.
