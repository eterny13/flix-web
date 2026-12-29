---
name: flix-web-dev
description: >-
  Use this skill when implementing features, fixing bugs, writing tests, or
  debugging compilation errors in flix-web-core or flix-web-jdk.
---

# flix-web Development Workflow

Follow these steps to iterate quickly without breaking package boundaries.

## 1. Check Package Scope First

- **Core (`packages/flix-web-core/`)**: pure Flix only (`plain`). Never add Java imports, `IO`, `unsafe`, or `unchecked_cast` — and avoid those words in `//` comments and identifiers because `scripts/check-plain.sh` only ignores `///` lines.
- **JDK (`packages/flix-web-jdk/`)**: compiles standalone against published Core `0.7.0`. Before calling any `core::` function or type, verify it appears in [core-0.7.0-api.md](./references/core-0.7.0-api.md).
- **Mounted consumer (`scripts/build-consumer.sh`)**: tests newly built candidate `.fpkg` archives together over live HTTP — add wire assertions here whenever changing public APIs, headers, framing, or limits.

## 2. Avoid Flix 0.81.0 Pitfalls

- Keep `@Test` functions small (< ~20 `Assert` calls) to avoid JVM `MethodTooLargeException` in generated closure classes.
- Import mounted types via `use core::...` before referencing them in function signatures (`core::Web.StaticFile.StaticFiles` inline is a parse error).
- Remember `Int8` is signed (`-128i8..127i8`): non-ASCII UTF-8 bytes are negative (`< 0i8`).
- Remember `String.splitOn(substr = d, "")` returns `"" :: Nil`, not `Nil`.
- Keep `serve(8080, appWith(loadStaticDir("static")))` intact in `packages/flix-web-jdk/src/Main.flix`'s `main()` (anchored by `scripts/build-integration.sh`).

## 3. Run Fast Targeted Checks

Start with the smallest target covering your edit, then finish with `all`:

```sh
bash scripts/dev-check.sh guards       # offline checks + AGENTS/skill/README sync
bash scripts/dev-check.sh core         # core check, test, check-plain, build-pkg
bash scripts/dev-check.sh jdk          # standalone jdk check & test vs Core 0.7.0
bash scripts/dev-check.sh integration  # assembled core + jdk + curl checks
bash scripts/dev-check.sh consumer     # candidate .fpkg mounted consumer + HTTP checks
bash scripts/dev-check.sh all          # full scripts/ci-local.sh
```

Note: `jdk`, `integration`, and `consumer` bind loopback ports. On macOS, run with `PATH="/opt/homebrew/bin:$PATH"` if `/usr/bin/git` is broken in your sandbox.

## 4. Validate Docs and Sync Before Committing

If you bumped a version or touched any README, `AGENTS.md`, or `.agents/skills/`:

```sh
python3 scripts/check-release-sync.py
```

Ensure `packages/flix-web-core/packages.lock` and `packages/flix-web-jdk/packages.lock` remain untouched and no `crash_report_*.txt` or `*.pyc` files are untracked.
