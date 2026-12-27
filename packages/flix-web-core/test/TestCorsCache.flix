use Assert.{assertEq, assertTrue}
use Web.Method.{Method, Get, Head, Options, Post}
use Web.Request.Request
use Web.Response.Response
use Web.Route.{get, router}

def corsCacheRequest(method: Method, path: String, origin: Option[String]): Request =
    let hs = match origin {
        case Some(o) => Map.singleton("Origin", o :: Nil)
        case None => Map.empty()
    };
    Web.Request.withHeaders(hs, Web.Request.mk(method, path, Map.empty(), ""))

def corsCacheAllowedOrigin(): String = "https://allowed.example"

def corsCacheDeniedOrigin(): String = "https://denied.example"

def corsCacheConfig(): Web.Cors.CorsConfig =
    Web.Cors.withAllowOrigins(corsCacheAllowedOrigin() :: Nil, Web.Cors.defaultConfig())

def corsCacheOrigins(): List[Option[String]] =
    Some(corsCacheAllowedOrigin()) :: Some(corsCacheDeniedOrigin()) :: None :: Nil

def corsCacheVaryValues(res: Response): List[String] =
    List.foldLeft((acc, kv) -> match kv {
        case (name, values) => if (String.toLowerCase(name) == "vary") List.append(acc, values) else acc
    }, Nil, Map.toList(Web.Response.headers(res)))

def corsCachePreflight(path: String, origin: String, method: String, headers: Option[String]): Request =
    let r = corsCacheRequest(Options, path, Some(origin));
    let base = Map.insert("Access-Control-Request-Method", method :: Nil, Web.Request.headers(r));
    let hs = match headers {
        case Some(v) => Map.insert("Access-Control-Request-Headers", v :: Nil, base)
        case None => base
    };
    Web.Request.withHeaders(hs, r)

def corsCachePreflightVary(): String =
    "Origin, Access-Control-Request-Method, Access-Control-Request-Headers"

@Test
def testCorsCacheDefaultWildcardVariesWithoutOrigin(): Unit \ Assert =
    let h = _ -> Web.Response.ok("resource");
    let mw = Web.Cors.middleware(Web.Cors.defaultConfig());
    let noOrigin = mw(h)(corsCacheRequest(Get, "/", None));
    let allowed = mw(h)(corsCacheRequest(Get, "/", Some(corsCacheAllowedOrigin())));
    assertEq(expected = "resource", Web.Response.body(noOrigin));
    assertEq(expected = 200, Web.Response.status(noOrigin));
    assertEq(expected = None, Web.Response.header("Access-Control-Allow-Origin", noOrigin));
    assertEq(expected = Some("*"), Web.Response.header("Access-Control-Allow-Origin", allowed));
    assertEq(expected = Some("Origin"), Web.Response.header("Vary", noOrigin));
    assertEq(expected = Some("Origin"), Web.Response.header("Vary", allowed))

@Test
def testCorsCacheMergeForAllOriginVariants(): Unit \ Assert =
    let h = _ -> Web.Response.addHeader("Set-Cookie", "b=2", Web.Response.addHeader("Set-Cookie", "a=1",
        Web.Response.withHeader("ETag", "\"v1\"", Web.Response.withHeader("Vary", "Accept-Encoding, Accept-Language", Web.Response.ok("payload")))));
    let mw = Web.Cors.middleware(corsCacheConfig());
    List.forEach(origin -> {
        let res = mw(h)(corsCacheRequest(Get, "/", origin));
        assertEq(expected = 200, Web.Response.status(res));
        assertEq(expected = "payload", Web.Response.body(res));
        assertEq(expected = Some("\"v1\""), Web.Response.header("ETag", res));
        assertEq(expected = Some("a=1" :: "b=2" :: Nil), Map.get("Set-Cookie", Web.Response.headers(res)));
        assertEq(expected = "Accept-Encoding, Accept-Language, Origin" :: Nil, corsCacheVaryValues(res));
        let expected = if (origin == Some(corsCacheAllowedOrigin())) origin else None;
        assertEq(expected = expected, Web.Response.header("Access-Control-Allow-Origin", res))
    }, corsCacheOrigins())

