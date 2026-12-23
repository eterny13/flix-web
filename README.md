# flix-web

A thin, Ktor-style web library for Flix. Flix 0.81.0 / Java 21.

It follows the officially recommended two-package split. The core stays `plain`, and Java interop is isolated in an `unrestricted` adapter.

| Package | Contents | Security |
|---|---|---|
| `packages/flix-web-core` | `Request` / `Response` / `Route` types, pure router, cookies, forms, CORS, redirects/errors, path, query, JSON, and static files | `plain` |
| `packages/flix-web-jdk` | JDK `HttpServer` adapter; `serve(port, routes)` and `serveOn(host, port, routes)` (public in JDK 0.7.0) | `unrestricted` (your own code is always treated this way) |

## Use it from your Flix application

See the [JDK consumer quickstart](packages/flix-web-jdk/README.md#quickstart-your-own-application)
for a complete manifest and a loopback-only HTTP server with grouped routes.
The example uses the published JDK 0.7.0; core 0.8.1 is the latest core release.
Use core 0.8.0 or later for route groups.
The standalone adapter continues to declare core 0.7.0; applications explicitly
select core 0.8.0 or later to use route groups. Route handlers remain pure.

## Layout

```
flix-web/
  README.md
  LICENSE
  .github/workflows/ci.yml     # core / integration / jdk / mounted consumer
  scripts/
    ci-local.sh                # runs the same checks as CI locally
    build-integration.sh       # assembles core + adapter into a temporary project and verifies it
    build-consumer.sh          # runs an app mounted against both candidate packages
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

## Local checks

```sh
bash scripts/ci-local.sh
```

The script downloads `flix.jar` (v0.81.0) to `/tmp/flix-web-ci/flix.jar`. If you already have it, pass `FLIX_JAR=/path/to/flix.jar bash scripts/ci-local.sh`.

## CI

GitHub Actions (`.github/workflows/ci.yml`) separates the core, source integration, standalone JDK, and mounted-consumer checks.

- `core` — the core's `check` / `test` / `check-plain` / `build-pkg`. Saves `package.fpkg` as an artifact.
- `integration` — assembles core + adapter with `scripts/build-integration.sh` and runs `check` / `test` / server startup + curl checks, including JSON echo, malformed JSON, redirects, cookies, form bodies, HEAD, static files (content types, ETag/304, ranges, traversal, byte-exact PNG). This is a real behavior check that passes even before core is published.
- `jdk` — the adapter's standalone `check` / `test`, resolved against the released core v0.7.0 from GitHub.
- Mounted-consumer fixture — checks a disposable application using the actual candidate package archives as distinct mounted dependencies, including a live HTTP request through the public server entry point.

## Next release candidates (unreleased)

- **Core 0.9.0**: typed query-parameter helpers for request validation and
  conditional single-range static-file responses using strong ETag `If-Range`
  validators. The existing request, routing and response APIs remain available.
- **JDK 0.7.1**: HTTP response framing corrections at the server boundary.
  The adapter remains compatible with core 0.7.0 and the existing public
  `serve` / `serveOn` entry points.
- **Developer tooling**: local HTTP integration checks use a loopback address
  and a dynamically allocated port to avoid colliding with other servers.

These are release candidates under development, not published packages.
The quickstart and publishing links below continue to refer to the latest
published versions. Flix 0.81.0, Java 21 and the plain-core / unrestricted-
adapter security split are unchanged.

## Released: core 0.8.1 and JDK 0.7.0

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

Core [v0.8.1](https://github.com/eterny13/flix-web-core/releases/tag/v0.8.1) and JDK [v0.7.0](https://github.com/eterny13/flix-web-jdk/releases/tag/v0.7.0) are released. The adapter's standalone `flix check`/`test` resolve the released core v0.7.0 from GitHub. The `Release` workflow (package `core` or `jdk`, plus the version) checks the package, syncs it to the standalone repository, and creates the GitHub release. The `RELEASE_PAT` repository secret needs write access to `eterny13/flix-web-core` and `eterny13/flix-web-jdk`. Release order: core first, then jdk (its CI resolves the released core from GitHub, so a jdk change that needs a new core API goes in a separate PR after the core release).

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
