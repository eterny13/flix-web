/// HTTP requests. Plain core: no Java import, no effect.
pub mod Web.Request {
    use Web.Method.Method
    use Web.Response.Response
    use Util.Json.{Json, JsonError}
    use Util.Json.FromJson
    use Util.Json.FromJson.fromJson

    /// A request: method, path, query map, headers, path
    /// parameters (filled in by the router), and body.
    /// Follows the standard library shape for HttpRequest:
    /// a single-case enum holding a record.
    pub enum Request({
        method  = Method,
        path    = String,
        queryParams = Map[String, String],
        headers = Map[String, List[String]],
        params  = Map[String, String],
        body    = String
    })

    /// Builds a request. Headers and path parameters start empty;
    /// the router fills `params` in before calling the handler.
    pub def mk(method: Method, path: String, queryParams: Map[String, String], body: String): Request =
        Request({
            method = method,
            path = path,
            queryParams = queryParams,
            headers = Map.empty(),
            params = Map.empty(),
            body = body
        })

    /// Returns the method of the request `r`.
    pub def method(r: Request): Method = match r {
        case Request(x) => x#method
    }

    /// Returns the path of the request `r` (no query string).
    pub def path(r: Request): String = match r {
        case Request(x) => x#path
    }

    /// Returns the query map of the request `r`.
    pub def queryParams(r: Request): Map[String, String] = match r {
        case Request(x) => x#queryParams
    }

    /// Returns the headers of the request `r`.
    pub def headers(r: Request): Map[String, List[String]] = match r {
        case Request(x) => x#headers
    }

    /// Returns the path parameters of the request `r`.
    pub def params(r: Request): Map[String, String] = match r {
        case Request(x) => x#params
    }

    /// Returns the body of the request `r`.
    pub def body(r: Request): String = match r {
        case Request(x) => x#body
    }

    /// Parses the request body as JSON.
    pub def jsonBody(r: Request): Result[JsonError, Json] =
        Json.parse(body(r))

    /// Parses the body as JSON and decodes it to `a` through FromJson.
    /// Parse and decode failures are both returned as Err.
    pub def jsonDecode(r: Request): Result[JsonError, a] with FromJson[a] =
        match jsonBody(r) {
            case Ok(j) => fromJson(j)
            case Err(e) => Err(e)
        }

    /// Returns the media type of the Content-Type header: lowercased,
    /// without parameters such as `; charset=utf-8`. None if absent.
    pub def mediaType(r: Request): Option[String] =
        match header("Content-Type", r) {
            case Some(ct) => match String.splitOn(substr = ";", ct) {
                case m :: _ => Some(String.toLowerCase(String.trim(m)))
                case Nil => None
            }
            case None => None
        }

    /// True if the Content-Type is application/json or a `+json` type
    /// such as application/vnd.api+json (case-insensitive).
    pub def isJson(r: Request): Bool =
        match mediaType(r) {
            case Some(m) => m == "application/json" or String.endsWith(suffix = "+json", m)
            case None => false
        }

    /// Like `jsonDecode`, but also checks the Content-Type and returns a
    /// ready-made error response on failure: 415 when the request is not
    /// JSON, 400 with {"error": "..."} when parsing or decoding fails.
    pub def jsonDecodeStrict(r: Request): Result[Response, a] with FromJson[a] =
        if (not isJson(r))
            Err(Web.Response.unsupportedMediaType())
        else
            match jsonDecode(r) {
                case Ok(x) => Ok(x)
                case Err(e) => Err(Web.Response.badRequestJson(ToString.toString(e)))
            }

    /// Returns the path parameter `name`, or None if absent.
    pub def param(name: String, r: Request): Option[String] =
        Map.get(name, params(r))

    /// The name of the parameter filled in by a trailing "*" wildcard
    /// route such as "/static/*".
    pub def wildcardName(): String = "*"

    /// Returns the remainder captured by a trailing "*" wildcard route,
    /// or None if the route had no wildcard.
    pub def wildcard(r: Request): Option[String] =
        param(wildcardName(), r)

    /// Returns the path parameter `name` as an Int32, or None if it is
    /// absent or not an integer.
    pub def paramInt32(name: String, r: Request): Option[Int32] =
        match param(name, r) {
            case Some(s) => Int32.fromString(s)
            case None => None
        }

    /// Like `paramInt32`, but returns a ready-made 400 {"error": "..."}
    /// response when the parameter is absent or not an integer.
    pub def requireInt32Param(name: String, r: Request): Result[Response, Int32] =
        match paramInt32(name, r) {
            case Some(n) => Ok(n)
            case None =>
                Err(Web.Response.badRequestJson("invalid path parameter '${name}': expected an integer"))
        }

