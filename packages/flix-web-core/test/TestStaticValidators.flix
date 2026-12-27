use Assert.{assertEq, assertTrue}
use Web.Method.{Get, Head}
use Web.Response.Response
use Web.StaticFile.{StaticFile, file, etag}

def validatorBytes(s: String): List[Int8] =
    Vector.toList(String.toBytes(s))

def validatorFile(s: String): StaticFile =
    file("text/plain; charset=utf-8", validatorBytes(s))

def rangeRequest(m: Web.Method.Method, hs: Map[String, List[String]], f: StaticFile): Response =
    let files = Map.singleton("file.txt", f);
    let routes = Web.Route.get("/static/*", Web.StaticFile.fileHandler(files)) :: Nil;
    let req = Web.Request.withHeaders(hs, Web.Request.mk(m, "/static/file.txt", Map.empty(), ""));
    Web.Route.router(routes, req)

def ifRangeHeaders(range: String, tags: List[String]): Map[String, List[String]] =
    Map.insert("Range", range :: Nil, Map.singleton("iF-rAnGe", tags))

def assertFullFile(expectedFile: StaticFile, res: Response): Unit \ Assert =
    assertEq(expected = 200, Web.Response.status(res));
    assertEq(expected = Some(Web.StaticFile.fileBody(expectedFile)), Web.Response.bodyBytes(res));
    assertEq(expected = Web.StaticFile.fileContentType(expectedFile), Web.Response.contentType(res));
    assertEq(expected = Some(etag(expectedFile)), Web.Response.header("ETag", res));
    assertEq(expected = Some("bytes"), Web.Response.header("Accept-Ranges", res));
    assertEq(expected = None, Web.Response.header("Content-Range", res))

@Test
def testStaticEtagSha256KnownVectors(): Unit \ Assert =
    assertEq(expected = "\"sha256-e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855\"", etag(validatorFile("")));
    assertEq(expected = "\"sha256-ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad\"", etag(validatorFile("abc")));
    let allBytes = List.map(Int32.truncateToInt8, List.range(0, 256));
    let binary = file("application/octet-stream", allBytes);
    assertEq(expected = "\"sha256-40aff2e9d2d8922e47afd4648e6967497158785fbd1da870e7110266bf944880\"", etag(binary))

@Test
def testStaticEtagOldCollisionDoesNotResume(): Unit \ Assert =
    let old = validatorFile("Aa");
    let current = validatorFile("BB");
    assertTrue(etag(old) != etag(current));
    assertEq(expected = etag(current), etag(validatorFile("BB")));
    let oldCacheReq = Map.singleton("If-None-Match", etag(old) :: Nil);
    assertFullFile(current, rangeRequest(Get, oldCacheReq, current));
    assertFullFile(current, rangeRequest(Get, ifRangeHeaders("bytes=1-", etag(old) :: Nil), current))

@Test
def testStaticIfRangeStrongMatch(): Unit \ Assert =
    let f = validatorFile("secret");
    let res = rangeRequest(Get, ifRangeHeaders("bytes=2-4", (" " + etag(f) + " ") :: Nil), f);
    assertEq(expected = 206, Web.Response.status(res));
    assertEq(expected = Some(validatorBytes("cre")), Web.Response.bodyBytes(res));
    assertEq(expected = Some("bytes 2-4/6"), Web.Response.header("Content-Range", res));
    assertEq(expected = Some(etag(f)), Web.Response.header("ETag", res));
    assertEq(expected = Some("bytes"), Web.Response.header("Accept-Ranges", res));
    let unsat = rangeRequest(Get, ifRangeHeaders("bytes=9-", etag(f) :: Nil), f);
    assertEq(expected = 416, Web.Response.status(unsat));
    assertEq(expected = Some("bytes */6"), Web.Response.header("Content-Range", unsat))

@Test
def testStaticIfRangeStaleWeakDateAndInvalidFallback(): Unit \ Assert =
    let f = validatorFile("secret");
    let invalid = "\"old\"" :: ("W/" + etag(f)) :: "Wed, 21 Oct 2015 07:28:00 GMT" :: "*" :: "" :: (etag(f) + ", " + etag(f)) :: Nil;
    List.forEach(tag -> {
        assertFullFile(f, rangeRequest(Get, ifRangeHeaders("bytes=0-1", tag :: Nil), f));
        assertFullFile(f, rangeRequest(Get, ifRangeHeaders("bytes=9-", tag :: Nil), f))
    }, invalid)

