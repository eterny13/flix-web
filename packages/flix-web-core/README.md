# flix-web-core

The core of a thin, Ktor-style web library for Flix. It contains only pure routing and the `Request` / `Response` types. There is no Java interop at all.

## What's included

- `Web.Method` — `Get` / `Post` / `Put` / `Delete` / `Head` / `Options` / `Patch` plus `fromString` / `toString` / `eq`.
- `Web.Request` — `method` / `path` / `queryParams` / `headers` / `params` / `body`. `percentDecode` decodes UTF-8 percent-encoded strings byte by byte, `parseQuery` / `parseQueryAll` parse query strings into single- or multi-value maps, `jsonBody` parses the body with `Util.Json`, and `jsonDecode` / `jsonDecodeStrict` decode it into a typed value through `FromJson`. `mediaType` / `isJson` read the `Content-Type` (case-insensitive, parameter values not interpreted, `+json` accepted); `jsonDecodeStrict` additionally returns a ready-made 415 (wrong Content-Type) or 400 `{"error": ...}` response. `param` / `queryParam` / `header` / `headerValues` retrieve path, query, or header values, and `withHeaders` / `withParams` update headers or path parameters. `cookies` / `cookie` parse the `Cookie` request header. `isForm` checks `application/x-www-form-urlencoded`, `parseForm` / `parseFormAll` / `formParams` / `formParamsAll` decode `+` as space plus percent-encoding, `formDecodeStrict` / `formDecodeAllStrict` return a ready-made 415 response when the Content-Type is wrong, and typed `Int32` / `Int64` / `Bool` / custom helpers validate path, query, and form inputs.
- `Web.Response` — `status` / `contentType` / `body` / `bodyBytes` / `headers`. `binary` / `binaryWithStatus` build responses with a raw byte body (static images, fonts, partial content), served without a UTF-8 round trip. `withHeader` sets a response header (case-insensitive replace), `addHeader` appends (for multiple `Set-Cookie` headers), `withoutHeader` removes one (case-insensitive), `headerValues` reads every matching value, and `header` reads the first. `withCookie` / `withCookieOptions` add a validated `Set-Cookie` header, and `clearCookie` / `clearCookieWithOptions` expire one with `Max-Age=0`. Provides `ok` / `html` / `json` (raw JSON string) / `jsonOf` (compact JSON value) / `jsonOfValue` / `createdJsonOfValue` (via `ToJson`) / `errorJson` / `badRequestJson` / `conflictJson` / `unprocessableEntityJson` / `tooManyRequestsJson` / `unsupportedMediaType` / `created` / `noContent` (204) / `notFound` and `methodNotAllowed` (both JSON `{"error": ...}`) / `methodNotAllowedWith` (405 plus an `Allow` header) / `notModified` (304) / `unauthorized` / `forbidden` / `internalServerError` / `notImplemented` (501) / `serviceUnavailable` (503) / `redirect` plus `movedPermanently` / `found` / `seeOther` / `temporaryRedirect` / `permanentRedirect` with a `Location` header.
- `Web.Cookie` — `CookieOptions` with safe defaults (`Path=/`, `HttpOnly`, `SameSite=Lax`) and builders (`withPath` / `withoutPath` / `withDomain` / `withMaxAge` / `expireOptions` / `withHttpOnly` / `withSecure` / `withSameSite` / `withoutSameSite`). `parse` parses a `Cookie` request header; `serialize` renders a `Set-Cookie` value and returns None for invalid names, values, or attributes, preventing header injection.
- `Web.Route` — `Route` (method, pattern, handler), `router`, and `routerHandler`. Segments such as `{id}` are captured into `Request.params`; a trailing `*` (e.g. `/static/*`) captures the remaining path, slashes included, as the parameter `*` (`Request.wildcard`). HEAD requests fall back to the matching GET route unless an explicit `head` route exists; the adapter omits the body on HEAD. If no route matches, it returns 404; if the path matches but the method differs, it returns 405 with an `Allow` header listing the methods the path supports (GET implies HEAD).
- `Web.Middleware` — pure `Handler -> Handler` wrappers: `identity` / `compose` / `chain` (first is outermost) / `mapRequest` / `mapResponse` / `withResponseHeader` / `withDefaultResponseHeader` / `requireJson` / `requireForm` (415 for POST/PUT/PATCH that are not JSON or form-encoded) / `wrapRoutes` (handlers only) / `wrapRouter` (includes router-made 404/405). Logging is not here (it needs IO); the adapter logs.
- `Web.Cors` — `CorsConfig` with `defaultConfig` and builders (`withAllowOrigins` / `withAllowMethods` / `withAllowHeaders` / `withExposeHeaders` / `withAllowCredentials` / `withMaxAge` / `withoutMaxAge`). `middleware` adds CORS headers for allowed origins, answers preflight requests with 204 (or 403 when origin, method, or headers are rejected), and preserves the underlying response for normal requests without an allowed `Origin` (subject to the cache metadata described below). `apply` wraps routes and generates per-pattern OPTIONS routes without introducing a catch-all, so unknown paths still 404.
- `Web.Request` also has `paramInt32` (path parameter as `Int32`) and `requireInt32Param` (ready-made 400 on failure).
- `Web.StaticFile` — pure static-file support: `safeRelativePath` (percent-decodes and rejects `..`, absolute paths, drive letters, backslashes and NUL), `contentType` (extension -> `Content-Type`, e.g. `.html` / `.css` / `.js` / `.png`, with a charset on text types), `extension`, and an in-memory `StaticFiles` table (`file` / `lookup` / `response` / `conditionalResponse` / `fileHandler`). Each file gets a deterministic strong `etag`; `conditionalResponse` handles `If-None-Match` -> 304 (including weak and list forms) and single byte ranges on GET (`Range: bytes=start-end`, `start-`, `-suffix`) -> 206 with `Content-Range`, or 416 with `bytes */total` when unsatisfiable, plus `Accept-Ranges: bytes`. HEAD ignores Range while still supporting conditional ETag responses. Reading the disk is the adapter's job; `fileHandler` serves `GET /static/*` from the table and answers 404 for missing or unsafe paths.
- `Web.App` — the demo route table. `GET /`, JSON `GET /health`, `GET /users/{id}`, `GET /search?q=...`, `POST /users` (201), JSON `POST /echo` (400 for malformed JSON), typed JSON `POST /users-json` (201; 400 for bad JSON; 415 unless `Content-Type` is JSON), `PUT /users/{id}` (JSON body, integer id; 200 echo, 400, or 415), `DELETE /users/{id}` (204), `GET /redirect`, `GET /set-cookie`, `GET /cookie`, `POST /form` (415 unless form-encoded), and `GET /static/*` (404 unless `appWith` was given files). Every demo response carries `X-Content-Type-Options: nosniff` through a middleware.

