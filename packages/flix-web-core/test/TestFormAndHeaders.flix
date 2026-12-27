use Assert.{assertEq, assertTrue}
use Web.Method.{Get, Post}
use Web.Request.Request
use Web.Response.Response

def expectFormError(expectedMessage: String, res: Result[Response, a]): Unit \ Assert =
    match res {
        case Err(r) =>
            assertEq(expected = 400, Web.Response.status(r));
            assertEq(expected = "application/json; charset=utf-8", Web.Response.contentType(r));
            assertEq(expected = Web.Response.body(Web.Response.badRequestJson(expectedMessage)), Web.Response.body(r))
        case Ok(_) => assertTrue(false)
    }

@Test
def testCookieOctetBracketAllowedAndBackslashRejected(): Unit \ Assert =
    let opts = Web.Cookie.defaultOptions();
    assertEq(expected = Some("tok=a[b]c; Path=/; SameSite=Lax; HttpOnly"),
        Web.Cookie.serialize("tok", "a[b]c", opts));
    assertEq(expected = None, Web.Cookie.serialize("tok", "a\\b", opts))

@Test
def testCookiePathValidationStrictAscii(): Unit \ Assert =
    let opts = Web.Cookie.defaultOptions();
    assertEq(expected = Some("s=1; Path=/app/v1; SameSite=Lax; HttpOnly"),
        Web.Cookie.serialize("s", "1", Web.Cookie.withPath("/app/v1", opts)));
    List.forEach(bad ->
        assertEq(expected = None, Web.Cookie.serialize("s", "1", Web.Cookie.withPath(bad, opts))),
        "" :: "/a;b" :: "/a\tb" :: "/a\u0007b" :: "/a\u007fb" :: "/a\rb" :: "/a\nb" :: "/日本語" :: Nil)

@Test
def testCookieDomainValidationStrictHostname(): Unit \ Assert =
    let opts = Web.Cookie.defaultOptions();
    List.forEach(good ->
        assertEq(expected = Some("s=1; Path=/; Domain=${good}; SameSite=Lax; HttpOnly"),
            Web.Cookie.serialize("s", "1", Web.Cookie.withDomain(good, opts))),
        "example.com" :: "sub-1.example.co.jp" :: "localhost" :: Nil);
    List.forEach(bad ->
        assertEq(expected = None, Web.Cookie.serialize("s", "1", Web.Cookie.withDomain(bad, opts))),
        "" :: ".example.com" :: "example.com." :: "a..b" :: "-a.com" :: "a-.com" ::
        "example.com:8080" :: "a/b" :: "a b" :: "a;b" :: "a\tb" :: "a\rb" :: "a\u007fb" ::
        "例.jp" :: Nil)

@Test
def testCookieExpireAndClearHelpers(): Unit \ Assert =
    let opts = Web.Cookie.withSecure(true, Web.Cookie.withDomain("example.com",
        Web.Cookie.withPath("/app", Web.Cookie.withMaxAge(3600, Web.Cookie.defaultOptions()))));
    assertEq(expected = Some("s=v; Path=/app; Domain=example.com; Max-Age=0; SameSite=Lax; Secure; HttpOnly"),
        Web.Cookie.serialize("s", "v", Web.Cookie.expireOptions(opts)));
    let cleared = Web.Response.clearCookie("session", Web.Response.ok("bye"));
    assertEq(expected = Some("session=; Path=/; Max-Age=0; SameSite=Lax; HttpOnly"),
        Web.Response.header("Set-Cookie", cleared));
    let clearedCustom = Web.Response.clearCookieWithOptions("session", opts, Web.Response.ok("bye"));
    assertEq(expected = Some("session=; Path=/app; Domain=example.com; Max-Age=0; SameSite=Lax; Secure; HttpOnly"),
        Web.Response.header("Set-Cookie", clearedCustom));
    let ignored = Web.Response.clearCookie("bad name", Web.Response.ok("bye"));
    assertTrue(Map.isEmpty(Web.Response.headers(ignored)))

