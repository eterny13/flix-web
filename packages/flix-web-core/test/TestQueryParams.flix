use Assert.{assertEq, assertTrue}
use Web.Method.Get
use Web.Request.Request
use Web.Response.Response
use Web.Route.{get, router}

/// Build a real request from the existing percent-decoding query parser.
def queryRequest(raw: String): Request =
    Web.Request.mk(Get, "/products", Web.Request.parseQuery(raw), "")

def expectQueryError(expectedMessage: String, res: Result[Response, a]): Unit \ Assert =
    match res {
        case Err(r) =>
            assertEq(expected = 400, Web.Response.status(r));
            assertEq(expected = "application/json; charset=utf-8", Web.Response.contentType(r));
            assertEq(expected = Web.Response.body(Web.Response.badRequestJson(expectedMessage)), Web.Response.body(r))
        case Ok(_) => assertTrue(false)
    }

@Test
def testRequiredQueryParam(): Unit \ Assert =
    let req = queryRequest("q=hello%20world&empty=");
    match Web.Request.requireQueryParam("q", req) {
        case Ok(v) => assertEq(expected = "hello world", v)
        case Err(_) => assertTrue(false)
    };
    match Web.Request.requireQueryParam("empty", req) {
        case Ok(v) => assertEq(expected = "", v)
        case Err(_) => assertTrue(false)
    };
    expectQueryError("missing query parameter 'absent'", Web.Request.requireQueryParam("absent", req))

@Test
def testQueryParamInt32(): Unit \ Assert =
    let req = queryRequest("min=-2147483648&max=2147483647&encoded=%34%32&invalid=abc&underflow=-2147483649&overflow=2147483648&empty=&plus=+5&encodedPlus=%2B5&trimmed=%20-5%20&duplicate=abc&duplicate=7");
    assertEq(expected = Some(-2147483648), Web.Request.queryParamInt32("min", req));
    assertEq(expected = Some(2147483647), Web.Request.queryParamInt32("max", req));
    assertEq(expected = Some(42), Web.Request.queryParamInt32("encoded", req));
    assertEq(expected = Some(5), Web.Request.queryParamInt32("plus", req));
    assertEq(expected = Some(5), Web.Request.queryParamInt32("encodedPlus", req));
    assertEq(expected = Some(-5), Web.Request.queryParamInt32("trimmed", req));
    assertEq(expected = Some(7), Web.Request.queryParamInt32("duplicate", req));
    assertEq(expected = None, Web.Request.queryParamInt32("invalid", req));
    assertEq(expected = None, Web.Request.queryParamInt32("underflow", req));
    assertEq(expected = None, Web.Request.queryParamInt32("overflow", req));
    assertEq(expected = None, Web.Request.queryParamInt32("empty", req));
    assertEq(expected = None, Web.Request.queryParamInt32("absent", req))

@Test
def testOptionalInt32QueryParam(): Unit \ Assert =
    let req = queryRequest("page=0&invalid=one&overflow=2147483648&empty=");
    match Web.Request.optionalInt32QueryParam("page", req) {
        case Ok(v) => assertEq(expected = Some(0), v)
        case Err(_) => assertTrue(false)
    };
    match Web.Request.optionalInt32QueryParam("absent", req) {
        case Ok(v) => assertEq(expected = None, v)
        case Err(_) => assertTrue(false)
    };
    expectQueryError("invalid query parameter 'invalid': expected an integer", Web.Request.optionalInt32QueryParam("invalid", req));
    expectQueryError("invalid query parameter 'overflow': expected an integer", Web.Request.optionalInt32QueryParam("overflow", req));
    expectQueryError("invalid query parameter 'empty': expected an integer", Web.Request.optionalInt32QueryParam("empty", req))

@Test
def testRequiredInt32QueryParam(): Unit \ Assert =
    let req = queryRequest("limit=25&invalid=abc");
    match Web.Request.requireInt32QueryParam("limit", req) {
        case Ok(v) => assertEq(expected = 25, v)
        case Err(_) => assertTrue(false)
    };
    expectQueryError("missing query parameter 'absent'", Web.Request.requireInt32QueryParam("absent", req));
    expectQueryError("invalid query parameter 'invalid': expected an integer", Web.Request.requireInt32QueryParam("invalid", req))

