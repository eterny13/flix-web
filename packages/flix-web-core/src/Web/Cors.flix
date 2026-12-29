/// CORS (Cross-Origin Resource Sharing): pure middleware and a helper
/// that wraps a route table with CORS headers and OPTIONS preflight
/// handling. Plain core: no Java import, no effect.
pub mod Web.Cors {
    use Web.Method.{Method, Options}
    use Web.Request.Request
    use Web.Response.Response
    use Web.Route.{Route, Handler}

    /// CORS policy. `allowOrigins` may contain "*" (any origin) or exact
    /// origins such as "https://example.com". When `allowCredentials` is
    /// true, a wildcard origin is echoed back instead of "*".
    pub enum CorsConfig({
        allowOrigins      = List[String],
        allowMethods      = List[Method],
        allowHeaders      = List[String],
        exposeHeaders     = List[String],
        allowCredentials  = Bool,
        maxAgeSeconds     = Option[Int32]
    })

    /// Default CORS policy: any origin, common methods, JSON/Authorization
    /// request headers, credentials off, preflight cached for one day.
    pub def defaultConfig(): CorsConfig =
        CorsConfig.CorsConfig({
            allowOrigins = "*" :: Nil,
            allowMethods = Web.Method.Get :: Web.Method.Post :: Web.Method.Put ::
                Web.Method.Delete :: Web.Method.Patch :: Web.Method.Head :: Nil,
            allowHeaders = "Content-Type" :: "Authorization" :: Nil,
            exposeHeaders = Nil,
            allowCredentials = false,
            maxAgeSeconds = Some(86400)
        })

    /// Returns a copy of `c` with the allowed origins replaced.
    pub def withAllowOrigins(origins: List[String], c: CorsConfig): CorsConfig =
        match c {
            case CorsConfig.CorsConfig(x) => CorsConfig.CorsConfig({
                allowOrigins = origins,
                allowMethods = x#allowMethods,
                allowHeaders = x#allowHeaders,
                exposeHeaders = x#exposeHeaders,
                allowCredentials = x#allowCredentials,
                maxAgeSeconds = x#maxAgeSeconds
            })
        }

    /// Returns a copy of `c` with the allowed methods replaced.
    pub def withAllowMethods(methods: List[Method], c: CorsConfig): CorsConfig =
        match c {
            case CorsConfig.CorsConfig(x) => CorsConfig.CorsConfig({
                allowOrigins = x#allowOrigins,
                allowMethods = methods,
                allowHeaders = x#allowHeaders,
                exposeHeaders = x#exposeHeaders,
                allowCredentials = x#allowCredentials,
                maxAgeSeconds = x#maxAgeSeconds
            })
        }

    /// Returns a copy of `c` with the allowed request headers replaced.
    pub def withAllowHeaders(headers: List[String], c: CorsConfig): CorsConfig =
        match c {
            case CorsConfig.CorsConfig(x) => CorsConfig.CorsConfig({
                allowOrigins = x#allowOrigins,
                allowMethods = x#allowMethods,
                allowHeaders = headers,
                exposeHeaders = x#exposeHeaders,
                allowCredentials = x#allowCredentials,
                maxAgeSeconds = x#maxAgeSeconds
            })
        }

    /// Returns a copy of `c` with the exposed response headers replaced.
    pub def withExposeHeaders(headers: List[String], c: CorsConfig): CorsConfig =
        match c {
            case CorsConfig.CorsConfig(x) => CorsConfig.CorsConfig({
                allowOrigins = x#allowOrigins,
                allowMethods = x#allowMethods,
                allowHeaders = x#allowHeaders,
                exposeHeaders = headers,
                allowCredentials = x#allowCredentials,
                maxAgeSeconds = x#maxAgeSeconds
            })
        }

