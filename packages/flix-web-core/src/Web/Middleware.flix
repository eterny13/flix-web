/// Middleware: pure wrappers around handlers. Plain core: no Java import,
/// no effect. Logging is not here because it needs IO; the adapter logs.
pub mod Web.Middleware {
    use Web.Method.{Post, Put, Patch}
    use Web.Request.Request
    use Web.Response.Response
    use Web.Route.{Route, Handler}

    /// A middleware wraps a handler and returns a new handler.
    pub type alias Middleware = Handler -> Handler

    /// The middleware that does nothing.
    pub def identity(): Middleware = h -> h

    /// `compose(outer, inner)` runs `outer` first, then `inner`, then the handler.
    pub def compose(outer: Middleware, inner: Middleware): Middleware =
        h -> outer(inner(h))

    /// Chains middlewares; the first in the list is the outermost.
    pub def chain(mws: List[Middleware]): Middleware =
        List.foldRight((mw, acc) -> compose(mw, acc), identity(), mws)

    /// Transforms every request before the handler sees it.
    pub def mapRequest(f: Request -> Request): Middleware =
        h -> req -> h(f(req))

    /// Transforms every response the handler returns.
    pub def mapResponse(f: Response -> Response): Middleware =
        h -> req -> f(h(req))

    /// Adds (or replaces) a response header on every response.
    pub def withResponseHeader(name: String, value: String): Middleware =
        mapResponse(res -> Web.Response.withHeader(name, value, res))

    /// Sets a response header only when no header with the same name
    /// (case-insensitive) is already present on the response.
    pub def withDefaultResponseHeader(name: String, value: String): Middleware =
        mapResponse(res ->
            match Web.Response.header(name, res) {
                case None => Web.Response.withHeader(name, value, res)
                case Some(_) => res
            })

    /// Rejects POST / PUT / PATCH requests whose Content-Type is not JSON
    /// with 415, before the handler runs. Other methods pass through.
    pub def requireJson(): Middleware =
        h -> req ->
            let hasBody = match Web.Request.method(req) {
                case Post => true
                case Put => true
                case Patch => true
                case _ => false
            };
            if (hasBody and not Web.Request.isJson(req))
                Web.Response.unsupportedMediaType()
            else
                h(req)

    /// Rejects POST / PUT / PATCH requests whose Content-Type is not
    /// application/x-www-form-urlencoded with 415, before the handler runs.
    /// Other methods pass through.
    pub def requireForm(): Middleware =
        h -> req ->
            let hasBody = match Web.Request.method(req) {
                case Post => true
                case Put => true
                case Patch => true
                case _ => false
            };
            if (hasBody and not Web.Request.isForm(req))
                Web.Response.errorJson(415, "unsupported media type: expected application/x-www-form-urlencoded")
            else
                h(req)

    /// Applies the middleware to the handler of every route in the table.
    /// Note: 404 and 405 are produced by the router, not by a handler,
    /// so they do not pass through route middleware.
    pub def wrapRoutes(mw: Middleware, routes: List[Route]): List[Route] =
        List.map(r -> Web.Route.mk(Web.Route.method(r), Web.Route.pattern(r), mw(Web.Route.handlerFn(r))), routes)

    /// Wraps the entire router as a single Handler so middleware runs on
    /// matched routes as well as router-generated 404 and 405 responses.
    pub def wrapRouter(mw: Middleware, routes: List[Route]): Handler =
        mw(Web.Route.routerHandler(routes))
}
