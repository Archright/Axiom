# synthetic enum-tag LLBC fixture

A HAND-WRITTEN, minimal Charon-shaped LLBC document used by
`tests/unit/test_llbc_to_canonical.nim` to pin the Stage 2B enum-tag producer
rules without depending on a developer-local extraction. It is not a Charon
extraction and carries no measured-subject provenance.

Shape: one `synth::is_f64(&self) -> bool` declaration with an anonymous shared
reference, the `self.n` tag read (`Deref` + `Field 0` + `Discriminant`), a
three-pattern integer `Switch` (0/1 → false, 2 → true), a
`Borrowck(FakeRead)` + `UndefinedBehavior` fallback, and a tail assigning
`false`. The real measured subject is serde_json v1.0.154
(`experiments/serde-json-stage2b-2026-12/`).