use Assert.assertEq
use Web.Request.{parseQueryUnique, parseFormUnique, formDecodeUniqueStrict}
use Web.Response.{status, body}

@Test
def testUniqueQueryRejectsDecodedDuplicates(): Unit \ Assert =
    List.forEach(raw ->
        assertEq(expected = Err((400, "{\"error\":\"duplicate query parameter\"}")),
            Result.mapErr(r -> (status(r), body(r)), parseQueryUnique(raw))),
        "secret=one&secret=two" :: "a=1&%61=1" :: "flag&&flag=" :: "=x&=y" :: Nil)

@Test
def testUniquePairsKeepExistingDecodingRules(): Unit \ Assert =
    let raw = "&&a+b=1%262%3D3=4&flag&=x&A+B=%2B&empty=&&";
    assertEq(expected = Ok(Map.empty()), Result.mapErr(status, parseQueryUnique("")));
    assertEq(expected = Ok(Map.empty()), Result.mapErr(status, parseFormUnique("&&")));
    assertEq(expected = Ok(Web.Request.parseQuery(raw)), Result.mapErr(status, parseQueryUnique(raw)));
    assertEq(expected = Ok(Web.Request.parseForm(raw)), Result.mapErr(status, parseFormUnique(raw)));
    assertEq(expected = Ok(Map.singleton("a+b", "1&2=3=4")),
        Result.mapErr(status, parseQueryUnique("a+b=1%262%3D3=4")));
    assertEq(expected = Ok(Map.singleton("a b", "+ ")),
        Result.mapErr(status, parseFormUnique("a+b=%2B+")));
    assertEq(expected = Ok(Web.Request.parseQuery("a+b=1&a%20b=2")),
        Result.mapErr(status, parseQueryUnique("a+b=1&a%20b=2")))

@Test
def testUniqueFormChecksMediaTypeFirst(): Unit \ Assert =
    let req = Web.Request.mk(Web.Method.Post, "/", Map.empty(), "a+b=secret&a%20b=other");
    let ct = Map.singleton("Content-Type", "application/x-www-form-urlencoded" :: Nil);
    assertEq(expected = Err(415), Result.mapErr(status, formDecodeUniqueStrict(req)));
    assertEq(expected = Err((400, "{\"error\":\"duplicate form field\"}")),
        Result.mapErr(r -> (status(r), body(r)), formDecodeUniqueStrict(Web.Request.withHeaders(ct, req))));
    let valid = Web.Request.mk(Web.Method.Post, "/", Map.empty(), "name=Jane+Doe");
    assertEq(expected = Ok(Map.singleton("name", "Jane Doe")),
        Result.mapErr(status, formDecodeUniqueStrict(Web.Request.withHeaders(ct, valid))))
