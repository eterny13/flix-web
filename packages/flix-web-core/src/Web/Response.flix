/// HTTP responses. Plain core: no Java import, no effect.
pub mod Web.Response {
    use Util.Json.Json
    use Util.Json.ToJson
    use Util.Json.ToJson.toJson
    /// A response: status, content type, and body.
    /// Follows the standard library shape for HttpRequest /
    /// HttpResponse: a single-case enum holding a record.
    pub enum Response({
        status      = Int32,
        contentType = String,
        body        = String
    })

    /// Returns the status code of the response `r`.
    pub def status(r: Response): Int32 = match r {
        case Response(x) => x#status
    }

    /// Returns the content type of the response `r`.
    pub def contentType(r: Response): String = match r {
        case Response(x) => x#contentType
    }

    /// Returns the body of the response `r`.
    pub def body(r: Response): String = match r {
        case Response(x) => x#body
    }

    /// Builds a response with the given status, content type, body.
    pub def mk(status: Int32, contentType: String, body: String): Response =
        Response({ status = status, contentType = contentType, body = body })

    /// 200 with a plain-text body.
    pub def ok(body: String): Response =
        mk(200, "text/plain; charset=utf-8", body)

    /// 200 with a JSON body.
    pub def json(body: String): Response =
        mk(200, "application/json; charset=utf-8", body)

    /// 200 with a JSON value encoded as compact JSON.
    pub def jsonOf(value: Json): Response =
        mk(200, "application/json; charset=utf-8", Json.toCompactString(value))

    /// 200 with `value` encoded through its ToJson instance.
    pub def jsonOfValue(value: a): Response with ToJson[a] =
        jsonOf(toJson(value))

    /// 201 with `value` encoded through its ToJson instance.
    pub def createdJsonOfValue(value: a): Response with ToJson[a] =
        mk(201, "application/json; charset=utf-8", Json.toCompactString(toJson(value)))

    /// 400 with a body of the form {"error": message}.
    pub def badRequestJson(message: String): Response =
        mk(400, "application/json; charset=utf-8",
            Json.toCompactString(Json.JObject(Map.singleton("error", Json.JString(message)))))

    /// 201 with a plain-text body.
    pub def created(body: String): Response =
        mk(201, "text/plain; charset=utf-8", body)

    /// 404 Not Found.
    pub def notFound(): Response =
        mk(404, "text/plain; charset=utf-8", "Not Found")

    /// 405 Method Not Allowed.
    pub def methodNotAllowed(): Response =
        mk(405, "text/plain; charset=utf-8", "Method Not Allowed")
}
