---
title: Use SQLite for the demo app's storage
type: decision
summary: Store the prototype's data in one SQLite file instead of running a separate database server.
status: active
created: 2026-01-15
updated: 2026-01-15
id: dw-20260115-a1b2c3
category: tech
scope: demo-app
decided_by: team
source: manual
source_ref: "manual:example-sqlite"
---

# Use SQLite for the demo app's storage

## Decision
Keep all of the demo app's data in a single SQLite file. Revisit only if the app
outgrows a single machine or needs concurrent writers.

## Context
The demo runs on one small server with a handful of users. Operational simplicity
matters more than write throughput at this stage, and a file-based store means
zero extra services to run, back up, or monitor.

## Alternatives considered
- Postgres: more capable, but adds a service to operate and back up for no benefit
  at the current scale.
- Flat JSON files: no query layer, and concurrent writes are hard to get right.

## 結果
- (pending)
