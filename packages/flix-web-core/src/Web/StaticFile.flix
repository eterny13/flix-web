/// Static files: safe relative paths, extension -> Content-Type,
/// and an in-memory file table. Plain core: no Java import, no effect.
/// Reading files from disk is the adapter's job; this module only
/// decides what is safe and what content type a file has.
pub mod Web.StaticFile {
    use Web.Request.Request
    use Web.Response.Response
    use Web.Route.Handler

    /// One static file: its content type, raw bytes, and strong ETag.
    pub enum StaticFile({
        contentType = String,
        body        = List[Int8],
        etag        = String
    })

    /// The result of checking a `Range` header against a file length.
    pub enum RangeOutcome {
        case NoRange,
        case IgnoredRange,
        case PartialRange(Int32, Int32),
        case UnsatisfiableRange
    }

    /// A table of static files keyed by normalized relative path
    /// such as "index.html" or "img/logo.png" (no leading "./" or "/").
    pub type alias StaticFiles = Map[String, StaticFile]

    /// Returns an empty static file table.
    pub def empty(): StaticFiles = Map.empty()

    /// Builds a static file from a content type and raw bytes.
    /// The ETag is derived deterministically from the bytes.
    pub def file(contentType: String, body: List[Int8]): StaticFile =
        StaticFile({ contentType = contentType, body = body, etag = computeEtag(body) })

    /// Returns the content type of the static file `f`.
    pub def fileContentType(f: StaticFile): String = match f {
        case StaticFile(x) => x#contentType
    }

    /// Returns the raw bytes of the static file `f`.
    pub def fileBody(f: StaticFile): List[Int8] = match f {
        case StaticFile(x) => x#body
    }

    /// Returns the strong ETag of the static file `f`, quotes included.
    pub def etag(f: StaticFile): String = match f {
        case StaticFile(x) => x#etag
    }

    /// Computes a deterministic, collision-resistant strong ETag from
    /// the bytes, using the standard library SHA-256 function.
    def computeEtag(bs: List[Int8]): String =
        let digest = Util.Checksum.sha256(List.toVector(bs));
        let hex = List.join("", List.map(hexByte, Vector.toList(digest)));
        "\"sha256-${hex}\""

    /// Formats a signed byte as two lowercase hexadecimal digits.
    def hexByte(b: Int8): String =
        let n = Int32.bitwiseAnd(Int8.toInt32(b), 255);
        hexDigit(n / 16) + hexDigit(Int32.remainder(n, 16))

    def hexDigit(n: Int32): String =
        String.slice(start = n, end = n + 1, "0123456789abcdef")

    /// Returns the extension of `fileName` in lowercase, without the dot.
    /// "index.html" gives "html", "img/a.tar.gz" gives "gz",
    /// and a name without an extension gives "".
    pub def extension(fileName: String): String =
        match List.reverse(String.splitOn(substr = ".", lastSegment(fileName))) {
            case ext :: _ :: _ => String.toLowerCase(ext)
            case _ => ""
        }

    /// Returns the last "/"-separated segment of `path`.
    def lastSegment(path: String): String =
        match List.reverse(String.splitOn(substr = "/", path)) {
            case s :: _ => s
            case Nil => path
        }

    /// Maps a file name to a Content-Type by extension.
    /// Unknown extensions and names without one give
    /// "application/octet-stream". Text formats carry "; charset=utf-8".
    pub def contentType(fileName: String): String =
        match extension(fileName) {
            case "html" => "text/html; charset=utf-8"
            case "htm" => "text/html; charset=utf-8"
            case "css" => "text/css; charset=utf-8"
            case "js" => "text/javascript; charset=utf-8"
            case "mjs" => "text/javascript; charset=utf-8"
            case "json" => "application/json; charset=utf-8"
            case "map" => "application/json; charset=utf-8"
            case "txt" => "text/plain; charset=utf-8"
            case "xml" => "application/xml; charset=utf-8"
            case "svg" => "image/svg+xml"
            case "png" => "image/png"
            case "jpg" => "image/jpeg"
            case "jpeg" => "image/jpeg"
            case "gif" => "image/gif"
            case "webp" => "image/webp"
            case "avif" => "image/avif"
            case "ico" => "image/x-icon"
            case "woff" => "font/woff"
            case "woff2" => "font/woff2"
            case "ttf" => "font/ttf"
            case "otf" => "font/otf"
            case "pdf" => "application/pdf"
            case "wasm" => "application/wasm"
            case "mp4" => "video/mp4"
            case "webm" => "video/webm"
            case "mp3" => "audio/mpeg"
            case "zip" => "application/zip"
            case _ => "application/octet-stream"
        }

