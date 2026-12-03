/// HTTP requests. Plain core: no Java import, no effect.
pub mod Web.Request {
    use Web.Method.Method

    /// A request: method, path, query map, headers, path
    /// parameters (filled in by the router), and body.
    /// Follows the standard library shape for HttpRequest:
    /// a single-case enum holding a record.
    pub enum Request({
        method  = Method,
        path    = String,
        queryParams = Map[String, String],
        headers = Map[String, List[String]],
        params  = Map[String, String],
        body    = String
    })

    /// Builds a request. Headers and path parameters start empty;
    /// the router fills `params` in before calling the handler.
    pub def mk(method: Method, path: String, queryParams: Map[String, String], body: String): Request =
        Request({
            method = method,
            path = path,
            queryParams = queryParams,
            headers = Map.empty(),
            params = Map.empty(),
            body = body
        })

    /// Returns the method of the request `r`.
    pub def method(r: Request): Method = match r {
        case Request(x) => x#method
    }

    /// Returns the path of the request `r` (no query string).
    pub def path(r: Request): String = match r {
        case Request(x) => x#path
    }

    /// Returns the query map of the request `r`.
    pub def queryParams(r: Request): Map[String, String] = match r {
        case Request(x) => x#queryParams
    }

    /// Returns the headers of the request `r`.
    pub def headers(r: Request): Map[String, List[String]] = match r {
        case Request(x) => x#headers
    }

    /// Returns the path parameters of the request `r`.
    pub def params(r: Request): Map[String, String] = match r {
        case Request(x) => x#params
    }

    /// Returns the body of the request `r`.
    pub def body(r: Request): String = match r {
        case Request(x) => x#body
    }

    /// Returns the path parameter `name`, or None if absent.
    pub def param(name: String, r: Request): Option[String] =
        Map.get(name, params(r))

    /// Returns the query value `name`, or None if absent.
    pub def queryParam(name: String, r: Request): Option[String] =
        Map.get(name, queryParams(r))

    /// Returns a copy of `r` with path parameters `ps`.
    pub def withParams(ps: Map[String, String], r: Request): Request =
        match r {
            case Request(x) => Request({
                method = x#method,
                path = x#path,
                queryParams = x#queryParams,
                headers = x#headers,
                params = ps,
                body = x#body
            })
        }

    /// Parses a raw query string such as "q=flix&lang=en"
    /// (without the leading "?") into a map.
    /// A pair without "=" gets the empty value.
    /// Note: values are not percent-decoded in Step 2.
    pub def parseQuery(raw: String): Map[String, String] =
        if (String.isEmpty(raw))
            Map.empty()
        else
            List.foldLeft(addPair, Map.empty(), String.splitOn(substr = "&", raw))

    /// Adds one "k=v" pair to the query map `acc`.
    def addPair(acc: Map[String, String], pair: String): Map[String, String] =
        match String.splitOn(substr = "=", pair) {
            case Nil       => acc
            case k :: Nil  => Map.insert(k, "", acc)
            case k :: v :: _ => Map.insert(k, v, acc)
        }
}
