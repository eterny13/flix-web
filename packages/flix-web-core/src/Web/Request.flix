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

    /// Returns the lowercased type/subtype of a single, valid Content-Type
    /// field, without its parameters. Missing, repeated and malformed fields
    /// return None rather than choosing an ambiguous interpretation.
    pub def mediaType(r: Request): Option[String] =
        match headerValues("Content-Type", r) {
            case ct :: Nil => parseMediaType(ct)
            case _ => None
        }

    // Content-Type is a singleton field (RFC 9110 sections 8.3, 8.3.1).
    // Parse the entire value so commas outside quotes cannot be mistaken for
    // parameters of the first media type in a combined field value.
    def parseMediaType(ct: String): Option[String] =
        let (major, rest) = List.span(isMediaNameByte, skipOws(Vector.toList(String.toBytes(ct))));
        match rest {
            case 47i8 :: tail =>
                let (minor, after) = List.span(isMediaNameByte, tail);
                if (List.isEmpty(major) or List.isEmpty(minor) or not validMediaParameters(after))
                    None
                else
                    let m = String.fromBytes(List.toVector(major)) + "/" + String.fromBytes(List.toVector(minor));
                    Some(String.toLowerCase(m))
            case _ => None
        }

    // Wildcards identify ranges in Accept, not actual Content-Type media types.
    def isMediaNameByte(b: Int8): Bool = isTokenByte(b) and b != 42i8

    // ASCII token characters (RFC 9110 section 5.6.2).
    def isTokenByte(b: Int8): Bool =
        (b >= 48i8 and b <= 57i8) or (b >= 65i8 and b <= 90i8) or (b >= 97i8 and b <= 122i8) or
        b == 33i8 or b == 35i8 or b == 36i8 or b == 37i8 or b == 38i8 or b == 39i8 or
        b == 42i8 or b == 43i8 or b == 45i8 or b == 46i8 or b == 94i8 or b == 95i8 or
        b == 96i8 or b == 124i8 or b == 126i8

    // Optional HTTP whitespace consists only of SP and HTAB.
    def skipOws(bs: List[Int8]): List[Int8] =
        List.dropWhile(b -> b == 32i8 or b == 9i8, bs)

    // RFC 9110 section 5.6.6 permits empty semicolon-delimited parameters;
    // a nonempty parameter has a token name, '=' and a token/quoted value.
    // Parameter values are validated, not interpreted by mediaType.
    def validMediaParameters(bs: List[Int8]): Bool =
        match skipOws(bs) {
            case Nil => true
            case 59i8 :: rest => match skipOws(rest) {
                case Nil => true
                case 59i8 :: tail => validMediaParameters(59i8 :: tail)
                case nameStart :: tail =>
                    if (not isTokenByte(nameStart))
                        false
                    else match List.dropWhile(isTokenByte, tail) {
                        case 61i8 :: value => match mediaParameterTail(value) {
                            case Some(after) => validMediaParameters(after)
                            case None => false
                        }
                        case _ => false
                    }
            }
            case _ => false
        }

    def mediaParameterTail(bs: List[Int8]): Option[List[Int8]] =
        match bs {
            case 34i8 :: rest => quotedParameterTail(rest)
            case b :: rest =>
                if (isTokenByte(b)) Some(List.dropWhile(isTokenByte, rest)) else None
            case Nil => None
        }

    // Quoted strings (RFC 9110 section 5.6.4): delimiters inside the quotes
    // are data, and a backslash escapes the next permitted byte. UTF-8 bytes
    // outside ASCII are allowed in quoted strings as obs-text, not tokens.
    def quotedParameterTail(bs: List[Int8]): Option[List[Int8]] =
        match bs {
            case 34i8 :: rest => Some(rest)
            case 92i8 :: b :: rest =>
                if (b == 9i8 or (b >= 32i8 and b <= 126i8) or b < 0i8)
                    quotedParameterTail(rest)
                else
                    None
            case b :: rest =>
                if (b == 9i8 or b == 32i8 or b == 33i8 or (b >= 35i8 and b <= 91i8) or
                    (b >= 93i8 and b <= 126i8) or b < 0i8)
                    quotedParameterTail(rest)
                else
                    None
            case Nil => None
        }

    /// True if the single, valid Content-Type is application/json or has a
    /// subtype with a +json suffix, such as application/vnd.api+json.
    pub def isJson(r: Request): Bool =
        match mediaType(r) {
            case Some(m) => m == "application/json" or
                (String.endsWith(suffix = "+json", m) and not String.endsWith(suffix = "/+json", m))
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

    /// Returns the path parameter `name` as an Int64, or None if it is
    /// absent or not an integer.
    pub def paramInt64(name: String, r: Request): Option[Int64] =
        match param(name, r) {
            case Some(s) => Int64.fromString(s)
            case None => None
        }

    /// Like `paramInt64`, but returns a ready-made 400 {"error": "..."}
    /// response when the parameter is absent or not an integer.
    pub def requireInt64Param(name: String, r: Request): Result[Response, Int64] =
        match paramInt64(name, r) {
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

    /// Returns a query value as an Int64, or None if absent or invalid.
    /// For unambiguous error handling, use `optionalInt64QueryParam`.
    pub def queryParamInt64(name: String, r: Request): Option[Int64] =
        match queryParam(name, r) {
            case Some(s) => Int64.fromString(s)
            case None => None
        }

    /// Returns Ok(None) for an absent parameter, Ok(Some(n)) for a valid
    /// Int64, or a JSON 400 response for an invalid or overflowing value.
    pub def optionalInt64QueryParam(name: String, r: Request): Result[Response, Option[Int64]] =
        decodeOptionalQueryParam(name, "an integer", Int64.fromString, r)

    /// Returns a query value as an Int64, or a JSON 400 response when
    /// absent, invalid, or outside the Int64 range.
    pub def requireInt64QueryParam(name: String, r: Request): Result[Response, Int64] =
        decodeRequiredQueryParam(name, "an integer", Int64.fromString, r)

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

    /// Returns all values for header `name` (case-insensitive) in order
    /// across all matching header entries.
    pub def headerValues(name: String, r: Request): List[String] =
        let lower = String.toLowerCase(name);
        List.foldLeft((acc, kv) -> match kv {
            case (k, vs) =>
                if (String.toLowerCase(k) == lower)
                    List.append(acc, vs)
                else
                    acc
        }, Nil, Map.toList(headers(r)))

    /// Returns the first value for header `name` (case-insensitive), or None if absent.
    pub def header(name: String, r: Request): Option[String] =
        findHeader(String.toLowerCase(name), Map.toList(headers(r)))

    /// Parses every `Cookie` request header into one map. If a cookie
    /// name appears more than once, the first value wins.
    pub def cookies(r: Request): Map[String, String] =
        List.foldLeft((acc, v) -> mergeCookieMap(acc, Web.Cookie.parse(v)), Map.empty(), headerValues("Cookie", r))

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

    /// Parses the request body as an HTML form preserving all values per key
    /// in order.
    pub def formParamsAll(r: Request): Map[String, List[String]] =
        parseFormAll(body(r))

    /// Like `formParamsAll`, but returns a ready-made 415 response unless
    /// the request Content-Type is application/x-www-form-urlencoded.
    pub def formDecodeAllStrict(r: Request): Result[Response, Map[String, List[String]]] =
        if (isForm(r))
            Ok(formParamsAll(r))
        else
            Err(Web.Response.errorJson(415, "unsupported media type: expected application/x-www-form-urlencoded"))

    /// Parses a form-encoded body into a multi-map preserving all values for
    /// repeated keys in order. Empty "&"-delimited segments are skipped.
    pub def parseFormAll(raw: String): Map[String, List[String]] =
        if (String.isEmpty(raw))
            Map.empty()
        else
            List.foldLeft(addFormPairAll, Map.empty(), String.splitOn(substr = "&", raw))

    /// Decodes one form component ("+" to space, then percent-decoding).
    def decodeFormComponent(s: String): String =
        percentDecode(String.replace(src = "+", dst = " ", s))

    /// Returns the form field `name` from a decoded form map, or None if absent.
    pub def formField(name: String, form: Map[String, String]): Option[String] =
        Map.get(name, form)

    /// Returns the form field `name` as an Int32, or None if absent or invalid.
    /// For unambiguous error handling, use `optionalInt32FormField`.
    pub def formFieldInt32(name: String, form: Map[String, String]): Option[Int32] =
        match formField(name, form) {
            case Some(s) => Int32.fromString(s)
            case None => None
        }

    /// Returns the form field `name`, or a JSON 400 response when absent.
    /// A present but empty value is returned as Ok("").
    pub def requireFormField(name: String, form: Map[String, String]): Result[Response, String] =
        match formField(name, form) {
            case Some(s) => Ok(s)
            case None => Err(missingFormField(name))
        }

    /// Decodes an optional form field with a pure parser. None means the
    /// field is absent; a present value the parser rejects produces a JSON
    /// 400 response. `expected` describes the parser's accepted input for
    /// the error message. The raw field value is not echoed.
    pub def decodeOptionalFormField(name: String, expected: String, parse: String -> Option[a], form: Map[String, String]): Result[Response, Option[a]] =
        match formField(name, form) {
            case None => Ok(None)
            case Some(raw) => match parse(raw) {
                case Some(v) => Ok(Some(v))
                case None => Err(Web.Response.badRequestJson("invalid form field '${name}': expected ${expected}"))
            }
        }

    /// Like `decodeOptionalFormField`, but absence also produces a 400.
    pub def decodeRequiredFormField(name: String, expected: String, parse: String -> Option[a], form: Map[String, String]): Result[Response, a] =
        match decodeOptionalFormField(name, expected, parse, form) {
            case Err(res) => Err(res)
            case Ok(None) => Err(missingFormField(name))
            case Ok(Some(v)) => Ok(v)
        }

    /// Returns Ok(None) for an absent form field, Ok(Some(n)) for a valid
    /// Int32, or a JSON 400 response for an invalid or overflowing value.
    pub def optionalInt32FormField(name: String, form: Map[String, String]): Result[Response, Option[Int32]] =
        decodeOptionalFormField(name, "an integer", Int32.fromString, form)

    /// Returns a form field as an Int32, or a JSON 400 response when absent,
    /// invalid, or outside the Int32 range.
    pub def requireInt32FormField(name: String, form: Map[String, String]): Result[Response, Int32] =
        decodeRequiredFormField(name, "an integer", Int32.fromString, form)

    /// Returns the form field `name` as an Int64, or None if absent or invalid.
    /// For unambiguous error handling, use `optionalInt64FormField`.
    pub def formFieldInt64(name: String, form: Map[String, String]): Option[Int64] =
        match formField(name, form) {
            case Some(s) => Int64.fromString(s)
            case None => None
        }

    /// Returns Ok(None) for an absent form field, Ok(Some(n)) for a valid
    /// Int64, or a JSON 400 response for an invalid or overflowing value.
    pub def optionalInt64FormField(name: String, form: Map[String, String]): Result[Response, Option[Int64]] =
        decodeOptionalFormField(name, "an integer", Int64.fromString, form)

    /// Returns a form field as an Int64, or a JSON 400 response when absent,
    /// invalid, or outside the Int64 range.
    pub def requireInt64FormField(name: String, form: Map[String, String]): Result[Response, Int64] =
        decodeRequiredFormField(name, "an integer", Int64.fromString, form)

    /// Returns Ok(None) when absent, or Ok(Some(b)) for the exact lowercase
    /// strings "true" or "false". Other values return a JSON 400.
    pub def optionalBoolFormField(name: String, form: Map[String, String]): Result[Response, Option[Bool]] =
        decodeOptionalFormField(name, "true or false", parseQueryBool, form)

    /// Like `optionalBoolFormField`, but absence also produces a 400.
    pub def requireBoolFormField(name: String, form: Map[String, String]): Result[Response, Bool] =
        decodeRequiredFormField(name, "true or false", parseQueryBool, form)

    def missingFormField(name: String): Response =
        Web.Response.badRequestJson("missing form field '${name}'")

    /// Adds one "k=v" form pair to `acc`, decoding key and value.
    /// Empty segments (e.g. from "a=1&&b=2" or trailing "&") are skipped.
    def addFormPair(acc: Map[String, String], pair: String): Map[String, String] =
        if (String.isEmpty(pair))
            acc
        else
            match String.splitOn(substr = "=", pair) {
                case Nil => acc
                case k :: Nil => Map.insert(decodeFormComponent(k), "", acc)
                case k :: v :: rest =>
                    let rawVal = List.join("=", v :: rest);
                    Map.insert(decodeFormComponent(k), decodeFormComponent(rawVal), acc)
            }

    def addFormPairAll(acc: Map[String, List[String]], pair: String): Map[String, List[String]] =
        if (String.isEmpty(pair))
            acc
        else
            match String.splitOn(substr = "=", pair) {
                case Nil => acc
                case k :: Nil => appendMapValue(decodeFormComponent(k), "", acc)
                case k :: v :: rest =>
                    let rawVal = List.join("=", v :: rest);
                    appendMapValue(decodeFormComponent(k), decodeFormComponent(rawVal), acc)
            }

    def appendMapValue(key: String, value: String, acc: Map[String, List[String]]): Map[String, List[String]] =
        match Map.get(key, acc) {
            case Some(vs) => Map.insert(key, List.append(vs, value :: Nil), acc)
            case None => Map.insert(key, value :: Nil, acc)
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

    /// Parses a raw query string into a multi-map preserving all values for
    /// repeated keys in order. Empty "&"-delimited segments are skipped.
    pub def parseQueryAll(raw: String): Map[String, List[String]] =
        if (String.isEmpty(raw))
            Map.empty()
        else
            List.foldLeft(addPairAll, Map.empty(), String.splitOn(substr = "&", raw))

    /// Adds one "k=v" pair to the query map `acc`, percent-decoding key and value.
    /// Empty segments (e.g. from "a=1&&b=2" or trailing "&") are skipped.
    def addPair(acc: Map[String, String], pair: String): Map[String, String] =
        if (String.isEmpty(pair))
            acc
        else
            match String.splitOn(substr = "=", pair) {
                case Nil            => acc
                case k :: Nil       => Map.insert(percentDecode(k), "", acc)
                case k :: v :: rest =>
                    let rawVal = List.join("=", v :: rest);
                    Map.insert(percentDecode(k), percentDecode(rawVal), acc)
            }

    def addPairAll(acc: Map[String, List[String]], pair: String): Map[String, List[String]] =
        if (String.isEmpty(pair))
            acc
        else
            match String.splitOn(substr = "=", pair) {
                case Nil            => acc
                case k :: Nil       => appendMapValue(percentDecode(k), "", acc)
                case k :: v :: rest =>
                    let rawVal = List.join("=", v :: rest);
                    appendMapValue(percentDecode(k), percentDecode(rawVal), acc)
            }
}