@Test
def testCorsCacheMergeMixedCaseAndRepeatedVary(): Unit \ Assert =
    let hs = Map.insert("vArY", " accept-language, ORIGIN, , X-Tenant " :: "x-tenant" :: Nil,
        Map.singleton("Vary", "Accept-Encoding, accept-encoding" :: Nil));
    let original = Web.Response.Response({status = 200, contentType = "text/plain", body = "ok", bodyBytes = None, headers = hs});
    let res = Web.Cors.middleware(corsCacheConfig())(_ -> original)(corsCacheRequest(Get, "/", Some(corsCacheAllowedOrigin())));
    let values = corsCacheVaryValues(res);
    assertEq(expected = 1, List.length(values));
    let names = List.map(String.toLowerCase, List.map(String.trim, String.splitOn(substr = ",", Option.getWithDefault("", List.head(values)))));
    assertEq(expected = 4, List.length(names));
    List.forEach(name -> assertTrue(List.exists(n -> n == name, names)), "accept-encoding" :: "accept-language" :: "origin" :: "x-tenant" :: Nil);
    let repeated = Web.Cors.middleware(corsCacheConfig())(_ -> res)(corsCacheRequest(Get, "/", Some(corsCacheAllowedOrigin())));
    assertEq(expected = values, corsCacheVaryValues(repeated))

@Test
def testCorsCacheVaryStarPreserved(): Unit \ Assert =
    let original = Web.Response.addHeader("Vary", " * ", Web.Response.withHeader("vary", "Accept-Encoding", Web.Response.ok("opaque")));
    let mw = Web.Cors.middleware(corsCacheConfig());
    List.forEach(origin -> {
        let res = mw(_ -> original)(corsCacheRequest(Get, "/", origin));
        assertEq(expected = "*" :: Nil, corsCacheVaryValues(res));
        assertEq(expected = "opaque", Web.Response.body(res))
    }, corsCacheOrigins());
    let options = mw(_ -> original)(corsCacheRequest(Options, "/", Some(corsCacheAllowedOrigin())));
    assertEq(expected = "*" :: Nil, corsCacheVaryValues(options))

@Test
def testCorsCacheStaticHeadAndNotModified(): Unit \ Assert =
    let bytes = 1i8 :: 2i8 :: Nil;
    let file = Web.StaticFile.file("application/octet-stream", bytes);
    let staticHandler = Web.StaticFile.fileHandler(Map.singleton("asset.bin", file));
    let routes = Web.Cors.apply(corsCacheConfig(), get("/static/*", req ->
        Web.Response.withHeader("Vary", "Accept-Encoding", staticHandler(req))) :: Nil);
    List.forEach(origin -> {
        List.forEach(method -> {
            let r = corsCacheRequest(method, "/static/asset.bin", origin);
            let full = router(routes, r);
            assertEq(expected = 200, Web.Response.status(full));
            assertEq(expected = Some(bytes), Web.Response.bodyBytes(full));
            assertEq(expected = Some("Accept-Encoding, Origin"), Web.Response.header("Vary", full));
            let hs = Map.insert("If-None-Match", Web.StaticFile.etag(file) :: Nil, Web.Request.headers(r));
            let conditional = router(routes, Web.Request.withHeaders(hs, r));
            assertEq(expected = 304, Web.Response.status(conditional));
            assertEq(expected = None, Web.Response.bodyBytes(conditional));
            assertEq(expected = Some(Web.StaticFile.etag(file)), Web.Response.header("ETag", conditional));
            assertEq(expected = Some("Accept-Encoding, Origin"), Web.Response.header("Vary", conditional));
            let expected = if (origin == Some(corsCacheAllowedOrigin())) origin else None;
            assertEq(expected = expected, Web.Response.header("Access-Control-Allow-Origin", full));
            assertEq(expected = expected, Web.Response.header("Access-Control-Allow-Origin", conditional))
        }, Get :: Head :: Nil)
    }, corsCacheOrigins())

