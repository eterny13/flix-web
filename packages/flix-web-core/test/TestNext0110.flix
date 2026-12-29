use Assert.{assertEq, assertTrue}
use Web.Method.{Get, Post, Put, Patch, Delete, Options}
use Web.Request.Request
use Web.Response.Response
use Web.Route.{get, router}

def v11Req(m: Web.Method.Method, path: String): Request =
    Web.Request.mk(m, path, Map.empty(), "")

def v11FormReq(m: Web.Method.Method, ct: String, body: String): Request =
    Web.Request.withHeaders(
        Map.singleton("Content-Type", ct :: Nil),
        Web.Request.mk(m, "/form", Map.empty(), body))

@Test
def testCorsWildcardCredentialsRejectsInvalidOrigins(): Unit \ Assert =
    let cfg = Web.Cors.withAllowCredentials(true, Web.Cors.defaultConfig());
    let routes = Web.Cors.apply(cfg, get("/r", _ -> Web.Response.ok("ok")) :: Nil);
    let badOrigins = "null" :: "https://a.example, https://b.example" ::
        "https://a.example/path" :: "https://a.example\u0007" :: "https://例.jp" ::
        "ftp@example.com" :: Nil;
    List.forEach(origin -> {
        let normal = router(routes, Web.Request.withHeaders(Map.singleton("Origin", origin :: Nil), v11Req(Get, "/r")));
        assertEq(expected = 200, Web.Response.status(normal));
        assertEq(expected = None, Web.Response.header("Access-Control-Allow-Origin", normal));
        assertEq(expected = Some("Origin"), Web.Response.header("Vary", normal));
        let pre = router(routes, Web.Request.withHeaders(
            Map.insert("Access-Control-Request-Method", "GET" :: Nil, Map.singleton("Origin", origin :: Nil)),
            v11Req(Options, "/r")));
        assertEq(expected = 403, Web.Response.status(pre))
    }, badOrigins)

@Test
def testCorsWildcardCredentialsAcceptsValidOrigins(): Unit \ Assert =
    let cfg = Web.Cors.withAllowCredentials(true, Web.Cors.defaultConfig());
    let routes = Web.Cors.apply(cfg, get("/r", _ -> Web.Response.ok("ok")) :: Nil);
    List.forEach(origin -> {
        let res = router(routes, Web.Request.withHeaders(Map.singleton("Origin", origin :: Nil), v11Req(Get, "/r")));
        assertEq(expected = 200, Web.Response.status(res));
        assertEq(expected = Some(origin), Web.Response.header("Access-Control-Allow-Origin", res));
        assertEq(expected = Some("true"), Web.Response.header("Access-Control-Allow-Credentials", res))
    }, "https://allowed.example" :: "http://localhost:8080" :: "http://[::1]:8080" :: Nil)

@Test
def testCorsApplyDeduplicatesOptionsRoutes(): Unit \ Assert =
    let routes = Web.Cors.apply(Web.Cors.defaultConfig(),
        get("/users", _ -> Web.Response.ok("a")) ::
        get("/users/", _ -> Web.Response.ok("b")) ::
        Web.Route.options("/custom", _ -> Web.Response.ok("custom")) ::
        get("/custom", _ -> Web.Response.ok("c")) :: Nil);
    let optionRoutes = List.filter(r -> Web.Method.eq(Web.Route.method(r), Options), routes);
    assertEq(expected = 2, List.length(optionRoutes));
    assertEq(expected = "custom", Web.Response.body(router(routes, v11Req(Options, "/custom"))))

@Test
def testRouterHandlerAndWrapRouterIncludeErrors(): Unit \ Assert =
    let routes = get("/ping", _ -> Web.Response.ok("pong")) :: Nil;
    let h = Web.Middleware.wrapRouter(
        Web.Middleware.withDefaultResponseHeader("X-Global", "1"), routes);
    let okRes = h(v11Req(Get, "/ping"));
    assertEq(expected = (200, Some("1")), (Web.Response.status(okRes), Web.Response.header("X-Global", okRes)));
    let notFoundRes = h(v11Req(Get, "/missing"));
    assertEq(expected = (404, Some("1")), (Web.Response.status(notFoundRes), Web.Response.header("X-Global", notFoundRes)));
    let notAllowedRes = h(v11Req(Post, "/ping"));
    assertEq(expected = (405, Some("1")), (Web.Response.status(notAllowedRes), Web.Response.header("X-Global", notAllowedRes)));
    assertEq(expected = Some("GET, HEAD"), Web.Response.header("Allow", notAllowedRes))

@Test
def testMiddlewareRequireForm(): Unit \ Assert =
    let mw = Web.Middleware.requireForm();
    let down = _ -> Web.Response.ok("ok");
    assertEq(expected = 200, Web.Response.status(mw(down)(v11Req(Get, "/form"))));
    assertEq(expected = 200, Web.Response.status(mw(down)(v11Req(Delete, "/form"))));
    List.forEach(m -> {
        assertEq(expected = 415, Web.Response.status(mw(down)(v11FormReq(m, "application/json", "{}"))));
        assertEq(expected = 200, Web.Response.status(mw(down)(v11FormReq(m, "application/x-www-form-urlencoded", "a=1"))))
    }, Post :: Put :: Patch :: Nil)