## 0.12.0 — Reject duplicate query parameters and form fields

Use these `Web.Request` helpers when a field should appear at most once.

- `parseQueryUnique(raw)` and `parseFormUnique(raw)` return
  `Result[Response, Map[String, String]]`. Repeated names produce JSON 400
  without echoing the name or value, even if the values are identical.
- `formDecodeUniqueStrict(req)` first checks for
  `application/x-www-form-urlencoded`. A missing, ambiguous or unsupported
  content type produces JSON 415 before the duplicate check.

Names are case-sensitive and compared after decoding. For example,
`limit=1&%6Cimit=2` is a duplicate. In `a+b=1&a%20b=2`, the names match
only in a form because a query preserves the literal plus sign.
Empty segments are ignored. Flags still have an empty value.

Pass `parseQueryUnique` to the JDK 0.11.0 query parser entry points to
reject duplicates before routing. The standard `parseQuery` and `parseForm`
keep the last value. Use `parseQueryAll` or `parseFormAll` to keep all
values in order.

## 0.11.0: global router wrapping, Int64/multi-value parsers, and CORS origin checks

- **Global router middleware**: `Web.Route.routerHandler(routes)` and
  `Web.Middleware.wrapRouter(mw, routes)` wrap the entire router so global
  middleware also applies to router-generated `404` and `405` responses.
