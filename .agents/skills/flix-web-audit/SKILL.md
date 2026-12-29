---
name: flix-web-audit
description: >-
  Use this skill when searching flix-web-core and flix-web-jdk for bugs,
  security edge cases, RFC violations, or additive API improvements before
  planning the next version bump.
---

# flix-web Audit Checklist

Use this checklist to identify high-signal bug fixes and clean additive features before cutting the next release.

## 1. Core (`packages/flix-web-core/src/Web/`)

- **HTTP Parsing & Singletons (`Request.flix`)**:
  - Check singleton headers (`Content-Type`, `Host`, etc.) for repeated lines, mixed casing, and comma-combined values.
  - Check `percentDecode`, `parseQuery*`, and `parseForm*` for empty segments, UTF-8 byte edge cases, literal `+` vs space, and repeated keys.
  - Ensure typed parameter validators never echo raw untrusted values in 400 error JSON.
- **CORS (`Cors.flix`)**:
  - Check `Origin` validation (no `"null"`, commas, paths, CTLs, or non-ASCII echoed under wildcard + credentials).
  - Check `Access-Control-Request-Method` singleton handling and multi-line `Access-Control-Request-Headers` token checks.
  - Check `Vary` merging across all branches (`200`, `204`, `304`, `403`, `HEAD`, `OPTIONS`, no `Origin`, denied `Origin`, `Vary: *`).
  - Check `Cors.apply` does not emit redundant `OPTIONS` routes over explicit `OPTIONS` or duplicate normalized patterns.
- **Cookies (`Cookie.flix`)**:
  - Verify RFC 6265 `cookie-name` (token), `cookie-octet` (`%x21 / %x23-2B / %x2D-3A / %x3C-5B / %x5D-7E`), `Path` (printable US-ASCII without `;`), and `Domain` (RFC 1034 / 1123 hostname 1..253 bytes).
- **Static Files (`StaticFile.flix`)**:
  - Check path traversal rejection (`..`, `%2e%2e`, backslashes, NUL, drive letters, leading `/`).
  - Check `extension` on dotfiles (`.env`, `.gitignore`, `.eslintrc.json`, `foo.`).
  - Check RFC 9110 `Range` (`1*DIGIT`, no whitespace around `-`, syntax-before-satisfiability, `> Int32.MAX_VALUE` offsets) and `If-None-Match` (GET/HEAD only, strict entity-tag list syntax, quoted commas).
  - Check `If-Range` rejects weak, stale, HTTP-date, and repeated validators.
- **Routing & Middleware (`Route.flix`, `Middleware.flix`, `Response.flix`)**:
  - Verify `HEAD` fallback to `GET`, `Allow` header ordering, and clear separation between `wrapRoutes` (matched handlers only) and `wrapRouter` (includes 404/405).

## 2. JDK Adapter (`packages/flix-web-jdk/src/Main.flix`)

- **Core `0.7.0` Compatibility**: confirm no `core::` symbol newer than `0.7.0` is referenced.
- **Wire Framing**: exact UTF-8/binary `Content-Length`, empty body uses `-1i64` (not chunked), `204` / `304` omit body & framing, `205` emits `Content-Length: 0`, `HEAD` never transmits body bytes.
- **Fail-Closed Validation & Errors**:
  - Outbound statuses strictly `200..599` (no interim `1xx`).
  - Outbound header names (RFC 9110 token) and values (printable US-ASCII / HTAB; block CRLF, `obs-fold`, NUL, CTL, non-ASCII).
  - Request-body read failures (`400`) and oversized bodies (`413`) reject before routing with `Connection: close` without draining first.
  - Unrecognized HTTP methods return `501` with `Connection: close`.
  - Unhandled exceptions inside route handlers return `500` JSON with `Connection: close`.
- **Logging & Filesystem**:
  - Logs use raw percent-encoded URI path, strip ASCII CTLs (`0x00..0x1F`, `0x7F`) while keeping UTF-8 (`< 0i8`), and record final post-sanitization status.
  - `loadStaticDir` checks `Files.isSymbolicLink` before `Files.isRegularFile`, closes directory walk streams, and catches `IOException`, `UncheckedIOException`, and `InvalidPathException`.
- **Lifecycle**: `start*` validates `maxBodyBytes` before binding; `stopServer` validates `delaySeconds >= 0` and shuts down the executor.

## 3. Tooling & Docs

- Check `scripts/check-release-sync.py`, `.github/workflows/ci.yml`, `.github/workflows/release.yml`, and `scripts/build-consumer.sh` cover every newly added public API and wire guarantee.
