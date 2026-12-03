# The personal experience library

App and CLI share one writable Git checkout: `~/.jingyan/.library`. The Skill itself is deployed
separately. For examples below, put the package's `scripts` directory on PATH or replace `jingyan`
with `python3 <jingyan-skill-root>/scripts/jingyan.py` (Python 3.9+). The App bundles its own Python.
Library commands also accept `--home HOME` (or `--library-root HOME/.jingyan`) for an alternate data
home. This does not change the Git credentials configured for the process user.

## Personal library and Git origin

- `jingyan library status` reports the actual checkout, branch, pending commits, effective fetch/push
  endpoints and fingerprint, policy switches, and legacy availability. It does not contact a server.
- `jingyan library setup` initializes a local-only checkout. Add a URL to clone the repository's
  default branch into a new checkout: `jingyan library setup https://example.com/me/library.git`.
- `jingyan library connect URL` connects or changes the checkout's `origin`;
  `jingyan library connect --remove` disconnects it without removing the checkout.
- The checkout's Git `origin` is the source of truth, including a configured push URL and Git URL
  rewrites. Use your existing Git credential helper or SSH configuration and agent. Jingyan does not
  request, store, or embed credentials in remote URLs or preferences. If the effective endpoints
  change, the next status or management operation invalidates old approval and turns off automatic
  update and upload. Review the new destinations before permitting either again.

`jingyan list --json` is filesystem-only: personal packages, visible flat legacy packages pending
migration, and a current project only when supplied as `--project-root PATH`. It does not read peer
projects, inspect Git, start synchronization or search browse caches. `jingyan list PATH --json`
explicitly inspects direct packages at a local path and is not recursive.

## Check, update, record and upload

The independent defaults are startup check on, automatic update off, automatic upload off. To turn
off startup checking, use `jingyan library configure --check-on-startup off`. Before enabling an
automatic transfer, review both effective destinations in `library status`, then explicitly run
`jingyan library approve --fingerprint FINGERPRINT` and enable the requested policy with
`jingyan library configure --auto-update on --fingerprint FINGERPRINT` or
`jingyan library configure --auto-push on --fingerprint FINGERPRINT`. Pass the same reviewed
fingerprint even after approval. Either can be turned off without a fingerprint.

- `jingyan library startup` checks the current startup policies and performs eligible transfers as
  one shared operation. Ordinary Agent discovery never calls it. Its JSON receipt contains the
  current `snapshot` and an `outcome`: `skipped`, `up_to_date`, `update_available`,
  `update_blocked`, or `updated`. `update_available` is only a preview; review the endpoints and
  token before an explicit update.
- `jingyan library check --fingerprint FINGERPRINT` fetches and reports incoming history without
  changing the working tree. After reviewing it, `jingyan library update --fingerprint FINGERPRINT
  --token CHECK_TOKEN` applies a still-current fast-forward only. A stale token, dirty working tree,
  or divergence stops the update. Check again if the preview becomes stale.
- After explicit permission to save a global package, record only its exact folder with
  `jingyan library record PACKAGE --action capture` (or `edit` for an update). This creates a local
  commit. Report the receipt, including whether it was pushed or remains pending. Pending history,
  deletions, migration, unapproved destinations and conflicts do not inherit automatic upload.
- `jingyan library push` previews the effective destination, branch and pending commit IDs; it
  contacts the remote to verify its current branch but does not upload. After consent covering the
  destination and **all** pending history, including private text and attachments, run
  `jingyan library push --token PUSH_TOKEN --confirm`. Add `--remember` only after separate consent
  for automatic upload on this destination. Inspect a reported warning before repeating any
  operation; a successful commit or push may already be durable.

## Browse and selectively import

```bash
jingyan list https://example.com/other/library.git --json
jingyan browse https://example.com/other/library.git
jingyan install https://example.com/other/library.git --package packages/swift-ui
```

`list URL` and `browse URL --json` explicitly contact and list the external repository, including
package paths, metadata and source revision. Interactive `browse URL` accepts numbers, comma
selections, ranges and `preview N`; it asks before importing. In a noninteractive shell, pass
exact paths from the listing to `install URL --package PATH`, repeating `--package` for multiple
selections. Optionally pass `--revision REVISION` from the listing to bind the review to that commit.
Pass the entire HTTPS or SSH address unchanged, including any `.git` suffix. A noninteractive
`browse URL` or `install URL` without a selection does not fetch or wait for input.

Browsing works before setup. To import, first set up the personal checkout. Import copies complete
selected packages and records source URL, package path, commit and available
author/license metadata in `.jingyan-provenance.json`. Missing license metadata is not permission to
reuse or redistribute; review the actual upstream license. A same-name conflict requires separate
consent for that package: interactive replacement or `--overwrite NAME=DESTINATION_HASH` with the
reviewed hash shown in the listing/conflict report. Changed content requires a fresh review.
Import creates a local commit. Only an already-approved, eligible automatic-upload policy can
upload a new import; an import that replaces a package never auto-uploads. Otherwise the receipt
reports pending local history for separate upload review.
The browse cache is not added to ordinary discovery. Import into the personal library does not
install a Skill into any Agent; use `jingyan deploy PATH --agent AGENT` separately.

## Migrate flat legacy packages

After setup, preview without moving originals:

```bash
jingyan library migrate --preview-file /path/to/new-preview.json
jingyan library migrate --apply --preview-file /path/to/new-preview.json --package example
```

Select only reviewed packages with repeatable `--package` options. The migration returns a backup
path and records local history; it never uploads automatically. Retain the backup and review any
pending upload separately. The management Skill and hidden metadata are not migrated. If setup reports
a populated old multi-source registry, review it manually; nothing is removed automatically. Never
initialize or commit a business-project repository merely to record an experience.
