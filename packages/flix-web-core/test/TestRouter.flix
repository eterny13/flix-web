use Assert.{assertEq, assertTrue}
use Web.App.{app, handle}
use Web.Method.{Get, Post}
use Web.Request.{Request, mk, parseQuery, percentDecode, withHeaders, withParams, headers, header, method, path, queryParams, params}
use Web.Response.{Response, status, contentType, body}
use Web.Route.{get, matchPattern, router, segments}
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
    assertEq(expected = Some("GET, PUT, DELETE"), Web.Response.header("Allow", res))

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
