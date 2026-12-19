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

    /// Builds a POST route.
    pub def post(pattern: String, h: Handler): Route =
        mk(Web.Method.Post, pattern, h)

    /// Builds a PUT route.
    pub def put(pattern: String, h: Handler): Route =
        mk(Web.Method.Put, pattern, h)

    /// Builds a DELETE route.
    pub def delete(pattern: String, h: Handler): Route =
        mk(Web.Method.Delete, pattern, h)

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
    /// No pattern match at all gives 404; a pattern match with a
    /// different method gives 405.
    pub def router(routes: List[Route], req: Request): Response =
        match find(routes, req) {
            case Some((h, ps)) => h(Web.Request.withParams(ps, req))
            case None =>
                match allowedMethods(routes, req, Nil) {
                    case Nil => Response.notFound()
                    case allowed => Response.methodNotAllowedWith(allowed)
                }
        }

    /// Finds the first route matching both method and pattern.
    /// Returns the handler together with the path parameters.
    def find(routes: List[Route], req: Request): Option[(Handler, Map[String, String])] =
        match routes {
            case Nil => None
            case r :: rs =>
                match matchPattern(pattern(r), Web.Request.path(req)) {
                    case Some(ps) =>
                        if (eq(method(r), Web.Request.method(req)))
                            Some((handlerFn(r), ps))
                        else
                            find(rs, req)
                    case None => find(rs, req)
                }
        }

    /// Returns the methods of every route whose pattern matches the
    /// request path, in route-table order without duplicates.
    /// Empty means 404; otherwise 405 with this list as `Allow`.
    def allowedMethods(routes: List[Route], req: Request, acc: List[Method]): List[Method] =
        match routes {
            case Nil => List.reverse(acc)
            case r :: rs =>
                match matchPattern(pattern(r), Web.Request.path(req)) {
                    case Some(_) =>
                        if (List.exists(m -> eq(m, method(r)), acc))
                            allowedMethods(rs, req, acc)
                        else
                            allowedMethods(rs, req, method(r) :: acc)
                    case None => allowedMethods(rs, req, acc)
                }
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
