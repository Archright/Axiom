# Selected+EMPTY admission observation (2026-12-08)

## Scope

This record captures the first real merge-queue admission of the ADR-0025
Amendment G selected+EMPTY scope after the checker rotation and the mint
pagination fix. It covers:

- #1130 (`fix/selected-empty-checker-2026-12-08`) at merge commit
  `2cf0710e30deb188aaefaf0fd0ad7ef3185f590f`;
- #1135 (`test/selected-empty-checker-contract-2026-12-08`) at merge commit
  `41ea4f86d1a56935a9e112d77ab9b39c489162a7`;
- #1136 (`test/ir-scope-regression-guards-2026-12-08`) at merge commit
  `0f243d04176eaeac18328831d09230078746a238`.

It makes no claim about required-CI execution of the restored IR guards; see
the guard-execution gap below.

## Preconditions landed

| PR | Merge commit | Role |
|---|---|---|
| #1132 | `304f67fe6ae5c8f963bdac836100af9d11c2ad82` | pagination-independent mint witness lookups |
| #1134 | `4eb5219448c8ea4fed74733945c6cb64cabfb96d` | certificate-mint callee pin rotation to `304f67fe` |
| #1129 | `f51a009d` | ADR-0025 Amendment G |

#1130's first merge-group attempt (`48106960152`, head `6a5bcfa4`) failed at
`mint-publish / publish`: the witness was artifact #31 and the old callee's
unpaginated list reported it absent. #1132 + #1134 removed that blocker.

## #1130 full merge group

| Field | Value |
|---|---|
| Run | [48133903917](https://github.com/Archright/Axiom/actions/runs/48133903917) |
| Head | `2cf0710e30deb188aaefaf0fd0ad7ef3185f590f` |
| Selection | full (checker rotation) |
| `mint-prepare / prepare` | success |
| `mint-publish / publish` | success |
| Gateway identity / proof / 8 shards | success |
| Admission / verdict | success |
| Merged | `2026-12-08T18:56:09Z` |

This run exercised the pagination path on a run with more than 30 artifacts
and passed both mint stages.

## #1135 selected+EMPTY merge group

| Field | Value |
|---|---|
| Run | [48138525277](https://github.com/Archright/Axiom/actions/runs/48138525277) |
| Head | `41ea4f86d1a56935a9e112d77ab9b39c489162a7` |
| Selection | `mode=selected`, `selectedWorkUnits=[W1]`, `executableWorkUnits=[]` |
| Gateway scope | `gatewayTestScope=EMPTY`, `shards=[]`, `ciBootstrap=false`, `landingPolicyFloor=false`, `derivedEmpty=true` |
| Gateway jobs | `select`, `sl09-scope`, `gateway-identity-gate`, `proof-reconcile` success; `candidate-build-arm`, `ci-bootstrap`, `gateway-shard` skipped |
| Admission / verdict | success |
| Artifacts | 10 (no pagination path claimed) |
| Merged | `2026-12-08T19:15:09Z` |

The `ci-select-decision` artifact records `base=2cf0710e`, `head=41ea4f86`,
`certainty=CERTAIN`, `planStatus=VALID`, and `derivedEmpty=true`.

## #1136 selected+EMPTY merge group

| Field | Value |
|---|---|
| Run | [48139859108](https://github.com/Archright/Axiom/actions/runs/48139859108) |
| Head | `0f243d04176eaeac18328831d09230078746a238` |
| Selection | `mode=selected`, `selectedWorkUnits=[W1,W4]`, `executableWorkUnits=[]` |
| Gateway scope | `gatewayTestScope=EMPTY`, `shards=[]`, `ciBootstrap=false`, `landingPolicyFloor=false`, `derivedEmpty=true` |
| Gateway jobs | same success/skip shape as #1135 |
| Admission / verdict | success |
| Artifacts | 10 (no pagination path claimed) |
| Merged | `2026-12-08T19:22:05Z` |

The `ci-select-decision` artifact records `base=41ea4f86`, `head=0f243d04`,
`certainty=CERTAIN`, `planStatus=VALID`, and `derivedEmpty=true`.

## Guard-execution gap

The four IR guards restored by #1136 are not made required-CI-blocking by this
observation:

- `make test-fast` is local-only;
- `tests-ci-unit-diagnostic` is non-blocking;
- `admission-check.yml` runs only the selected `test-fast-one` targets;
- the selected+EMPTY merge group proves the selector/checker path, not guard
  execution.

Local evidence for #1136: `make test-fast-one
T=tests/unit/ir_precompute_scope_test.nim` reported 11/11 OK. No CI execution
of those four guards is claimed.

## Conclusion

Within the observed scope, the real merge queue admits selector-derived
selected+EMPTY scope and the full checker rotation merge group passes both mint
stages after the #1132/#1134 activation. The main tip after #1136 is
`0f243d04176eaeac18328831d09230078746a238`.