- **Form middleware**: `Web.Middleware.requireForm()` rejects POST/PUT/PATCH
  requests whose `Content-Type` is not `application/x-www-form-urlencoded`
  with JSON `415`.
- **Int64 helpers**: `paramInt64`, `requireInt64Param`, `queryParamInt64`,
  `optionalInt64QueryParam`, `requireInt64QueryParam`, `formFieldInt64`,
  `optionalInt64FormField`, and `requireInt64FormField`.
- **Multi-value query/form parsers**: `parseQueryAll`, `parseFormAll`,
  `formParamsAll`, and `formDecodeAllStrict` preserve repeated keys in order
  and skip empty `&`-segments.
- **Response constructors**: `html`, `conflictJson` (409),
  `unprocessableEntityJson` (422), `tooManyRequestsJson` (429), and
  `serviceUnavailable` (503).
- **CORS fixes**: wildcard `"*"` now matches only syntactically valid
  `scheme://authority` origins (rejecting `"null"`, comma-separated lists,
  paths, control bytes, and non-ASCII values). `Cors.apply` deduplicates
  generated `OPTIONS` routes by normalized segments and skips patterns that
  already declare an explicit `OPTIONS` route.

## 0.10.0: typed forms, cookie/header helpers, and HTTP strictness

- **Header and response helpers**: `Web.Request.headerValues`,
  `Web.Response.headerValues`, `Web.Response.withoutHeader`,
  `Web.Response.notImplemented` (501), `Web.Middleware.withDefaultResponseHeader`.
- **Typed form-field helpers**: `formField`, `formFieldInt32`,
  `requireFormField`, `decodeOptionalFormField`, `decodeRequiredFormField`,
  `optionalInt32FormField`, `requireInt32FormField`, `optionalBoolFormField`,
  and `requireBoolFormField` validate decoded `Map[String, String]` maps from
  `formDecodeStrict` or `formParams` without echoing invalid values in 400 JSON.
- **Query and form parsing**: empty `&`-delimited segments (such as `a=1&&b=2&`)
  no longer insert a bogus `"" -> ""` entry; `=x`, `flag`, and `empty=` keep
  their existing behavior.
