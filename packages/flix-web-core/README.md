# flix-web-core

The core of a thin, Ktor-style web library for Flix. It contains only pure routing and the `Request` / `Response` types. There is no Java interop at all.

## What's included

- `Web.Method` — `Get` / `Post` / `Put` / `Delete` / `Head` / `Options` / `Patch` plus `fromString` / `toString` / `eq`.
- `Web.Request` — `method` / `path` / `queryParams` / `headers` / `params` / `body`. `percentDecode` decodes UTF-8 percent-encoded strings byte by byte, `parseQuery` turns `?q=flix&lang=en` into a decoded `Map`, `jsonBody` parses the body with `Util.Json`, and `jsonDecode` / `jsonDecodeStrict` decode it into a typed value through `FromJson`. `mediaType` / `isJson` read the `Content-Type` (case-insensitive, parameters ignored, `+json` accepted); `jsonDecodeStrict` additionally returns a ready-made 415 (wrong Content-Type) or 400 `{"error": ...}` response. `param` / `queryParam` / `header` retrieve a single value, and `withHeaders` / `withParams` update headers or path parameters.
- `Web.Response` — `status` / `contentType` / `body` / `headers`. `withHeader` sets a response header (case-insensitive replace) and `header` reads one. Provides `ok` / `json` (raw JSON string) / `jsonOf` (compact JSON value) / `jsonOfValue` / `createdJsonOfValue` (via `ToJson`) / `errorJson` / `badRequestJson` / `unsupportedMediaType` / `created` / `noContent` (204) / `notFound` and `methodNotAllowed` (both JSON `{"error": ...}`) / `methodNotAllowedWith` (405 plus an `Allow` header).
- `Web.Route` — `Route` (method, pattern, handler) and `router`. Segments such as `{id}` are captured into `Request.params`. If no route matches, it returns 404; if the path matches but the method differs, it returns 405 with an `Allow` header listing the methods the path supports.
- `Web.Middleware` — pure `Handler -> Handler` wrappers: `identity` / `compose` / `chain` (first is outermost) / `mapRequest` / `mapResponse` / `withResponseHeader` / `requireJson` (415 for POST/PUT/PATCH that are not JSON) / `wrapRoutes`. Route middleware wraps handlers only, so router-made 404/405 responses do not pass through it. Logging is not here (it needs IO); the adapter logs.
- `Web.Request` also has `paramInt32` (path parameter as `Int32`) and `requireInt32Param` (ready-made 400 on failure).
- `Web.App` — the demo route table. `GET /`, JSON `GET /health`, `GET /users/{id}`, `GET /search?q=...`, `POST /users` (201), JSON `POST /echo` (400 for malformed JSON), typed JSON `POST /users-json` (201; 400 for bad JSON; 415 unless `Content-Type` is JSON), `PUT /users/{id}` (JSON body, integer id; 200 echo, 400, or 415) and `DELETE /users/{id}` (204). Every demo response carries `X-Content-Type-Options: nosniff` through a middleware.

## Security

This package is built as `plain` (the dependency declaration in `flix-web-jdk` specifies `security = "plain"`). It cannot use Java `import`s, Java method calls, `unsafe`, or unchecked casts. `scripts/check-plain.sh` verifies this with grep.

## Usage (from a dependent package)

```toml
[dependencies]
"github:eterny13/flix-web-core" = { version = "0.5.0", mount = "core", security = "plain" }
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
java -jar flix.jar test        # 71 tests
bash scripts/check-plain.sh
java -jar flix.jar build-pkg   # produces artifact/package.fpkg
```

## Releasing

The monorepo's `.github/workflows/release.yml` workflow publishes this package. After the version and implementation changes are merged, run it with package `core` and the matching version. It checks and builds this package, syncs it to the standalone repository, and creates the GitHub release. The `RELEASE_PAT` repository secret needs write access to `eterny13/flix-web-core`.

## Limitations

- JSON support uses standard `Util.Json` values. Numbers use `BigDecimal`, compact output sorts object keys, and parsing is limited to 128 levels of nesting. Typed decoding needs hand-written `FromJson` / `ToJson` instances (Flix has no automatic derivation); see `Web.User`. `Request.body` is already read by the adapter, so the request size limit (413) is enforced there, not in core.
