# flix-web

A thin, Ktor-style web library for Flix. Flix 0.81.0 / Java 21.

It follows the officially recommended two-package split. The core stays `plain`, and Java interop is isolated in an `unrestricted` adapter.

| Package | Contents | Security |
|---|---|---|
| `packages/flix-web-core` | `Request` / `Response` / `Route` types, pure router, cookies, forms, CORS, redirects/errors, path, query, JSON, and static files | `plain` |
| `packages/flix-web-jdk` | JDK `HttpServer` adapter. `serve(port, routes)` | `unrestricted` (your own code is always treated this way) |

## Layout

```
flix-web/
  README.md
  LICENSE
  .github/workflows/ci.yml     # 3 jobs: core / integration / jdk
  scripts/
    ci-local.sh                # runs the same checks as CI locally
    build-integration.sh       # assembles core + adapter into a temporary project and verifies it
  packages/
    flix-web-core/             # public package 1
      flix.toml
      src/Web.flix, src/Web/{Method,Request,Response,Route,Middleware,Cookie,Cors,StaticFile,User,App}.flix
      test/                    # router and route-group tests
      scripts/check-plain.sh
    flix-web-jdk/              # public package 2
      flix.toml                # declares the GitHub dependency on core
      src/Main.flix
      test/TestJdk.flix        # 44 tests
```

The spec lives at `~/workspace/goals/flix-web-application-library/files/flix-web-spec.md` (working notes outside this repository). It is planned to move to `docs/spec.md` when published.

## Local checks

```sh
bash scripts/ci-local.sh
```

The script downloads `flix.jar` (v0.81.0) to `/tmp/flix-web-ci/flix.jar`. If you already have it, pass `FLIX_JAR=/path/to/flix.jar bash scripts/ci-local.sh`.

## CI

GitHub Actions (`.github/workflows/ci.yml`) has 3 jobs.

- `core` — the core's `check` / `test` / `check-plain` / `build-pkg`. Saves `package.fpkg` as an artifact.
- `integration` — assembles core + adapter with `scripts/build-integration.sh` and runs `check` / `test` / server startup + curl checks, including JSON echo, malformed JSON, redirects, cookies, form bodies, HEAD, static files (content types, ETag/304, ranges, traversal, byte-exact PNG). This is a real behavior check that passes even before core is published.
- `jdk` — the adapter's standalone `check` / `test`, resolved against the released core v0.7.0 from GitHub.

## Released: core 0.8.0 and JDK 0.6.1

This release prioritizes route composition: mount a feature under a common path
such as `/api/v1`, nest groups, and apply existing middleware to just those
routes. It also adds `patch` and `options` builders alongside `get` and `post`.
Existing routes and HTTP behavior are unchanged. See the
[route group example](packages/flix-web-core/README.md#route-groups).

JDK 0.6.1 fixes query values containing literal question marks, preserving
subsequent values and parameters. Standalone JDK CI still uses the published
core 0.7.0; integration uses the new core sources. Adapter configuration,
multipart and streaming remain outside this release.

## Publishing

Flix dependencies only support packages published on GitHub; there are no local-path dependencies. The standalone `flix-web-core` and `flix-web-jdk` repositories were created and their v0.2.0 packages published on 2026-12-03.

Core [v0.8.0](https://github.com/eterny13/flix-web-core/releases/tag/v0.8.0) and JDK [v0.6.1](https://github.com/eterny13/flix-web-jdk/releases/tag/v0.6.1) are released. The adapter's standalone `flix check`/`test` resolve the released core v0.7.0 from GitHub. The `Release` workflow (package `core` or `jdk`, plus the version) checks the package, syncs it to the standalone repository, and creates the GitHub release. The `RELEASE_PAT` repository secret needs write access to `eterny13/flix-web-core` and `eterny13/flix-web-jdk`. Release order: core first, then jdk (its CI resolves the released core from GitHub, so a jdk change that needs a new core API goes in a separate PR after the core release).

## Demo

```sh
cd packages/flix-web-jdk
java -jar flix.jar run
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

Before core is published, `scripts/build-integration.sh` runs the same demo in a temporary project.