@Test
def testInt64PathAndQueryHelpers(): Unit \ Assert =
    let rPath = Web.Request.withParams(Map.singleton("id", "9007199254740993"), v11Req(Get, "/items/9007199254740993"));
    assertEq(expected = Some(9007199254740993i64), Web.Request.paramInt64("id", rPath));
    assertEq(expected = Ok(9007199254740993i64), Result.mapErr(Web.Response.status, Web.Request.requireInt64Param("id", rPath)));
    let badPath = Web.Request.withParams(Map.singleton("id", "9223372036854775808"), v11Req(Get, "/items/x"));
    assertEq(expected = None, Web.Request.paramInt64("id", badPath));
    assertEq(expected = Err(400), Result.mapErr(Web.Response.status, Web.Request.requireInt64Param("id", badPath)));
    let q = Web.Request.mk(Get, "/q", Web.Request.parseQuery("big=9007199254740993&min=-9223372036854775808&over=9223372036854775808&bad=abc"), "");
    assertEq(expected = Some(9007199254740993i64), Web.Request.queryParamInt64("big", q));
    assertEq(expected = Ok(Some(-9223372036854775808i64)), Result.mapErr(Web.Response.status, Web.Request.optionalInt64QueryParam("min", q)));
    assertEq(expected = Ok(None), Result.mapErr(Web.Response.status, Web.Request.optionalInt64QueryParam("absent", q)));
    assertEq(expected = Ok(9007199254740993i64), Result.mapErr(Web.Response.status, Web.Request.requireInt64QueryParam("big", q)));
    assertEq(expected = Err(400), Result.mapErr(Web.Response.status, Web.Request.optionalInt64QueryParam("over", q)));
    assertEq(expected = Err(400), Result.mapErr(Web.Response.status, Web.Request.requireInt64QueryParam("bad", q)))

@Test
def testInt64FormHelpersAndMultiValueParsers(): Unit \ Assert =
    let form = Web.Request.parseForm("big=9007199254740993&over=9223372036854775808");
    assertEq(expected = Some(9007199254740993i64), Web.Request.formFieldInt64("big", form));
    assertEq(expected = Ok(Some(9007199254740993i64)), Result.mapErr(Web.Response.status, Web.Request.optionalInt64FormField("big", form)));
    assertEq(expected = Ok(None), Result.mapErr(Web.Response.status, Web.Request.optionalInt64FormField("missing", form)));
    assertEq(expected = Ok(9007199254740993i64), Result.mapErr(Web.Response.status, Web.Request.requireInt64FormField("big", form)));
    assertEq(expected = Err(400), Result.mapErr(Web.Response.status, Web.Request.optionalInt64FormField("over", form)));
    let qAll = Web.Request.parseQueryAll("&tag=a&&tag=b&tag=c&flag&");
    assertEq(expected = Some("a" :: "b" :: "c" :: Nil), Map.get("tag", qAll));
    assertEq(expected = Some("" :: Nil), Map.get("flag", qAll));
    assertEq(expected = None, Map.get("", qAll));
    let fReq = v11FormReq(Post, "application/x-www-form-urlencoded", "&tag=flix+lang&&tag=web&");
    match Web.Request.formDecodeAllStrict(fReq) {
        case Ok(m) => assertEq(expected = Some("flix lang" :: "web" :: Nil), Map.get("tag", m))
        case Err(_) => assertTrue(false)
    };
    let badForm = v11FormReq(Post, "text/plain", "tag=a");
    assertEq(expected = Err(415), Result.mapErr(Web.Response.status, Web.Request.formDecodeAllStrict(badForm)))

@Test
def testResponseConvenienceConstructors(): Unit \ Assert =
    let h = Web.Response.html("<h1>Hi</h1>");
    assertEq(expected = (200, "text/html; charset=utf-8", "<h1>Hi</h1>"),
        (Web.Response.status(h), Web.Response.contentType(h), Web.Response.body(h)));
    let c = Web.Response.conflictJson("exists");
    assertEq(expected = (409, "{\"error\":\"exists\"}"), (Web.Response.status(c), Web.Response.body(c)));
    let u = Web.Response.unprocessableEntityJson("bad");
    assertEq(expected = (422, "{\"error\":\"bad\"}"), (Web.Response.status(u), Web.Response.body(u)));
    let t = Web.Response.tooManyRequestsJson("slow down");
    assertEq(expected = (429, "{\"error\":\"slow down\"}"), (Web.Response.status(t), Web.Response.body(t)));
    let s = Web.Response.serviceUnavailable();
    assertEq(expected = (503, "{\"error\":\"Service Unavailable\"}"), (Web.Response.status(s), Web.Response.body(s)))
