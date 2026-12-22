use Assert.{assertEq, assertTrue}
use Web.App.{app, appWith, handle}
use Web.Method.{Get, Post}
use Web.Request.{Request, mk, parseQuery, percentDecode, withHeaders, withParams, headers, header, method, path, queryParams, params}
use Web.Response.{Response, status, contentType, body}
use Web.Response.{bodyBytes}
use Web.Route.{get, matchPattern, router, segments}
use Web.StaticFile.{StaticFiles, empty, file, lookup, safeRelativePath, extension}
use Util.Json.{JObject, JString, parse, toCompactString}

def req(method: Web.Method.Method, path: String): Request =
    mk(method, path, Map.empty(), "")

def reqWithQuery(method: Web.Method.Method, path: String, rawQuery: String): Request =
    mk(method, path, parseQuery(rawQuery), "")

@Test
def testRouterRoot(): Unit \ Assert =
    let res = handle(req(Get, "/"));
    assertEq(expected = 200, status(res))

@Test
def testRouterRootBody(): Unit \ Assert =
    let res = handle(req(Get, "/"));
    assertEq(expected = "Hello, Flix!", body(res))

@Test
def testRouterHealth(): Unit \ Assert =
    let res = handle(req(Get, "/health"));
    assertEq(expected = 200, status(res))

@Test
def testRouterHealthBody(): Unit \ Assert =
    let res = handle(req(Get, "/health"));
    assertEq(expected = "{\"status\":\"ok\"}", body(res));
    assertEq(expected = "application/json; charset=utf-8", contentType(res));
    match parse(body(res)) {
        case Ok(JObject(fields)) => assertEq(expected = Some(JString("ok")), Map.get("status", fields))
        case _ => assertTrue(false)
    }

@Test
def testRequestJsonBody(): Unit \ Assert =
    let r = mk(Post, "/echo", Map.empty(), "{\"name\":\"alice\"}");
    match Web.Request.jsonBody(r) {
        case Ok(JObject(fields)) => assertEq(expected = Some(JString("alice")), Map.get("name", fields))
        case _ => assertTrue(false)
    }

@Test
def testRequestJsonBodyMalformed(): Unit \ Assert =
    let r = mk(Post, "/echo", Map.empty(), "{invalid");
    match Web.Request.jsonBody(r) {
        case Err(_) => assertTrue(true)
        case Ok(_) => assertTrue(false)
    }

@Test
def testJsonParseCompactRoundTrip(): Unit \ Assert =
    match parse("{\"z\":1,\"a\":[true,null]}") {
        case Ok(value) =>
            let encoded = toCompactString(value);
            assertEq(expected = "{\"a\":[true,null],\"z\":1}", encoded);
            match parse(encoded) {
                case Ok(reparsed) => assertEq(expected = value, reparsed)
                case Err(_) => assertTrue(false)
            }
        case Err(_) => assertTrue(false)
    }

@Test
def testRouterEchoJson(): Unit \ Assert =
    let r = mk(Post, "/echo", Map.empty(), "{\"name\":\"alice\"}");
    let res = handle(r);
    assertEq(expected = 200, status(res));
    assertEq(expected = "application/json; charset=utf-8", contentType(res));
    assertEq(expected = "{\"name\":\"alice\"}", body(res))

@Test
def testRouterEchoMalformedJsonIsBadRequest(): Unit \ Assert =
    let r = mk(Post, "/echo", Map.empty(), "{invalid");
    assertEq(expected = 400, status(handle(r)))

@Test
def testRouterUserParam(): Unit \ Assert =
    let res = handle(req(Get, "/users/42"));
    assertEq(expected = "User 42", body(res))

@Test
def testRouterUserParamOther(): Unit \ Assert =
    let res = handle(req(Get, "/users/abc"));
    assertEq(expected = "User abc", body(res))

@Test
def testRouterUserNoId(): Unit \ Assert =
    // "/users" exists as a POST route, so GET /users is 405,
    // not 404: the path matches, the method does not.
    let res = handle(req(Get, "/users"));
    assertEq(expected = 405, status(res))

@Test
def testRouterUserTooDeep(): Unit \ Assert =
    // No pattern matches "/users/42/posts" at all, so this is 404.
    let res = handle(req(Get, "/users/42/posts"));
    assertEq(expected = 404, status(res))

@Test
def testRouterUnknown(): Unit \ Assert =
    let res = handle(req(Get, "/nope"));
    assertEq(expected = 404, status(res))

@Test
def testRouterMethodMismatch(): Unit \ Assert =
    let res = handle(req(Post, "/"));
    assertEq(expected = 405, status(res))

@Test
def testRouterPostUsers(): Unit \ Assert =
    let r = mk(Post, "/users", Map.empty(), "alice");
    let res = handle(r);
    assertEq(expected = 201, status(res))

@Test
def testRouterPostUsersBody(): Unit \ Assert =
    let r = mk(Post, "/users", Map.empty(), "alice");
    let res = handle(r);
    assertEq(expected = "Created: alice", body(res))

@Test
def testRouterSearchQuery(): Unit \ Assert =
    let res = handle(reqWithQuery(Get, "/search", "q=flix"));
    assertEq(expected = "Search: flix", body(res))

@Test
def testRouterSearchNoQuery(): Unit \ Assert =
    let res = handle(req(Get, "/search"));
    assertEq(expected = "Search: (empty)", body(res))

@Test
def testParseQueryTwoPairs(): Unit \ Assert =
    let q = parseQuery("q=flix&lang=en");
    assertEq(expected = Some("en"), Map.get("lang", q))

@Test
def testParseQueryEmpty(): Unit \ Assert =
    let q = parseQuery("");
    assertTrue(Map.isEmpty(q))

@Test
def testMatchPatternCaptures(): Unit \ Assert =
    match matchPattern("/users/{id}", "/users/42") {
        case Some(ps) => assertEq(expected = Some("42"), Map.get("id", ps))
        case None => assertTrue(false)
    }

@Test
def testMatchPatternNoMatch(): Unit \ Assert =
    match matchPattern("/users/{id}", "/users") {
        case Some(_) => assertTrue(false)
        case None => assertTrue(true)
    }

@Test
def testSegmentsRoot(): Unit \ Assert =
    assertEq(expected = Nil, segments("/"))

@Test
def testSegmentsTwo(): Unit \ Assert =
    assertEq(expected = "users" :: "42" :: Nil, segments("/users/42"))

@Test
def testPercentDecodeAsciiAndEmpty(): Unit \ Assert =
    assertEq(expected = "", percentDecode(""));
    assertEq(expected = "hello", percentDecode("hello"))

@Test
def testPercentDecodeSpaceAndHexCases(): Unit \ Assert =
    assertEq(expected = "hello world", percentDecode("hello%20world"));
    assertEq(expected = "a/b/c", percentDecode("a%2fb%2Fc"))

