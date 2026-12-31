# flix-web

A thin, Ktor-style web library for Flix. Flix 0.81.0 / Java 21.

It follows the officially recommended two-package split. The core stays `plain`, and Java interop is isolated in an `unrestricted` adapter.

| Package | Contents | Security |
|---|---|---|
| `packages/flix-web-core` | `Request` / `Response` / `Route` types, pure router, cookies, forms, typed `Int32`/`Int64` query/form helpers, multi-value query/form parsers, optional duplicate rejection, CORS, redirects/errors, path, query, JSON, and static files | `plain` |
| `packages/flix-web-jdk` | JDK `HttpServer` adapter; blocking `serve*`, non-blocking `start*` / `serverPort` / `stopServer`, handler entry points (`serveHandler*` / `startHandler*`), custom query parsers, configurable request limits, unhandled-exception `500` recovery, and `loadStaticDir` | `unrestricted` (your own code is always treated this way) |

## Use it from your Flix application

See the [JDK consumer quickstart](packages/flix-web-jdk/README.md#quickstart-your-own-application)
for a complete manifest and a loopback-only HTTP server with grouped routes
and typed query parameters. The example uses the published core 0.12.0 and
JDK 0.11.0. The standalone adapter continues to declare core 0.7.0; applications
explicitly select core 0.8.0 or later for route groups, 0.9.0 or later for
typed query helpers and strong-ETag `If-Range` handling, 0.10.0 or later
for typed form-field helpers, and 0.11.0 or later for `Int64`/multi-value
request helpers, `routerHandler`, `wrapRouter`, and `requireForm`. Select
core 0.12.0 or later for duplicate query and form field rejection.
Route handlers remain pure.

## Layout

```
flix-web/
  README.md
  LICENSE
  AGENTS.md                    # concise monorepo invariants, gotchas, and commands for AI agents
  CLAUDE.md                    # Claude Code pointer to AGENTS.md and .agents/skills/
  .agents/skills/              # progressive-disclosure skills (dev, release, audit)
  .github/
    PULL_REQUEST_TEMPLATE.md
    workflows/ci.yml           # core / integration / jdk / mounted consumer
  scripts/
    dev-check.sh               # fast targeted check runner (guards|core|jdk|integration|consumer|all)
    ci-local.sh                # runs the same checks as CI locally
    build-integration.sh       # assembles core + adapter into a temporary project and verifies it
    build-consumer.sh          # runs an app mounted against both candidate packages
    resolve-flix-jar.sh        # resolves/downloads the compiler for local checks
    test-fixture-tools.sh      # verifies test fixture helpers
    verify-published.py        # cold check of actual published releases
    test-verify-published.py   # offline verifier guard tests
    check-release-sync.py      # offline release/README/agent-doc sync guard
    test-check-release-sync.py # tests for check-release-sync.py
  packages/
    flix-web-core/             # public package 1
      flix.toml
      src/Web.flix, src/Web/{Method,Request,Response,Route,Middleware,Cookie,Cors,StaticFile,User,App}.flix
      test/                    # core HTTP and routing tests
      scripts/check-plain.sh
    flix-web-jdk/              # public package 2
      flix.toml                # declares the GitHub dependency on core
      src/Main.flix
      test/TestJdk.flix        # standalone adapter tests
```

Package-level API and limitation documentation is maintained in the corresponding READMEs.

## AI-assisted development

Monorepo-only agent instructions and tooling live strictly outside `packages/flix-web-*` (which are rsynced directly into standalone package repos and packed into `.fpkg` archives).

- [AGENTS.md](AGENTS.md) holds the hard invariants (`plain` core, standalone JDK pinned to Core `0.7.0`, Quickstart verifier contract, integration anchor), Flix `0.81.0` compiler gotchas, and environment notes.
- [CLAUDE.md](CLAUDE.md) points Claude Code to `AGENTS.md` and `.agents/skills/`.
- `.agents/skills/` provides focused workflows for development (`flix-web-dev`, including the Core `0.7.0` public API reference), releasing (`flix-web-release`), and RFC/security auditing (`flix-web-audit`).
- Use `bash scripts/dev-check.sh <guards|core|jdk|integration|consumer|all>` for fast targeted verification during edits. `guards` runs offline in CI and checks release manifests, Quickstart contract sync, `AGENTS.md` size, and skill frontmatter via `scripts/check-release-sync.py`.

## Local checks

```sh
bash scripts/ci-local.sh
```

The script downloads `flix.jar` (v0.81.0) to `/tmp/flix-web-ci/flix.jar`. If you already have it, pass `FLIX_JAR=/path/to/flix.jar bash scripts/ci-local.sh`.

## CI

GitHub Actions (`.github/workflows/ci.yml`) separates the core, source integration, standalone JDK, and mounted-consumer checks.

- `core` — the core's `check` / `test` / `check-plain` / `build-pkg`. Saves `package.fpkg` as an artifact.
- `integration` — assembles core + adapter with `scripts/build-integration.sh` and runs `check` / `test` / server startup + curl checks, including JSON echo, malformed JSON, redirects, cookies, form bodies, HEAD, static files (content types, ETag/304, ranges, If-Range, traversal, byte-exact PNG). This is a real behavior check that passes even before core is published.
- `jdk` — the adapter's standalone `check` / `test`, resolved against the released core v0.7.0 from GitHub.
- Mounted-consumer fixture — checks a disposable application using the actual candidate package archives as distinct mounted dependencies, including live HTTP requests through the public server entry point, typed queries, byte-exact binary/UTF-8 responses and framing headers.

## Released: core 0.12.0 and JDK 0.11.0

- **Core 0.12.0** adds `Web.Request.parseQueryUnique`, `parseFormUnique`,
  and `formDecodeUniqueStrict`. They return JSON 400 for repeated decoded
  names, including `?limit=1&%6Cimit=2`. The strict form decoder checks
  the media type first and returns 415 for unsupported content types.
- **JDK 0.11.0** adds [custom query parsing](packages/flix-web-jdk/README.md#custom-query-parsing)
  through `startHandlerOnWithQueryParser` and `serveHandlerOnWithQueryParser`.
  Pass `parseQueryUnique` to reject duplicate names before routing.
  Existing entry points keep the last value for each name.

The published pair passed the fresh consumer check using the tagged
quickstart and 12 live HTTP assertions.

## Previous release: core 0.11.0 and JDK 0.10.0

- **Core 0.11.0** tightens CORS origin validation by trimming only HTTP OWS
  (`SP` / `HTAB`) instead of `String.trim` (preserving CTL rejection such as
  `\u0007`), validating serialized origin syntax under wildcard `"*"`
  (rejecting `"null"`, commas, paths, CTLs, and non-ASCII), and deduplicating
  generated `OPTIONS` routes by normalized segments while skipping explicit
  `OPTIONS` routes. It adds `Route.routerHandler`, `Middleware.requireForm`,
  `Middleware.wrapRouter`, `Int64` path/query/form helpers, multi-value
  query/form parsers (`parseQueryAll`, `parseFormAll`, `formParamsAll`,
  `formDecodeAllStrict`), and response constructors (`html`, `conflictJson`,
  `unprocessableEntityJson`, `tooManyRequestsJson`, `serviceUnavailable`).
- **JDK 0.10.0** adds programmatic `Server` lifecycle APIs (`start`, `startOn`,
  `startWithLimit`, `startOnWithLimit`, `serverPort`, `stopServer`), handler
  entry points (`startHandlerOnWithLimit`, `serveHandlerOnWithLimit`,
  `startHandlerAt`, `serveHandlerAt`), and unhandled `Exception` recovery
  returning `500 Internal Server Error` with `Connection: close`. It removes
  the unused private `appHandlerWithLimit` helper so mounted consumer builds
  pass Flix redundancy checks cleanly.

The mounted-consumer fixture tests these changes across both freshly built
package archives at the actual HTTP boundary, and the published pair passes
the cold published-package verifier.

## Previous release: core 0.10.0 and JDK 0.9.0

- **Core 0.10.0** adds typed form-field validation helpers, multi-value
  `Request.headerValues` / `Response.headerValues`, `Response.withoutHeader`,
  `Response.notImplemented` (501), `Middleware.withDefaultResponseHeader`, and
  cookie-clearing helpers (`Cookie.expireOptions`, `Response.clearCookie`,
  `Response.clearCookieWithOptions`). It fixes RFC 6265 `cookie-octet`
  (`]` allowed, `\` rejected), tightens `Path` and `Domain` validation,
  skips empty `&`-segments in query/form parsing, treats CORS `Origin` and
  `Access-Control-Request-Method` as singletons while validating all
  `Access-Control-Request-Headers` lines, fixes single-dot hidden filename
  extensions, enforces strict `1*DIGIT` / syntax-before-satisfiability /
  `> Int32.MAX_VALUE` `Range` handling, and validates `If-None-Match` lists
  strictly on GET/HEAD only.
- **JDK 0.9.0** exports `loadStaticDir` (symlink-first check, safe stream
  cleanup, and empty fallback on invalid/unreadable paths), adds fail-closed
  `500` validation for outbound statuses outside `200..599` (including interim
  `1xx`), invalid/empty `Content-Type`, invalid header names, and
  CRLF/`obs-fold`/CTL/non-ASCII header values, returns JSON `501 Not Implemented`
  with `Connection: close` for unrecognized HTTP methods, and sanitizes access
  logs using the raw percent-encoded URI path with ASCII control bytes stripped.

The mounted-consumer fixture tests these changes across both freshly built
package archives at the actual HTTP boundary, and the published pair passes
the cold published-package verifier.

## Previous release: core 0.9.1 and JDK 0.8.0

- **Core 0.9.1** corrects CORS cache handling. Matched wrapped routes now vary
  on Origin even for missing or disallowed origins, merge and deduplicate
  existing Vary fields, and add the preflight request-method and request-header
  dimensions for OPTIONS. Existing route and origin-allow policies are
  unchanged; router-generated 404/405 responses still bypass route middleware.
  JSON and form Content-Type decisions require a single syntactically valid
  media type, while valid quoted parameters and vendor JSON subtypes remain
  supported. Malformed/duplicate types produce 415 in the strict decoders
  and JSON middleware.
- **JDK 0.8.0** keeps the default 1 MiB request-body limit for existing
  `serve` and `serveOn` calls. The additive `serveWithLimit` and
  `serveOnWithLimit` APIs configure the maximum number of request bytes;
  a valid empty body remains distinct from a failed read and an over-limit
  request. Read failures do not reach route handlers; rejected body reads
  prevent connection reuse, with 400 for failed or truncated body reads when a
  response can be delivered and 413 for oversized bodies. Response framing
  and the standalone core 0.7.0 dependency minimum remain unchanged.

The mounted-consumer fixture tests these changes against both freshly built
package archives at the actual HTTP boundary, including exact UTF-8 byte
limits. The published pair also passes the cold published-package verifier.

## Previous release: core 0.9.0 and JDK 0.7.1

- **Core 0.9.0** adds [typed query-parameter validation](packages/flix-web-core/README.md#typed-query-parameters)
  with optional, required and custom-decoded values. Malformed supplied values can
  return a JSON 400 instead of silently defaulting. Static-file responses now
  support strong-ETag `If-Range`: a stale or unsupported validator receives the
  complete representation. Static ETags now use SHA-256; upgrading invalidates
  previously cached rolling-hash ETags once. HTTP-date validators and multipart
  ranges remain unsupported.
- **JDK 0.7.1** corrects HTTP response framing for text, binary and empty bodies,
  as well as HEAD, no-content and conditional responses. The established
  `serve` and `serveOn` APIs and core 0.7.0 minimum dependency remain unchanged.
- **Developer tooling** makes integration and mounted consumer HTTP checks use
  loopback and dynamically allocated ports. Added coverage verifies byte lengths,
  repeated headers, typed queries and conditional static responses across the
  actual server boundary.

Flix 0.81.0, Java 21 and the plain-core / unrestricted-adapter security split
are unchanged.

## Previous release: core 0.8.1 and JDK 0.7.0

The adapter exposes the public server entry points required by a dependent
application, adds explicit host binding through `serveOn`, and ensures HTTP
205 Reset Content responses have no body. A new mounted
consumer fixture verifies package visibility and dependency compatibility,
in addition to the existing source integration tests. Core 0.8.1 fixes
HEAD requests with Range and preserves conditional ETag handling. The release
workflow now validates the target and builds the package before publishing.

## Previous release: core 0.8.0 and JDK 0.6.1

This release prioritizes route composition: mount a feature under a common path
such as `/api/v1`, nest groups, and apply existing middleware to just those
routes. It also adds `patch` and `options` builders alongside `get` and `post`.
Existing routes and HTTP behavior are unchanged. See the
[route group example](packages/flix-web-core/README.md#route-groups).

JDK 0.6.1 fixes query values containing literal question marks, preserving
subsequent values and parameters. Standalone JDK CI still uses the published
core 0.7.0; integration uses the new core sources. Multipart and streaming remain outside this release.

## Publishing

Flix dependencies only support packages published on GitHub; there are no local-path dependencies. The standalone `flix-web-core` and `flix-web-jdk` repositories were created and their v0.2.0 packages published on 2026-12-03.

Core [v0.12.0](https://github.com/eterny13/flix-web-core/releases/tag/v0.12.0) and JDK [v0.11.0](https://github.com/eterny13/flix-web-jdk/releases/tag/v0.11.0) are released. The adapter's standalone `flix check`/`test` resolve the released core v0.7.0 from GitHub. The `Release` workflow (package `core` or `jdk`, plus the version) checks the package, syncs it to the standalone repository, and creates the GitHub release. The `RELEASE_PAT` repository secret needs write access to `eterny13/flix-web-core` and `eterny13/flix-web-jdk`. Release order: core first, then jdk (its CI resolves the released core from GitHub, so a jdk change that needs a new core API goes in a separate PR after the core release).

## Verify published packages (read-only)

After the intended core and JDK tags have both been released, verify their
actual GitHub assets and tagged quickstart from a fresh temporary consumer:

```sh
python3 scripts/verify-published.py 0.12.0 0.11.0
```

Requires Python 3.11+, Java 21, Flix 0.81.0 (resolved using the existing
compiler helper; set `FLIX_JAR` or use `--flix-jar /path/to/flix.jar`) and
public GitHub access. No write credentials or preseeded package cache/lock
are needed. Checks the exact resolved package pair, SHA-256 of each
downloaded archive and manifest against GitHub release metadata and the
resolver lock, the embedded manifest, and the tagged JDK sample's compile
and 12 live HTTP assertions. The sample is compiled unchanged, then only
its loopback port is changed to a dynamically allocated port for the
HTTP check. The temporary server and consumer are cleaned up on failure
as well as success.

Arguments are explicit, matching published numeric versions (without
the leading `v`). This verifier targets the typed-query quickstart contract
introduced with core 0.9.0 / JDK 0.7.1. Older tags, mismatched quickstart
dependency pins, or a changed sample contract fail explicitly rather than
silently substituting source or declaring a different resolved pair valid.
Read-only means no repository or release writes; this command deliberately
compiles and runs the selected published code locally, so use only trusted
tags. The cold published-package check is separate from candidate-mounted
CI and the release workflow. CI runs the verifier's offline guard tests
without downloading published packages. Run the same guards locally with:

```sh
python3 scripts/test-verify-published.py
```

## Standalone demo

```sh
cd packages/flix-web-jdk
java -jar /path/to/flix.jar run
curl -i http://localhost:8080/users/42   # 200 User 42
curl -i "http://localhost:8080/search?q=flix"  # 200 Search: flix
curl -i -X POST -H 'Content-Type: application/json' -d '{"name":"alice"}' http://localhost:8080/echo
curl -i http://localhost:8080/static/index.html   # 200 static/html; css, js, png, nested files too
curl -i http://localhost:8080/static/missing.html # 404
curl -i http://localhost:8080/redirect          # 302 Location: /
curl -i http://localhost:8080/set-cookie        # 200 Set-Cookie: session=demo; ...
curl -i -H 'Cookie: session=abc' http://localhost:8080/cookie
curl -i -X POST -d 'name=alice+smith&role=admin' http://localhost:8080/form
curl -i -H 'Range: bytes=0-4' http://localhost:8080/static/hello.txt  # 206
```

`scripts/build-integration.sh` runs the same demo in a temporary project directly from the current sources, without requiring a new core release.