    /// Validates a path taken from a request and returns it in normalized
    /// form: percent-decoded, "/"-separated, with no leading slash and no
    /// "." or empty segments. Returns None for anything unsafe:
    ///
    /// - a ".." segment anywhere (path traversal),
    /// - an absolute path or a Windows drive / ":" segment,
    /// - a backslash or NUL character,
    /// - an empty result.
    ///
    /// A ".." is rejected outright rather than resolved, so
    /// "a/../b" is refused even though it stays inside the root.
    pub def safeRelativePath(raw: String): Option[String] =
        let decoded = Web.Request.percentDecode(raw);
        if (String.isEmpty(decoded) or
            String.startsWith(prefix = "/", decoded) or
            String.contains(substr = "\\", decoded) or
            hasNul(decoded))
            None
        else
            match List.filter(s -> not String.isEmpty(s) and s != ".", String.splitOn(substr = "/", decoded)) {
                case Nil => None
                case segs =>
                    if (List.exists(dangerousSegment, segs)) None
                    else Some(List.join("/", segs))
            }

    /// True for a segment that could escape the root.
    def dangerousSegment(seg: String): Bool =
        seg == ".." or String.contains(substr = ":", seg)

    /// True if the string contains a NUL byte.
    def hasNul(s: String): Bool =
        Vector.exists(b -> b == 0i8, String.toBytes(s))

    /// Looks up `rawPath` in the static file table `files` after
    /// validating and normalizing it. None means "not found or unsafe".
    /// The lookup is an exact map hit, so a path that was not read at
    /// startup can never resolve to a file outside the root.
    pub def lookup(rawPath: String, files: StaticFiles): Option[StaticFile] =
        match safeRelativePath(rawPath) {
            case Some(rel) => Map.get(rel, files)
            case None => None
        }

    /// Serves `rawPath` from `files`: 200 with the file's content type,
    /// raw bytes, ETag and Accept-Ranges, or 404 when the path is
    /// missing or unsafe.
    pub def response(rawPath: String, files: StaticFiles): Response =
        match lookup(rawPath, files) {
            case Some(f) => fullResponse(f)
            case None => Response.notFound()
        }

    /// Serves `rawPath` with conditional-GET and single byte-range
    /// support:
    ///
    /// - If-None-Match matching the file ETag gives 304 (no body).
    /// - On GET, a valid single "bytes=start-end", "bytes=start-", or
    ///   "bytes=-suffix" Range gives 206 with the requested slice and
    ///   Content-Range. An unsatisfiable range gives 416 with
    ///   "Content-Range: bytes */total". Malformed or multi-range
    ///   headers are ignored and get the full 200 response.
    /// - If-Range permits a range only when its validator is a single
    ///   strong ETag equal to the file's ETag. Otherwise the full file
    ///   is sent; HTTP-date validators are unsupported.
    /// - Range is ignored for HEAD and other methods.
    /// - Otherwise the full 200 response is returned.
    pub def conditionalResponse(req: Request, rawPath: String, files: StaticFiles): Response =
        match lookup(rawPath, files) {
            case None => Response.notFound()
            case Some(f) =>
                let tag = etag(f);
                if (List.exists(inm -> etagMatches(inm, tag), requestHeaderValues("If-None-Match", req)))
                    Response.withHeader("ETag", tag,
                        Response.withHeader("Accept-Ranges", "bytes", Response.notModified()))
                else
                    rangeOrFull(req, f)
        }

