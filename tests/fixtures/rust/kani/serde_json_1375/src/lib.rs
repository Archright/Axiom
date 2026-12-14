#[cfg(any(kani, test))]
use serde::Deserialize;
#[cfg(any(kani, test))]
use serde_json::error::Category;

#[cfg(any(kani, test))]
#[allow(dead_code)]
#[derive(Debug, Deserialize)]
enum Animal {
    Dog,
    Frog(String, Vec<isize>),
}

#[cfg(test)]
mod tests {
    use super::Animal;
    use super::Category;

    #[test]
    fn observes_published_behavior() {
        let err = serde_json::from_str::<Animal>(r#""Frog""#).unwrap_err();
        eprintln!(
            "category={:?} line={} column={} display={:?}",
            err.classify(),
            err.line(),
            err.column(),
            err.to_string()
        );
        assert_eq!(err.classify(), Category::Data);
        assert_eq!((err.line(), err.column()), (0, 0));
    }
}

#[cfg(kani)]
mod harnesses {
    use serde::de::{self, DeserializeSeed, Deserializer, EnumAccess, Visitor};
    use serde_json::error::Category;

    const MSG: &str = "invalid type: unit variant, expected tuple variant";

    struct IdentVisitor;
    impl<'de> Visitor<'de> for IdentVisitor {
        type Value = ();
        fn expecting(&self, f: &mut core::fmt::Formatter) -> core::fmt::Result {
            f.write_str("variant identifier")
        }
        fn visit_str<E: de::Error>(self, _v: &str) -> Result<(), E> {
            Ok(())
        }
        fn visit_borrowed_str<E: de::Error>(self, _v: &'de str) -> Result<(), E> {
            Ok(())
        }
        fn visit_string<E: de::Error>(self, _v: String) -> Result<(), E> {
            Ok(())
        }
    }

    struct IdentSeed;
    impl<'de> DeserializeSeed<'de> for IdentSeed {
        type Value = ();
        fn deserialize<D: Deserializer<'de>>(self, d: D) -> Result<(), D::Error> {
            d.deserialize_identifier(IdentVisitor)
        }
    }

    struct RejectVisitor;
    impl<'de> Visitor<'de> for RejectVisitor {
        type Value = ();
        fn expecting(&self, f: &mut core::fmt::Formatter) -> core::fmt::Result {
            f.write_str("enum Animal")
        }
        fn visit_enum<A: EnumAccess<'de>>(self, data: A) -> Result<(), A::Error> {
            let (_variant, _variant_access) = data.variant_seed(IdentSeed)?;
            Err(de::Error::custom(MSG))
        }
    }

    #[kani::proof]
    #[kani::unwind(64)]
    fn issue_1375_enum_string_drops_position() {
        let mut de = serde_json::Deserializer::from_str("\"Frog\"");
        let result: Result<(), _> = de.deserialize_enum("Animal", &["Dog", "Frog"], RejectVisitor);
        let err = result.unwrap_err();
        assert!(err.classify() == Category::Data);
        assert!(err.line() == 1);
    }

    #[kani::proof]
    #[kani::unwind(64)]
    fn control_enum_string_yields_zero_position() {
        let mut de = serde_json::Deserializer::from_str("\"Frog\"");
        let result: Result<(), _> = de.deserialize_enum("Animal", &["Dog", "Frog"], RejectVisitor);
        let err = result.unwrap_err();
        assert!(err.classify() == Category::Data);
        assert!(err.line() == 0);
        assert!(err.column() == 0);
    }
}
