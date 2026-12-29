# Core 0.7.0 Public API Reference

`packages/flix-web-jdk/flix.toml` pins `github:eterny13/flix-web-core = "0.7.0"`. Only use the symbols below inside `packages/flix-web-jdk/src/` and `packages/flix-web-jdk/test/`.

> Symbols added in Core `0.8.0+` (`group`, `patch`, `options`, typed query/form helpers, `headerValues`, `withoutHeader`, `clearCookie`, `notImplemented`, `withDefaultResponseHeader`, `routerHandler`, `wrapRouter`, `requireForm`, `Int64` helpers, `parseQueryAll`, `parseFormAll`, `html`, `conflictJson`, etc.) are **not** available in standalone `packages/flix-web-jdk` builds.

## `Web.Method`
- `pub enum Method { Get, Post, Put, Delete, Head, Options, Patch }`
- `fromString(s: String): Option[Method]`
- `toString(m: Method): String`
- `eq(a: Method, b: Method): Bool`

## `Web.Request`
- `pub enum Request({ method, path, queryParams, headers, params, body })`
- `mk(method, path, queryParams, body): Request`
- `method(r)`, `path(r)`, `queryParams(r)`, `headers(r)`, `params(r)`, `body(r)`
- `jsonBody(r)`, `jsonDecode(r)`, `jsonDecodeStrict(r)`
- `mediaType(r)`, `isJson(r)`
- `param(name, r)`, `wildcardName()`, `wildcard(r)`, `paramInt32(name, r)`, `requireInt32Param(name, r)`
- `queryParam(name, r)`, `header(name, r)`
- `cookies(r)`, `cookie(name, r)`
- `isForm(r)`, `formParams(r)`, `formDecodeStrict(r)`, `parseForm(raw)`
- `withParams(ps, r)`, `withHeaders(hs, r)`
- `percentDecode(s)`, `parseQuery(raw)`

## `Web.Response`
- `pub enum Response({ status, contentType, body, bodyBytes, headers })`
- `status(r)`, `contentType(r)`, `body(r)`, `bodyBytes(r)`, `headers(r)`
- `mk(status, contentType, body)`, `binary(contentType, data)`, `binaryWithStatus(status, contentType, data)`
- `withHeader(name, value, r)`, `addHeader(name, value, r)`, `header(name, r)`
- `withCookie(name, value, r)`, `withCookieOptions(name, value, options, r)`
- `ok(body)`, `json(body)`, `jsonOf(value)`, `jsonOfValue(value)`, `createdJsonOfValue(value)`
- `errorJson(status, message)`, `badRequestJson(message)`, `unsupportedMediaType()`
- `created(body)`, `noContent()`, `notFound()`, `methodNotAllowed()`, `methodNotAllowedWith(allowed)`
- `unauthorized()`, `forbidden()`, `internalServerError()`, `notModified()`
- `redirect(status, location)`, `movedPermanently(loc)`, `found(loc)`, `seeOther(loc)`, `temporaryRedirect(loc)`, `permanentRedirect(loc)`

## `Web.Route`
- `pub enum Route({ method, pattern, handlerFn })`
- `pub type alias Handler = Request -> Response`
- `mk(method, pattern, h)`, `get(pat, h)`, `head(pat, h)`, `post(pat, h)`, `put(pat, h)`, `delete(pat, h)`
- `method(r)`, `pattern(r)`, `handlerFn(r)`
- `router(routes, req)`, `matchPattern(pattern, path)`, `segments(path)`

## `Web.Middleware`
- `pub type alias Middleware = Handler -> Handler`
- `identity()`, `compose(outer, inner)`, `chain(mws)`
- `mapRequest(f)`, `mapResponse(f)`, `withResponseHeader(name, value)`
- `requireJson()`, `wrapRoutes(mw, routes)`

## `Web.Cookie`
- `pub enum CookieOptions({ path, domain, maxAgeSeconds, httpOnly, secure, sameSite })`
- `pub enum SameSite { Lax, Strict, NoRestriction }`
- `sameSiteToString(s)`, `defaultOptions()`
- `withPath`, `withoutPath`, `withDomain`, `withMaxAge`, `withHttpOnly`, `withSecure`, `withSameSite`, `withoutSameSite`
- `parse(headerValue)`, `serialize(name, value, options)`

## `Web.Cors`
- `pub enum CorsConfig({ allowOrigins, allowMethods, allowHeaders, exposeHeaders, allowCredentials, maxAgeSeconds })`
- `defaultConfig()`, `withAllowOrigins`, `withAllowMethods`, `withAllowHeaders`, `withExposeHeaders`, `withAllowCredentials`, `withMaxAge`, `withoutMaxAge`
- `middleware(config)`, `apply(config, routes)`

## `Web.StaticFile`
- `pub enum StaticFile({ contentType, body, etag })`
- `pub enum RangeOutcome { NoRange, IgnoredRange, PartialRange(Int32, Int32), UnsatisfiableRange }`
- `pub type alias StaticFiles = Map[String, StaticFile]`
- `empty()`, `file(contentType, body)`, `fileContentType(f)`, `fileBody(f)`, `etag(f)`
- `extension(fileName)`, `contentType(fileName)`, `safeRelativePath(raw)`
- `lookup(rawPath, files)`, `response(rawPath, files)`, `conditionalResponse(req, rawPath, files)`
- `parseByteRange(headerValue, total)`, `fileHandler(files)`

## `Web.User` & `Web.App`
- `User`: `mk(name, age)`, `name(u)`, `age(u)`, instances `Eq`, `ToString`, `ToJson`, `FromJson`
- `App`: `app()`, `appWith(files)`, `routes()`, `routesWith(files)`, `handle(req)`