@Test
def testStaticIfRangeRejectsRepeatedHeaders(): Unit \ Assert =
    let f = validatorFile("secret");
    let repeated = ifRangeHeaders("bytes=0-1", etag(f) :: "\"old\"" :: Nil);
    assertFullFile(f, rangeRequest(Get, repeated, f));
    let differentCasings = Map.insert("If-Range", etag(f) :: Nil, repeated);
    assertFullFile(f, rangeRequest(Get, differentCasings, f));
    let repeatedRange = Map.singleton("Range", "bytes=0-1" :: "bytes=2-3" :: Nil);
    assertFullFile(f, rangeRequest(Get, repeatedRange, f))

@Test
def testStaticIfRangeIfNoneMatchPriority(): Unit \ Assert =
    let f = validatorFile("secret");
    let hs = Map.insert("If-None-Match", "\"old\"" :: ("W/" + etag(f)) :: Nil, ifRangeHeaders("bytes=0-1", "\"old\"" :: Nil));
    let res = rangeRequest(Get, hs, f);
    assertEq(expected = 304, Web.Response.status(res));
    assertEq(expected = None, Web.Response.bodyBytes(res));
    assertEq(expected = None, Web.Response.header("Content-Range", res));
    assertEq(expected = Some(etag(f)), Web.Response.header("ETag", res))

@Test
def testStaticIfRangeWithoutRangeAndHead(): Unit \ Assert =
    let f = validatorFile("secret");
    assertFullFile(f, rangeRequest(Get, Map.singleton("If-Range", "\"old\"" :: Nil), f));
    assertFullFile(f, rangeRequest(Head, ifRangeHeaders("bytes=0-1", etag(f) :: Nil), f))

@Test
def testStaticIfRangeDoesNotAcceptWeakSelectedValidator(): Unit \ Assert =
    let f = StaticFile.StaticFile({ contentType = "text/plain", body = validatorBytes("secret"), etag = "W/\"weak\"" });
    assertFullFile(f, rangeRequest(Get, ifRangeHeaders("bytes=0-1", etag(f) :: Nil), f))



@Test
def testStaticIfRangeRejectsMalformedSelectedValidator(): Unit \ Assert =
    let tags = "\"" :: "\"with space\"" :: "\"x\", \"y\"" :: "\"x\ny\"" :: Nil;
    List.forEach(tag -> {
        let f = StaticFile.StaticFile({ contentType = "text/plain", body = validatorBytes("secret"), etag = tag });
        assertFullFile(f, rangeRequest(Get, ifRangeHeaders("bytes=0-1", tag :: Nil), f))
    }, tags)

@Test
def testStaticIfRangeAcceptsQuotedCustomStrongValidator(): Unit \ Assert =
    let f = StaticFile.StaticFile({ contentType = "text/plain", body = validatorBytes("secret"), etag = "\"custom,tag!\"" });
    let res = rangeRequest(Get, ifRangeHeaders("bytes=0-1", etag(f) :: Nil), f);
    assertEq(expected = 206, Web.Response.status(res));
    assertEq(expected = Some(validatorBytes("se")), Web.Response.bodyBytes(res))


@Test
def testStaticIfNoneMatchQuotedCommaValidator(): Unit \ Assert =
    let f = StaticFile.StaticFile({ contentType = "text/plain", body = validatorBytes("secret"), etag = "\"custom,tag!\"" });
    let exact = Map.singleton("If-None-Match", etag(f) :: Nil);
    assertEq(expected = 304, Web.Response.status(rangeRequest(Get, exact, f)));
    let weakList = "\"other,tag\", W/" + etag(f) + ", \"tail\"";
    let hs = Map.insert("If-None-Match", weakList :: Nil, ifRangeHeaders("bytes=0-1", etag(f) :: Nil));
    let res = rangeRequest(Get, hs, f);
    assertEq(expected = 304, Web.Response.status(res));
    assertEq(expected = None, Web.Response.header("Content-Range", res));
    let partial = Map.singleton("If-None-Match", "\"custom\", \"tag!\"" :: Nil);
    assertFullFile(f, rangeRequest(Get, partial, f))