@Test
def testPercentDecodeUtf8Multibyte(): Unit \ Assert =
    assertEq(expected = "日本語", percentDecode("%E6%97%A5%E6%9C%AC%E8%AA%9E"));
    assertEq(expected = "あ い", percentDecode("あ%20い"))

@Test
def testPercentDecodeIncompleteAndInvalid(): Unit \ Assert =
    assertEq(expected = "abc%", percentDecode("abc%"));
    assertEq(expected = "abc%2", percentDecode("abc%2"));
    assertEq(expected = "%ZZ", percentDecode("%ZZ"));
    assertEq(expected = "% ", percentDecode("%%20"))

@Test
def testParseQueryPercentDecoded(): Unit \ Assert =
    let q = parseQuery("q=hello%20world&ja=%E6%97%A5%E6%9C%AC%E8%AA%9E&a%20b=1%202&token=abc==");
    assertEq(expected = Some("hello world"), Map.get("q", q));
    assertEq(expected = Some("日本語"), Map.get("ja", q));
    assertEq(expected = Some("1 2"), Map.get("a b", q));
    assertEq(expected = Some("abc=="), Map.get("token", q))

@Test
def testRouterSearchQueryUtf8(): Unit \ Assert =
    let res = handle(reqWithQuery(Get, "/search", "q=%E6%97%A5%E6%9C%AC%E8%AA%9E"));
    assertEq(expected = "Search: 日本語", body(res))

@Test
def testWithHeadersAndHeaderLookup(): Unit \ Assert =
    let r0 = withParams(
        Map.singleton("id", "42"),
        mk(Post, "/users", parseQuery("q=a%20b"), "alice")
    );
    let hs = Map.singleton("Content-Type", "application/json" :: Nil);
    let r1 = withHeaders(hs, r0);
    assertEq(expected = hs, headers(r1));
    assertEq(expected = Some("application/json"), header("Content-Type", r1));
    assertEq(expected = Some("application/json"), header("content-type", r1));
    assertEq(expected = None, header("X-Missing", r1));
    assertTrue(Web.Method.eq(Post, method(r1)));
    assertEq(expected = "/users", path(r1));
    assertEq(expected = Some("a b"), Map.get("q", queryParams(r1)));
    assertEq(expected = Some("42"), Map.get("id", params(r1)));
    assertEq(expected = "alice", Web.Request.body(r1))

def userReq(b: String): Request =
    userReqCt("application/json", b)

def userReqCt(ct: String, b: String): Request =
    withHeaders(Map.singleton("Content-Type", ct :: Nil), mk(Post, "/users-json", Map.empty(), b))

@Test
def testJsonDecodeUser(): Unit \ Assert =
    let r: Result[Util.Json.JsonError, Web.User.User] = Web.Request.jsonDecode(userReq("{\"name\":\"alice\",\"age\":30}"));
    match r {
        case Ok(u) => assertEq(expected = Web.User.mk("alice", 30), u)
        case Err(_) => assertTrue(false)
    }

@Test
def testJsonDecodeMissingKey(): Unit \ Assert =
    let r: Result[Util.Json.JsonError, Web.User.User] = Web.Request.jsonDecode(userReq("{\"name\":\"alice\"}"));
    match r {
        case Err(e) => assertEq(expected = "missing key 'age'", ToString.toString(e))
        case Ok(_) => assertTrue(false)
    }

@Test
def testJsonDecodeTypeMismatch(): Unit \ Assert =
    let r: Result[Util.Json.JsonError, Web.User.User] = Web.Request.jsonDecode(userReq("{\"name\":\"alice\",\"age\":\"x\"}"));
    assertTrue(Result.isErr(r))

@Test
def testJsonDecodeMalformed(): Unit \ Assert =
    let r: Result[Util.Json.JsonError, Web.User.User] = Web.Request.jsonDecode(userReq("{bad"));
    assertTrue(Result.isErr(r))

@Test
def testJsonOfValue(): Unit \ Assert =
    let res = Web.Response.jsonOfValue(Web.User.mk("alice", 30));
    assertEq(expected = 200, status(res));
    assertEq(expected = "application/json; charset=utf-8", contentType(res));
    assertEq(expected = "{\"age\":30,\"name\":\"alice\"}", body(res))

@Test
def testCreatedJsonOfValue(): Unit \ Assert =
    assertEq(expected = 201, status(Web.Response.createdJsonOfValue(Web.User.mk("a", 1))))

@Test
def testBadRequestJson(): Unit \ Assert =
    let res = Web.Response.badRequestJson("oops");
    assertEq(expected = 400, status(res));
    assertEq(expected = "{\"error\":\"oops\"}", body(res))

@Test
def testRouterUsersJsonOk(): Unit \ Assert =
    let res = handle(userReq("{\"name\":\"alice\",\"age\":30}"));
    assertEq(expected = 201, status(res));
    assertEq(expected = "{\"age\":30,\"name\":\"alice\"}", body(res))

@Test
def testRouterUsersJsonMissingKey(): Unit \ Assert =
    let res = handle(userReq("{\"name\":\"alice\"}"));
    assertEq(expected = 400, status(res));
    assertEq(expected = "{\"error\":\"missing key 'age'\"}", body(res))

@Test
def testRouterUsersJsonMalformed(): Unit \ Assert =
    assertEq(expected = 400, status(handle(userReq("{bad"))))

@Test
def testMediaTypeStripsParamsAndCase(): Unit \ Assert =
    let r = userReqCt("Application/JSON; charset=UTF-8", "{}");
    assertEq(expected = Some("application/json"), Web.Request.mediaType(r));
    assertTrue(Web.Request.isJson(r))

@Test
def testIsJsonPlusJsonSuffix(): Unit \ Assert =
    assertTrue(Web.Request.isJson(userReqCt("application/vnd.api+json", "{}")))

@Test
def testIsJsonRejectsOthers(): Unit \ Assert =
    assertTrue(not Web.Request.isJson(userReqCt("text/plain", "{}")));
    assertTrue(not Web.Request.isJson(userReqCt("application/jsonx", "{}")));
    assertTrue(not Web.Request.isJson(mk(Post, "/x", Map.empty(), "{}")))

@Test
def testJsonDecodeStrictOk(): Unit \ Assert =
    let r: Result[Response, Web.User.User] =
        Web.Request.jsonDecodeStrict(userReqCt("application/json; charset=utf-8", "{\"name\":\"bob\",\"age\":7}"));
    match r {
        case Ok(u) => assertEq(expected = Web.User.mk("bob", 7), u)
        case Err(_) => assertTrue(false)
    }

@Test
def testJsonDecodeStrictWrongContentType(): Unit \ Assert =
    let r: Result[Response, Web.User.User] =
        Web.Request.jsonDecodeStrict(userReqCt("text/plain", "{\"name\":\"bob\",\"age\":7}"));
    match r {
        case Err(res) =>
            assertEq(expected = 415, status(res));
            assertEq(expected = "application/json; charset=utf-8", contentType(res))
        case Ok(_) => assertTrue(false)
    }

