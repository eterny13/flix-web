/// HTTP responses. Plain core: no Java import, no effect.
pub mod Web.Response {
    use Util.Json.Json
    use Util.Json.ToJson
    use Util.Json.ToJson.toJson
    use Web.Method.Method

    /// A response: status, content type, body, and extra headers.
    /// Follows the standard library shape for HttpRequest /
    /// HttpResponse: a single-case enum holding a record.
    /// `contentType` is sent as the Content-Type header; `headers`
    /// holds every other response header. `body` is the UTF-8 text
    /// body; `bodyBytes` holds a raw binary body instead (static
    /// files such as PNGs), in which case `body` is "".
    pub enum Response({
        status      = Int32,
        contentType = String,
        body        = String,
        bodyBytes   = Option[List[Int8]],
        headers     = Map[String, List[String]]
    })

    /// Returns the status code of the response `r`.
    pub def status(r: Response): Int32 = match r {
        case Response(x) => x#status
    }

    /// Returns the content type of the response `r`.
    pub def contentType(r: Response): String = match r {
        case Response(x) => x#contentType
    }

    /// Returns the body of the response `r`.
    /// Empty when the response carries raw bytes instead.
    pub def body(r: Response): String = match r {
        case Response(x) => x#body
    }

    /// Returns the raw binary body of the response `r`, or None
    /// when the response carries a UTF-8 text body.
    pub def bodyBytes(r: Response): Option[List[Int8]] = match r {
        case Response(x) => x#bodyBytes
    }

    /// Returns the extra headers of the response `r`
    /// (everything except Content-Type).
    pub def headers(r: Response): Map[String, List[String]] = match r {
        case Response(x) => x#headers
    }

    /// Builds a response with the given status, content type, body.
    /// It has no extra headers; add them with `withHeader`.
    pub def mk(status: Int32, contentType: String, body: String): Response =
        Response({ status = status, contentType = contentType, body = body, bodyBytes = None, headers = Map.empty() })

    /// 200 with a raw binary body such as a PNG or a font file.
    pub def binary(contentType: String, data: List[Int8]): Response =
        binaryWithStatus(200, contentType, data)

    /// A response with `status` and a raw binary body such as a
    /// 206 Partial Content slice of a static file.
    pub def binaryWithStatus(status: Int32, contentType: String, data: List[Int8]): Response =
        Response({ status = status, contentType = contentType, body = "", bodyBytes = Some(data), headers = Map.empty() })