@Test
def testStaticExtensionDotfiles(): Unit \ Assert =
    assertEq(expected = "", Web.StaticFile.extension(".gitignore"));
    assertEq(expected = "", Web.StaticFile.extension("dir/.env"));
    assertEq(expected = "json", Web.StaticFile.extension(".eslintrc.json"));
    assertEq(expected = "", Web.StaticFile.extension("foo."))

@Test
def testStaticRangeStrictSyntaxAndOverflow(): Unit \ Assert =
    let f = validatorFile("secret");
    // Strict 1*DIGIT and no whitespace around hyphen or after "bytes=".
    List.forEach(spec ->
        assertFullFile(f, rangeRequest(Get, Map.singleton("Range", spec :: Nil), f)),
        "bytes=+0-3" :: "bytes=0-+3" :: "bytes=-+3" :: "bytes=0 - 3" :: "bytes= 0-3" ::
        // Syntax validated before satisfiability (start=10 > total=6).
        "bytes=10-5" :: "bytes=10-abc" :: Nil);
    // Zero suffix is unsatisfiable (416).
    let zeroSuffix = rangeRequest(Get, Map.singleton("Range", "bytes=-00" :: Nil), f);
    assertEq(expected = 416, Web.Response.status(zeroSuffix));
    assertEq(expected = Some("bytes */6"), Web.Response.header("Content-Range", zeroSuffix));
    // Offsets larger than Int32.MAX_VALUE.
    List.forEach(spec -> {
        let res = rangeRequest(Get, Map.singleton("Range", spec :: Nil), f);
        assertEq(expected = 416, Web.Response.status(res));
        assertEq(expected = Some("bytes */6"), Web.Response.header("Content-Range", res))
    }, "bytes=9999999999-" :: "bytes=9999999999-10000000000" :: Nil);
    let largeEnd = rangeRequest(Get, Map.singleton("Range", "bytes=2-9999999999" :: Nil), f);
    assertEq(expected = 206, Web.Response.status(largeEnd));
    assertEq(expected = Some(validatorBytes("cret")), Web.Response.bodyBytes(largeEnd));
    assertEq(expected = Some("bytes 2-5/6"), Web.Response.header("Content-Range", largeEnd));
    let largeSuffix = rangeRequest(Get, Map.singleton("Range", "bytes=-9999999999" :: Nil), f);
    assertEq(expected = 206, Web.Response.status(largeSuffix));
    assertEq(expected = Some(validatorBytes("secret")), Web.Response.bodyBytes(largeSuffix));
    assertEq(expected = Some("bytes 0-5/6"), Web.Response.header("Content-Range", largeSuffix))

@Test
def testStaticIfNoneMatchStrictValidationAndMethod(): Unit \ Assert =
    let f = validatorFile("secret");
    let tag = etag(f);
    assertFullFile(f, rangeRequest(Get, Map.singleton("If-None-Match", "${tag}, \"unterminated" :: Nil), f));
    assertFullFile(f, rangeRequest(Get, Map.singleton("If-None-Match", "garbage, ${tag}" :: Nil), f));
    assertFullFile(f, rangeRequest(Get, Map.singleton("If-None-Match", "\"other\", *" :: Nil), f));
    assertFullFile(f, rangeRequest(Get, Map.singleton("If-None-Match", "*" :: tag :: Nil), f));
    assertFullFile(f, rangeRequest(Get, Map.singleton("If-None-Match", "W/" :: Nil), f));
    assertFullFile(f, rangeRequest(Get, Map.singleton("If-None-Match", "" :: Nil), f));
    // Non-GET/HEAD method must not return 304 for If-None-Match.
    let files = Map.singleton("file.txt", f);
    let req = Web.Request.withHeaders(
        Map.singleton("If-None-Match", tag :: Nil),
        Web.Request.mk(Web.Method.Post, "/static/file.txt", Map.empty(), ""));
    assertFullFile(f, Web.StaticFile.conditionalResponse(req, "file.txt", files))