@Test
def testJsonDecodeStrictBadBody(): Unit \ Assert =
    let r: Result[Response, Web.User.User] = Web.Request.jsonDecodeStrict(userReq("{\"name\":\"bob\"}"));
    match r {
        case Err(res) =>
            assertEq(expected = 400, status(res));
            assertEq(expected = "{\"error\":\"missing key 'age'\"}", body(res))
        case Ok(_) => assertTrue(false)
    }

@Test
def testRouterUsersJsonUnsupportedMediaType(): Unit \ Assert =
    let res = handle(userReqCt("text/plain", "{\"name\":\"alice\",\"age\":30}"));
    assertEq(expected = 415, status(res));
    assertEq(expected = "{\"error\":\"unsupported media type: expected application/json\"}", body(res))

@Test
def testRouterUsersJsonNoContentType(): Unit \ Assert =
    let res = handle(mk(Post, "/users-json", Map.empty(), "{\"name\":\"alice\",\"age\":30}"));
    assertEq(expected = 415, status(res))

@Test
def testErrorJson(): Unit \ Assert =
    let res = Web.Response.errorJson(418, "teapot");
    assertEq(expected = 418, status(res));
    assertEq(expected = "{\"error\":\"teapot\"}", body(res))

// ---- Step 7: response headers, Allow, JSON 404/405, int params, PUT/DELETE, middleware

def jsonReq(method: Web.Method.Method, path: String, b: String): Request =
    withHeaders(Map.singleton("Content-Type", "application/json" :: Nil), mk(method, path, Map.empty(), b))

@Test
def testResponseMkHasNoExtraHeaders(): Unit \ Assert =
    assertTrue(Map.isEmpty(Web.Response.headers(Web.Response.ok("x"))))

@Test
def testResponseWithHeaderReplacesCaseInsensitively(): Unit \ Assert =
    let r = Web.Response.withHeader("x-test", "2", Web.Response.withHeader("X-Test", "1", Web.Response.ok("x")));
    assertEq(expected = Some("2"), Web.Response.header("X-TEST", r));
    assertEq(expected = 1, Map.size(Web.Response.headers(r)))

@Test
def testNoContent(): Unit \ Assert =
    let res = Web.Response.noContent();
    assertEq(expected = 204, status(res));
    assertEq(expected = "", body(res))

@Test
def testNotFoundIsJson(): Unit \ Assert =
    let res = handle(req(Get, "/nope"));
    assertEq(expected = 404, status(res));
    assertEq(expected = "application/json; charset=utf-8", contentType(res));
    assertEq(expected = "{\"error\":\"Not Found\"}", body(res))

@Test
def testMethodNotAllowedIsJsonWithAllow(): Unit \ Assert =
    let res = handle(req(Get, "/users"));
    assertEq(expected = 405, status(res));
    assertEq(expected = "{\"error\":\"Method Not Allowed\"}", body(res));
    assertEq(expected = Some("POST"), Web.Response.header("Allow", res))

@Test
def testAllowListsEveryMethodForPattern(): Unit \ Assert =
    let res = handle(req(Post, "/users/42"));
    assertEq(expected = 405, status(res));
    assertEq(expected = Some("GET, HEAD, PUT, DELETE"), Web.Response.header("Allow", res))

@Test
def testParamInt32(): Unit \ Assert =
    let r = withParams(Map.singleton("id", "42"), req(Get, "/"));
    assertEq(expected = Some(42), Web.Request.paramInt32("id", r));
    assertEq(expected = None, Web.Request.paramInt32("nope", r));
    let bad = withParams(Map.singleton("id", "abc"), req(Get, "/"));
    assertEq(expected = None, Web.Request.paramInt32("id", bad))

@Test
def testRequireInt32ParamBadIs400(): Unit \ Assert =
    let bad = withParams(Map.singleton("id", "abc"), req(Get, "/"));
    match Web.Request.requireInt32Param("id", bad) {
        case Err(res) =>
            assertEq(expected = 400, status(res));
            assertEq(expected = "{\"error\":\"invalid path parameter 'id': expected an integer\"}", body(res))
        case Ok(_) => assertTrue(false)
    }

@Test
def testPutUser(): Unit \ Assert =
    let res = handle(jsonReq(Web.Method.Put, "/users/7", "{\"name\":\"alice\",\"age\":30}"));
    assertEq(expected = 200, status(res));
    assertEq(expected = "{\"age\":30,\"id\":7,\"name\":\"alice\"}", body(res))

@Test
def testPutUserInvalidId(): Unit \ Assert =
    let res = handle(jsonReq(Web.Method.Put, "/users/abc", "{\"name\":\"alice\",\"age\":30}"));
    assertEq(expected = 400, status(res))

@Test
def testPutUserBadBody(): Unit \ Assert =
    let res = handle(jsonReq(Web.Method.Put, "/users/7", "{\"name\":\"alice\"}"));
    assertEq(expected = 400, status(res));
    assertEq(expected = "{\"error\":\"missing key 'age'\"}", body(res))

@Test
def testPutUserWrongContentTypeIs415(): Unit \ Assert =
    let r = withHeaders(Map.singleton("Content-Type", "text/plain" :: Nil), mk(Web.Method.Put, "/users/7", Map.empty(), "{}"));
    assertEq(expected = 415, status(handle(r)))

@Test
def testDeleteUser(): Unit \ Assert =
    let res = handle(req(Web.Method.Delete, "/users/7"));
    assertEq(expected = 204, status(res));
    assertEq(expected = "", body(res))

@Test
def testDeleteUserInvalidId(): Unit \ Assert =
    assertEq(expected = 400, status(handle(req(Web.Method.Delete, "/users/abc"))))

@Test
def testAppResponsesCarryNosniffHeader(): Unit \ Assert =
    assertEq(expected = Some("nosniff"), Web.Response.header("X-Content-Type-Options", handle(req(Get, "/"))));
    assertEq(expected = Some("nosniff"), Web.Response.header("X-Content-Type-Options", handle(req(Web.Method.Delete, "/users/7"))));
    assertEq(expected = Some("nosniff"), Web.Response.header("x-content-type-options", handle(jsonReq(Post, "/echo", "{}"))))

def okHandler(_r: Request): Response = Web.Response.ok("h")

def appendBody(s: String): Web.Middleware.Middleware =
    Web.Middleware.mapResponse(r -> Web.Response.mk(status(r), contentType(r), body(r) + s))

@Test
def testMiddlewareIdentity(): Unit \ Assert =
    let mw = Web.Middleware.identity();
    assertEq(expected = "h", body(mw(okHandler)(req(Get, "/"))))

@Test
def testMiddlewareChainFirstIsOutermost(): Unit \ Assert =
    let mw = Web.Middleware.chain(appendBody("A") :: appendBody("B") :: Nil);
    assertEq(expected = "hBA", body(mw(okHandler)(req(Get, "/"))))

