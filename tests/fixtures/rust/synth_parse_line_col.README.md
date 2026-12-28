# synthetic parse_line_col LLBC fixture (issue #977)

A HAND-WRITTEN, minimal Charon-shaped LLBC document used by
`tests/unit/test_llbc_to_canonical.nim` to pin the v1.93 signature-stage
declared-spec decode attempt without depending on a developer-local extraction.
It is not a Charon extraction and carries no measured-subject provenance.

Shape: one `synth::parse_line_col(msg: &mut String) -> Option<(usize, usize)>`
declaration. The anonymous region parameter, the `&mut alloc::string::String`
input and the `Option<(usize, usize)>` output are the admitted opaque
`rtyRef` / `rtyAdt` handles; the body starts with a `Ref` rvalue that fails
closed outside the closed v1 grammar. The real measured subject is serde_json
v1.0.154 (`experiments/serde-json-parse-line-col-2026-12-28/`).
