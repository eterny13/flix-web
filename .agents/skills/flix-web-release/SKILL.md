---
name: flix-web-release
description: >-
  Use this skill when bumping flix-web-core and/or flix-web-jdk versions,
  creating release PRs, dispatching .github/workflows/release.yml, running
  cold published-package verification, or recording a release in root README.md.
---

# flix-web Release Runbook

Release order is always **Core first, then JDK**, then cold verification, then a docs PR updating root `README.md`. Never manually push tags or force-push to `eterny13/flix-web-core` or `eterny13/flix-web-jdk`.

## 1. Version Bump & Package README Sync (PR 1)

1. Bump `version` in `packages/flix-web-core/flix.toml` and/or `packages/flix-web-jdk/flix.toml` (keep JDK's `flix-web-core` dependency at `0.7.0` unless intentionally changing minimum compatibility).
2. Update `packages/flix-web-core/README.md` (API notes + `## Usage` pin).
3. Update `packages/flix-web-jdk/README.md` (new `## <version>` notes + `## Quickstart: your own application` **single** `toml` block — keep the single `flix` block compatible with `scripts/verify-published.py`).
4. Verify offline sync and full CI locally:
   ```sh
   bash scripts/dev-check.sh guards
   PATH="/opt/homebrew/bin:$PATH" FLIX_JAR=/tmp/flix-web-ci/flix.jar bash scripts/ci-local.sh
   ```

## 2. Push, Open PR 1, Check CI, and Merge

On macOS where `osxkeychain` may fail non-interactively, override the credential helper with `gh`:

```sh
/opt/homebrew/bin/git -c credential.helper= -c 'credential.helper=!/opt/homebrew/bin/gh auth git-credential' push -u origin <branch>
/opt/homebrew/bin/gh pr create --repo eterny13/flix-web --head <branch> --base main --title "..." --body "..."
/opt/homebrew/bin/gh pr checks <pr> --repo eterny13/flix-web --watch
/opt/homebrew/bin/gh pr merge <pr> --repo eterny13/flix-web --squash --delete-branch
```

Sync local `main` and wait for the `main` push CI run:

```sh
/opt/homebrew/bin/git checkout main
/opt/homebrew/bin/git -c credential.helper= -c 'credential.helper=!/opt/homebrew/bin/gh auth git-credential' pull --ff-only origin main
/opt/homebrew/bin/gh run list --repo eterny13/flix-web --branch main --workflow ci.yml --limit 1 --json databaseId,headSha,status,conclusion
/opt/homebrew/bin/gh run watch <run-id> --repo eterny13/flix-web --exit-status
```

## 3. Dispatch Release Workflows (Core First, Then JDK)

```sh
/opt/homebrew/bin/gh workflow run release.yml --repo eterny13/flix-web -f package=core -f version=<CORE_VER>
# Watch the printed run ID until conclusion == success:
/opt/homebrew/bin/gh run watch <core-run-id> --repo eterny13/flix-web --exit-status

/opt/homebrew/bin/gh workflow run release.yml --repo eterny13/flix-web -f package=jdk -f version=<JDK_VER>
/opt/homebrew/bin/gh run watch <jdk-run-id> --repo eterny13/flix-web --exit-status
```

If either workflow fails, stop and inspect logs — never create manual tags or retry blindly.

## 4. Cold-Verify Published Packages

Use a Python binary with OpenSSL `https` support (e.g. `/opt/homebrew/bin/python3`):

```sh
/opt/homebrew/bin/python3 scripts/verify-published.py <CORE_VER> <JDK_VER> --flix-jar /tmp/flix-web-ci/flix.jar
```

Must end with: `=== PUBLISHED Core <CORE_VER> + JDK <JDK_VER>: ALL OK ===`.

## 5. Record Release in Root `README.md` (PR 2)

1. Branch `docs/released-core-<CORE_VER>-jdk-<JDK_VER>` from `main`.
2. Update root `README.md` (summary table, quickstart note, `## Released`, `## Previous release`, `## Publishing` links, `verify-published.py` command).
3. Verify:
   ```sh
   python3 scripts/check-release-sync.py --check-root-readme
   ```
4. Commit, push via `gh auth git-credential`, open PR 2 with `--repo eterny13/flix-web`, watch CI checks, merge with `--squash --delete-branch`, sync local `main`, and delete merged local branches.