@Test
def testMiddlewareMapRequest(): Unit \ Assert =
    let mw = Web.Middleware.mapRequest(r -> withParams(Map.singleton("id", "9"), r));
    let h = r -> Web.Response.ok(Option.getWithDefault("none", Web.Request.param("id", r)));
    assertEq(expected = "9", body(mw(h)(req(Get, "/"))))

@Test
def testMiddlewareRequireJson(): Unit \ Assert =
    let mw = Web.Middleware.requireJson();
    assertEq(expected = 200, status(mw(okHandler)(req(Get, "/"))));
    assertEq(expected = 415, status(mw(okHandler)(req(Post, "/"))));
    assertEq(expected = 200, status(mw(okHandler)(jsonReq(Post, "/", "{}"))))

@Test
def testMiddlewareWrapRoutes(): Unit \ Assert =
    let routes = Web.Middleware.wrapRoutes(appendBody("!"), get("/x", okHandler) :: Nil);
    assertEq(expected = "h!", body(router(routes, req(Get, "/x"))))

// ---- Static files: wildcard routes, safe paths, content types, serving

def textFile(ct: String, s: String): Web.StaticFile.StaticFile =
    file(ct, Vector.toList(String.toBytes(s)))

def textBytes(s: String): List[Int8] =
    Vector.toList(String.toBytes(s))

def demoFiles(): StaticFiles =
    Map.insert("secret.txt", textFile("text/plain; charset=utf-8", "secret"),
        Map.insert("docs/notes.txt", textFile("text/plain; charset=utf-8", "nested"),
            Map.insert("index.html", textFile("text/html; charset=utf-8", "<h1>hi</h1>"), empty())))

@Test
def testWildcardCapturesRemainingSegments(): Unit \ Assert =
    match matchPattern("/static/*", "/static/css/style.css") {
        case Some(ps) => assertEq(expected = Some("css/style.css"), Map.get("*", ps))
        case None => assertTrue(false)
    }

@Test
def testWildcardCapturesEmptyRemainder(): Unit \ Assert =
    match matchPattern("/static/*", "/static") {
        case Some(ps) => assertEq(expected = Some(""), Map.get("*", ps))
        case None => assertTrue(false)
    };
    match matchPattern("/static/*", "/static/") {
        case Some(ps) => assertEq(expected = Some(""), Map.get("*", ps))
        case None => assertTrue(false)
    }

@Test
def testWildcardRequiresThePrefix(): Unit \ Assert =
    match matchPattern("/static/*", "/images/logo.png") {
        case Some(_) => assertTrue(false)
        case None => assertTrue(true)
    }

@Test
def testWildcardIsOnlySpecialAtTheEnd(): Unit \ Assert =
    // A non-trailing "*" is an ordinary literal segment.
    match matchPattern("/*/x", "/a/x") {
        case Some(_) => assertTrue(false)
        case None => assertTrue(true)
    }

@Test
def testRequestWildcard(): Unit \ Assert =
    assertEq(expected = Some("a/b.txt"), Web.Request.wildcard(withParams(Map.singleton("*", "a/b.txt"), req(Get, "/static/a/b.txt"))));
    assertEq(expected = None, Web.Request.wildcard(req(Get, "/static/a")))

@Test
def testRouterWildcardHandler(): Unit \ Assert =
    let routes = get("/files/*", r -> Web.Response.ok(Option.getWithDefault("none", Web.Request.wildcard(r)))) :: Nil;
    assertEq(expected = "a/b.txt", body(router(routes, req(Get, "/files/a/b.txt"))));
    assertEq(expected = "", body(router(routes, req(Get, "/files"))))

@Test
def testRouterWildcardMethodMismatchIs405(): Unit \ Assert =
    let routes = get("/files/*", _ -> Web.Response.ok("x")) :: Nil;
    let res = router(routes, req(Post, "/files/a"));
    assertEq(expected = 405, status(res));
    assertEq(expected = Some("GET, HEAD"), Web.Response.header("Allow", res))

@Test
def testStaticRouteServesHtml(): Unit \ Assert =
    let res = router(appWith(demoFiles()), req(Get, "/static/index.html"));
    assertEq(expected = 200, status(res));
    assertEq(expected = "text/html; charset=utf-8", contentType(res));
    assertEq(expected = Some(textBytes("<h1>hi</h1>")), bodyBytes(res));
    assertEq(expected = "", body(res))

@Test
def testStaticRouteServesNestedFile(): Unit \ Assert =
    let res = router(appWith(demoFiles()), req(Get, "/static/docs/notes.txt"));
    assertEq(expected = 200, status(res));
    assertEq(expected = "text/plain; charset=utf-8", contentType(res));
    assertEq(expected = Some(textBytes("nested")), bodyBytes(res))

@Test
def testStaticRouteMissingIs404(): Unit \ Assert =
    let res = router(appWith(demoFiles()), req(Get, "/static/nope.txt"));
    assertEq(expected = 404, status(res));
    assertEq(expected = "{\"error\":\"Not Found\"}", body(res))

@Test
def testStaticRouteRootIs404(): Unit \ Assert =
    assertEq(expected = 404, status(router(appWith(demoFiles()), req(Get, "/static"))));
    assertEq(expected = 404, status(router(appWith(demoFiles()), req(Get, "/static/"))))

@Test
def testStaticRouteRejectsTraversal(): Unit \ Assert =
    assertEq(expected = 404, status(router(appWith(demoFiles()), req(Get, "/static/../secret.txt"))));
    assertEq(expected = 404, status(router(appWith(demoFiles()), req(Get, "/static/%2e%2e/secret.txt"))));
    assertEq(expected = 404, status(router(appWith(demoFiles()), req(Get, "/static/docs/../../secret.txt"))))

@Test
def testAppWithEmptyFilesIs404(): Unit \ Assert =
    assertEq(expected = 404, status(router(appWith(empty()), req(Get, "/static/index.html"))));
    assertEq(expected = 404, status(handle(req(Get, "/static/index.html"))))

@Test
def testSafeRelativePathAcceptsNormalPaths(): Unit \ Assert =
    assertEq(expected = Some("index.html"), safeRelativePath("index.html"));
    assertEq(expected = Some("img/logo.png"), safeRelativePath("img/logo.png"));
    assertEq(expected = Some("a/b"), safeRelativePath("a//b"));
    assertEq(expected = Some("a/b"), safeRelativePath("./a/b"));
    assertEq(expected = Some("日本語.txt"), safeRelativePath("日本語.txt"));
    assertEq(expected = Some("a b.txt"), safeRelativePath("a%20b.txt"))