    /// Returns the full 200 response for a static file with its ETag
    /// and Accept-Ranges headers.
    def fullResponse(f: StaticFile): Response =
        Response.withHeader("ETag", etag(f),
            Response.withHeader("Accept-Ranges", "bytes",
                Response.binary(fileContentType(f), fileBody(f))))

    /// Collects all values case-insensitively. Repeated field lines are
    /// meaningful for If-None-Match and ambiguous for single-range handling.
    def requestHeaderValues(name: String, req: Request): List[String] =
        let lower = String.toLowerCase(name);
        List.foldLeft((acc, kv) -> match kv {
            case (k, vs) =>
                if (String.toLowerCase(k) == lower) List.append(acc, vs)
                else acc
        }, Nil, Map.toList(Web.Request.headers(req)))

    /// RFC 9110 section 13.1.5: a failed If-Range condition suppresses
    /// Range. This table has no Last-Modified validator; use strong ETag
    /// comparison only, rejecting weak and repeated validators.
    def ifRangeMatches(req: Request, tag: String): Bool =
        match requestHeaderValues("If-Range", req) {
            case Nil => true
            case raw :: Nil => isStrongEtag(tag) and String.trim(raw) == tag
            case _ => false
        }

    /// A strong ETag is a quoted opaque tag (RFC 9110 section 8.8.3).
    /// Check the syntax here since callers can construct StaticFile values.
    def isStrongEtag(tag: String): Bool =
        match Vector.toList(String.toBytes(tag)) {
            case 34i8 :: rest => match List.reverse(rest) {
                case 34i8 :: inside => List.forAll(validEtagByte, inside)
                case _ => false
            }
            case _ => false
        }

    /// etagc = %x21 / %x23-7E / obs-text (high bytes >= 0x80).
    def validEtagByte(b: Int8): Bool =
        let n = Int8.toInt32(b);
        n == 33 or (n >= 35 and n <= 126) or n < 0

    /// Applies a single Range header to a GET request, falling back to the full response.
    /// RFC 9110 section 14.2 defines Range only for GET.
    def rangeOrFull(req: Request, f: StaticFile): Response =
        if (not Web.Method.eq(Web.Request.method(req), Web.Method.Get) or not ifRangeMatches(req, etag(f)))
            fullResponse(f)
        else
            let value = match requestHeaderValues("Range", req) {
                case raw :: Nil => Some(raw)
                case _ => None
            };
            let total = List.length(fileBody(f));
            match classifyRange(value, total) {
                case RangeOutcome.PartialRange(s, e) =>
                    let part = List.slice(start = s, end = e + 1, fileBody(f));
                    let res1 = Response.binaryWithStatus(206, fileContentType(f), part);
                    let res2 = Response.withHeader("Content-Range", "bytes ${s}-${e}/${total}", res1);
                    let res3 = Response.withHeader("Accept-Ranges", "bytes", res2);
                    Response.withHeader("ETag", etag(f), res3)
                case RangeOutcome.UnsatisfiableRange =>
                    let res1 = Response.errorJson(416, "range not satisfiable");
                    let res2 = Response.withHeader("Content-Range", "bytes */${total}", res1);
                    let res3 = Response.withHeader("Accept-Ranges", "bytes", res2);
                    Response.withHeader("ETag", etag(f), res3)
                case _ => fullResponse(f)
            }

    /// Parses a single-range `Range` header value against `total` bytes.
    /// Returns the inclusive (start, end) pair, or None when the header
    /// is malformed, unsupported, or unsatisfiable.
    pub def parseByteRange(headerValue: String, total: Int32): Option[(Int32, Int32)] =
        match classifyRange(Some(headerValue), total) {
            case RangeOutcome.PartialRange(s, e) => Some((s, e))
            case _ => None
        }

    /// Classifies a Range header value for a file of `total` bytes.
    def classifyRange(value: Option[String], total: Int32): RangeOutcome =
        match value {
            case None => RangeOutcome.NoRange
            case Some(v) =>
                let s = String.trim(v);
                if (not String.startsWith(prefix = "bytes=", s))
                    RangeOutcome.IgnoredRange
                else
                    let spec = String.trim(String.slice(start = 6, end = String.length(s), s));
                    if (String.contains(substr = ",", spec))
                        RangeOutcome.IgnoredRange
                    else
                        parseRangeSpec(spec, total)
        }