    /// Returns a copy of `c` with allowCredentials set to `v`.
    pub def withAllowCredentials(v: Bool, c: CorsConfig): CorsConfig =
        match c {
            case CorsConfig.CorsConfig(x) => CorsConfig.CorsConfig({
                allowOrigins = x#allowOrigins,
                allowMethods = x#allowMethods,
                allowHeaders = x#allowHeaders,
                exposeHeaders = x#exposeHeaders,
                allowCredentials = v,
                maxAgeSeconds = x#maxAgeSeconds
            })
        }

    /// Returns a copy of `c` with the preflight max age set in seconds.
    pub def withMaxAge(seconds: Int32, c: CorsConfig): CorsConfig =
        match c {
            case CorsConfig.CorsConfig(x) => CorsConfig.CorsConfig({
                allowOrigins = x#allowOrigins,
                allowMethods = x#allowMethods,
                allowHeaders = x#allowHeaders,
                exposeHeaders = x#exposeHeaders,
                allowCredentials = x#allowCredentials,
                maxAgeSeconds = Some(seconds)
            })
        }

    /// Returns a copy of `c` that sends no Access-Control-Max-Age header.
    pub def withoutMaxAge(c: CorsConfig): CorsConfig =
        match c {
            case CorsConfig.CorsConfig(x) => CorsConfig.CorsConfig({
                allowOrigins = x#allowOrigins,
                allowMethods = x#allowMethods,
                allowHeaders = x#allowHeaders,
                exposeHeaders = x#exposeHeaders,
                allowCredentials = x#allowCredentials,
                maxAgeSeconds = None
            })
        }

    /// CORS middleware. Requests without an Origin header, or from an
    /// origin that is not allowed (including repeated Origin headers), get
    /// the underlying handler's response for normal requests and 403 for
    /// preflight requests. Requests from a single allowed origin get CORS
    /// response headers. Preflight requests (OPTIONS with Origin and
    /// Access-Control-Request-Method) are answered directly with 204 and
    /// the CORS headers, or 403 when the origin, method, or requested
    /// headers are not allowed or ambiguous. Every response varies by
    /// Origin; OPTIONS also varies by the preflight request fields.
    pub def middleware(config: CorsConfig): Web.Middleware.Middleware =
        h -> req ->
            let res = match Web.Request.headerValues("Origin", req) {
                case Nil => h(req)
                case rawOrigin :: Nil =>
                    let origin = trimOws(rawOrigin);
                    if (String.isEmpty(origin) or not originAllowed(config, origin))
                        if (isPreflight(req)) Response.errorJson(403, "CORS origin not allowed")
                        else h(req)
                    else if (isPreflight(req))
                        preflightResponse(config, origin, req)
                    else
                        addCorsHeaders(config, origin, h(req))
                case _ =>
                    if (isPreflight(req)) Response.errorJson(403, "CORS origin not allowed")
                    else h(req)
            };
            addVary(req, res)

    /// Wraps every route in `routes` with the CORS middleware and adds an
    /// OPTIONS route for each distinct normalized pattern that does not
    /// already define an explicit OPTIONS route, so preflight and plain
    /// OPTIONS requests work without turning unknown paths into 405s.
    pub def apply(config: CorsConfig, routes: List[Route]): List[Route] =
        let mw = middleware(config);
        let wrapped = Web.Middleware.wrapRoutes(mw, routes);
        let explicitOptions = List.filterMap(r ->
            if (Web.Method.eq(Web.Route.method(r), Options))
                Some(Web.Route.segments(Web.Route.pattern(r)))
            else
                None,
            routes);
        let optionRoutes = List.map(pattern ->
            Web.Route.mk(Options, pattern, optionsResponder(config)),
            uniquePatterns(routes, explicitOptions, Nil));
        List.append(wrapped, Web.Middleware.wrapRoutes(mw, optionRoutes))

    /// Handler used for generated OPTIONS routes (when not a preflight).
    def optionsResponder(config: CorsConfig): Handler =
        _ -> Response.withHeader("Allow", allowMethodsHeader(config), Response.noContent())

