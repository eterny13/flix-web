use Assert.assertEq
use Web.Method.{Get, Post, Head, Options, Patch}
use Web.Request.Request
use Web.Route.{get, group, router}

def groupRequest(m: Web.Method.Method, path: String): Request =
    Web.Request.mk(m, path, Map.empty(), "")

@Test
def testGroupNormalizesSlashesAndMountsRoot(): Unit \ Assert =
    let routes = group("//api/v1//", get("/", _ -> Web.Response.ok("mounted")) :: Nil);
    assertEq(expected = "/api/v1" :: Nil, List.map(Web.Route.pattern, routes));
    assertEq(expected = "mounted", Web.Response.body(router(routes, groupRequest(Get, "/api/v1/"))));
    assertEq(expected = 404, Web.Response.status(router(routes, groupRequest(Get, "/api/v10"))))

@Test
def testGroupWithEmptyPrefixOrNoRoutes(): Unit \ Assert =
    let routes = group("", get("about/", _ -> Web.Response.ok("about")) :: Nil);
    assertEq(expected = "about", Web.Response.body(router(routes, groupRequest(Get, "/about"))));
    assertEq(expected = 404, Web.Response.status(router(group("/api", Nil), groupRequest(Get, "/api"))))

@Test
def testNestedGroupCapturesPrefixAndChildParams(): Unit \ Assert =
    let routes = group("/api", group("/teams/{team}", get("/members/{member}", req ->
        let team = Option.getWithDefault("", Web.Request.param("team", req));
        let member = Option.getWithDefault("", Web.Request.param("member", req));
        Web.Response.ok(team + ":" + member)) :: Nil));
    let res = router(routes, groupRequest(Get, "/api/teams/a/members/b"));
    assertEq(expected = "a:b", Web.Response.body(res))

@Test
def testGroupKeepsTrailingWildcard(): Unit \ Assert =
    let routes = group("/api", get("/assets/*", req ->
        Web.Response.ok(Option.getWithDefault("missing", Web.Request.wildcard(req)))) :: Nil);
    assertEq(expected = "img/a.png", Web.Response.body(router(routes, groupRequest(Get, "/api/assets/img/a.png"))));
    assertEq(expected = "", Web.Response.body(router(routes, groupRequest(Get, "/api/assets"))))

@Test
def testGroupPreservesFirstMatchAndHeadFallback(): Unit \ Assert =
    let routes = group("/api",
        get("/{id}", _ -> Web.Response.ok("first")) ::
        get("/fixed", _ -> Web.Response.ok("second")) :: Nil);
    assertEq(expected = "first", Web.Response.body(router(routes, groupRequest(Get, "/api/fixed"))));
    assertEq(expected = "first", Web.Response.body(router(routes, groupRequest(Head, "/api/fixed"))));
    let withHead = List.append(routes, group("/api", Web.Route.head("/fixed", _ -> Web.Response.ok("explicit")) :: Nil));
    assertEq(expected = "explicit", Web.Response.body(router(withHead, groupRequest(Head, "/api/fixed"))))

@Test
def testGroupPatchOptionsAndAllow(): Unit \ Assert =
    let routes = group("/api",
        get("/users", _ -> Web.Response.ok("read")) ::
        Web.Route.patch("/users", _ -> Web.Response.ok("updated")) ::
        Web.Route.options("/users", _ -> Web.Response.noContent()) :: Nil);
    assertEq(expected = "updated", Web.Response.body(router(routes, groupRequest(Patch, "/api/users"))));
    assertEq(expected = 204, Web.Response.status(router(routes, groupRequest(Options, "/api/users"))));
    let unsupported = router(routes, groupRequest(Post, "/api/users"));
    assertEq(expected = 405, Web.Response.status(unsupported));
    assertEq(expected = Some("GET, HEAD, PATCH, OPTIONS"), Web.Response.header("Allow", unsupported));
    assertEq(expected = 404, Web.Response.status(router(routes, groupRequest(Post, "/users"))))

@Test
def testGroupMiddlewareOnlyWrapsItsHandlers(): Unit \ Assert =
    let scoped = Web.Middleware.wrapRoutes(
        Web.Middleware.withResponseHeader("X-Scope", "api"),
        group("/api", get("/health", _ -> Web.Response.ok("ok")) :: Nil));
    let routes = get("/", _ -> Web.Response.ok("public")) :: scoped;
    let scopeAt = (m, path) -> Web.Response.header("X-Scope", router(routes, groupRequest(m, path)));
    assertEq(expected = Some("api"), scopeAt(Get, "/api/health"));
    assertEq(expected = None, scopeAt(Get, "/"));
    assertEq(expected = None, scopeAt(Post, "/api/health"));
    assertEq(expected = None, scopeAt(Get, "/api/missing"))
