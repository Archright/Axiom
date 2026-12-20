Feature: skReport Cross-Path Reproduction Comparison
  Verifies the section 6c verdict rules implemented by core/utils/skreport_comparison.nim.

  Scenario: v2 relocation positive with production-time rejection binding is equal
  Scenario: identical payloads and identity are equal
  Scenario: displaced reason without rejection evidence stays unknown
  Scenario: different offending file is not equal without reason promotion
  Scenario: different offending table position is not equal
  Scenario: rawPath not contained in its own leaf gives no promotion
  Scenario: skeleton recompute mismatch gives no promotion
  Scenario: absent sidecar is unknown
  Scenario: payload without identityBundleDigest is unknown
  Scenario: tampered identityBundleDigest does not recompute
  Scenario: tampered binding payloadSha256 does not recompute
  Scenario: re-measured anchors keep equal for matching measurement and refute on divergence
  Scenario: subject source change is not equal
  Scenario: claim change is not equal
  Scenario: scope lock change is not equal
  Scenario: toolchain change is not equal
  Scenario: error-kind status flip is not equal
