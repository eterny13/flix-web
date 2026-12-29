/// Routing: the route table and the pure router.
 /// Plain core: no Java import, no effect.
pub mod Web.Route {
    use Web.Method.{Method, eq}
    use Web.Request.Request
    use Web.Response.Response

    /// A route: a method, a pattern such as "/users/{id}",
    /// and the handler to run when both match.
    pub enum Route({
        method  = Method,
        pattern = String,
        handlerFn = Handler
    })

    /// A handler: a pure function from request to response.
    pub type alias Handler = Request -> Response

    /// Builds a route from a method, a pattern, and a handler.
    pub def mk(method: Method, pattern: String, h: Handler): Route =
        Route({ method = method, pattern = pattern, handlerFn = h })

    /// Builds a GET route.
    pub def get(pattern: String, h: Handler): Route =
        mk(Web.Method.Get, pattern, h)

    /// Builds an explicit HEAD route. Without one, HEAD requests fall
    /// back to the matching GET route (the adapter omits the body).
    pub def head(pattern: String, h: Handler): Route =
        mk(Web.Method.Head, pattern, h)

    /// Builds a POST route.
    pub def post(pattern: String, h: Handler): Route =
        mk(Web.Method.Post, pattern, h)

    /// Builds a PUT route.
    pub def put(pattern: String, h: Handler): Route =
        mk(Web.Method.Put, pattern, h)

    /// Builds a DELETE route.
    pub def delete(pattern: String, h: Handler): Route =
        mk(Web.Method.Delete, pattern, h)

    /// Builds a PATCH route.
    pub def patch(pattern: String, h: Handler): Route =
        mk(Web.Method.Patch, pattern, h)

    /// Builds an explicit OPTIONS route.
    pub def options(pattern: String, h: Handler): Route =
        mk(Web.Method.Options, pattern, h)

    /// Mounts a list of routes under a common path prefix, preserving order,
    /// methods, and handlers. The prefix uses the same segment syntax as a route:
    /// named parameters are captured, and "*" is special only as the final
    /// segment of the combined pattern. Use "/" as the child's pattern to
    /// match the prefix itself. Extra slashes are ignored, as in matchPattern.
    pub def group(prefix: String, routes: List[Route]): List[Route] =
        let base = segments(prefix);
        List.map(r ->
            let path = "/" + List.join("/", List.append(base, segments(pattern(r))));
            mk(method(r), path, handlerFn(r)), routes)

    /// Returns the method of the route `r`.
    pub def method(r: Route): Method = match r {
        case Route(x) => x#method
    }

    /// Returns the pattern of the route `r`.
    pub def pattern(r: Route): String = match r {
        case Route(x) => x#pattern
    }

    /// Returns the handler of the route `r`.
    pub def handlerFn(r: Route): Handler = match r {
        case Route(x) => x#handlerFn
    }

    /// Routes the request `req` through the route table `routes`.
    /// The first route whose method and pattern both match wins.
    /// A HEAD request without an explicit HEAD route falls back to the
    /// matching GET route. No pattern match at all gives 404; a pattern
    /// match with a different method gives 405 with an `Allow` header.
    pub def router(routes: List[Route], req: Request): Response =
        match find(routes, req) {
            case Some((h, ps)) => h(Web.Request.withParams(ps, req))
            case None =>
                match allowedMethods(routes, req, Nil) {
                    case Nil => Response.notFound()
                    case allowed => Response.methodNotAllowedWith(allowed)
                }
        }

    /// Converts a route table into a single Handler so global middleware can
    /// wrap all responses, including router-generated 404 and 405 responses.
    pub def routerHandler(routes: List[Route]): Handler =
        req -> router(routes, req)

    /// Finds the first route matching both method and pattern.
    /// Returns the handler together with the path parameters.
    /// HEAD falls back to GET when no explicit HEAD route exists.
    def find(routes: List[Route], req: Request): Option[(Handler, Map[String, String])] =
        let wantsHead = eq(Web.Request.method(req), Web.Method.Head);
        match findExact(routes, req, Web.Request.method(req)) {
            case Some(hit) => Some(hit)
            case None => if (wantsHead) findExact(routes, req, Web.Method.Get) else None
        }

