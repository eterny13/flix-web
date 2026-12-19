/// Cookies: parsing `Cookie` request headers and building `Set-Cookie`
/// response values. Plain core: no Java import, no effect.
pub mod Web.Cookie {

    /// Options for a Set-Cookie value. The defaults are deliberately
    /// safe: `Path=/`, `HttpOnly`, `SameSite=Lax`, and not `Secure`
    /// (so local HTTP development works).
    pub enum CookieOptions({
        path           = Option[String],
        domain         = Option[String],
        maxAgeSeconds  = Option[Int32],
        httpOnly       = Bool,
        secure         = Bool,
        sameSite       = Option[SameSite]
    })

    /// SameSite attribute for a cookie. `SameSite=None` is rendered as
    /// `SameSite=None` (which requires `Secure` in modern browsers).
    pub enum SameSite {
        case Lax,
        case Strict,
        case NoRestriction
    }

    /// Renders a SameSite value as its attribute text.
    pub def sameSiteToString(s: SameSite): String =
        match s {
            case SameSite.Lax => "Lax"
            case SameSite.Strict => "Strict"
            case SameSite.NoRestriction => "None"
        }

    /// Default cookie options: Path=/, HttpOnly, SameSite=Lax.
    pub def defaultOptions(): CookieOptions =
        CookieOptions.CookieOptions({
            path = Some("/"),
            domain = None,
            maxAgeSeconds = None,
            httpOnly = true,
            secure = false,
            sameSite = Some(SameSite.Lax)
        })

    /// Returns a copy of `o` with the Path attribute set to `path`.
    pub def withPath(path: String, o: CookieOptions): CookieOptions =
        match o {
            case CookieOptions.CookieOptions(x) => CookieOptions.CookieOptions({
                path = Some(path),
                domain = x#domain,
                maxAgeSeconds = x#maxAgeSeconds,
                httpOnly = x#httpOnly,
                secure = x#secure,
                sameSite = x#sameSite
            })
        }

    /// Returns a copy of `o` without a Path attribute.
    pub def withoutPath(o: CookieOptions): CookieOptions =
        match o {
            case CookieOptions.CookieOptions(x) => CookieOptions.CookieOptions({
                path = None,
                domain = x#domain,
                maxAgeSeconds = x#maxAgeSeconds,
                httpOnly = x#httpOnly,
                secure = x#secure,
                sameSite = x#sameSite
            })
        }

    /// Returns a copy of `o` with the Domain attribute set to `domain`.
    pub def withDomain(domain: String, o: CookieOptions): CookieOptions =
        match o {
            case CookieOptions.CookieOptions(x) => CookieOptions.CookieOptions({
                path = x#path,
                domain = Some(domain),
                maxAgeSeconds = x#maxAgeSeconds,
                httpOnly = x#httpOnly,
                secure = x#secure,
                sameSite = x#sameSite
            })
        }

    /// Returns a copy of `o` with the Max-Age attribute set to `seconds`.
    pub def withMaxAge(seconds: Int32, o: CookieOptions): CookieOptions =
        match o {
            case CookieOptions.CookieOptions(x) => CookieOptions.CookieOptions({
                path = x#path,
                domain = x#domain,
                maxAgeSeconds = Some(seconds),
                httpOnly = x#httpOnly,
                secure = x#secure,
                sameSite = x#sameSite
            })
        }

    /// Returns a copy of `o` with the HttpOnly flag set to `v`.
    pub def withHttpOnly(v: Bool, o: CookieOptions): CookieOptions =
        match o {
            case CookieOptions.CookieOptions(x) => CookieOptions.CookieOptions({
                path = x#path,
                domain = x#domain,
                maxAgeSeconds = x#maxAgeSeconds,
                httpOnly = v,
                secure = x#secure,
                sameSite = x#sameSite
            })
        }

    /// Returns a copy of `o` with the Secure flag set to `v`.
    pub def withSecure(v: Bool, o: CookieOptions): CookieOptions =
        match o {
            case CookieOptions.CookieOptions(x) => CookieOptions.CookieOptions({
                path = x#path,
                domain = x#domain,
                maxAgeSeconds = x#maxAgeSeconds,
                httpOnly = x#httpOnly,
                secure = v,
                sameSite = x#sameSite
            })
        }

    /// Returns a copy of `o` with the SameSite attribute set to `s`.
    pub def withSameSite(s: SameSite, o: CookieOptions): CookieOptions =
        match o {
            case CookieOptions.CookieOptions(x) => CookieOptions.CookieOptions({
                path = x#path,
                domain = x#domain,
                maxAgeSeconds = x#maxAgeSeconds,
                httpOnly = x#httpOnly,
                secure = x#secure,
                sameSite = Some(s)
            })
        }

    /// Returns a copy of `o` without a SameSite attribute.
    pub def withoutSameSite(o: CookieOptions): CookieOptions =
        match o {
            case CookieOptions.CookieOptions(x) => CookieOptions.CookieOptions({
                path = x#path,
                domain = x#domain,
                maxAgeSeconds = x#maxAgeSeconds,
                httpOnly = x#httpOnly,
                secure = x#secure,
                sameSite = None
            })
        }

