# AGENTS.md — flix-web

Guidance for AI coding agents working in `eterny13/flix-web`. Keep monorepo-only agent files at the repo root, `.agents/`, `.github/`, or `scripts/` — **never** inside `packages/flix-web-*` (which are rsynced directly into standalone package repositories and packed into `.fpkg` archives).

## Architecture

Flix 0.81.0 / Java 21 thin Ktor-style web library split into two public packages:

| Package | Security | Role |
|---|---|---|
| `packages/flix-web-core` | `plain` | Pure routing, `Method`, `Request`, `Response`, `Middleware`, `Cookie`, `Cors`, `StaticFile`, `User`, `App`. Zero Java interop or `IO`. |
| `packages/flix-web-jdk` | `unrestricted` | JDK `HttpServer` adapter (`src/Main.flix`). Owns transport framing, body limits, header/status sanitization, `loadStaticDir`, blocking `serve*`, and non-blocking `start*` / `stopServer` lifecycle. |

Release order is always **core first, then jdk**.

## Hard Invariants

1. **Core stays `plain`**: `packages/flix-web-core/src/Web/` must not contain Java imports, `IO`, `unsafe`, or `unchecked_cast`.
   - `packages/flix-web-core/scripts/check-plain.sh` is a grep check that filters out **only `///` doc-comment lines** (not `//` comments or code). Avoid the tokens `unsafe`, `IO`, `unchecked_cast`, `import java.`, `import com.`, and `import sun.` in identifiers, string literals, and `//` comments under `src/Web/`.
2. **Standalone JDK targets Core `0.7.0`**: `packages/flix-web-jdk/flix.toml` intentionally pins `"github:eterny13/flix-web-core" = { version = "0.7.0", mount = "core", security = "plain" }`.
   - Inside `packages/flix-web-jdk/`, only call `core::` symbols that exist in Core `0.7.0` (see [core-0.7.0-api.md](.agents/skills/flix-web-dev/references/core-0.7.0-api.md)).
   - Do **not** bump the JDK package's own `core` dependency unless you intend to drop `0.7.0` compatibility in a separate PR after a new Core release is published.
3. **Quickstart verifier contract**: `scripts/verify-published.py` downloads `packages/flix-web-jdk/README.md` from the published tag and parses `## Quickstart: your own application`.
   - Keep **exactly one** fenced `toml` block (pinning the exact release pair) and **exactly one** fenced `flix` block containing `optionalInt32QueryParam`, `optionalBoolQueryParam`, and `serveOn("127.0.0.1", 8080, routes())` serving `/api/health` and `/api/products`.
   - `scripts/check-release-sync.py` enforces this offline in CI.
4. **Integration rewrite anchor**: `scripts/build-integration.sh` expects `main()` in `packages/flix-web-jdk/src/Main.flix` to contain the exact line `serve(8080, appWith(loadStaticDir("static")))`.
5. **Do not touch `packages.lock` accidentally**: Never commit unrelated changes to `packages/flix-web-core/packages.lock` or `packages/flix-web-jdk/packages.lock`.

## Flix 0.81.0 Gotchas

- **JVM bytecode limit**: Large `@Test` functions with many `Assert` calls can crash the compiler with `MethodTooLargeException`. Split large tests into small focused `@Test` functions (under ~20 assertions each). Delete stray `crash_report_*.txt` if triggered.
- **Mounted package types**: In Flix, `core::Web.StaticFile.StaticFiles` cannot appear inline in parameter/return type annotations. Import types first: `use core::Web.StaticFile.{StaticFiles, fileHandler}`.
- **Reserved keyword `handler`**: Flix reserves `handler` for effect handlers; name `Handler` parameters `h`.
- **Pure `Handler` exceptions & `String.trim`**: Route handlers are pure (`Request -> Response`). `String.trim` strips ASCII control bytes (`<= 0x20`, e.g. `\u0007`), so use HTTP OWS (`SP` / `HTAB`) trimming before validating untrusted header values.
- **Signed bytes**: `Int8` is signed (`-128i8..127i8`). Non-ASCII UTF-8 bytes are `< 0i8`. For ASCII control-byte filtering that preserves UTF-8, check `(b >= 0i8 and b < 32i8) or b == 127i8`.
- **`String.splitOn`**: Splitting `""` returns `"" :: Nil` (never `Nil`). Guard empty segments explicitly when parsing delimited inputs.
- **RFC 6265 / 9110 strictness**: Keep `headerValues` case-insensitive across all matching header entries. Validate syntax before satisfiability for HTTP `Range` and fail closed on ambiguous singleton headers (`Content-Type`, `Origin`, `Access-Control-Request-Method`).

## Fast Verification Commands

Use `scripts/dev-check.sh` for fast targeted feedback instead of running everything on every edit:

```sh
bash scripts/dev-check.sh guards       # offline: preflight, fixture tools, verifier guards, release-sync
bash scripts/dev-check.sh core         # core check, test, check-plain, build-pkg
bash scripts/dev-check.sh jdk          # standalone jdk check & test vs Core 0.7.0 (needs loopback)
bash scripts/dev-check.sh integration  # core + jdk assembled + live curl suite (needs loopback)
bash scripts/dev-check.sh consumer     # candidate .fpkg mounted consumer + live HTTP (needs loopback)
bash scripts/dev-check.sh all          # full scripts/ci-local.sh
```

Before opening a PR, run `bash scripts/dev-check.sh all` (or verify every touched target + `guards`).

## Environment Notes (macOS)

- Use `/opt/homebrew/bin/git` if `/usr/bin/git` fails with an `xcode-select` error inside a sandbox.
- For `git push` / `git pull` when `osxkeychain` fails non-interactively:
  `/opt/homebrew/bin/git -c credential.helper= -c 'credential.helper=!/opt/homebrew/bin/gh auth git-credential' push ...`
- Use `gh ... --repo eterny13/flix-web` so `gh` calls the GitHub API directly without spawning local `git`.
- Run `scripts/verify-published.py` with `/opt/homebrew/bin/python3` if `python3` (e.g. pyenv) lacks OpenSSL `https`.

## Skills & Workflows

Activate the relevant skill under `.agents/skills/` when performing these tasks:

- `flix-web-dev` — implementing features/fixes across core and JDK, using `dev-check.sh`, and respecting Core `0.7.0` API limits.
- `flix-web-release` — bumping versions, opening/merging PRs, dispatching `release.yml` (`core` then `jdk`), cold-verifying with `verify-published.py`, and recording releases in root `README.md`.
- `flix-web-audit` — auditing HTTP RFC (9110 / 6265 / Fetch CORS) and JDK `HttpServer` behavior to find bugs and high-value additions for the next version.