@Test
def testSafeRelativePathRejectsTraversal(): Unit \ Assert =
    assertEq(expected = None, safeRelativePath(".."));
    assertEq(expected = None, safeRelativePath("../secret"));
    assertEq(expected = None, safeRelativePath("a/../../secret"));
    assertEq(expected = None, safeRelativePath("%2e%2e/secret"));
    assertEq(expected = None, safeRelativePath("..%2fsecret"));
    assertEq(expected = None, safeRelativePath("a/..%2f..%2fsecret"))

@Test
def testSafeRelativePathRejectsAbsoluteAndOddPaths(): Unit \ Assert =
    assertEq(expected = None, safeRelativePath(""));
    assertEq(expected = None, safeRelativePath("."));
    assertEq(expected = None, safeRelativePath("/etc/passwd"));
    assertEq(expected = None, safeRelativePath("%2fetc/passwd"));
    assertEq(expected = None, safeRelativePath("C:/windows/win.ini"));
    assertEq(expected = None, safeRelativePath("a/C:/x"));
    assertEq(expected = None, safeRelativePath("a\\b"));
    assertEq(expected = None, safeRelativePath("a\u0000b"))

@Test
def testStaticLookupIsExactAndCannotEscape(): Unit \ Assert =
    match lookup("secret.txt", demoFiles()) {
        case Some(f) => assertEq(expected = textBytes("secret"), Web.StaticFile.fileBody(f))
        case None => assertTrue(false)
    };
    assertTrue(Option.isEmpty(lookup("../secret.txt", demoFiles())));
    assertTrue(Option.isEmpty(lookup("/secret.txt", demoFiles())));
    assertTrue(Option.isEmpty(lookup("missing.txt", demoFiles())))

@Test
def testStaticExtension(): Unit \ Assert =
    assertEq(expected = "html", extension("index.html"));
    assertEq(expected = "gz", extension("img/a.tar.gz"));
    assertEq(expected = "png", extension("IMG/Logo.PNG"));
    assertEq(expected = "", extension("Makefile"));
    assertEq(expected = "", extension(""))

@Test
def testStaticContentTypeTable(): Unit \ Assert =
    assertEq(expected = "text/html; charset=utf-8", Web.StaticFile.contentType("index.html"));
    assertEq(expected = "text/css; charset=utf-8", Web.StaticFile.contentType("css/style.CSS"));
    assertEq(expected = "text/javascript; charset=utf-8", Web.StaticFile.contentType("app.js"));
    assertEq(expected = "application/json; charset=utf-8", Web.StaticFile.contentType("data.json"));
    assertEq(expected = "text/plain; charset=utf-8", Web.StaticFile.contentType("a/b/notes.txt"));
    assertEq(expected = "image/svg+xml", Web.StaticFile.contentType("logo.svg"));
    assertEq(expected = "image/png", Web.StaticFile.contentType("img/pixel.png"));
    assertEq(expected = "image/jpeg", Web.StaticFile.contentType("photo.JPEG"));
    assertEq(expected = "font/woff2", Web.StaticFile.contentType("f.woff2"));
    assertEq(expected = "application/octet-stream", Web.StaticFile.contentType("archive.tar.gz"));
    assertEq(expected = "application/octet-stream", Web.StaticFile.contentType("noext"));
    assertEq(expected = "application/octet-stream", Web.StaticFile.contentType(""))

@Test
def testStaticResponseMissingIs404(): Unit \ Assert =
    let res = Web.StaticFile.response("secret.txt", demoFiles());
    assertEq(expected = 200, status(res));
    assertEq(expected = Some(textBytes("secret")), bodyBytes(Web.StaticFile.response("secret.txt", demoFiles())));
    assertEq(expected = 404, status(Web.StaticFile.response("../secret.txt", demoFiles())))

@Test
def testBinaryResponseKeepsBytesAndHeaders(): Unit \ Assert =
    let res = Web.Response.withHeader("X-Test", "1", Web.Response.binary("image/png", 1i8 :: 2i8 :: 3i8 :: 4i8 :: Nil));
    assertEq(expected = 200, status(res));
    assertEq(expected = "image/png", contentType(res));
    assertEq(expected = "", body(res));
    assertEq(expected = Some(1i8 :: 2i8 :: 3i8 :: 4i8 :: Nil), bodyBytes(res));
    assertEq(expected = Some("1"), Web.Response.header("X-Test", res))

// ---- Step 9: cookies, forms, redirects, HEAD, CORS, conditional/range static

@Test
def testCookieParseRequestHeader(): Unit \ Assert =
    let m = Web.Cookie.parse("session=abc; theme=dark; quoted=\"hi there\"; empty=; noeq; =x; session=ignored");
    assertEq(expected = Some("abc"), Map.get("session", m));
    assertEq(expected = Some("dark"), Map.get("theme", m));
    assertEq(expected = Some("hi there"), Map.get("quoted", m));
    assertEq(expected = Some(""), Map.get("empty", m));
    assertEq(expected = None, Map.get("noeq", m));
    assertEq(expected = None, Map.get("", m))

@Test
def testCookieSerializeDefaults(): Unit \ Assert =
    let opts = Web.Cookie.defaultOptions();
    assertEq(expected = Some("session=abc; Path=/; SameSite=Lax; HttpOnly"),
        Web.Cookie.serialize("session", "abc", opts));
    assertEq(expected = Some("empty=; Path=/; SameSite=Lax; HttpOnly"),
        Web.Cookie.serialize("empty", "", opts));
    assertEq(expected = "None", Web.Cookie.sameSiteToString(Web.Cookie.SameSite.NoRestriction))

@Test
def testCookieSerializeCustomOptions(): Unit \ Assert =
    let opts = Web.Cookie.withSameSite(Web.Cookie.SameSite.Strict,
        Web.Cookie.withMaxAge(3600,
            Web.Cookie.withDomain("example.com",
                Web.Cookie.withPath("/app",
                    Web.Cookie.withSecure(true, Web.Cookie.defaultOptions())))));
    assertEq(expected = Some("session=abc; Path=/app; Domain=example.com; Max-Age=3600; SameSite=Strict; Secure; HttpOnly"),
        Web.Cookie.serialize("session", "abc", opts));
    let bare = Web.Cookie.withoutSameSite(
        Web.Cookie.withHttpOnly(false,
            Web.Cookie.withoutPath(Web.Cookie.defaultOptions())));
    assertEq(expected = Some("session=abc"), Web.Cookie.serialize("session", "abc", bare))

@Test
def testCookieSerializeRejectsUnsafeValues(): Unit \ Assert =
    let opts = Web.Cookie.defaultOptions();
    assertEq(expected = None, Web.Cookie.serialize("bad name", "v", opts));
    assertEq(expected = None, Web.Cookie.serialize("bad;name", "v", opts));
    assertEq(expected = None, Web.Cookie.serialize("", "v", opts));
    assertEq(expected = None, Web.Cookie.serialize("session", "a b", opts));
    assertEq(expected = None, Web.Cookie.serialize("session", "a;b", opts));
    assertEq(expected = None, Web.Cookie.serialize("session", "a\r\nb", opts));
    assertEq(expected = None, Web.Cookie.serialize("session", "v", Web.Cookie.withPath("a;b", opts)));
    assertEq(expected = None, Web.Cookie.serialize("session", "v", Web.Cookie.withDomain("a\rb", opts)))

