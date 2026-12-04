# flix-web-core

The core of a thin, Ktor-style web library for Flix. It contains only pure routing and the `Request` / `Response` types. There is no Java interop at all.

## What's included

- `Web.Method` — `Get` / `Post` / `Put` / `Delete` / `Head` / `Options` / `Patch` plus `fromString` / `toString` / `eq`.
- `Web.Request` — `method` / `path` / `queryParams` / `headers` / `params` / `body`. `percentDecode` decodes UTF-8 percent-encoded strings byte by byte, and `parseQuery` turns `?q=flix&lang=en` into a decoded `Map`. `param` / `queryParam` / `header` retrieve a single value, and `withHeaders` / `withParams` update headers or path parameters.
- `Web.Response` — `status` / `contentType` / `body`. Provides `ok` / `json` / `created` / `notFound` / `methodNotAllowed`.
- `Web.Route` — `Route` (method, pattern, handler) and `router`. Segments such as `{id}` are captured into `Request.params`. If no route matches, it returns 404; if the path matches but the method differs, it returns 405.
- `Web.App` — the demo route table. `GET /`, `GET /health`, `GET /users/{id}`, `GET /search?q=...`, `POST /users` (201).

## Security

This package is built as `plain` (the dependency declaration in `flix-web-jdk` specifies `security = "plain"`). It cannot use Java `import`s, Java method calls, `unsafe`, or unchecked casts. `scripts/check-plain.sh` verifies this with grep.

## Usage (from a dependent package)

```toml
[dependencies]
"github:eterny13/flix-web-core" = { version = "0.2.0", mount = "core", security = "plain" }
```

```flix
use core::Web.Route.{Route, router}
use core::Web.App.app

def main(): Unit \ IO = serve(8080, app())
```

## Running it

Prerequisites: Java 21+ and `flix.jar` (v0.81.0). `flix.jar` is not included in the repository. `scripts/ci-local.sh` (at the repository root) downloads it.

```sh
java -jar flix.jar check
java -jar flix.jar test        # 27 tests
bash scripts/check-plain.sh
java -jar flix.jar build-pkg   # produces artifact/package.fpkg
```

## Limitations

- JSON conversion (`Util.Json`) is not implemented yet. `/health` still uses hand-written JSON.