@Test
def testBooleanQueryParameters(): Unit \ Assert =
    let req = queryRequest("yes=true&no=false&upper=True&number=1&empty=");
    match Web.Request.requireBoolQueryParam("yes", req) {
        case Ok(v) => assertTrue(v)
        case Err(_) => assertTrue(false)
    };
    match Web.Request.optionalBoolQueryParam("no", req) {
        case Ok(v) => assertEq(expected = Some(false), v)
        case Err(_) => assertTrue(false)
    };
    match Web.Request.optionalBoolQueryParam("absent", req) {
        case Ok(v) => assertEq(expected = None, v)
        case Err(_) => assertTrue(false)
    };
    expectQueryError("missing query parameter 'absent'", Web.Request.requireBoolQueryParam("absent", req));
    expectQueryError("invalid query parameter 'upper': expected true or false", Web.Request.requireBoolQueryParam("upper", req));
    expectQueryError("invalid query parameter 'number': expected true or false", Web.Request.optionalBoolQueryParam("number", req));
    expectQueryError("invalid query parameter 'empty': expected true or false", Web.Request.optionalBoolQueryParam("empty", req))

/// A custom domain parser can validate an enum without handler-level boilerplate.
def sortOrder(s: String): Option[String] =
    if (s == "asc" or s == "desc") Some(s) else None

@Test
def testCustomQueryDecoder(): Unit \ Assert =
    let req = queryRequest("sort=desc&invalid=private-value");
    match Web.Request.decodeRequiredQueryParam("sort", "asc or desc", sortOrder, req) {
        case Ok(v) => assertEq(expected = "desc", v)
        case Err(_) => assertTrue(false)
    };
    match Web.Request.decodeOptionalQueryParam("sort", "asc or desc", sortOrder, req) {
        case Ok(v) => assertEq(expected = Some("desc"), v)
        case Err(_) => assertTrue(false)
    };
    match Web.Request.decodeOptionalQueryParam("absent", "asc or desc", sortOrder, req) {
        case Ok(v) => assertEq(expected = None, v)
        case Err(_) => assertTrue(false)
    };
    expectQueryError("missing query parameter 'absent'", Web.Request.decodeRequiredQueryParam("absent", "asc or desc", sortOrder, req));
    expectQueryError("invalid query parameter 'invalid': expected asc or desc", Web.Request.decodeOptionalQueryParam("invalid", "asc or desc", sortOrder, req))

/// A handler with pagination defaults, domain validation and strict decoding.
def paginated(req: Request): Response =
    match Web.Request.optionalInt32QueryParam("limit", req) {
        case Err(r) => r
        case Ok(v) =>
            let limit = Option.getWithDefault(20, v);
            if (limit < 1 or limit > 100)
                Web.Response.badRequestJson("limit must be 1..100")
            else match Web.Request.optionalBoolQueryParam("archived", req) {
                case Err(r) => r
                case Ok(archived) => Web.Response.ok("limit=${limit}; archived=${Option.getWithDefault(false, archived)}")
            }
    }

@Test
def testTypedQueryThroughRouter(): Unit \ Assert =
    let routes = get("/products", paginated) :: Nil;
    let defaults = router(routes, queryRequest(""));
    let custom = router(routes, queryRequest("limit=%32%35&archived=true"));
    assertEq(expected = 200, Web.Response.status(defaults));
    assertEq(expected = "limit=20; archived=false", Web.Response.body(defaults));
    assertEq(expected = 200, Web.Response.status(custom));
    assertEq(expected = "limit=25; archived=true", Web.Response.body(custom));
    assertEq(expected = 400, Web.Response.status(router(routes, queryRequest("limit=oops"))));
    assertEq(expected = 400, Web.Response.status(router(routes, queryRequest("limit=0"))));
    assertEq(expected = 400, Web.Response.status(router(routes, queryRequest("limit=101"))));
    assertEq(expected = 400, Web.Response.status(router(routes, queryRequest("archived=yes"))))