    /// Returns a copy of `r` with the header `name` set to `value`.
    /// An existing header with the same name (case-insensitive) is replaced.
    pub def withHeader(name: String, value: String, r: Response): Response =
        match r {
            case Response(x) =>
                let lower = String.toLowerCase(name);
                let kept = Map.filterWithKey((k, _) -> String.toLowerCase(k) != lower, x#headers);
                Response({
                    status = x#status,
                    contentType = x#contentType,
                    body = x#body,
                    bodyBytes = x#bodyBytes,
                    headers = Map.insert(name, value :: Nil, kept)
                })
        }

    /// Returns a copy of `r` with `value` appended to the header `name`
    /// (case-insensitive). Unlike `withHeader`, existing values are kept;
    /// multiple Set-Cookie headers are the common case.
    pub def addHeader(name: String, value: String, r: Response): Response =
        match r {
            case Response(x) =>
                let lower = String.toLowerCase(name);
                let existing = List.foldLeft((acc, kv) -> match kv {
                    case (k, vs) =>
                        if (String.toLowerCase(k) == lower)
                            List.append(acc, vs)
                        else
                            acc
                }, Nil, Map.toList(x#headers));
                let kept = Map.filterWithKey((k, _) -> String.toLowerCase(k) != lower, x#headers);
                Response({
                    status = x#status,
                    contentType = x#contentType,
                    body = x#body,
                    bodyBytes = x#bodyBytes,
                    headers = Map.insert(name, List.append(existing, value :: Nil), kept)
                })
        }

    /// Returns a copy of `r` with every header matching `name`
    /// (case-insensitive) removed.
    pub def withoutHeader(name: String, r: Response): Response =
        match r {
            case Response(x) =>
                let lower = String.toLowerCase(name);
                let kept = Map.filterWithKey((k, _) -> String.toLowerCase(k) != lower, x#headers);
                Response({
                    status = x#status,
                    contentType = x#contentType,
                    body = x#body,
                    bodyBytes = x#bodyBytes,
                    headers = kept
                })
        }

    /// Adds a Set-Cookie header with safe default options
    /// (Path=/, HttpOnly, SameSite=Lax). Invalid names or values are
    /// ignored, leaving `r` unchanged.
    pub def withCookie(name: String, value: String, r: Response): Response =
        withCookieOptions(name, value, Web.Cookie.defaultOptions(), r)

    /// Adds a Set-Cookie header using the given cookie options.
    /// Invalid names, values, or attributes are ignored.
    pub def withCookieOptions(name: String, value: String, options: Web.Cookie.CookieOptions, r: Response): Response =
        match Web.Cookie.serialize(name, value, options) {
            case Some(cookie) => addHeader("Set-Cookie", cookie, r)
            case None => r
        }

    /// Clears a cookie by emitting Set-Cookie with an empty value and
    /// Max-Age=0 using the default options (Path=/, HttpOnly, SameSite=Lax).
    pub def clearCookie(name: String, r: Response): Response =
        clearCookieWithOptions(name, Web.Cookie.defaultOptions(), r)

    /// Clears a cookie using the given options with Max-Age=0 so Path,
    /// Domain, HttpOnly, Secure, and SameSite match the original cookie.
    pub def clearCookieWithOptions(name: String, options: Web.Cookie.CookieOptions, r: Response): Response =
        withCookieOptions(name, "", Web.Cookie.expireOptions(options), r)

    /// Returns all values of the response header `name`
    /// (case-insensitive) in order across all matching header entries.
    pub def headerValues(name: String, r: Response): List[String] =
        let lower = String.toLowerCase(name);
        List.foldLeft((acc, kv) -> match kv {
            case (k, vs) =>
                if (String.toLowerCase(k) == lower)
                    List.append(acc, vs)
                else
                    acc
        }, Nil, Map.toList(headers(r)))

    /// Returns the first value of the response header `name`
    /// (case-insensitive), or None if absent.
    pub def header(name: String, r: Response): Option[String] =
        findHeader(String.toLowerCase(name), Map.toList(headers(r)))

    /// Searches header entries case-insensitively and returns the first value.
    def findHeader(targetLower: String, entries: List[(String, List[String])]): Option[String] =
        match entries {
            case Nil => None
            case (k, vs) :: rest =>
                if (String.toLowerCase(k) == targetLower)
                    List.head(vs)
                else
                    findHeader(targetLower, rest)
        }

    /// 200 with a plain-text body.
    pub def ok(body: String): Response =
        mk(200, "text/plain; charset=utf-8", body)

    /// 200 with an HTML UTF-8 body.
    pub def html(body: String): Response =
        mk(200, "text/html; charset=utf-8", body)

    /// 200 with a JSON body.
    pub def json(body: String): Response =
        mk(200, "application/json; charset=utf-8", body)

    /// 200 with a JSON value encoded as compact JSON.
    pub def jsonOf(value: Json): Response =
        mk(200, "application/json; charset=utf-8", Json.toCompactString(value))

    /// 200 with `value` encoded through its ToJson instance.
    pub def jsonOfValue(value: a): Response with ToJson[a] =
        jsonOf(toJson(value))

    /// 201 with `value` encoded through its ToJson instance.
    pub def createdJsonOfValue(value: a): Response with ToJson[a] =
        mk(201, "application/json; charset=utf-8", Json.toCompactString(toJson(value)))

    /// A JSON error response with the given status and a body of the
    /// form {"error": message}.
    pub def errorJson(status: Int32, message: String): Response =
        mk(status, "application/json; charset=utf-8",
            Json.toCompactString(Json.JObject(Map.singleton("error", Json.JString(message)))))

    /// 400 with a body of the form {"error": message}.
    pub def badRequestJson(message: String): Response =
        errorJson(400, message)

    /// 415 Unsupported Media Type, as {"error": "..."}.
    pub def unsupportedMediaType(): Response =
        errorJson(415, "unsupported media type: expected application/json")

    /// 201 with a plain-text body.
    pub def created(body: String): Response =
        mk(201, "text/plain; charset=utf-8", body)

    /// 204 No Content: no body.
    pub def noContent(): Response =
        mk(204, "text/plain; charset=utf-8", "")

    /// 404 Not Found, as {"error": "Not Found"}.
    pub def notFound(): Response =
        errorJson(404, "Not Found")

    /// 405 Method Not Allowed, as {"error": "Method Not Allowed"}.
    pub def methodNotAllowed(): Response =
        errorJson(405, "Method Not Allowed")

    /// 405 with an `Allow` header listing the permitted methods,
    /// e.g. "GET, PUT, DELETE".
    pub def methodNotAllowedWith(allowed: List[Method]): Response =
        withHeader("Allow", List.join(", ", List.map(Web.Method.toString, allowed)), methodNotAllowed())

    /// 401 Unauthorized, as {"error": "Unauthorized"}.
    pub def unauthorized(): Response =
        errorJson(401, "Unauthorized")

    /// 403 Forbidden, as {"error": "Forbidden"}.
    pub def forbidden(): Response =
        errorJson(403, "Forbidden")

    /// 409 Conflict, as {"error": message}.
    pub def conflictJson(message: String): Response =
        errorJson(409, message)

    /// 422 Unprocessable Entity, as {"error": message}.
    pub def unprocessableEntityJson(message: String): Response =
        errorJson(422, message)

    /// 429 Too Many Requests, as {"error": message}.
    pub def tooManyRequestsJson(message: String): Response =
        errorJson(429, message)

    /// 500 Internal Server Error, as {"error": "Internal Server Error"}.
    pub def internalServerError(): Response =
        errorJson(500, "Internal Server Error")

    /// 501 Not Implemented, as {"error": "Not Implemented"}.
    pub def notImplemented(): Response =
        errorJson(501, "Not Implemented")

    /// 503 Service Unavailable, as {"error": "Service Unavailable"}.
    pub def serviceUnavailable(): Response =
        errorJson(503, "Service Unavailable")

    /// 304 Not Modified: no body, used for conditional GET responses.
    pub def notModified(): Response =
        mk(304, "text/plain; charset=utf-8", "")

    /// A redirect response with the given status and `Location` header.
    /// The body is empty.
    pub def redirect(status: Int32, location: String): Response =
        withHeader("Location", location, mk(status, "text/plain; charset=utf-8", ""))

    /// 301 Moved Permanently with a `Location` header.
    pub def movedPermanently(location: String): Response =
        redirect(301, location)

    /// 302 Found with a `Location` header.
    pub def found(location: String): Response =
        redirect(302, location)

    /// 303 See Other with a `Location` header (use after a POST).
    pub def seeOther(location: String): Response =
        redirect(303, location)

    /// 307 Temporary Redirect with a `Location` header.
    pub def temporaryRedirect(location: String): Response =
        redirect(307, location)

    /// 308 Permanent Redirect with a `Location` header.
    pub def permanentRedirect(location: String): Response =
        redirect(308, location)
}