    /// Finds the first route with the given `m` and a matching pattern.
    def findExact(routes: List[Route], req: Request, m: Method): Option[(Handler, Map[String, String])] =
        match routes {
            case Nil => None
            case r :: rs =>
                match matchPattern(pattern(r), Web.Request.path(req)) {
                    case Some(ps) =>
                        if (eq(method(r), m))
                            Some((handlerFn(r), ps))
                        else
                            findExact(rs, req, m)
                    case None => findExact(rs, req, m)
                }
        }

    /// Returns the methods of every route whose pattern matches the
    /// request path, in route-table order without duplicates.
    /// A GET route also implies HEAD. Empty means 404; otherwise 405
    /// with this list as `Allow`.
    def allowedMethods(routes: List[Route], req: Request, acc: List[Method]): List[Method] =
        let ms = collectAllowedMethods(routes, req, acc);
        if (List.exists(m -> eq(m, Web.Method.Head), ms))
            ms
        else
            insertHeadAfterGet(ms, Nil)

    /// Collects the explicit route methods matching the request path.
    def collectAllowedMethods(routes: List[Route], req: Request, acc: List[Method]): List[Method] =
        match routes {
            case Nil => List.reverse(acc)
            case r :: rs =>
                match matchPattern(pattern(r), Web.Request.path(req)) {
                    case Some(_) =>
                        if (List.exists(m -> eq(m, method(r)), acc))
                            collectAllowedMethods(rs, req, acc)
                        else
                            collectAllowedMethods(rs, req, method(r) :: acc)
                    case None => collectAllowedMethods(rs, req, acc)
                }
        }

    /// Inserts Head right after Get when Get is present.
    def insertHeadAfterGet(ms: List[Method], acc: List[Method]): List[Method] =
        match ms {
            case Nil => List.reverse(acc)
            case m :: rest =>
                if (eq(m, Web.Method.Get))
                    insertHeadAfterGet(rest, Web.Method.Head :: m :: acc)
                else
                    insertHeadAfterGet(rest, m :: acc)
        }

    /// Matches a pattern such as "/users/{id}" against a path
    /// such as "/users/42". Returns the captured parameters,
    /// or None when the pattern does not match.
    /// A trailing "*" captures the rest of the path, including its
    /// slashes, as one parameter named "*": "/static/*" matches
    /// "/static/a/b.txt" with "*" = "a/b.txt". Because path segments
    /// are compared one by one, "*" only means wildcard at the end.
    pub def matchPattern(pattern: String, path: String): Option[Map[String, String]] =
        matchSegments(segments(pattern), segments(path), Map.empty())

    /// Matches pattern segments against path segments, one by one.
    /// A "{name}" segment captures one path segment into `acc`;
    /// a trailing "*" captures every remaining segment at once.
    def matchSegments(pats: List[String], paths: List[String], acc: Map[String, String]): Option[Map[String, String]] =
        match pats {
            case Nil =>
                if (List.isEmpty(paths)) Some(acc) else None
            case p :: Nil =>
                if (p == Web.Request.wildcardName())
                    Some(Map.insert(p, List.join("/", paths), acc))
                else
                    match paths {
                        case x :: Nil => matchOne(p, x, Nil, Nil, acc)
                        case _ => None
                    }
            case p :: ps =>
                match paths {
                    case x :: xs => matchOne(p, x, ps, xs, acc)
                    case Nil => None
                }
        }

    /// Matches one pattern segment `p` against one path segment `x`,
    /// then continues with the remaining pattern and path segments.
    def matchOne(p: String, x: String, ps: List[String], xs: List[String], acc: Map[String, String]): Option[Map[String, String]] =
        if (isParam(p))
            matchSegments(ps, xs, Map.insert(paramName(p), x, acc))
        else if (p == x)
            matchSegments(ps, xs, acc)
        else
            None

    /// Returns true if the segment is a "{name}" parameter.
    def isParam(seg: String): Bool =
        String.startsWith(prefix = "{", seg) and String.endsWith(suffix = "}", seg) and String.length(seg) > 2

    /// Returns the name inside a "{name}" segment.
    def paramName(seg: String): String =
        String.slice(start = 1, end = String.length(seg) - 1, seg)

    /// Splits a path such as "/users/42" into ["users", "42"].
    /// The root path "/" gives the empty list.
    pub def segments(path: String): List[String] =
        List.filter(s -> not String.isEmpty(s), String.splitOn(substr = "/", path))
}
