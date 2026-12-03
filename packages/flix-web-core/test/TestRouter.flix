use Assert.{assertEq, assertTrue}
use Web.App.{app, handle}
use Web.Method.{Get, Post}
use Web.Request.{Request, mk, parseQuery}
use Web.Response.{Response, status, body}
use Web.Route.{matchPattern, router, segments}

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
    assertEq(expected = "{\"status\":\"ok\"}", body(res))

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
