/// Static files: safe relative paths, extension -> Content-Type,
/// and an in-memory file table. Plain core: no Java import, no effect.
/// Reading files from disk is the adapter's job; this module only
/// decides what is safe and what content type a file has.
pub mod Web.StaticFile {
    use Web.Request.Request
    use Web.Response.Response
    use Web.Route.Handler

    /// One static file: its content type and raw bytes.
    pub enum StaticFile({
        contentType = String,
        body        = List[Int8]
    })

    /// A table of static files keyed by normalized relative path
    /// such as "index.html" or "img/logo.png" (no leading "./" or "/").
    pub type alias StaticFiles = Map[String, StaticFile]

    /// Returns an empty static file table.
    pub def empty(): StaticFiles = Map.empty()

    /// Builds a static file from a content type and raw bytes.
    pub def file(contentType: String, body: List[Int8]): StaticFile =
        StaticFile({ contentType = contentType, body = body })

    /// Returns the content type of the static file `f`.
    pub def fileContentType(f: StaticFile): String = match f {
        case StaticFile(x) => x#contentType
    }

    /// Returns the raw bytes of the static file `f`.
    pub def fileBody(f: StaticFile): List[Int8] = match f {
        case StaticFile(x) => x#body
    }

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

    /// Serves `rawPath` from `files`: 200 with the file's content type
    /// and raw bytes, or 404 when the path is missing or unsafe.
    pub def response(rawPath: String, files: StaticFiles): Response =
        match lookup(rawPath, files) {
            case Some(f) => Response.binary(fileContentType(f), fileBody(f))
            case None => Response.notFound()
        }

    /// A handler that serves the wildcard parameter of a route such as
    /// get("/static/*", ...) from `files`. A request without a wildcard
    /// parameter, or one whose file is missing, gets 404.
    pub def fileHandler(files: StaticFiles): Handler =
        req -> response(Option.getWithDefault("", Web.Request.wildcard(req)), files)
}