@Test
def testHeaderValuesAndWithoutHeaderAndNotImplemented(): Unit \ Assert =
    let reqHs = Map.insert("X-Tag", "a" :: "b" :: Nil, Map.singleton("x-tag", "c" :: Nil));
    let r = Web.Request.withHeaders(reqHs, Web.Request.mk(Get, "/", Map.empty(), ""));
    let reqTags = Web.Request.headerValues("x-TAG", r);
    assertEq(expected = 3, List.length(reqTags));
    List.forEach(v -> assertTrue(List.exists(x -> x == v, reqTags)), "a" :: "b" :: "c" :: Nil);
    assertEq(expected = Nil, Web.Request.headerValues("X-Missing", r));
    let res0 = Web.Response.addHeader("x-tag", "two",
        Web.Response.withHeader("X-Tag", "one", Web.Response.ok("ok")));
    assertEq(expected = "one" :: "two" :: Nil, Web.Response.headerValues("X-TAG", res0));
    let res1 = Web.Response.withoutHeader("x-tag", res0);
    assertEq(expected = Nil, Web.Response.headerValues("X-Tag", res1));
    assertEq(expected = None, Web.Response.header("X-Tag", res1));
    let ni = Web.Response.notImplemented();
    assertEq(expected = 501, Web.Response.status(ni));
    assertEq(expected = "{\"error\":\"Not Implemented\"}", Web.Response.body(ni))

@Test
def testMiddlewareWithDefaultResponseHeader(): Unit \ Assert =
    let mw = Web.Middleware.withDefaultResponseHeader("X-Mode", "default");
    let absent = mw(_ -> Web.Response.ok("a"))(Web.Request.mk(Get, "/", Map.empty(), ""));
    assertEq(expected = Some("default"), Web.Response.header("X-Mode", absent));
    let present = mw(_ -> Web.Response.withHeader("x-mode", "custom", Web.Response.ok("b")))(
        Web.Request.mk(Get, "/", Map.empty(), ""));
    assertEq(expected = Some("custom"), Web.Response.header("X-Mode", present))

@Test
def testParseQueryAndFormSkipEmptySegments(): Unit \ Assert =
    let q = Web.Request.parseQuery("&a=1&&b=2&flag&empty=&");
    assertEq(expected = 4, Map.size(q));
    assertEq(expected = None, Map.get("", q));
    assertEq(expected = Some("1"), Map.get("a", q));
    assertEq(expected = Some("2"), Map.get("b", q));
    assertEq(expected = Some(""), Map.get("flag", q));
    assertEq(expected = Some(""), Map.get("empty", q));
    let qLeadingEq = Web.Request.parseQuery("=x&a=1");
    assertEq(expected = Some("x"), Map.get("", qLeadingEq));
    let f = Web.Request.parseForm("&name=alice+smith&&role=admin&flag&empty=&");
    assertEq(expected = 4, Map.size(f));
    assertEq(expected = None, Map.get("", f));
    assertEq(expected = Some("alice smith"), Map.get("name", f));
    assertEq(expected = Some("admin"), Map.get("role", f));
    assertEq(expected = Some(""), Map.get("flag", f));
    assertEq(expected = Some(""), Map.get("empty", f));
    let fLeadingEq = Web.Request.parseForm("=x&k=v");
    assertEq(expected = Some("x"), Map.get("", fLeadingEq))

def parseRole(s: String): Option[String] =
    if (s == "admin" or s == "user") Some(s) else None

def sampleForm(): Map[String, String] =
    Web.Request.parseForm("name=alice+smith&empty=&age=30&badAge=secret&overflow=2147483648&active=true&muted=false&badBool=Yes&role=admin&badRole=private")