- **Cookies**: `Cookie.expireOptions`, `Response.clearCookie`, and
  `Response.clearCookieWithOptions` emit `Max-Age=0`. Fixes RFC 6265
  `cookie-octet` so `]` (`0x5D`) is allowed and `\` (`0x5C`) is rejected,
  and tightens `Path` to printable US-ASCII without `;` and `Domain` to valid
  RFC 1034 / RFC 1123 hostnames (1..253 bytes, labels 1..63 alnum/hyphen).
- **CORS**: `Origin` and `Access-Control-Request-Method` are treated as
  singleton fields (repeated values fail preflight with 403 and omit
  `Access-Control-Allow-Origin` on normal requests while keeping `Vary`).
  All `Access-Control-Request-Headers` lines are validated as RFC 9110 tokens
  and checked against `allowHeaders`; wildcard policies echo deduplicated
  tokens across lines and omit `*` when credentials are enabled and no headers
  were requested.
- **Static files**: single-dot hidden files such as `.gitignore` and `dir/.env`
  now report extension `""` (while `.eslintrc.json` still reports `"json"`).
  `Range` requires strict `1*DIGIT` positions with no whitespace around `-` or
  after `bytes=`, validates syntax before satisfiability, and handles byte
  offsets larger than `Int32.MAX_VALUE`. `If-None-Match` runs only for GET/HEAD
  and validates every entity-tag list line strictly (`*` allowed only alone on
  a single line).

## 0.9.0: static validators

Core 0.9.0 adds `If-Range` for GET: a single exact strong ETag permits a
single byte-range request to resume, while stale, weak, date-based, repeated or
malformed validators fall back to the complete 200 representation. `If-None-Match`
retains priority, now including multiple header lines and opaque quoted tags
containing commas. Repeated `Range` field lines fall back to the full response.
The strong ETag generated by `StaticFile.file` is now the SHA-256 digest of the
raw file bytes; legacy rolling-hash ETags change when you upgrade, so clients
will revalidate once. HTTP-date `If-Range` validators are not supported.

## CORS cache correctness (0.9.1)

The middleware adds `Vary: Origin` on all wrapped responses, including
requests without an Origin, requests from denied origins, HEAD and 304.
Even the default wildcard policy needs this because CORS response headers
are not sent by the middleware when the request lacks Origin. Wrapped OPTIONS
responses also vary by `Access-Control-Request-Method` and
`Access-Control-Request-Headers`, including rejected and plain OPTIONS.
Existing Vary fields are merged case-insensitively, with duplicate members
removed and `Vary: *` preserved. Other response data and CORS policy are unchanged.

This metadata is applied only to responses that pass through the middleware;
router-generated 404/405 responses remain unchanged. Apply CORS to all routes
where the policy is relevant, and ensure later middleware does not replace
the resulting Vary header. See [Fetch: CORS and HTTP caches](https://fetch.spec.whatwg.org/#cors-protocol-and-http-caches)
and [RFC 9110 §12.5.5](https://www.rfc-editor.org/rfc/rfc9110.html#section-12.5.5).

## Security

This package is built as `plain` (the dependency declaration in `flix-web-jdk` specifies `security = "plain"`). It cannot use Java `import`s, Java method calls, `unsafe`, or unchecked casts. `scripts/check-plain.sh` verifies this with grep.

## Usage (from a dependent package)

The following manifest targets core 0.12.0. The route-group example below
requires core 0.8.0 or later, typed query helpers require core 0.9.0 or
later, typed form-field helpers require core 0.10.0 or later, and global
router wrapping / `Int64` / multi-value parsers require core 0.11.0 or later.
Duplicate rejection requires core 0.12.0 or later.
The JDK adapter 0.11.0 declares core 0.7.0 as its own dependency.
Applications using newer core APIs should select the required core version
explicitly. GitHub dependency resolution requires the corresponding package
release to be available.

```toml
[dependencies]
"github:eterny13/flix-web-core" = { version = "0.12.0", mount = "core", security = "plain" }
```

```flix
use core::Web.App.app
use core::Web.Method.Get
use core::Web.Request.mk
use core::Web.Response.Response
use core::Web.Route.router

def demoResponse(): Response =
    let req = mk(Get, "/health", Map.empty(), "");
    router(app(), req)
```

## Route groups

Since core 0.8.0, `group(prefix, routes)` adds a common path prefix without
changing the order, methods, or handlers of its routes. A child pattern of `/`
matches the prefix itself, and groups can be nested.

```flix
use core::Web.Route.{Route, get, group}
use core::Web.Response.ok
use core::Web.Middleware.{wrapRoutes, withResponseHeader}

def apiRoutes(): List[Route] =
    group("/api/v1", wrapRoutes(withResponseHeader("X-Api-Version", "1"),
        get("/", _ -> ok("API v1")) ::
        get("/health", _ -> ok("ok")) ::
        Nil))
```

Pass the resulting list to `router`, or to the adapter of your choice using
the same core version. The example handles `GET /api/v1` and
`GET /api/v1/health`. Scoped middleware runs for matched handlers, not for
404/405 responses produced by the router. Use distinct names for captured path
parameters across prefix and child. `patch` and `options` create explicit
routes and do not add automatic OPTIONS handling.

## Typed query parameters

Since core 0.9.0.

Use `requireQueryParam` for a required string (empty strings are still
present). For a required integer or boolean, use `requireInt32QueryParam`
or `requireBoolQueryParam`. The `optionalInt32QueryParam` and
`optionalBoolQueryParam` variants distinguish an absent value (`Ok(None)`)
from a present but invalid value (a ready-made JSON 400 response).
`queryParamInt32` is a simpler `Option[Int32]` lookup that intentionally
returns `None` for either case.

For example, a request with no `limit` uses 20; `?limit=25` uses 25;
`?limit=`, `?limit=abc` and out-of-range integers return 400, rather than
silently using the default. Domain-specific bounds remain the handler's job:

```flix
use core::Web.Request.{Request, optionalInt32QueryParam}
use core::Web.Response.{Response, ok, badRequestJson}

