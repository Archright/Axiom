import tools/stale_cert_gate

let staged = @[
  "src/core/staged_module.nim",
  "src/verification/certificates/staged_cert.json"
]

doAssert certInCommitScope("src/core/staged_module.nim",
  "src/verification/certificates/other.json", staged, false)
doAssert certInCommitScope("src/core/other_module.nim",
  "src/verification/certificates/staged_cert.json", staged, false)
doAssert not certInCommitScope("src/core/other_module.nim",
  "src/verification/certificates/other.json", staged, false)
doAssert certInCommitScope("src/core/other_module.nim",
  "src/verification/certificates/other.json", staged, true)

echo "stale-cert gate scope tests PASS"