    /// Returns the query value `name`, or None if absent.
    pub def queryParam(name: String, r: Request): Option[String] =
        Map.get(name, queryParams(r))

    /// Returns the query value `name`, or a JSON 400 response when absent.
    /// A present but empty value is returned as Ok("").
    pub def requireQueryParam(name: String, r: Request): Result[Response, String] =
        match queryParam(name, r) {
            case Some(s) => Ok(s)
            case None => Err(missingQueryParam(name))
        }

    /// Decodes an optional query parameter with a pure parser. None means
    /// the parameter is absent; a present value the parser rejects produces
    /// a JSON 400 response. `expected` describes the parser's accepted
    /// input for the error message. The raw query value is not echoed.
    pub def decodeOptionalQueryParam(name: String, expected: String, parse: String -> Option[a], r: Request): Result[Response, Option[a]] =
        match queryParam(name, r) {
            case None => Ok(None)
            case Some(raw) => match parse(raw) {
                case Some(v) => Ok(Some(v))
                case None => Err(Web.Response.badRequestJson("invalid query parameter '${name}': expected ${expected}"))
            }
        }

    /// Like `decodeOptionalQueryParam`, but absence also produces a 400.
    pub def decodeRequiredQueryParam(name: String, expected: String, parse: String -> Option[a], r: Request): Result[Response, a] =
        match decodeOptionalQueryParam(name, expected, parse, r) {
            case Err(res) => Err(res)
            case Ok(None) => Err(missingQueryParam(name))
            case Ok(Some(v)) => Ok(v)
        }

    /// Returns a query value as an Int32, or None if absent or invalid.
    /// For unambiguous error handling, use `optionalInt32QueryParam`.
    pub def queryParamInt32(name: String, r: Request): Option[Int32] =
        match queryParam(name, r) {
            case Some(s) => Int32.fromString(s)
            case None => None
        }

    /// Returns Ok(None) for an absent parameter, Ok(Some(n)) for a
    /// valid Int32, or a JSON 400 response for an invalid or overflowing
    /// value. This does not enforce application-specific numeric bounds.
    pub def optionalInt32QueryParam(name: String, r: Request): Result[Response, Option[Int32]] =
        decodeOptionalQueryParam(name, "an integer", Int32.fromString, r)

    /// Returns a query value as an Int32, or a JSON 400 response when
    /// absent, invalid, or outside the Int32 range.
    pub def requireInt32QueryParam(name: String, r: Request): Result[Response, Int32] =
        decodeRequiredQueryParam(name, "an integer", Int32.fromString, r)

    /// Returns Ok(None) when absent, or Ok(Some(b)) for the exact
    /// lowercase strings "true" or "false". Other values return a JSON 400.
    pub def optionalBoolQueryParam(name: String, r: Request): Result[Response, Option[Bool]] =
        decodeOptionalQueryParam(name, "true or false", parseQueryBool, r)

    /// Like `optionalBoolQueryParam`, but absence also produces a 400.
    pub def requireBoolQueryParam(name: String, r: Request): Result[Response, Bool] =
        decodeRequiredQueryParam(name, "true or false", parseQueryBool, r)

    def missingQueryParam(name: String): Response =
        Web.Response.badRequestJson("missing query parameter '${name}'")

    def parseQueryBool(s: String): Option[Bool] =
        if (s == "true") Some(true)
        else if (s == "false") Some(false)
        else None

    /// Returns the first value for header `name` (case-insensitive), or None if absent.
    pub def header(name: String, r: Request): Option[String] =
        findHeader(String.toLowerCase(name), Map.toList(headers(r)))

    /// Parses every `Cookie` request header into one map. If a cookie
    /// name appears more than once, the first value wins.
    pub def cookies(r: Request): Map[String, String] =
        let entries = List.foldLeft((acc, kv) -> match kv {
            case (k, vs) =>
                if (String.toLowerCase(k) == "cookie")
                    List.append(acc, vs)
                else
                    acc
        }, Nil, Map.toList(headers(r)));
        List.foldLeft((acc, v) -> mergeCookieMap(acc, Web.Cookie.parse(v)), Map.empty(), entries)

    /// Merges parsed cookies into `acc` without overwriting existing names.
    def mergeCookieMap(acc: Map[String, String], parsed: Map[String, String]): Map[String, String] =
        Map.foldLeftWithKey((m, k, v) -> if (Map.memberOf(k, m)) m else Map.insert(k, v, m), acc, parsed)

    /// Returns the request cookie `name`, or None if absent.
    pub def cookie(name: String, r: Request): Option[String] =
        Map.get(name, cookies(r))

    /// True if the request Content-Type is application/x-www-form-urlencoded.
    pub def isForm(r: Request): Bool =
        mediaType(r) == Some("application/x-www-form-urlencoded")

