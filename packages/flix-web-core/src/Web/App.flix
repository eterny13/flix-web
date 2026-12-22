/// Demo application: the route table used by main.
/// Plain core: the routes are data, the handlers are pure.
pub mod Web.App {
    use Web.Method.{Get, Post}
    use Web.Request.Request
    use Web.Response.Response
    use Web.Route.{Route, Handler, get, post, put, delete, group, router}
    use Web.Middleware.{wrapRoutes, withResponseHeader, requireJson}
    use Util.Json.{Json, JNumber}
    use Util.Json.ToJson
    use Util.Json.{JObject, JString}
    use Web.User.User

    /// The demo route table. Every response carries
    /// `X-Content-Type-Options: nosniff` (a middleware applied to all routes).
    /// No static files are loaded, so GET /static/* answers 404.
    pub def app(): List[Route] =
        appWith(Web.StaticFile.empty())

    /// Like `app`, but serves GET /static/* from the given file table.
    /// The table is built by the adapter (which may read the disk);
    /// the handlers themselves stay pure.
    pub def appWith(files: Web.StaticFile.StaticFiles): List[Route] =
        wrapRoutes(withResponseHeader("X-Content-Type-Options", "nosniff"), routesWith(files))

    /// Runs `h` only for JSON requests (415 otherwise).
    def jsonOnly(h: Handler): Handler =
        let mw = requireJson();
        mw(h)

    /// Adds `"id": id` to a JSON object; other values pass through.
    def withId(id: Int32, json: Json): Json =
        match json {
            case JObject(m) => JObject(Map.insert("id", ToJson.toJson(id), m))
            case other => other
        }

    /// PUT /users/{id}: decodes a User from the body and echoes it with the id.
    def updateUser(req: Request): Response =
        match Request.requireInt32Param("id", req) {
            case Err(res) => res
            case Ok(id) =>
                match (Request.jsonDecodeStrict(req): Result[Response, User]) {
                    case Err(res) => res
                    case Ok(u) => Response.jsonOf(withId(id, ToJson.toJson(u)))
                }
        }

    /// DELETE /users/{id}: 204 No Content for a valid id.
    def deleteUser(req: Request): Response =
        match Request.requireInt32Param("id", req) {
            case Err(res) => res
            case Ok(_) => Response.noContent()
        }

    /// The routes before middleware is applied.
    pub def routes(): List[Route] =
        routesWith(Web.StaticFile.empty())

    /// The routes before middleware is applied, with GET /static/*
    /// served from `files`.
    pub def routesWith(files: Web.StaticFile.StaticFiles): List[Route] =
        let userRoutes = group("/users",
            get("/{id}", req ->
                match Request.param("id", req) {
                    case Some(id) => Response.ok("User ${id}")
                    case None => Response.notFound()
                }) ::
            put("/{id}", jsonOnly(updateUser)) ::
            delete("/{id}", deleteUser) ::
            post("/", req -> Response.created("Created: ${Request.body(req)}")) ::
            Nil);
        let base =
            get("/", _ -> Response.ok("Hello, Flix!")) ::
            get("/health", _ -> Response.jsonOf(JObject(Map.singleton("status", JString("ok"))))) ::
            get("/redirect", _ -> Response.found("/")) ::
            get("/set-cookie", _ -> Response.withCookie("session", "demo", Response.ok("Cookie set"))) ::
            get("/cookie", req ->
                match Request.cookie("session", req) {
                    case Some(v) => Response.ok("Cookie: ${v}")
                    case None => Response.ok("Cookie: (none)")
                }) ::
            post("/form", req ->
                match Request.formDecodeStrict(req) {
                    case Ok(ps) => Response.jsonOf(JObject(Map.map(v -> JString(v), ps)))
                    case Err(res) => res
                }) ::
            post("/echo", req ->
                match Request.jsonBody(req) {
                    case Ok(json) => Response.jsonOf(json)
                    case Err(_) => Response.mk(400, "text/plain; charset=utf-8", "Bad Request")
                }) ::
            get("/search", req ->
                match Request.queryParam("q", req) {
                    case Some(q) => Response.ok("Search: ${q}")
                    case None => Response.ok("Search: (empty)")
                }) ::
            Nil;
        let tail =
            post("/users-json", req ->
                match (Request.jsonDecodeStrict(req): Result[Response, User]) {
                    case Ok(u) => Response.createdJsonOfValue(u)
                    case Err(res) => res
                }) ::
            get("/static/*", Web.StaticFile.fileHandler(files)) ::
            Nil;
        List.append(base, List.append(userRoutes, tail))

    /// Handles one request through the demo route table.
    pub def handle(req: Request): Response =
        router(app(), req)
}
