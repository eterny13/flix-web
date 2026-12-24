use Assert.{assertEq, assertTrue}
use Web.Method.{Get, Post}
use Web.Request.Request
use Web.Response.Response

def contentRequest(hs: Map[String, List[String]], body: String): Request =
    Web.Request.withHeaders(hs, Web.Request.mk(Post, "/users-json", Map.empty(), body))

def typedRequest(ct: String): Request =
    contentRequest(Map.singleton("Content-Type", ct :: Nil), "{\"name\":\"bob\",\"age\":7}")

@Test
def testMediaTypeValidTokensAndParameters(): Unit \ Assert =
    let req = typedRequest(" \tApplication/Vnd.Api+JSON ; charset=\"utf-8\"; note=\"x, y; z\"; escaped=\"a\\\"b\" ; empty=\"\"; ");
    assertEq(expected = Some("application/vnd.api+json"), Web.Request.mediaType(req));
    assertTrue(Web.Request.isJson(req));
    assertEq(expected = Some("text/plain"), Web.Request.mediaType(typedRequest("TEXT/PLAIN")));
    assertEq(expected = Some("application/json"), Web.Request.mediaType(typedRequest("application/json;;")));
    assertEq(expected = Some("application/json"), Web.Request.mediaType(typedRequest("application/json; note=\"a\\\\b\"; label=\"日本語\"")));
    assertEq(expected = Some("application/json"), Web.Request.mediaType(typedRequest("application/json; token=a!#$%&'*+-.^_`|~")))

@Test
def testMediaTypeRejectsMalformedSingleton(): Unit \ Assert =
    List.forEach(ct -> assertEq(expected = None, Web.Request.mediaType(typedRequest(ct))),
        "" :: "application" :: "foo+json" :: "/json" :: "application/" ::
        "application /json" :: "application/json/extra" :: "application/json, text/plain" ::
        "text/plain, application/vnd.api+json" :: "application/json; charset=utf-8, text/plain" ::
        "application/json; broken" :: "application/json; charset=" ::
        "application/json; charset =utf-8" :: "application/json; charset= utf-8" ::
        "application/json; note=\"unterminated" :: "application/json; note=\"a\"junk" ::
        "application/json; note=\"a\rb\"" :: "application/json\n" :: Nil)

@Test
def testJsonRejectsMalformedSuffixTypes(): Unit \ Assert =
    List.forEach(ct -> assertTrue(not Web.Request.isJson(typedRequest(ct))),
        "foo+json" :: "application/+json" :: "application/*+json" :: "*/problem+json" ::
        "application/json, application/problem+json" :: Nil)

@Test
def testMediaTypeRejectsRepeatedContentType(): Unit \ Assert =
    let sameName = contentRequest(Map.singleton("content-type", "application/json" :: "application/json" :: Nil), "{}");
    let mixedNames = contentRequest(Map.insert("Content-Type", "application/json" :: Nil,
        Map.singleton("content-type", "text/plain" :: Nil)), "{}");
    assertEq(expected = None, Web.Request.mediaType(sameName));
    assertEq(expected = None, Web.Request.mediaType(mixedNames));
    assertTrue(not Web.Request.isJson(sameName));
    assertTrue(not Web.Request.isJson(mixedNames))

@Test
def testStrictJsonBadMediaTypeBeforeBody(): Unit \ Assert =
    let r = contentRequest(Map.singleton("Content-Type", "foo+json" :: Nil), "{bad");
    let decoded: Result[Response, Web.User.User] = Web.Request.jsonDecodeStrict(r);
    match decoded {
        case Err(res) => assertEq(expected = 415, Web.Response.status(res))
        case Ok(_) => assertTrue(false)
    };
    assertEq(expected = 415, Web.Response.status(Web.App.handle(typedRequest("application/json; note=\"bad"))));
    let valid = contentRequest(Map.singleton("Content-type", "application/problem+json; note=\"a,b\"" :: Nil), "{bad");
    assertEq(expected = 400, Web.Response.status(Web.App.handle(valid)))

@Test
def testRequireJsonRejectsRepeatedTypeBeforeHandler(): Unit \ Assert =
    let duplicate = contentRequest(Map.singleton("Content-Type", "application/json" :: "text/plain" :: Nil), "{}");
    let requireJson = Web.Middleware.requireJson();
    let downstream = _ -> Web.Response.ok("handler reached");
    assertEq(expected = 415, Web.Response.status(requireJson(downstream)(duplicate)));
    assertEq(expected = 200, Web.Response.status(requireJson(downstream)(typedRequest("application/problem+json; note=\"a,b\""))));
    assertEq(expected = 200, Web.Response.status(requireJson(downstream)(Web.Request.mk(Get, "/", Map.empty(), ""))))

@Test
def testStrictFormValidAndMalformedContentType(): Unit \ Assert =
    let valid = contentRequest(Map.singleton("content-type", "Application/X-WWW-Form-Urlencoded; note=\"a,b\"" :: Nil), "name=a+b");
    let bad = contentRequest(Map.singleton("Content-Type", "application/x-www-form-urlencoded; charset=utf-8, text/plain" :: Nil), "name=a+b");
    let duplicate = contentRequest(Map.singleton("Content-Type", "application/x-www-form-urlencoded" :: "application/x-www-form-urlencoded" :: Nil), "name=a+b");
    assertTrue(Web.Request.isForm(valid));
    match Web.Request.formDecodeStrict(valid) {
        case Ok(params) => assertEq(expected = Some("a b"), Map.get("name", params))
        case Err(_) => assertTrue(false)
    };
    assertTrue(not Web.Request.isForm(bad));
    match Web.Request.formDecodeStrict(bad) {
        case Err(res) => assertEq(expected = 415, Web.Response.status(res))
        case Ok(_) => assertTrue(false)
    };
    match Web.Request.formDecodeStrict(duplicate) {
        case Err(res) => assertEq(expected = 415, Web.Response.status(res))
        case Ok(_) => assertTrue(false)
    }