    /// Parses "start-end", "start-", or "-suffix" after "bytes=".
    def parseRangeSpec(spec: String, total: Int32): RangeOutcome =
        match String.splitOn(substr = "-", spec) {
            case startRaw :: endRaw :: Nil =>
                let startS = String.trim(startRaw);
                let endS = String.trim(endRaw);
                if (String.isEmpty(startS))
                    parseSuffixRange(endS, total)
                else
                    parseStartRange(startS, endS, total)
            case _ => RangeOutcome.IgnoredRange
        }

    /// Parses a suffix range such as "-3" (the last 3 bytes).
    def parseSuffixRange(endS: String, total: Int32): RangeOutcome =
        match Int32.fromString(endS) {
            case None => RangeOutcome.IgnoredRange
            case Some(suffix) =>
                if (suffix <= 0 or total <= 0)
                    RangeOutcome.UnsatisfiableRange
                else
                    RangeOutcome.PartialRange(Int32.max(0, total - suffix), total - 1)
        }

    /// Parses a range with an explicit start such as "0-3" or "5-".
    def parseStartRange(startS: String, endS: String, total: Int32): RangeOutcome =
        match Int32.fromString(startS) {
            case None => RangeOutcome.IgnoredRange
            case Some(start) =>
                if (start < 0)
                    RangeOutcome.IgnoredRange
                else if (start >= total)
                    RangeOutcome.UnsatisfiableRange
                else if (String.isEmpty(endS))
                    RangeOutcome.PartialRange(start, total - 1)
                else
                    match Int32.fromString(endS) {
                        case None => RangeOutcome.IgnoredRange
                        case Some(rawEnd) =>
                            if (rawEnd < start)
                                RangeOutcome.IgnoredRange
                            else
                                RangeOutcome.PartialRange(start, Int32.min(rawEnd, total - 1))
                    }
        }

    /// True if an If-None-Match header value matches `tag`. Handles "*",
    /// comma-separated lists, weak prefixes, and surrounding whitespace.
    def etagMatches(headerValue: String, tag: String): Bool =
        matchEtagList(Vector.toList(String.toBytes(headerValue)), false, Nil, tag)

    /// A comma inside the opaque quoted tag is legal RFC 9110 etagc.
    /// Split the list only at commas outside quotes; ETags have no escaping.
    def matchEtagList(bs: List[Int8], quoted: Bool, acc: List[Int8], tag: String): Bool =
        match bs {
            case Nil => not quoted and tokenMatches(tag, String.fromBytes(List.toVector(List.reverse(acc))))
            case 34i8 :: rest => matchEtagList(rest, not quoted, 34i8 :: acc, tag)
            case 44i8 :: rest if not quoted =>
                if (tokenMatches(tag, String.fromBytes(List.toVector(List.reverse(acc))))) true
                else matchEtagList(rest, false, Nil, tag)
            case b :: rest => matchEtagList(rest, quoted, b :: acc, tag)
        }

    /// True if one If-None-Match token matches `tag` using weak comparison.
    def tokenMatches(tag: String, rawToken: String): Bool =
        let t = String.trim(rawToken);
        let opaque = stripWeak(t);
        t == "*" or (isStrongEtag(opaque) and opaque == stripWeak(tag))

    /// Removes a leading weak validator prefix "W/" if present.
    def stripWeak(tag: String): String =
        if (String.startsWith(prefix = "W/", tag))
            String.slice(start = 2, end = String.length(tag), tag)
        else
            tag

    /// A handler that serves the wildcard parameter of a route such as
    /// get("/static/*", ...) from `files` with conditional and range
    /// support. A request without a wildcard parameter, or one whose
    /// file is missing, gets 404.
    pub def fileHandler(files: StaticFiles): Handler =
        req -> conditionalResponse(req, Option.getWithDefault("", Web.Request.wildcard(req)), files)
}
