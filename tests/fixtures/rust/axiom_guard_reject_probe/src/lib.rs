// Axiom guard-obligation rejection probe: declaration-free fixture for the
// out-of-grammar class. Kept separate from the measured boolean-Switch probe
// (tests/fixtures/rust/axiom_guard_probe) so that fixture stays byte-identical.
//
// `pick` lowers to an integer-pattern Switch. The closed v1 grammar admits
// exactly one bool pattern per Switch (integer/enum patterns are rejected), so
// the producer must fail closed before the attempt runs.
pub fn pick(a: u8, b: u8) -> u8 {
    match a {
        0 => b,
        1 => a,
        _ => b,
    }
}