    /// Returns distinct route patterns by normalized segments in route-table
    /// order, skipping patterns that already have an explicit OPTIONS route.
    def uniquePatterns(routes: List[Route], skip: List[List[String]], acc: List[String]): List[String] =
        match routes {
            case Nil => List.reverse(acc)
            case r :: rs =>
                let p = Web.Route.pattern(r);
                let segs = Web.Route.segments(p);
                if (List.exists(s -> s == segs, skip))
                    uniquePatterns(rs, skip, acc)
                else
                    uniquePatterns(rs, segs :: skip, p :: acc)
        }

    /// True if `req` is a CORS preflight request.
    def isPreflight(req: Request): Bool =
        Web.Method.eq(Web.Request.method(req), Options) and
        not List.isEmpty(Web.Request.headerValues("Access-Control-Request-Method", req))

    /// True if `origin` matches the configured allow-list. Wildcard "*"
    /// matches only syntactically valid HTTP/origin strings (rejecting
    /// "null", comma-separated lists, paths, control bytes, and non-ASCII).
    def originAllowed(config: CorsConfig, origin: String): Bool =
        match config {
            case CorsConfig.CorsConfig(x) =>
                List.exists(allowed -> allowed == origin or (allowed == "*" and isValidOrigin(origin)), x#allowOrigins)
        }

    /// Trims only HTTP OWS (SP = 32, HTAB = 9) from both ends of `s`,
    /// preserving control bytes such as BEL so validation rejects them.
    def trimOws(s: String): String =
        let isOws = b -> b == 32i8 or b == 9i8;
        let trimmed = List.reverse(List.dropWhile(isOws, List.reverse(List.dropWhile(isOws, Vector.toList(String.toBytes(s))))));
        String.fromBytes(List.toVector(trimmed))

    /// Validates an Origin header value as `scheme "://" authority`.
    def isValidOrigin(origin: String): Bool =
        match String.indexOf(substr = "://", origin) {
            case None => false
            case Some(i) =>
                let scheme = String.take(i, origin);
                let authority = String.drop(i + 3, origin);
                isValidScheme(scheme) and isValidOriginAuthority(authority)
        }

    /// RFC 3986 scheme = ALPHA *( ALPHA / DIGIT / "+" / "-" / "." ).
    def isValidScheme(scheme: String): Bool =
        match Vector.toList(String.toBytes(scheme)) {
            case first :: rest =>
                isAsciiAlpha(first) and List.forAll(isSchemeByte, rest)
            case Nil => false
        }

    def isAsciiAlpha(b: Int8): Bool =
        (b >= 65i8 and b <= 90i8) or (b >= 97i8 and b <= 122i8)

    def isSchemeByte(b: Int8): Bool =
        isAsciiAlpha(b) or (b >= 48i8 and b <= 57i8) or b == 43i8 or b == 45i8 or b == 46i8

    /// Authority part of an Origin: non-empty printable ASCII without path,
    /// query, fragment, userinfo, comma, quote, backslash, or delimiter chars.
    def isValidOriginAuthority(authority: String): Bool =
        let bs = Vector.toList(String.toBytes(authority));
        not List.isEmpty(bs) and List.forAll(isOriginAuthorityByte, bs)

    def isOriginAuthorityByte(b: Int8): Bool =
        b >= 33i8 and b <= 126i8 and
        b != 47i8 and b != 63i8 and b != 35i8 and b != 44i8 and b != 64i8 and
        b != 92i8 and b != 34i8 and b != 39i8 and b != 60i8 and b != 62i8 and
        b != 123i8 and b != 125i8 and b != 124i8 and b != 94i8 and b != 96i8

    /// Validates a preflight request and returns 204 with CORS headers,
    /// or 403 when the requested method/headers are not allowed or ambiguous.
    def preflightResponse(config: CorsConfig, origin: String, req: Request): Response =
        match Web.Request.headerValues("Access-Control-Request-Method", req) {
            case rawMethod :: Nil =>
                let reqMethod = String.trim(rawMethod);
                if (String.isEmpty(reqMethod) or not methodAllowed(config, reqMethod) or not requestedHeadersAllowed(config, req))
                    Response.errorJson(403, "CORS preflight rejected")
                else
                    let res1 = Response.noContent();
                    let res2 = addCorsHeaders(config, origin, res1);
                    let res3 = Response.withHeader("Access-Control-Allow-Methods", allowMethodsHeader(config), res2);
                    let res4 = addAllowHeaders(config, req, res3);
                    addMaxAge(config, res4)
            case _ => Response.errorJson(403, "CORS preflight rejected")
        }

    /// Adds the standard CORS response headers for `origin`.
    def addCorsHeaders(config: CorsConfig, origin: String, res: Response): Response =
        match config {
            case CorsConfig.CorsConfig(x) =>
                let res1 = Response.withHeader("Access-Control-Allow-Origin", allowOriginValue(x#allowOrigins, x#allowCredentials, origin), res);
                let res2 = if (x#allowCredentials) Response.withHeader("Access-Control-Allow-Credentials", "true", res1) else res1;
                if (List.isEmpty(x#exposeHeaders))
                    res2
                else
                    Response.withHeader("Access-Control-Expose-Headers", List.join(", ", x#exposeHeaders), res2)
        }

    /// Add all dimensions that can change the CORS response, on every
    /// branch, including absence of Origin and rejected preflights.
    /// Even wildcard policies emit CORS headers only when Origin is present.
    /// Gather every Vary field line (with case-insensitive names) and
    /// combine its comma-separated field names without duplicates.
    /// RFC 9110 section 12.5.5: "*" already varies by every selection factor.
    def addVary(req: Request, res: Response): Response =
        let required = if (Web.Method.eq(Web.Request.method(req), Options))
            "Origin" :: "Access-Control-Request-Method" :: "Access-Control-Request-Headers" :: Nil
        else
            "Origin" :: Nil;
        let existing = List.foldLeft((acc, kv) -> match kv {
            case (name, values) =>
                if (String.toLowerCase(name) == "vary")
                    List.foldLeft((fields, line) ->
                        List.foldLeft(addVaryField, fields, String.splitOn(substr = ",", line)), acc, values)
                else
                    acc
        }, Nil, Map.toList(Response.headers(res)));
        let fields = List.foldLeft(addVaryField, existing, required);
        let value = if (List.exists(n -> n == "*", fields)) "*" else List.join(", ", List.reverse(fields));
        Response.withHeader("Vary", value, res)

    /// Accumulate unique Vary field names in reverse first-occurrence order.
    def addVaryField(acc: List[String], raw: String): List[String] =
        let field = String.trim(raw);
        let lower = String.toLowerCase(field);
        if (String.isEmpty(field) or List.exists(n -> String.toLowerCase(n) == lower, acc))
            acc
        else
            field :: acc

    /// The Access-Control-Allow-Origin value: exact origin if listed,
    /// otherwise "*" unless credentials require echoing the origin.
    def allowOriginValue(origins: List[String], allowCredentials: Bool, origin: String): String =
        if (List.exists(o -> o == origin, origins))
            origin
        else if (allowCredentials)
            origin
        else
            "*"

    /// True if the requested method is in the configured allow-list.
    def methodAllowed(config: CorsConfig, requested: String): Bool =
        match config {
            case CorsConfig.CorsConfig(x) =>
                let lower = String.toLowerCase(requested);
                List.exists(m -> String.toLowerCase(Web.Method.toString(m)) == lower, x#allowMethods)
        }

    /// True if every requested header token across all
    /// Access-Control-Request-Headers lines is valid and allowed
    /// (or "*" is configured).
    def requestedHeadersAllowed(config: CorsConfig, req: Request): Bool =
        match parseRequestedHeaders(req) {
            case None => false
            case Some(requested) =>
                match config {
                    case CorsConfig.CorsConfig(x) =>
                        if (List.exists(h -> h == "*", x#allowHeaders))
                            true
                        else
                            List.forAll(h -> headerAllowed(x#allowHeaders, h), requested)
                }
        }

    /// Parses all Access-Control-Request-Headers lines into deduplicated
    /// valid RFC 9110 header tokens in first-seen order. Returns None if
    /// any non-empty comma-separated element is not a valid token.
    def parseRequestedHeaders(req: Request): Option[List[String]] =
        let lines = Web.Request.headerValues("Access-Control-Request-Headers", req);
        let parsed = List.foldLeft((accOpt, line) ->
            List.foldLeft(addRequestedHeader, accOpt, String.splitOn(substr = ",", line)),
            Some(Nil), lines);
        Option.map(List.reverse, parsed)

    def addRequestedHeader(accOpt: Option[List[String]], raw: String): Option[List[String]] =
        match accOpt {
            case None => None
            case Some(acc) =>
                let name = String.trim(raw);
                if (String.isEmpty(name))
                    Some(acc)
                else if (not isHeaderToken(name))
                    None
                else
                    let lower = String.toLowerCase(name);
                    if (List.exists(existing -> String.toLowerCase(existing) == lower, acc))
                        Some(acc)
                    else
                        Some(name :: acc)
        }

    /// True if `name` is a non-empty RFC 9110 section 5.6.2 token.
    def isHeaderToken(name: String): Bool =
        let bs = Vector.toList(String.toBytes(name));
        not List.isEmpty(bs) and List.forAll(isTokenByte, bs)

    def isTokenByte(b: Int8): Bool =
        (b >= 48i8 and b <= 57i8) or (b >= 65i8 and b <= 90i8) or (b >= 97i8 and b <= 122i8) or
        b == 33i8 or b == 35i8 or b == 36i8 or b == 37i8 or b == 38i8 or b == 39i8 or
        b == 42i8 or b == 43i8 or b == 45i8 or b == 46i8 or b == 94i8 or b == 95i8 or
        b == 96i8 or b == 124i8 or b == 126i8

    /// True if one header name is present in the allow-list (case-insensitive).
    def headerAllowed(allowList: List[String], name: String): Bool =
        let lower = String.toLowerCase(name);
        List.exists(a -> String.toLowerCase(a) == lower, allowList)

    /// Renders the Access-Control-Allow-Methods header value.
    def allowMethodsHeader(config: CorsConfig): String =
        match config {
            case CorsConfig.CorsConfig(x) => List.join(", ", List.map(Web.Method.toString, x#allowMethods))
        }

    /// Adds Access-Control-Allow-Headers when there is something to send.
    /// For wildcard policies with credentials enabled, omit "*" when no
    /// request headers were listed.
    def addAllowHeaders(config: CorsConfig, req: Request, res: Response): Response =
        match config {
            case CorsConfig.CorsConfig(x) =>
                if (List.exists(h -> h == "*", x#allowHeaders))
                    match parseRequestedHeaders(req) {
                        case Some(requested) if not List.isEmpty(requested) =>
                            Response.withHeader("Access-Control-Allow-Headers", List.join(", ", requested), res)
                        case _ =>
                            if (x#allowCredentials) res
                            else Response.withHeader("Access-Control-Allow-Headers", "*", res)
                    }
                else if (List.isEmpty(x#allowHeaders))
                    res
                else
                    Response.withHeader("Access-Control-Allow-Headers", List.join(", ", x#allowHeaders), res)
        }

    /// Adds Access-Control-Max-Age when configured.
    def addMaxAge(config: CorsConfig, res: Response): Response =
        match config {
            case CorsConfig.CorsConfig(x) => match x#maxAgeSeconds {
                case Some(seconds) => Response.withHeader("Access-Control-Max-Age", "${seconds}", res)
                case None => res
            }
        }
}
