# flix-web-jdk

The JDK `HttpServer` adapter for `flix-web-core`. All Java interop is confined here. Routing decisions are made by the core (`router`).

## What's included

- `Main.flix` — `serve(port, routes)` / `appHandler` / `toRequest` / `respond`. `main` is just `serve(8080, app())`.
- `test/TestJdk.flix` — 4 tests that exercise the core's demo routes through the adapter.

## Dependencies

```toml
[dependencies]
"github:eterny13/flix-web-core" = { version = "0.1.0", mount = "core", security = "plain" }
```

Flix dependencies only support packages published on GitHub; there are no local-path dependencies. This package resolves `flix-web-core` v0.1.0 from GitHub.

## How to verify without a published core

`scripts/build-integration.sh` at the repository root assembles the core and the adapter into a single temporary project and runs `check` / `test` / server startup + curl. It lets you verify everything right now without a GitHub dependency. The CI `integration` job uses the same script.

## Running it

```sh
java -jar flix.jar check
java -jar flix.jar test        # 4 tests
java -jar flix.jar run         # starts at http://localhost:8080/
```

## Limitations

- The request body is not read yet. `POST /users` returns 201, but the submitted body is not appended after `Created: `.
- Request headers are not copied into `Request` yet.
