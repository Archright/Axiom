# #710 post-promotion dry-run marker (2026-12-07)

No-effect marker for the post-promotion `merge_group` observation of the
SL-09 executed-jobs contract (promotion PR #1091 @ `c18a4905`).

Documentation-only change: the selector's certified no-effect classification
keeps this PR at `mode=none` with `derivedEmpty=true`, so the required
observation is:

- `gateway / select` -> success (decision mode=none, head = 40-hex OID)
- `gateway / gateway-shard` -> `skipped(not_selected)`
- `gateway / candidate-build-arm` -> `skipped(not_selected)`
- `gateway / ci-bootstrap` -> `skipped(not_selected)`
- `gateway / gateway-identity-gate` -> success
- `gateway / proof-reconcile` -> success
- `mint-publish / publish` -> success (exact skip-set identity, DEBT#472)

The observation record is referenced from the completion evidence of issue
#710.