/// HTTP methods. Plain core: no Java import, no effect.
pub mod Web.Method {
    pub enum Method {
        case Get,
        case Post,
        case Put,
        case Delete,
        case Head,
        case Options,
        case Patch
    }

    /// Parses a method name such as "GET". Unknown names give None.
    pub def fromString(s: String): Option[Method] =
        match s {
            case "GET"     => Some(Get)
            case "POST"    => Some(Post)
            case "PUT"     => Some(Put)
            case "DELETE"  => Some(Delete)
            case "HEAD"    => Some(Head)
            case "OPTIONS" => Some(Options)
            case "PATCH"   => Some(Patch)
            case _         => None
        }

    /// Renders a method as its standard name, e.g. Get -> "GET".
    pub def toString(m: Method): String =
        match m {
            case Get     => "GET"
            case Post    => "POST"
            case Put     => "PUT"
            case Delete  => "DELETE"
            case Head    => "HEAD"
            case Options => "OPTIONS"
            case Patch   => "PATCH"
        }

    /// Equality on methods. Used by the router instead of relying
    /// on a derived instance.
    pub def eq(a: Method, b: Method): Bool =
        match (a, b) {
            case (Get, Get)         => true
            case (Post, Post)       => true
            case (Put, Put)         => true
            case (Delete, Delete)   => true
            case (Head, Head)       => true
            case (Options, Options) => true
            case (Patch, Patch)     => true
            case _                  => false
        }
}