@Test
def testRequestCookies(): Unit \ Assert =
    let r = withHeaders(Map.singleton("Cookie", "session=abc; theme=dark; session=second" :: Nil), req(Get, "/"));
    assertEq(expected = Some("abc"), Web.Request.cookie("session", r));
    assertEq(expected = Some("dark"), Web.Request.cookie("theme", r));
    assertEq(expected = None, Web.Request.cookie("missing", r));
    let lower = withHeaders(Map.singleton("cookie", "token=t1" :: Nil), req(Get, "/"));
    assertEq(expected = Some("t1"), Web.Request.cookie("token", lower));
    assertTrue(Map.isEmpty(Web.Request.cookies(req(Get, "/"))))

@Test
def testResponseWithCookie(): Unit \ Assert =
    let res = Web.Response.withCookie("session", "abc", Web.Response.ok("x"));
    assertEq(expected = Some("session=abc; Path=/; SameSite=Lax; HttpOnly"),
        Web.Response.header("Set-Cookie", res));
    let two = Web.Response.withCookie("a", "1",
        Web.Response.withCookie("b", "2", Web.Response.ok("x")));
    assertEq(expected = Some(
        "b=2; Path=/; SameSite=Lax; HttpOnly" :: "a=1; Path=/; SameSite=Lax; HttpOnly" :: Nil),
        Map.get("Set-Cookie", Web.Response.headers(two)));
    let bad = Web.Response.withCookie("bad name", "v", Web.Response.ok("x"));
    assertTrue(Map.isEmpty(Web.Response.headers(bad)))

@Test
def testFormParsing(): Unit \ Assert =
    let m = Web.Request.parseForm("name=alice+smith&role=admin&ja=%E6%97%A5%E6%9C%AC%E8%AA%9E&empty=&flag");
    assertEq(expected = Some("alice smith"), Map.get("name", m));
    assertEq(expected = Some("admin"), Map.get("role", m));
    assertEq(expected = Some("日本語"), Map.get("ja", m));
    assertEq(expected = Some(""), Map.get("empty", m));
    assertEq(expected = Some(""), Map.get("flag", m));
    assertTrue(Map.isEmpty(Web.Request.parseForm("")));
    let formReq = withHeaders(
        Map.singleton("Content-Type", "application/x-www-form-urlencoded; charset=utf-8" :: Nil),
        mk(Post, "/form", Map.empty(), "name=alice+smith&role=admin"));
    assertTrue(Web.Request.isForm(formReq));
    assertEq(expected = Some("alice smith"), Map.get("name", Web.Request.formParams(formReq)));
    match Web.Request.formDecodeStrict(formReq) {
        case Ok(ps) => assertEq(expected = Some("admin"), Map.get("role", ps))
        case Err(_) => assertTrue(false)
    };
    let notForm = withHeaders(Map.singleton("Content-Type", "application/json" :: Nil), formReq);
    assertTrue(not Web.Request.isForm(notForm));
    match Web.Request.formDecodeStrict(notForm) {
        case Ok(_) => assertTrue(false)
        case Err(res) =>
            assertEq(expected = 415, status(res));
            assertEq(expected = "{\"error\":\"unsupported media type: expected application/x-www-form-urlencoded\"}", body(res))
    }

@Test
def testDemoFormRoute(): Unit \ Assert =
    let r = withHeaders(
        Map.singleton("Content-Type", "application/x-www-form-urlencoded" :: Nil),
        mk(Post, "/form", Map.empty(), "name=alice+smith&role=admin"));
    let res = handle(r);
    assertEq(expected = 200, status(res));
    assertEq(expected = "{\"name\":\"alice smith\",\"role\":\"admin\"}", body(res));
    let wrong = withHeaders(Map.singleton("Content-Type", "text/plain" :: Nil), mk(Post, "/form", Map.empty(), "name=x"));
    assertEq(expected = 415, status(handle(wrong)))

@Test
def testRedirectAndStatusHelpers(): Unit \ Assert =
    let r1 = Web.Response.movedPermanently("/a");
    assertEq(expected = 301, status(r1));
    assertEq(expected = Some("/a"), Web.Response.header("Location", r1));
    assertEq(expected = "", body(r1));
    assertEq(expected = 302, status(Web.Response.found("/b")));
    assertEq(expected = 303, status(Web.Response.seeOther("/c")));
    assertEq(expected = 307, status(Web.Response.temporaryRedirect("/d")));
    assertEq(expected = 308, status(Web.Response.permanentRedirect("/e")));
    assertEq(expected = 401, status(Web.Response.unauthorized()));
    assertEq(expected = "{\"error\":\"Unauthorized\"}", body(Web.Response.unauthorized()));
    assertEq(expected = 403, status(Web.Response.forbidden()));
    assertEq(expected = 500, status(Web.Response.internalServerError()));
    let nm = Web.Response.notModified();
    assertEq(expected = 304, status(nm));
    assertEq(expected = "", body(nm))

@Test
def testDemoRedirectAndCookieRoutes(): Unit \ Assert =
    let red = handle(req(Get, "/redirect"));
    assertEq(expected = 302, status(red));
    assertEq(expected = Some("/"), Web.Response.header("Location", red));
    let sc = handle(req(Get, "/set-cookie"));
    assertEq(expected = 200, status(sc));
    assertEq(expected = Some("session=demo; Path=/; SameSite=Lax; HttpOnly"),
        Web.Response.header("Set-Cookie", sc));
    let withCookie = withHeaders(Map.singleton("Cookie", "session=abc" :: Nil), req(Get, "/cookie"));
    assertEq(expected = "Cookie: abc", body(handle(withCookie)));
    assertEq(expected = "Cookie: (none)", body(handle(req(Get, "/cookie"))))

@Test
def testHeadFallsBackToGetRoute(): Unit \ Assert =
    let res = router(app(), mk(Web.Method.Head, "/", Map.empty(), ""));
    assertEq(expected = 200, status(res));
    assertEq(expected = "Hello, Flix!", body(res))

@Test
def testExplicitHeadRouteWins(): Unit \ Assert =
    let routes =
        get("/x", _ -> Web.Response.ok("from-get")) ::
        Web.Route.head("/x", _ -> Web.Response.ok("from-head")) ::
        Nil;
    let res = router(routes, mk(Web.Method.Head, "/x", Map.empty(), ""));
    assertEq(expected = "from-head", body(res));
    let mismatch = router(routes, mk(Post, "/x", Map.empty(), ""));
    assertEq(expected = 405, status(mismatch));
    assertEq(expected = Some("GET, HEAD"), Web.Response.header("Allow", mismatch))

