/// Demo application: the route table used by main.
/// Plain core: the routes are data, the handlers are pure.
pub mod Web.App {
    use Web.Method.{Get, Post}
    use Web.Request.Request
    use Web.Response.Response
    use Web.Route.{Route, get, post, router}
    use Util.Json.{JObject, JString}
    use Web.User.User

    /// The demo route table.
    pub def app(): List[Route] =
        get("/", _ -> Response.ok("Hello, Flix!")) ::
        get("/health", _ -> Response.jsonOf(JObject(Map.singleton("status", JString("ok"))))) ::
        post("/echo", req ->
            match Request.jsonBody(req) {
                case Ok(json) => Response.jsonOf(json)
                case Err(_) => Response.mk(400, "text/plain; charset=utf-8", "Bad Request")
            }) ::
        get("/users/{id}", req ->
            match Request.param("id", req) {
                case Some(id) => Response.ok("User ${id}")
                case None => Response.notFound()
            }) ::
        get("/search", req ->
            match Request.queryParam("q", req) {
                case Some(q) => Response.ok("Search: ${q}")
                case None => Response.ok("Search: (empty)")
            }) ::
        post("/users", req -> Response.created("Created: ${Request.body(req)}")) ::
        post("/users-json", req ->
            match (Request.jsonDecode(req): Result[Util.Json.JsonError, User]) {
                case Ok(u) => Response.createdJsonOfValue(u)
                case Err(e) => Response.badRequestJson(ToString.toString(e))
            }) ::
        Nil

    /// Handles one request through the demo route table.
    pub def handle(req: Request): Response =
        router(app(), req)
}