@Test
def testTypedFormStringFields(): Unit \ Assert =
    let form = sampleForm();
    assertEq(expected = Some("alice smith"), Web.Request.formField("name", form));
    assertEq(expected = None, Web.Request.formField("absent", form));
    match Web.Request.requireFormField("name", form) {
        case Ok(v) => assertEq(expected = "alice smith", v)
        case Err(_) => assertTrue(false)
    };
    match Web.Request.requireFormField("empty", form) {
        case Ok(v) => assertEq(expected = "", v)
        case Err(_) => assertTrue(false)
    };
    expectFormError("missing form field 'absent'", Web.Request.requireFormField("absent", form))

@Test
def testTypedFormInt32Fields(): Unit \ Assert =
    let form = sampleForm();
    assertEq(expected = Some(30), Web.Request.formFieldInt32("age", form));
    assertEq(expected = None, Web.Request.formFieldInt32("badAge", form));
    assertEq(expected = None, Web.Request.formFieldInt32("absent", form));
    match Web.Request.optionalInt32FormField("age", form) {
        case Ok(v) => assertEq(expected = Some(30), v)
        case Err(_) => assertTrue(false)
    };
    match Web.Request.optionalInt32FormField("absent", form) {
        case Ok(v) => assertEq(expected = None, v)
        case Err(_) => assertTrue(false)
    };
    expectFormError("invalid form field 'badAge': expected an integer", Web.Request.optionalInt32FormField("badAge", form));
    expectFormError("invalid form field 'overflow': expected an integer", Web.Request.optionalInt32FormField("overflow", form));
    match Web.Request.requireInt32FormField("age", form) {
        case Ok(v) => assertEq(expected = 30, v)
        case Err(_) => assertTrue(false)
    };
    expectFormError("missing form field 'absent'", Web.Request.requireInt32FormField("absent", form))

@Test
def testTypedFormBoolFields(): Unit \ Assert =
    let form = sampleForm();
    match Web.Request.optionalBoolFormField("active", form) {
        case Ok(v) => assertEq(expected = Some(true), v)
        case Err(_) => assertTrue(false)
    };
    match Web.Request.optionalBoolFormField("muted", form) {
        case Ok(v) => assertEq(expected = Some(false), v)
        case Err(_) => assertTrue(false)
    };
    match Web.Request.optionalBoolFormField("absent", form) {
        case Ok(v) => assertEq(expected = None, v)
        case Err(_) => assertTrue(false)
    };
    expectFormError("invalid form field 'badBool': expected true or false", Web.Request.optionalBoolFormField("badBool", form));
    match Web.Request.requireBoolFormField("active", form) {
        case Ok(v) => assertTrue(v)
        case Err(_) => assertTrue(false)
    };
    expectFormError("missing form field 'absent'", Web.Request.requireBoolFormField("absent", form))

@Test
def testTypedFormCustomDecoderAndStrictPrecedence(): Unit \ Assert =
    let form = sampleForm();
    match Web.Request.decodeRequiredFormField("role", "admin or user", parseRole, form) {
        case Ok(v) => assertEq(expected = "admin", v)
        case Err(_) => assertTrue(false)
    };
    match Web.Request.decodeOptionalFormField("absent", "admin or user", parseRole, form) {
        case Ok(v) => assertEq(expected = None, v)
        case Err(_) => assertTrue(false)
    };
    expectFormError("invalid form field 'badRole': expected admin or user",
        Web.Request.decodeOptionalFormField("badRole", "admin or user", parseRole, form));
    // Verify 415 takes precedence over 400 when composed with formDecodeStrict.
    let badCt = Web.Request.withHeaders(
        Map.singleton("Content-Type", "text/plain" :: Nil),
        Web.Request.mk(Post, "/form", Map.empty(), "age=abc"));
    match Web.Request.formDecodeStrict(badCt) {
        case Err(res) => assertEq(expected = 415, Web.Response.status(res))
        case Ok(_) => assertTrue(false)
    }
