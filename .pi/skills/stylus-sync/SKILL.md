---
name: stylus-sync
description: >
  Sync the Zen Browser Stylus style from a Stylus export into the repo. Use when the
  user says "stylus sync" or "sync stylus", passes a stylus-*.json export, or edits
  dendritic/home-modules/zen-browser/extensions/stylus.css.
---

# Stylus sync

Every host runs its own Stylus copy with its own URL filters. The repo file holds the
union of all hosts, so a sync merges and never replaces.

## Steps

1. Find the export. Default: newest `~/Downloads/stylus-*.json`. When none exists, ask
   the user to export: Stylus manager → Export → save to `~/Downloads`.
2. Run `bash scripts/sync-stylus.sh [EXPORT.json]` from the repo root. Add `--dry-run`
   to inspect without writing.
3. Check every filter list in the diff of `stylus-match.json`. The diff may only add
   entries. A removed URL means the merge broke, so fix `scripts/sync-stylus.sh` before
   committing.
4. Commit on `main` with a subject-only message, then stop. Do not push, and do not run
   `nh`.

## Merge rule

The script unions the export with `stylus-match.json` on disk for `domains`,
`urlPrefixes`, `urls`, `regexps`, `exclusions`, and `inclusions`. That keeps the filters
a host set on another machine. A sync that overwrites the file drops every other host's
entries.

The script leaves `stylus.css` untouched unless you pass `--css`. Each host's browser
holds its own CSS variant, so an export from one host must not overwrite the repo CSS.
Pass `--css` only when the user asks to adopt that export's style.

Stylus stores styles in IndexedDB, so Nix cannot write them. The repo JSON is the source
for the next manual import.
