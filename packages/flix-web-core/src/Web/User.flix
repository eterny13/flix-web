/// Demo domain type. Flix has no automatic derivation for JSON, so the
/// FromJson / ToJson / Eq / ToString instances are written by hand.
/// Plain core: no Java import, no effect.
pub mod Web.User {
    use Util.Json.{Json, JsonError}
    use Util.Json.Json.{JObject, JString, JNumber}
    use Util.Json.FromJson
    use Util.Json.FromJson.decodeAtKey
    use Util.Json.ToJson

    /// A user with a name and an age.
    pub enum User({
        name = String,
        age  = Int32
    })

    /// Builds a user.
    pub def mk(name: String, age: Int32): User =
        User({ name = name, age = age })

    /// Returns the name of user `u`.
    pub def name(u: User): String = match u {
        case User(x) => x#name
    }

    /// Returns the age of user `u`.
    pub def age(u: User): Int32 = match u {
        case User(x) => x#age
    }

    instance Eq[User] {
        pub def eq(a: User, b: User): Bool = name(a) == name(b) and age(a) == age(b)
    }

    instance ToString[User] {
        pub def toString(u: User): String = "User(${name(u)}, ${age(u)})"
    }

    instance ToJson[User] {
        pub def toJson(u: User): Json =
            JObject(Map.empty() |> Map.insert("name", JString(name(u))) |> Map.insert("age", ToJson.toJson(age(u))))
    }

    instance FromJson[User] {
        pub def fromJson(j: Json): Result[JsonError, User] =
            match decodeAtKey("name", j) {
                case Err(e) => Err(e)
                case Ok(n) => match decodeAtKey("age", j) {
                    case Err(e) => Err(e)
                    case Ok(a) => Ok(mk(n, a))
                }
            }
    }
}
