# Stale-base closure(H) canary — 2026-12-09

Purpose: exercise the merge-group execution-closure subject after the
`runner-pool-acceptance.yml` producer fix (#1159) and the callee-pin rotation
(#1160).

This PR is intentionally based on `ef41100e`, before the #1150 closure
rotation. The queue's tested merge commit `G` therefore contains the rotated
trusted-checker closure while the PR head `H` does not. The producer must
certify `closure(H)`; certifying `closure(G)` would reproduce the #1157
mismatch and fail `proof-reconcile`.

The change is docs-only and does not touch closure members or the
rotation allowlist.