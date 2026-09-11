# dwhy

A small command-line tool for keeping a durable, searchable record of the decisions
behind a project. Each decision lives in its own Markdown file with YAML frontmatter,
and `dwhy` turns that pile of files into something you can query, validate, and trust.

[日本語版 README はこちら](README.ja.md)

## Why keep decision records

Code tells you *what* the system does. It rarely tells you *why* it does it that way,
why an obvious alternative was rejected, or whether a past choice still holds. That
context lives in people's heads, in chat scrollback, and in commit messages nobody
searches. Six months later the reasoning is gone, and the same debate happens again.

A decision log fixes that when it is easy to write, easy to search, and hard to
silently corrupt. `dwhy` aims for all three:

- **Easy to write.** One decision is one Markdown file. No database, no server, no web app.
- **Easy to search.** `dwhy why "<term>"` finds every record that mentions your terms and shows how each decision was later replaced.
- **Hard to corrupt.** Every record is sealed with a hash, so an edit to the sealed reasoning of a past decision is detected the next time you run `dwhy check`.

## Install

`dwhy` is a single Python 3 file. It needs `pyyaml` and nothing else.

```bash
pip install pyyaml

# Put the CLI on your PATH (or run it directly with ./dwhy)
chmod +x dwhy
cp dwhy /usr/local/bin/dwhy   # or anywhere on your PATH
```

By default, records are stored under `~/.dwhy/decisions`. Point `dwhy` at any
directory with the `DWHY_DIR` environment variable:

```bash
export DWHY_DIR="$HOME/my-project/decisions"
```

## Quickstart

This repository ships a ready-made example under `examples/decisions`, so you can see
the tool work before writing anything of your own.

```bash
export DWHY_DIR="$PWD/examples/decisions"

./dwhy check              # validate the corpus
./dwhy why sqlite         # search for a decision
./dwhy status dw-20260115-a1b2c3
```

To start your own log, point `DWHY_DIR` at a fresh directory and write a decision file.
A record is a Markdown file with YAML frontmatter and a body:

```markdown
---
title: Adopt trunk-based development
type: decision
summary: Merge small changes to main behind flags instead of long-lived branches.
status: active
created: 2026-02-01
id: dw-20260201-branch1
category: process
scope: my-project
source: manual
source_ref: "manual:trunk-based"
---

# Adopt trunk-based development

## Decision
Everyone merges to `main` daily behind feature flags.

## Context
Long-lived branches kept producing painful merges and stale reviews.

## 結果
- (pending)
```

Then seal it, rebuild the index, and query:

```bash
./dwhy reseal dw-20260201-branch1   # record the integrity hash
./dwhy index                        # regenerate INDEX.md
./dwhy check                        # should print: OK
./dwhy why branch
```