def products(req: Request): Response =
    match optionalInt32QueryParam("limit", req) {
        case Err(res) => res
        case Ok(value) =>
            let limit = Option.getWithDefault(20, value);
            if (limit < 1 or limit > 100) badRequestJson("limit must be 1..100")
            else ok("limit=${limit}")
    }
```

Integer decoding uses Flix's `Int32.fromString` (including signs and trimmed
leading or trailing whitespace). Boolean decoding accepts only lowercase
`true` and `false`; `1`, `yes` and `True` are invalid. For custom types, pass a
pure `String -> Option[a]` parser and an expected-value description to
`decodeOptionalQueryParam(name, expected, parse, request)` or
`decodeRequiredQueryParam(name, expected, parse, request)`. These helpers do
not reflect the raw query value in their 400 error response.

These helpers read the decoded query map. By default, duplicate keys retain
their last value, percent escapes are decoded, and literal `+` remains `+`.
To reject duplicate names, use `parseQueryUnique` on the raw query before
constructing the request.

## Content-Type validation (0.9.1)

`Web.Request.mediaType` interprets one syntactically valid Content-Type
field, returning the lowercase type/subtype without its parameters.
Missing, repeated (including identical values or differently cased field
names), comma-combined and malformed fields return `None`. JSON and form
strict decoders, and the JSON middleware for POST/PUT/PATCH, respond with
415 to invalid or unsupported media types before decoding or handling.

For example, `Application/Vnd.Api+JSON; note="a,b; c"` remains a valid JSON
media type, whereas bare `foo+json` or a comma-combined Content-Type does
not. The parameter syntax follows [RFC 9110 sections 5.6.4, 5.6.6 and 8.3](https://www.rfc-editor.org/rfc/rfc9110.html#section-8.3);
quoted delimiters and escaped quotes/backslashes are accepted. Validation
covers field syntax, not IANA registration or media-type-specific parameter
semantics (including duplicate parameter names or charset values); body
decoding remains unchanged. The generic first-value `Web.Request.header`
accessor is unchanged.

## Running it

Prerequisites: Java 21+ and `flix.jar` (v0.81.0). `flix.jar` is not included in the repository. `scripts/ci-local.sh` (at the repository root) downloads it.

```sh
java -jar flix.jar check
java -jar flix.jar test
bash scripts/check-plain.sh
java -jar flix.jar build-pkg   # produces artifact/package.fpkg
```

## Releasing

The monorepo's `.github/workflows/release.yml` workflow publishes this package. After the version and implementation changes are merged, run it with package `core` and the matching version. It checks and builds this package, syncs it to the standalone repository, and creates the GitHub release. The `RELEASE_PAT` repository secret needs write access to `eterny13/flix-web-core`.

## Limitations

- Static files live in an in-memory table built by the adapter; there are no directory listings, `If-Modified-Since` or HTTP-date `If-Range` handling, or multi-range responses yet (single byte ranges only).
- Form parsing covers `application/x-www-form-urlencoded` only (no `multipart/form-data`). Cookies use `Max-Age` rather than `Expires`, and no `Priority` / `Partitioned` attributes.
- JSON support uses standard `Util.Json` values. Numbers use `BigDecimal`, compact output sorts object keys, and parsing is limited to 128 levels of nesting. Typed decoding needs hand-written `FromJson` / `ToJson` instances (Flix has no automatic derivation); see `Web.User`. `Request.body` is already read by the adapter, so the request size limit (413) is enforced there, not in core.