    /// Parses a `Cookie` request header such as "session=abc; theme=dark"
    /// into a map. Keys and values are trimmed; surrounding double quotes
    /// on a value are removed. Pairs without "=" and pairs with an empty
    /// name are ignored. If a name appears more than once, the first wins.
    pub def parse(headerValue: String): Map[String, String] =
        List.foldLeft(addPair, Map.empty(), String.splitOn(substr = ";", headerValue))

    /// Adds one "name=value" cookie pair to `acc`.
    def addPair(acc: Map[String, String], part: String): Map[String, String] =
        let trimmed = String.trim(part);
        match String.splitOn(substr = "=", trimmed) {
            case Nil => acc
            case name :: rest =>
                if (List.isEmpty(rest))
                    acc
                else
                    let n = String.trim(name);
                    let rawValue = List.join("=", rest);
                    let v = unquote(String.trim(rawValue));
                    if (String.isEmpty(n) or Map.memberOf(n, acc))
                        acc
                    else
                        Map.insert(n, v, acc)
        }

    /// Removes one pair of surrounding double quotes from `s`.
    def unquote(s: String): String =
        let n = String.length(s);
        if (n >= 2 and String.startsWith(prefix = "\"", s) and String.endsWith(suffix = "\"", s))
            String.slice(start = 1, end = n - 1, s)
        else
            s

    /// Renders a Set-Cookie header value for `name` and `value` with
    /// `options`, or None when the name, value, or an attribute contains
    /// invalid characters (empty names, separators, control characters).
    /// Rejecting those prevents response-header injection.
    pub def serialize(name: String, value: String, options: CookieOptions): Option[String] =
        let validName = isValidName(name);
        let validValue = isValidValue(value);
        if (not validName or not validValue)
            None
        else
            match options {
                case CookieOptions.CookieOptions(x) =>
                    let base = "${name}=${value}" :: Nil;
                    match pathParts(x#path) {
                        case None => None
                        case Some(pPs) => match domainParts(x#domain) {
                            case None => None
                            case Some(dPs) =>
                                let maxPs = match x#maxAgeSeconds {
                                    case Some(sec) => "Max-Age=${sec}" :: Nil
                                    case None => Nil
                                };
                                let samePs = match x#sameSite {
                                    case Some(s) => "SameSite=${sameSiteToString(s)}" :: Nil
                                    case None => Nil
                                };
                                let securePs = if (x#secure) "Secure" :: Nil else Nil;
                                let httpPs = if (x#httpOnly) "HttpOnly" :: Nil else Nil;
                                let all = List.append(base,
                                    List.append(pPs, List.append(dPs,
                                        List.append(maxPs, List.append(samePs, List.append(securePs, httpPs))))));
                                Some(List.join("; ", all))
                        }
                    }
            }

    /// Renders the Path attribute, or rejects an unsafe Path value.
    def pathParts(pathOpt: Option[String]): Option[List[String]] =
        match pathOpt {
            case None => Some(Nil)
            case Some(p) => if (isValidAttr(p)) Some("Path=${p}" :: Nil) else None
        }

    /// Renders the Domain attribute, or rejects an unsafe Domain value.
    def domainParts(domainOpt: Option[String]): Option[List[String]] =
        match domainOpt {
            case None => Some(Nil)
            case Some(d) => if (isValidAttr(d)) Some("Domain=${d}" :: Nil) else None
        }

    /// True if `name` is a non-empty RFC 6265 cookie-name token.
    def isValidName(name: String): Bool =
        not String.isEmpty(name) and
        not List.exists(b -> not isTokenByte(b), Vector.toList(String.toBytes(name)))

    /// Returns true for an ASCII token byte allowed in a cookie name.
    def isTokenByte(b: Int8): Bool =
        let n = Int8.toInt32(b);
        (n >= 48 and n <= 57) or
        (n >= 65 and n <= 90) or
        (n >= 97 and n <= 122) or
        n == 33 or n == 35 or n == 36 or n == 37 or n == 38 or n == 39 or
        n == 42 or n == 43 or n == 45 or n == 46 or
        n == 94 or n == 95 or n == 96 or n == 124 or n == 126

    /// True if `value` is empty or made only of RFC 6265 cookie-octet
    /// bytes (printable US-ASCII excluding whitespace, quotes, comma,
    /// semicolon and backslash).
    def isValidValue(value: String): Bool =
        not List.exists(b -> not isCookieOctet(b), Vector.toList(String.toBytes(value)))

    /// Returns true for a byte allowed in a cookie value.
    def isCookieOctet(b: Int8): Bool =
        let n = Int8.toInt32(b);
        n == 33 or (n >= 35 and n <= 43) or (n >= 45 and n <= 58) or
        (n >= 60 and n <= 92) or (n >= 94 and n <= 126)

    /// True if an attribute value contains no separator, CR, LF, or NUL.
    def isValidAttr(s: String): Bool =
        not String.isEmpty(s) and
        not String.contains(substr = ";", s) and
        not String.contains(substr = "\r", s) and
        not String.contains(substr = "\n", s) and
        not String.contains(substr = "\u0000", s)
}