@Test
def testCorsSimpleRequestAndPreflight(): Unit \ Assert =
    let mw = Web.Cors.middleware(Web.Cors.defaultConfig());
    let h = _ -> Web.Response.ok("ok");
    let simple = mw(h)(withHeaders(Map.singleton("Origin", "https://example.com" :: Nil), req(Get, "/")));
    assertEq(expected = 200, status(simple));
    assertEq(expected = Some("*"), Web.Response.header("Access-Control-Allow-Origin", simple));
    assertEq(expected = Some("Origin"), Web.Response.header("Vary", simple));
    let noOrigin = mw(h)(req(Get, "/"));
    assertEq(expected = None, Web.Response.header("Access-Control-Allow-Origin", noOrigin));
    let pre = mw(h)(preflightReq("/", "https://example.com", "POST", Some("content-type, authorization")));
    assertEq(expected = 204, status(pre));
    assertEq(expected = Some("*"), Web.Response.header("Access-Control-Allow-Origin", pre));
    assertEq(expected = Some("GET, POST, PUT, DELETE, PATCH, HEAD"),
        Web.Response.header("Access-Control-Allow-Methods", pre));
    assertEq(expected = Some("Content-Type, Authorization"),
        Web.Response.header("Access-Control-Allow-Headers", pre));
    assertEq(expected = Some("86400"), Web.Response.header("Access-Control-Max-Age", pre));
    assertEq(expected = Some("Origin, Access-Control-Request-Method, Access-Control-Request-Headers"),
        Web.Response.header("Vary", pre))

def preflightReq(path: String, origin: String, requestedMethod: String, requestedHeaders: Option[String]): Request =
    let h0 = Map.insert("Origin", origin :: Nil,
        Map.insert("Access-Control-Request-Method", requestedMethod :: Nil, Map.empty()));
    let h1 = match requestedHeaders {
        case Some(raw) => Map.insert("Access-Control-Request-Headers", raw :: Nil, h0)
        case None => h0
    };
    withHeaders(h1, req(Web.Method.Options, path))

@Test
def testCorsRejectsDisallowedOriginMethodHeader(): Unit \ Assert =
    let cfg = Web.Cors.withAllowOrigins("https://allowed.example" :: Nil, Web.Cors.defaultConfig());
    let mw = Web.Cors.middleware(cfg);
    let h = _ -> Web.Response.ok("ok");
    let evilPre = mw(h)(preflightReq("/", "https://evil.example", "GET", None));
    assertEq(expected = 403, status(evilPre));
    let evilSimple = mw(h)(withHeaders(Map.singleton("Origin", "https://evil.example" :: Nil), req(Get, "/")));
    assertEq(expected = 200, status(evilSimple));
    assertEq(expected = None, Web.Response.header("Access-Control-Allow-Origin", evilSimple));
    let badMethod = mw(h)(preflightReq("/", "https://allowed.example", "TRACE", None));
    assertEq(expected = 403, status(badMethod));
    let badHeader = mw(h)(preflightReq("/", "https://allowed.example", "POST", Some("x-custom")));
    assertEq(expected = 403, status(badHeader));
    let ok = mw(h)(preflightReq("/", "https://allowed.example", "POST", Some("content-type")));
    assertEq(expected = 204, status(ok));
    assertEq(expected = Some("https://allowed.example"), Web.Response.header("Access-Control-Allow-Origin", ok))

@Test
def testCorsCredentialsAndExposeHeaders(): Unit \ Assert =
    let cfg = Web.Cors.withExposeHeaders("X-Total" :: Nil,
        Web.Cors.withAllowCredentials(true,
            Web.Cors.withAllowOrigins("https://app.example" :: Nil, Web.Cors.defaultConfig())));
    let res = Web.Cors.middleware(cfg)(_ -> Web.Response.ok("ok"))(
        withHeaders(Map.singleton("Origin", "https://app.example" :: Nil), req(Get, "/")));
    assertEq(expected = Some("https://app.example"), Web.Response.header("Access-Control-Allow-Origin", res));
    assertEq(expected = Some("true"), Web.Response.header("Access-Control-Allow-Credentials", res));
    assertEq(expected = Some("X-Total"), Web.Response.header("Access-Control-Expose-Headers", res));
    let noAgeCfg = Web.Cors.withoutMaxAge(Web.Cors.defaultConfig());
    let pre = Web.Cors.middleware(noAgeCfg)(_ -> Web.Response.ok("ok"))(
        preflightReq("/", "https://example.com", "GET", None));
    assertEq(expected = None, Web.Response.header("Access-Control-Max-Age", pre))

@Test
def testCorsApplyGeneratesPerPatternOptionsRoutes(): Unit \ Assert =
    let routes = Web.Cors.apply(Web.Cors.defaultConfig(),
        get("/api/items", _ -> Web.Response.ok("items")) ::
        Web.Route.post("/api/items", _ -> Web.Response.created("made")) ::
        Nil);
    let plain = router(routes, req(Get, "/api/items"));
    assertEq(expected = 200, status(plain));
    assertEq(expected = None, Web.Response.header("Access-Control-Allow-Origin", plain));
    let corsGet = router(routes, withHeaders(Map.singleton("Origin", "https://example.com" :: Nil), req(Get, "/api/items")));
    assertEq(expected = Some("*"), Web.Response.header("Access-Control-Allow-Origin", corsGet));
    let pre = router(routes, preflightReq("/api/items", "https://example.com", "POST", None));
    assertEq(expected = 204, status(pre));
    assertEq(expected = Some("*"), Web.Response.header("Access-Control-Allow-Origin", pre));
    let plainOptions = router(routes, req(Web.Method.Options, "/api/items"));
    assertEq(expected = 204, status(plainOptions));
    assertEq(expected = Some("GET, POST, PUT, DELETE, PATCH, HEAD"),
        Web.Response.header("Allow", plainOptions));
    let missing = router(routes, preflightReq("/nope", "https://example.com", "GET", None));
    assertEq(expected = 404, status(missing))

@Test
def testStaticEtagDeterministic(): Unit \ Assert =
    let a = textFile("text/plain; charset=utf-8", "hello");
    let b = textFile("text/plain; charset=utf-8", "hello");
    let c = textFile("text/plain; charset=utf-8", "world");
    let ta = Web.StaticFile.etag(a);
    assertEq(expected = ta, Web.StaticFile.etag(b));
    assertTrue(not (ta == Web.StaticFile.etag(c)));
    assertTrue(String.startsWith(prefix = "\"", ta));
    assertTrue(String.endsWith(suffix = "\"", ta))