The `## 結果` (Outcome) heading is required. It marks where the sealed part of the
record ends, so you can add outcomes later without breaking the seal. See
[The seal: tamper-evident records](#the-seal-tamper-evident-records) below.

## Command reference

| Command | What it does |
|---|---|
| `dwhy check` | Validate the whole corpus: required frontmatter fields, allowed vocabulary, reference integrity, supersede symmetry and acyclicity, seals, and index freshness. Exits non-zero if any error is found. |
| `dwhy index` | Recompute `INDEX.md` from the records. Refuses to run if the corpus has validation errors. |
| `dwhy why <terms...>` | Full-text search across all records (a record must contain every term). Prints each match and its chain of successors. Records a miss when nothing matches. |
| `dwhy status <id>` | Follow one record's supersede chain to its end and print the current status. |
| `dwhy reseal <id>` | Compute and store the integrity seal for a record. Run this after you author a record or deliberately edit its sealed part. |
| `dwhy supersede <old> <new>` | Mark `<old>` as superseded by `<new>`, wire the reverse link, reseal both, and reindex. |
| `dwhy sweep [--dry-run] [--all] [--transcript PATH]` | Optional Claude Code integration. Capture decisions from transcripts into records. See [below](#optional-claude-code-integration). |
| `dwhy audit [--days N]` | Optional Claude Code integration. Report how many capturable decisions were actually captured over the last N days. |
| `dwhy demote <id>` | Remove a record that should not have been promoted, and tombstone its source so a later sweep will not recreate it. |
| `dwhy doctor` | Check that the store directories exist and report on the optional Claude Code hook. |

## Design

### Markdown is the source of truth

Every decision is a plain Markdown file you can read, edit, diff, and grep without
`dwhy` installed. There is no database and no hidden state that can drift away from
what you see on disk. The frontmatter carries the structured fields; the body carries
the reasoning.

Required frontmatter fields are `id`, `title`, `type`, `summary`, `status`, `created`,
`category`, `scope`, `source`, and `source_ref`. Three fields draw from a fixed
vocabulary that `dwhy check` enforces:

| Field | Allowed values |
|---|---|
| `status` | `active`, `superseded`, `reverted`, `draft` |
| `category` | `direction`, `tech`, `process`, `scope`, `policy`, `people` |
| `source` | `auq`, `manual`, `retro`, `trailer`, `bd`, `decide` |

### The index is derived, never authoritative

`INDEX.md` is a table of every decision, regenerated from scratch on every `dwhy index`.
It holds no value that cannot be recomputed from the records, so it can never become
authoritative and then wrong. The only failure mode is staleness, which is detected
by a corpus hash embedded in the index header. When the records change and the index
has not been rebuilt, `dwhy check` reports it, and `dwhy index` fixes it. Do not edit
`INDEX.md` by hand.

### The seal: tamper-evident records

When you run `dwhy reseal <id>`, `dwhy` computes a hash over the record's core (the
key frontmatter fields plus the body up to the `## 結果` heading) and stores it in
`_meta/seal.json`. On every `dwhy check`, the hash is recomputed and compared. If the
sealed reasoning of a past decision was changed after it was sealed, the check fails.

The section after `## 結果` is deliberately left outside the seal. That is where you
append what actually happened once a decision plays out, without disturbing the record
of what was decided and why. The one other section allowed after `## 結果` is a single
`## 補注 (derived)` block, reserved for regeneratable annotations. `dwhy check` rejects
any other section placed after the outcome, and rejects a record that has no `## 結果`
heading at all.

The goal is modest but useful: the seal does not stop a determined editor, it makes an
after-the-fact change to a recorded decision visible instead of silent.

### Supersede chains

Decisions get replaced. Rather than deleting or rewriting the old record, you link the
new one to it:

```bash
dwhy supersede dw-20260101-oldrec dw-20260601-newrec
```

This marks the old record `superseded`, records `supersedes`/`superseded_by` links on
both sides, and reseals and reindexes them. `dwhy check` verifies the links are
symmetric and that the chain never forms a cycle. `dwhy why` and `dwhy status` walk the
chain so a search for an old topic always leads you to the decision that currently
holds.

## Optional Claude Code integration

If you use [Claude Code](https://claude.com/claude-code), `dwhy sweep` can capture
decisions straight from your session transcripts, so the log fills itself. It reads two
kinds of events:

- **AskUserQuestion answers.** When a substantial question with real options was
  answered, the question and the chosen option become a decision record.
- **`DECIDE:` lines.** An assistant line of the form `DECIDE: <conclusion> | <why>`
  is captured as a decision reached in conversation.

Everything else that does not carry enough context is written to a log rather than
promoted, and `dwhy audit` reports the gap between what fired and what was captured.

By default the sweep looks under `~/.claude/projects`. Override the base directory with
`DWHY_TRANSCRIPTS_DIR`:

```bash
export DWHY_TRANSCRIPTS_DIR="$HOME/.claude/projects"
dwhy sweep --dry-run     # preview what would be captured
dwhy sweep               # capture new decisions since the last sweep
dwhy sweep --all         # re-scan every transcript, ignoring the watermark
```

This integration is entirely optional. The core of `dwhy` (writing records, indexing,
searching, sealing, and superseding) works with no Claude Code setup at all.

## Testing

```bash
bash tests/test-dwhy.sh
```

The suite writes good and bad fixtures to a temporary directory and confirms that
`dwhy check` accepts the valid corpus and rejects each kind of corruption (dangling
references, vocabulary violations, broken seals, section injection past the seal
boundary, a stale index, and malformed derived edges). It also runs the transcript
sweep end to end against a synthetic transcript.

## License

MIT. See [LICENSE](LICENSE).