    /// Parses the request body as an HTML form
    /// (`application/x-www-form-urlencoded`). Keys and values are
    /// percent-decoded and "+" becomes a space.
    pub def formParams(r: Request): Map[String, String] =
        parseForm(body(r))

    /// Like `formParams`, but returns a ready-made 415 response unless
    /// the request Content-Type is application/x-www-form-urlencoded.
    pub def formDecodeStrict(r: Request): Result[Response, Map[String, String]] =
        if (isForm(r))
            Ok(formParams(r))
        else
            Err(Web.Response.errorJson(415, "unsupported media type: expected application/x-www-form-urlencoded"))

    /// Parses a form-encoded body such as "name=alice+smith&role=admin"
    /// into a map. Both keys and values are percent-decoded, and "+"
    /// is treated as a space. A pair without "=" gets the empty value.
    pub def parseForm(raw: String): Map[String, String] =
        if (String.isEmpty(raw))
            Map.empty()
        else
            List.foldLeft(addFormPair, Map.empty(), String.splitOn(substr = "&", raw))

    /// Decodes one form component ("+" to space, then percent-decoding).
    def decodeFormComponent(s: String): String =
        percentDecode(String.replace(src = "+", dst = " ", s))

    /// Adds one "k=v" form pair to `acc`, decoding key and value.
    def addFormPair(acc: Map[String, String], pair: String): Map[String, String] =
        match String.splitOn(substr = "=", pair) {
            case Nil => acc
            case k :: Nil => Map.insert(decodeFormComponent(k), "", acc)
            case k :: v :: rest =>
                let rawVal = List.join("=", v :: rest);
                Map.insert(decodeFormComponent(k), decodeFormComponent(rawVal), acc)
        }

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

    /// Returns a copy of `r` with path parameters `ps`.
    pub def withParams(ps: Map[String, String], r: Request): Request =
        match r {
            case Request(x) => Request({
                method = x#method,
                path = x#path,
                queryParams = x#queryParams,
                headers = x#headers,
                params = ps,
                body = x#body
            })
        }

    /// Returns a copy of `r` with headers `hs`.
    pub def withHeaders(hs: Map[String, List[String]], r: Request): Request =
        match r {
            case Request(x) => Request({
                method = x#method,
                path = x#path,
                queryParams = x#queryParams,
                headers = hs,
                params = x#params,
                body = x#body
            })
        }

    /// Decodes percent-encoded UTF-8 sequences such as "%20" or "%E3%81%82"
    /// byte by byte. Incomplete or invalid "%" sequences are kept as-is.
    pub def percentDecode(s: String): String =
        let bs = Vector.toList(String.toBytes(s));
        String.fromBytes(List.toVector(decodeBytes(bs, Nil)))

    /// Walks raw UTF-8 bytes, decoding valid "%HH" triples into single bytes.
    def decodeBytes(bs: List[Int8], acc: List[Int8]): List[Int8] =
        match bs {
            case Nil => List.reverse(acc)
            case 37i8 :: h1 :: h2 :: rest =>
                match (hexDigit(h1), hexDigit(h2)) {
                    case (Some(hi), Some(lo)) =>
                        let decoded = Int32.truncateToInt8(hi * 16 + lo);
                        decodeBytes(rest, decoded :: acc)
                    case _ =>
                        decodeBytes(h1 :: h2 :: rest, 37i8 :: acc)
                }
            case b :: rest =>
                decodeBytes(rest, b :: acc)
        }

    /// Converts an ASCII hex digit byte ('0'-'9', 'A'-'F', 'a'-'f')
    /// to 0..15, or None otherwise.
    def hexDigit(b: Int8): Option[Int32] =
        let n = Int8.toInt32(b);
        if (n >= 48 and n <= 57)       Some(n - 48)
        else if (n >= 65 and n <= 70)  Some(n - 65 + 10)
        else if (n >= 97 and n <= 102) Some(n - 97 + 10)
        else None

    /// Parses a raw query string such as "q=flix&lang=en"
    /// (without the leading "?") into a map, percent-decoding keys and values.
    /// A pair without "=" gets the empty value.
    pub def parseQuery(raw: String): Map[String, String] =
        if (String.isEmpty(raw))
            Map.empty()
        else
            List.foldLeft(addPair, Map.empty(), String.splitOn(substr = "&", raw))

    /// Adds one "k=v" pair to the query map `acc`, percent-decoding key and value.
    def addPair(acc: Map[String, String], pair: String): Map[String, String] =
        match String.splitOn(substr = "=", pair) {
            case Nil            => acc
            case k :: Nil       => Map.insert(percentDecode(k), "", acc)
            case k :: v :: rest =>
                let rawVal = List.join("=", v :: rest);
                Map.insert(percentDecode(k), percentDecode(rawVal), acc)
        }
}