@Test
def testCorsCachePreflightAllVariants(): Unit \ Assert =
    let routes = Web.Cors.apply(corsCacheConfig(), get("/resource", _ -> Web.Response.ok("resource")) :: Nil);
    let allowed = router(routes, corsCachePreflight("/resource", corsCacheAllowedOrigin(), "GET", Some("Content-Type")));
    assertEq(expected = 204, Web.Response.status(allowed));
    assertEq(expected = Some(corsCacheAllowedOrigin()), Web.Response.header("Access-Control-Allow-Origin", allowed));
    assertEq(expected = corsCachePreflightVary() :: Nil, corsCacheVaryValues(allowed));
    let denied = corsCachePreflight("/resource", corsCacheDeniedOrigin(), "GET", None) ::
        corsCachePreflight("/resource", corsCacheAllowedOrigin(), "TRACE", None) ::
        corsCachePreflight("/resource", corsCacheAllowedOrigin(), "GET", Some("X-No")) :: Nil;
    List.forEach(r -> {
        let res = router(routes, r);
        assertEq(expected = 403, Web.Response.status(res));
        assertEq(expected = None, Web.Response.header("Access-Control-Allow-Origin", res));
        assertEq(expected = corsCachePreflightVary() :: Nil, corsCacheVaryValues(res))
    }, denied)

@Test
def testCorsCachePlainAndExplicitOptionsRouting(): Unit \ Assert =
    let original = Web.Response.withHeader("Vary", "Accept, access-control-request-method", Web.Response.ok("custom options"));
    let routes = Web.Cors.apply(corsCacheConfig(),
        get("/generated", _ -> Web.Response.ok("generated")) ::
        Web.Route.options("/explicit", _ -> original) :: Nil);
    List.forEach(origin -> {
        let generated = router(routes, corsCacheRequest(Options, "/generated", origin));
        assertEq(expected = 204, Web.Response.status(generated));
        assertEq(expected = Some("GET, POST, PUT, DELETE, PATCH, HEAD"), Web.Response.header("Allow", generated));
        assertEq(expected = corsCachePreflightVary() :: Nil, corsCacheVaryValues(generated));
        let explicit = router(routes, corsCacheRequest(Options, "/explicit", origin));
        assertEq(expected = 200, Web.Response.status(explicit));
        assertEq(expected = "custom options", Web.Response.body(explicit));
        assertEq(expected = "Accept, access-control-request-method, Origin, Access-Control-Request-Headers" :: Nil, corsCacheVaryValues(explicit))
    }, corsCacheOrigins());
    let pre = router(routes, corsCachePreflight("/explicit", corsCacheAllowedOrigin(), "GET", None));
    assertEq(expected = 204, Web.Response.status(pre));
    assertEq(expected = corsCachePreflightVary() :: Nil, corsCacheVaryValues(pre));
    let missing = router(routes, corsCachePreflight("/missing", corsCacheAllowedOrigin(), "GET", None));
    assertEq(expected = 404, Web.Response.status(missing));
    assertEq(expected = None, Web.Response.header("Vary", missing));
    let mismatch = router(routes, corsCacheRequest(Post, "/generated", Some(corsCacheAllowedOrigin())));
    assertEq(expected = 405, Web.Response.status(mismatch));
    assertEq(expected = Some("GET, HEAD, OPTIONS"), Web.Response.header("Allow", mismatch));
    assertEq(expected = None, Web.Response.header("Vary", mismatch))

@Test
def testCorsCacheWildcardCredentialsAndExplicitHead(): Unit \ Assert =
    let config = Web.Cors.withAllowCredentials(true, Web.Cors.defaultConfig());
    let routes = Web.Cors.apply(config,
        get("/resource", _ -> Web.Response.ok("get")) ::
        Web.Route.head("/resource", _ -> Web.Response.withHeader("X-Handler", "head", Web.Response.noContent())) :: Nil);
    List.forEach(origin -> {
        let res = router(routes, corsCacheRequest(Head, "/resource", origin));
        assertEq(expected = 204, Web.Response.status(res));
        assertEq(expected = Some("head"), Web.Response.header("X-Handler", res));
        assertEq(expected = Some("Origin"), Web.Response.header("Vary", res));
        assertEq(expected = origin, Web.Response.header("Access-Control-Allow-Origin", res));
        let credentials = match origin {
            case Some(_) => Some("true")
            case None => None
        };
        assertEq(expected = credentials, Web.Response.header("Access-Control-Allow-Credentials", res))
    }, corsCacheOrigins())