@Test
def testStaticConditionalGet(): Unit \ Assert =
    let files = demoFiles();
    let tag = Web.StaticFile.etag(textFile("text/plain; charset=utf-8", "secret"));
    let reqTag = withHeaders(Map.singleton("If-None-Match", tag :: Nil), req(Get, "/static/secret.txt"));
    let res = router(appWith(files), reqTag);
    assertEq(expected = 304, status(res));
    assertEq(expected = "", body(res));
    assertEq(expected = Some(tag), Web.Response.header("ETag", res));
    assertEq(expected = Some("bytes"), Web.Response.header("Accept-Ranges", res));
    let weak = withHeaders(Map.singleton("If-None-Match", "W/${tag}" :: Nil), req(Get, "/static/secret.txt"));
    assertEq(expected = 304, status(router(appWith(files), weak)));
    let list = withHeaders(Map.singleton("If-None-Match", "\"other\", ${tag}" :: Nil), req(Get, "/static/secret.txt"));
    assertEq(expected = 304, status(router(appWith(files), list)));
    let star = withHeaders(Map.singleton("If-None-Match", "*" :: Nil), req(Get, "/static/secret.txt"));
    assertEq(expected = 304, status(router(appWith(files), star)));
    let miss = withHeaders(Map.singleton("If-None-Match", "\"nope\"" :: Nil), req(Get, "/static/secret.txt"));
    let missRes = router(appWith(files), miss);
    assertEq(expected = 200, status(missRes));
    assertEq(expected = Some(tag), Web.Response.header("ETag", missRes))

@Test
def testParseByteRange(): Unit \ Assert =
    assertEq(expected = Some((0, 3)), Web.StaticFile.parseByteRange("bytes=0-3", 6));
    assertEq(expected = Some((2, 5)), Web.StaticFile.parseByteRange("bytes=2-", 6));
    assertEq(expected = Some((4, 5)), Web.StaticFile.parseByteRange("bytes=-2", 6));
    assertEq(expected = Some((0, 5)), Web.StaticFile.parseByteRange("bytes=-100", 6));
    assertEq(expected = Some((2, 5)), Web.StaticFile.parseByteRange("bytes=2-100", 6));
    assertEq(expected = None, Web.StaticFile.parseByteRange("bytes=6-", 5));
    assertEq(expected = None, Web.StaticFile.parseByteRange("bytes=-0", 5));
    assertEq(expected = None, Web.StaticFile.parseByteRange("bytes=4-2", 5));
    assertEq(expected = None, Web.StaticFile.parseByteRange("bytes=0-1,3-4", 5));
    assertEq(expected = None, Web.StaticFile.parseByteRange("items=0-1", 5));
    assertEq(expected = None, Web.StaticFile.parseByteRange("garbage", 5))

@Test
def testStaticRangeResponses(): Unit \ Assert =
    let files = demoFiles();
    let tag = Web.StaticFile.etag(textFile("text/plain; charset=utf-8", "secret"));
    let partialReq = withHeaders(Map.singleton("Range", "bytes=0-2" :: Nil), req(Get, "/static/secret.txt"));
    let partial = router(appWith(files), partialReq);
    assertEq(expected = 206, status(partial));
    assertEq(expected = Some(textBytes("sec")), bodyBytes(partial));
    assertEq(expected = Some("bytes 0-2/6"), Web.Response.header("Content-Range", partial));
    assertEq(expected = Some("bytes"), Web.Response.header("Accept-Ranges", partial));
    assertEq(expected = Some(tag), Web.Response.header("ETag", partial));
    let suffixReq = withHeaders(Map.singleton("Range", "bytes=-2" :: Nil), req(Get, "/static/secret.txt"));
    let suffix = router(appWith(files), suffixReq);
    assertEq(expected = 206, status(suffix));
    assertEq(expected = Some(textBytes("et")), bodyBytes(suffix));
    assertEq(expected = Some("bytes 4-5/6"), Web.Response.header("Content-Range", suffix));
    let badReq = withHeaders(Map.singleton("Range", "bytes=4-2" :: Nil), req(Get, "/static/secret.txt"));
    let badRange = router(appWith(files), badReq);
    assertEq(expected = 200, status(badRange));
    assertEq(expected = Some(textBytes("secret")), bodyBytes(badRange));
    let unsatReq = withHeaders(Map.singleton("Range", "bytes=9-" :: Nil), req(Get, "/static/secret.txt"));
    let unsat = router(appWith(files), unsatReq);
    assertEq(expected = 416, status(unsat));
    assertEq(expected = Some("bytes */6"), Web.Response.header("Content-Range", unsat));
    assertEq(expected = "{\"error\":\"range not satisfiable\"}", body(unsat));
    let bothReq = withHeaders(
        Map.insert("Range", "bytes=0-1" :: Nil,
            Map.insert("If-None-Match", tag :: Nil, Map.empty())),
        req(Get, "/static/secret.txt"));
    assertEq(expected = 304, status(router(appWith(files), bothReq)))

@Test
def testStaticHeadFallsBackToGet(): Unit \ Assert =
    let res = router(appWith(demoFiles()), req(Web.Method.Head, "/static/secret.txt"));
    assertEq(expected = 200, status(res));
    assertEq(expected = Some(textBytes("secret")), bodyBytes(res))

@Test
def testStaticHeadIgnoresSatisfiableRange(): Unit \ Assert =
    let files = demoFiles();
    let tag = Web.StaticFile.etag(textFile("text/plain; charset=utf-8", "secret"));
    let r = withHeaders(Map.singleton("Range", "bytes=0-2" :: Nil), req(Web.Method.Head, "/static/secret.txt"));
    let res = router(appWith(files), r);
    assertEq(expected = 200, status(res));
    assertEq(expected = Some(textBytes("secret")), bodyBytes(res));
    assertEq(expected = None, Web.Response.header("Content-Range", res));
    assertEq(expected = Some("bytes"), Web.Response.header("Accept-Ranges", res));
    assertEq(expected = Some(tag), Web.Response.header("ETag", res))

@Test
def testStaticHeadIgnoresUnsatisfiableRange(): Unit \ Assert =
    let r = withHeaders(Map.singleton("Range", "bytes=9-" :: Nil), req(Web.Method.Head, "/static/secret.txt"));
    let res = router(appWith(demoFiles()), r);
    assertEq(expected = 200, status(res));
    assertEq(expected = Some(textBytes("secret")), bodyBytes(res));
    assertEq(expected = None, Web.Response.header("Content-Range", res))

@Test
def testStaticHeadConditionalStillReturns304WithRange(): Unit \ Assert =
    let tag = Web.StaticFile.etag(textFile("text/plain; charset=utf-8", "secret"));
    let r = withHeaders(Map.insert("Range", "bytes=0-1" :: Nil,
        Map.insert("If-None-Match", tag :: Nil, Map.empty())), req(Web.Method.Head, "/static/secret.txt"));
    let res = router(appWith(demoFiles()), r);
    assertEq(expected = 304, status(res));
    assertEq(expected = "", body(res));
    assertEq(expected = None, bodyBytes(res));
    assertEq(expected = None, Web.Response.header("Content-Range", res));
    assertEq(expected = Some(tag), Web.Response.header("ETag", res))
