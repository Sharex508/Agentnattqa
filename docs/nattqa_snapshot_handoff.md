# NATTQA Snapshot Handoff

This workspace is a temporary full-state snapshot of the active NATTQA `sf_repo_ai` environment.

## What this snapshot is for

Use this repo on another laptop so work can continue without rebuilding the current NATTQA backend state from scratch.

This snapshot is intended to preserve:

- current backend code
- UI automation code
- local UI feature definitions
- run history metadata
- indexed runtime database
- local NATT Salesforce metadata repo snapshot

## Important state inside this repo

- runtime database:
  - `data/index.sqlite`
- UI automation definitions and run artifacts:
  - `data/ui_features/`
- local NATT metadata source:
  - `data/repos/local/natt-qa/`

## What will still need to be redone on a new laptop

Even with this snapshot copied or cloned, these items are machine-specific and must be recreated:

- Salesforce CLI authentication
- ngrok session
- local browser permissions
- Playwright browser runtime if not already installed

## One-command bootstrap

Run:

```bash
cd "/path/to/this/repo"
./scripts/bootstrap_nattqa_snapshot.sh
```

## Manual startup after bootstrap

Terminal 1:

```bash
cd "/path/to/this/repo"
source .venv/bin/activate
./scripts/start_api.sh
```

Terminal 2:

```bash
cd "/path/to/this/repo"
source .venv/bin/activate
./scripts/start_ngrok.sh
```

## Health check

```bash
curl http://127.0.0.1:8001/sf-repo-ai/health
curl http://127.0.0.1:8001/sf-repo-ai/ui-features/catalog
```

## Notes for Codex on the new laptop

When opening this repo on the next laptop, Codex should treat this as the source of truth for the current NATTQA state.

Operational rules:

1. Do not rebuild or wipe `data/index.sqlite` unless explicitly requested.
2. Reuse the existing `data/ui_features/` state instead of recreating saved UI features.
3. Reuse `data/repos/local/natt-qa/` as the current local Salesforce metadata snapshot.
4. Ask only for the missing machine-specific items:
   - Salesforce login
   - ngrok restart
   - browser permissions if UI automation is needed
5. Start from health checks first:
   - `/sf-repo-ai/health`
   - `/sf-repo-ai/ui-features/catalog`
6. Prefer continuing existing NPS UI automation state over creating duplicate features.

## Recommended first prompt for Codex on the next laptop

Use something like:

```text
This repo is a transferred NATTQA snapshot. Do not rebuild state. Reuse the existing data/index.sqlite, data/ui_features, and data/repos/local/natt-qa. Help me validate health, restore Salesforce login if needed, and continue from the saved NPS UI automation features.
```