@Test
def testCorsRejectsDuplicateOriginAndMethodAndMultiLineHeaders(): Unit \ Assert =
    let cfg = Web.Cors.withAllowHeaders("Content-Type" :: Nil, corsCacheConfig());
    let routes = Web.Cors.apply(cfg, get("/resource", _ -> Web.Response.ok("ok")) :: Nil);
    // Duplicate Origin lines: normal request omits ACAO with Vary; preflight 403.
    let dupOriginGet = Web.Request.withHeaders(
        Map.singleton("Origin", corsCacheAllowedOrigin() :: corsCacheDeniedOrigin() :: Nil),
        Web.Request.mk(Get, "/resource", Map.empty(), ""));
    let getRes = router(routes, dupOriginGet);
    assertEq(expected = 200, Web.Response.status(getRes));
    assertEq(expected = None, Web.Response.header("Access-Control-Allow-Origin", getRes));
    assertEq(expected = Some("Origin"), Web.Response.header("Vary", getRes));
    let dupOriginPre = Web.Request.withHeaders(
        Map.insert("Access-Control-Request-Method", "GET" :: Nil,
            Map.singleton("Origin", corsCacheAllowedOrigin() :: corsCacheDeniedOrigin() :: Nil)),
        Web.Request.mk(Options, "/resource", Map.empty(), ""));
    let preOriginRes = router(routes, dupOriginPre);
    assertEq(expected = 403, Web.Response.status(preOriginRes));
    assertEq(expected = corsCachePreflightVary() :: Nil, corsCacheVaryValues(preOriginRes));
    // Duplicate Access-Control-Request-Method lines: 403.
    let dupMethodPre = Web.Request.withHeaders(
        Map.insert("Access-Control-Request-Method", "GET" :: "POST" :: Nil,
            Map.singleton("Origin", corsCacheAllowedOrigin() :: Nil)),
        Web.Request.mk(Options, "/resource", Map.empty(), ""));
    assertEq(expected = 403, Web.Response.status(router(routes, dupMethodPre)));
    // Multi-line Access-Control-Request-Headers with disallowed header on second line: 403.
    let multiLineDenied = Web.Request.withHeaders(
        Map.insert("Access-Control-Request-Headers", "content-type" :: "x-denied" :: Nil,
            Map.insert("Access-Control-Request-Method", "GET" :: Nil,
                Map.singleton("Origin", corsCacheAllowedOrigin() :: Nil))),
        Web.Request.mk(Options, "/resource", Map.empty(), ""));
    assertEq(expected = 403, Web.Response.status(router(routes, multiLineDenied)));
    // Invalid non-token header name in Access-Control-Request-Headers: 403.
    let badToken = corsCachePreflight("/resource", corsCacheAllowedOrigin(), "GET", Some("bad header"));
    assertEq(expected = 403, Web.Response.status(router(routes, badToken)));
    // Wildcard allowHeaders echoes deduplicated headers across all lines.
    let wildcardCfg = Web.Cors.withAllowHeaders("*" :: Nil, Web.Cors.withAllowCredentials(true, corsCacheConfig()));
    let wildcardRoutes = Web.Cors.apply(wildcardCfg, get("/resource", _ -> Web.Response.ok("ok")) :: Nil);
    let multiLineEcho = Web.Request.withHeaders(
        Map.insert("Access-Control-Request-Headers", "X-One, content-type" :: "CONTENT-TYPE, X-Two" :: Nil,
            Map.insert("Access-Control-Request-Method", "GET" :: Nil,
                Map.singleton("Origin", corsCacheAllowedOrigin() :: Nil))),
        Web.Request.mk(Options, "/resource", Map.empty(), ""));
    let echoRes = router(wildcardRoutes, multiLineEcho);
    assertEq(expected = 204, Web.Response.status(echoRes));
    assertEq(expected = Some("X-One, content-type, X-Two"),
        Web.Response.header("Access-Control-Allow-Headers", echoRes));
    // Wildcard allowHeaders with credentials enabled and no request headers omits "*".
    let noReqHeaders = corsCachePreflight("/resource", corsCacheAllowedOrigin(), "GET", None);
    let noReqRes = router(wildcardRoutes, noReqHeaders);
    assertEq(expected = 204, Web.Response.status(noReqRes));
    assertEq(expected = None, Web.Response.header("Access-Control-Allow-Headers", noReqRes))
