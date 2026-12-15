# publication-integrity 게이트 — 단일 판정 공개 준비성 계약

**Status**: Normative (v1.8, 2026-12-04 — **preflight text-gate parity**: the `pull_request` venue requires `{secret-scan, nlid, script-scan}`; the landing venue remains canonical with all 7 dimensions; v1.7, 2026-12-01 — **tree scope + Migration/Strict + the NLID seventh dimension (issue #359 PR-1)**: the evaluator implements `--mode tree` over the provenance-derived in-scope set with a deterministic tree digest, Migration (findings-identity baseline) and Strict adjudication, and a fail-closed mode matrix; images/PDFs/Git-LFS pointers are declared out-of-scope assets; NLID is the seventh dimension behind the existing `--require-nlid` seam. The production workflow invocation remains `--mode diff` and NLID stays inert until PR-2. v1.6, 2026-11-27 — **license-scan 5-shard expansion + the dead duplicate-path check repaired**: `license-scan-shards` runs `[0..4]` (5-way LPT split), the shard-count assertion and the split's `n` are the same constant, and the cross-shard duplicate-path guard now reads the RAW per-shard reports BEFORE the merge dedup — the previous placement (after `group_by(.path) | map(.[0])`) was unreachable and could never fire (§0.9 theater). A zero-report shard directory now prints the count diagnostic instead of dying inside the command substitution. v1.5, 2026-11-21 — **script-scan sixth landing dimension**: the landing venue runs all six dimensions, preflight remains `{secret-scan}`, and any other event is FAIL. [ADR-0044](../adr/0044-unicode-script-allowlist-admission.md) adds a Unicode Script allowlist over added diff lines without a new required check, App, workflow file, or permanent ruleset structure change. v1.4 = venue split (ADR-0043): `pull_request`=preflight `{secret-scan}` / `merge_group|schedule|workflow_dispatch`=landing, all dimensions / any other event=FAIL; ADR-0043 extended ADR-0032 (a)(b) to this workflow's job layer and amended (e); v1.3 = license-scan shard 3-leg expansion (VS-PI-3) + self-heal local audit scope alignment; v1.2 = staging single-root scan restructuring; v1.1 = 2-shard structuring)
**워크플로**: `.github/workflows/publication-integrity.yml` (required context `publication-integrity`)
**정책 SSOT**:
- `compliance/policy/license-policy.yml` — 허용 라이선스 allowlist + 거부 가족
- `compliance/policy/security-policy.yml` — secret/dependency/sbom 도구 핀 + 판정 시맨틱
- `compliance/policy/provenance-policy.yml` — 기원 클래스 시맨틱
- `compliance/policy/secret-scan-baseline.json` — 감사된 비밀 검출 핑거프린트 baseline
- `compliance/provenance/source-origin.yml` — 전 트랙 파일 경로 기원 선언 (무 catch-all)
- `compliance/provenance/license-attribution.yml` — 감사된 검출 attribution (무 glob catch-all)
- `compliance/policy/script-scan-policy.yml` — Unicode Script allowlist, exact-path i18n exemptions, tool contract, declared limitations

**권한 관계**: 본 게이트의 판정 논리 SSOT 전부가 `config/policy/merge_admission.json`
trustSurface에 등록되어 있다 (v1.20.0) — 정책 약화 PR은 자동 병합이 거부된다
(TRUST_SURFACE_MODIFIED → rotation/운영자 경로).

---

## 1. 게이트가 보장하는 것 (Claim)

공개(public) 전환 시점의 저장소 표면에 대해:

1. **비밀**: 공개 표면 스코프(origin/main + HEAD + 서버 PR refs, 전 이력)의 모든
   gitleaks 검출이 감사된 baseline 핑거프린트에 정확히 일치한다. 신규 핑거프린트 = FAIL.
2. **라이선스·저작권**: 모든 ScanCode 검출 라이선스 원자와 저작권 홀더가
   (a) 경로 선언(source-origin.yml) 또는 (b) 감사 attribution 항목으로 회계된다.
   회계 안 된 검출(거부 가족 포함) = FAIL.
3. **의존성 취약점**: OSV 색인 생태계에서 알려진 취약점 0건 (osv-scanner exit-code 판정).
4. **기원**: 트랙된 모든 파일이 정확히 하나의 기원 클래스로 선언되고, THIRD_PARTY는
   출처+허용 라이선스를, ORIGINAL은 자가 라이선스를 만족한다. 미선언·불일치 = FAIL.
5. **SBOM**: SPDX-2.3 산출물이 비공허(≥1 package/file)로 생성·검증되고 sha256이 기록된다.
6. **Script allowlist (preflight + landing diff, added lines only)**: the PR
   preflight and the landing diff add no Unicode code point whose Unicode Script
   property is outside `{ASCII range, Latin, Greek, Common, Inherited}`, except
   exact-path product i18n exemptions (`data/i18n/ko.json`). The landing venue
   remains the sole canonical verdict.
7. **NLID (seventh dimension; issue #359)**: over the declared in-scope text, prose
   units are classified by a pinned NLID detector (franc-min) and adjudicated by
   `tools/ci/publication_nlid_classify`; a confident non-English unit FAILs. NLID
   runs at both the PR preflight and the landing venue; the landing verdict remains
   canonical. This is a classification over the declared scope, not an
   "English-only proof".

본 게이트는 **침해 부재의 증명**이 아니다 (rightsVerificationLimit — 자동 분석 통과는
권리 검증이 아니다). 계약은 "정책 SSOT와의 기계적 일치"이며, 정책 SSOT 자체는
감사 문서(`docs/evidence/sal10_publication/B1_third_party_inventory.md`,
`B2_copyright_report.md`)에 근거한다.

## 2. 구조와 판정

```
venue = github.event_name   (job-level if — the `steps` context does not exist yet)

pull_request                                → preflight {secret-scan, nlid, script-scan}
merge_group | schedule | workflow_dispatch  → landing   all 6 dimensions + nlid
anything else                               → FAIL (no venue → no verdict)

secret-scan ──────┐  gitleaks 8.30.1 (release pin + sha256 verify)
license-scan ─────┤  scancode-toolkit==32.5.0 + pluggy==1.5.0 (venv pin)
dependency-scan ──┼─→ publication-integrity (aggregator job, needs all + if: !cancelled())
provenance ───────┤  tools/ci/publication_provenance_validator.nim
sbom ─────────────┤  syft v1.57.0 → publication_sbom_eval.nim
script-scan ──────┤  ripgrep 14.1.0 → publication_script_eval.nim (--mode diff|tree)
nlid ─────────────┘  franc-min 6.2.0 → publication_script_eval.nim --dimension nlid
```

- sub-job id = dimension name (secret-scan, license-scan, dependency-scan, provenance, sbom, script-scan).
- license-scan runs internally as `license-scan-shards` (a matrix of 5 legs — the
  scan surface is the HEAD tree blob set minus the ScanCode default-ignored names
  (`ignores_VCS`), split by a **size-greedy deterministic 5-partition**
  (longest-processing-time placement); each leg stages its own file set under a
  root directory named like the workspace basename and scans that ONE directory
  — a single directory argument is the only input form ScanCode handles
  correctly, §5) + `license-scan` (the shard-report merge and adjudication job).
  **Adjudication stays one evaluator over one merged report** — the
  "sub-job id = dimension name" rule is carried by the adjudicating
  `license-scan` job, and the shards are internal execution structure (required
  context, aggregate-job needs, and the dimension report artifact surface are
  unchanged). The shards and the adjudicating job share the **same venue
  condition**: a partial shard set FAILs the merge step's exactly-5 assertion, so
  a half-run has no path to a silent partial pass.
  The shard count is one value in three places (matrix length, the partition's
  awk `-v n=`, the merge assertion `-eq`), and
  `tests/ci/test_publication_shard_merge.nim` pins them as a set. That contract
  is executed, not declared — the same test also runs from a diagnostic step in
  `tests-ci-unit-diagnostic.yml`, outside `make test-unit`, because no CI target
  runs `make test-unit` (AGENTS.md §0.9).
- 종합 job은 `needs.*.result`와 **venue가 요구하는** 차원 보고서 JSON을 **이중** 검증한다
  (`tools/ci/publication_report.nim`, `--venue` 필수).

### 2.1 venue split (v1.4; the landing set gains its sixth dimension in v1.5)

| 요소 | preflight (`pull_request`) | landing (`merge_group`/`schedule`/`workflow_dispatch`) |
|---|---|---|
| Required dimensions | `{secret-scan, nlid, script-scan}` | all 6 dimensions + `nlid` (§3.7) |
| 판정 권위 | **착지 자격 아님** (early-warning) | **착지 자격의 유일 정본** |
| PASS 문구 | `PREFLIGHT PASS — full publication verification is the merge_group venue` | `publication_report: PASS (venue=landing, canonical)` |
| context 이름 | `publication-integrity` (불변) | `publication-integrity` (불변) |

계약 불변식:

1. **종합 job은 어떤 venue에서도 스킵되지 않는다** (`if: !cancelled()`). required
   context는 종합 job id 하나뿐이며, 차원 job은 required context가 **아니다** —
   플랫폼이 skipped required check를 성공으로 보고하는 함정을 구조적으로 차단한다.
2. **venue는 `github.event_name`만으로 결정된다** — job-level `if:` 시점에 `steps`
   context는 존재하지 않는다(현재 job의 이미 실행된 step만 담는다).
3. **미인식 이벤트 = FAIL** (exit 1). venue 부재는 관측 부재가 아니라 **거부된 입력**이다.
4. **비요구 차원의 `success`는 credit이 아니다** — BLOCKER로 처리한다. 워크플로가
   실행하지 않기로 한 검사에 대해 초록을 얻는 경로가 없어야 한다(퇴역·개명 job id 포함).
5. **비요구 차원의 report 공급 = 게이팅 드리프트** — UNKNOWN으로 차단한다. 계약과
   워크플로가 서로 다른 집합을 말하는 상태를 조용히 통과시키지 않는다.
6. **skipped/cancelled 필수 차원 = UNKNOWN(차단)** — 필수 집합에 대해서만 적용된다.
- 판정·exit: PASS=0, FAIL=1, UNKNOWN=2 (폐쇄 집합). UNKNOWN은 항상 차단이며
  결코 통과로 해석되지 않는다 (fail-closed).
- 보고서·SBOM artifact는 `if: always()`로 업로드된다 (NOT-ADMIT도 증거가 남는다).

### 2.2 Why this split is not a weakening of verification

The landing venue runs all seven dimensions unchanged — the meaning, evidence, and
issuer of the landing credential are all invariant. The PR preflight now runs the same
three deterministic text detectors (`secret-scan`, `nlid`, `script-scan`) so a text
defect is visible before enqueue. The remaining four dimensions (license, dependency,
origin, SBOM) stay landing-only; that gap is explicitly accepted (ADR-0032 (b);
ADR-0043 (e') limits the scope of "no job skip" to the admission legs and the
required-context aggregator). The preflight is still an early-warning lane, not a
landing credential.

### 2.3 Preflight text-gate parity (v1.8 amendment)

The re-open condition in ADR-0043 was met by measured landing-only text failures:
#979 required three `merge_group` attempts and #987 required two; both were eventually
fixed by content changes. The `pull_request` required set is therefore
`{secret-scan, nlid, script-scan}`. The landing venue remains all seven dimensions and
the sole canonical verdict. The required context name (`publication-integrity`), the
aggregator job id, the workflow path, the required-check set, the App identity, and the
merge authority are unchanged. The PR runner allocation rises and is measured in the
acceptance record; the 20-job plan cap remains binding and this amendment does not raise
`max_entries_to_build`. Rollback is a contract amendment and requires the same audited
MUST-T2 lane; no `ciEpochId` bump is introduced by this amendment.

## 3. 차원별 판정 시맨틱

### 3.1 secret-scan
- 스코프 = 공개 표면: `origin/main HEAD --glob=refs/remotes/pr/*`
  (security-policy.yml `secretScan.historyScopeLogOpts`) + 현재 트리 dir 스캔.
- 로컬 감사(`tools/ci/publication_self_heal.sh --audit-refs`)도 동일 선언 스코프를
  소비한다(동일 history pass — 격리 클론의 working tree가 HEAD 트리와 동일하므로 별도
  dir leg는 중복이다). 로컬 감사와 CI가 같은 커밋 집합을 스캔한다 (판정 결정성).
  구 폐쇄-PR 정보 lane(`--glob=refs/remotes/pr/* --not ...`)은 폐지한다:
  refs/pull/*/head가 선언 스코프의 positive revision이므로 두 번째 lane은 같은
  커밋 집합을 재계산할 뿐이다 (duplicated-lane anti-pattern — 워크플로의 2026-11-13
  폐지 결정과 동일). `--support-bundle`의 PR-only 열거(`--not` 제외 포함)는
  dereference 티켓 의미론상 유지하며 게이트 판정 lane이 아니다. baseline
  `_meta.historyScope`는 이 선언 스코프를 기록한다.
- 회계 단위 = gitleaks 핑거프린트(`Commit:File:Rule:Line` / `File:Rule:Line`) —
  경로가 아니라 정확한 튜플로 baseline이 고정되므로 baseline에 숨은 경로 안에서
  실제 비밀이 새 핑거프린트로 잡힌다.
- 신규 핑거프린트 = FAIL; 검출이 baseline보다 적으면 정보성(표면 축소).
- baseline 분류는 폐쇄 집합: `synthetic-hash-or-cas-key` / `synthetic-test-fixture` /
  `identifier-false-positive`.

### 3.2 license-scan
- ScanCode 32.5 스키마(`license_detections[].license_expression_spdx`,
  파일별 `detected_license_expression_spdx`)에서 원자를 추출한다
  (AND/OR 복합식 분해, LicenseRef 포함).
- 회계: 원자 ∈ 선언 라이선스 집합(source-origin) **또는** (파일, 원자) attribution.
- 저작권: 검출 홀더의 유의 토큰(≥4자, stopword 제외)이 선언 저작권 필드 또는
  attribution 홀더 문자열과 중첩. 유의 토큰 0개 검출("(c) inc"류)은 noise로
  보고되고 위반이 아니다(회계할 홀더가 없다).
- attribution 분류 폐쇄 집합: `self-license-text` / `documentary-mention` /
  `subject-manifest-record` / `upstream-header` / `spurious-scanner-match`.
  거부 가족(GPL/AGPL/LGPL/CC-BY-NC/CC-BY-ND/SSPL/BUSL/Proprietary) 원자의
  attribution은 `documentary-mention`이어야 한다 (텍스트 언급이지 부여가 아님을
  명시적으로 주장).
- 신규 검출에 attribution 항목이 없으면 FAIL (fail-closed; 항목 추가는 리뷰되는
  가시적 행위다 — 극장 금지 §0.9).
- **shard merge completeness contract**: the merged report's file-path **set**
  == the **expected scannable set** (the `git ls-tree -r -l HEAD` blob set minus
  the ScanCode `ignores_VCS` names — derived exactly like the shard partition, no
  duplicates). Missing or unexpected files FAIL. This is a set comparison, not a
  count comparison, and adjudication does not proceed unless the shard report
  count is exactly 5 (no verdict over a partial scan surface — fail-closed; even
  at zero reports the `expected 5 shard reports, found 0` diagnostic is printed).
- **cross-shard duplicate-path contract (v1.6)**: the duplicate check runs on the
  **raw shard reports, BEFORE the merge jq**. The merge jq dedups `.files` by path
  (`sort_by(.path) | group_by(.path) | map(.[0])`), so a duplicate cannot exist in
  the merged report and a check placed there was unreachable — a dead check
  (measured 2026-11-27). A file emitted by two shards now FAILS: the partition is
  disjoint by construction, so a duplicate is a real split/merge defect.
  `tests/ci/test_publication_shard_merge.nim` pins this path — a fixture in which
  two shards both emit one file (`b.txt`) FAILs, and a valid five-shard set
  passes.
  (v1.1까지의 "`git ls-files` 집합" 기술은 오류였다 — ScanCode가
  `.gitignore`·`.gitattributes`를 어떤 토폴로지에서도 방출하지 않으므로(§5) 그
  기대집합으로는 검사가 항상 FAIL한다.)

### 3.3 dependency-scan
- osv-scanner exit-code 판정 (security-policy.yml `exitCodeAdjudication`):
  0=보고서 파싱(발견→FAIL) / 100=FAIL / 128="No package sources found"=
  완료된 스캔 — PASS with **선언된** 한계(Nim·Lean 생태계는 OSV 색인 없음;
  매 보고서에 기록) / 기타=UNKNOWN 차단.
- ORT Reporter 대체 기록: hosted runner에 JVM이 없어 syft(SBOM)+license-scan이
  동일 역할을 수행한다 — 판정 시맨틱 동일, 문서화된 대체, 검사 영역 삭제 아님.

### 3.4 provenance
- `git ls-files` 전수를 source-origin.yml 선언과 대조:
  커버리지(무 catch-all — 미선언 경로=FAIL) / 다중 일치 규칙 (origin,license)
  전체 일치 / 클래스 시맨틱(THIRD_PARTY: source+허용 라이선스, ORIGINAL: 자가
  라이선스) / `exclude`는 정확 경로만 — 제외 후 재선언 없는 파일은 여전히 구멍=FAIL.

### 3.5 sbom
- syft SPDX-2.3 JSON: 스키마 필드 존재 + 비공허 + 산출물 sha256 기록
  (재현성 주장 — ADR-0037 §5와 동일 의미론).
- **선언된 한계**: syft에 Nim 카탈로거가 없어 nimble.lock 의존성은 파일 항목으로만
  나타난다 (매 보고서에 기록).

### 3.6 script-scan (diff | tree)

- **Exact claim**: a landing diff may add no Unicode code point whose Unicode Script
  property is outside `{ASCII range, Latin, Greek, Common, Inherited}`, except
  exact-path product i18n exemptions (currently only `data/i18n/ko.json`, declared
  with a reason; wildcards are rejected by the policy parser).
- **Not the claim**: "English-only". The following are outside this stage's detection
  and are copied into every report as `declaredLimitations`: Latin-script non-English
  prose (French, Spanish, German); Greek prose (Greek is allowed for mathematical
  notation); Common/Inherited punctuation (U+3002, U+3001, U+30FC, emoji, symbols);
  HTML numeric entities and Unicode escapes (ASCII bytes); images and binaries
  outside the policy's `documentExtensions` (`pdf`, `docx`, `xlsx`, `pptx`, `odt`,
  `ods`, `odp`, `epub`); and PR titles, bodies, issues, reviews, and commit messages.
- **Scope**: added lines only (`scope: added-lines`). Context and removed lines are
  never scanned; a modified existing non-English line emits a new added line and
  FAILS. Inside the non-exempt zone a rename keeps existing debt in place (it adds no
  lines); a rename out of an exempt path is fully rescanned at its destination; a
  rename into an exempt JSON path must still parse as JSON.
- **Tree scope (`--mode tree`, issue #359 PR-1)**: enumerate `git ls-tree -r -l <head>`
  blobs, derive the in-scope set from `compliance/provenance/source-origin.yml`
  (`ORIGINAL` minus `THIRD_PARTY` and declared assets), read each blob once, decode once
  when decoding is enabled, and judge the whole tree. A path in no provenance class is
  UNKNOWN; a submodule/gitlink in the tree is UNKNOWN. The report binds
  `binding.treeSha` (the git tree) and `binding.treeDigestSha256` = sha256 over the
  sorted `path NUL blob-oid NUL sha256(decodedContent) LF` tuples; the aggregator
  requires both for a tree-mode report. **Migration** compares a findings-identity
  (content-digest) multiset per path to `--baseline`: a new/changed identity FAILs, a
  resolved identity is allowed, and a missing baseline / non-ancestor `originCommit` /
  detector-pin mismatch is UNKNOWN. **Strict** takes no baseline (a supplied baseline is
  UNKNOWN), any finding FAILs, per-unit UNKNOWN blocks, and UNKNOWN outranks FAIL. The
  production workflow still invokes only `--mode diff` in this PR.
- **Declared out-of-scope assets (issue #359 decision 2)**: images, declared document
  formats (`documentExtensions`), and Git-LFS pointer blobs are assets, not prose. A
  pointer blob is skipped, never scanned as prose; no OCR is performed.
- **Verdicts**: PASS / FAIL / UNKNOWN (closed set); exit 0 / 1 / 2. UNKNOWN is always
  blocking and never a pass.
- **Fail-closed UNKNOWN**: invalid UTF-8 (the evaluator validates strictly because
  ripgrep silently drops invalid bytes), submodule/gitlink changes, binary files with
  a `documentExtensions` extension, quoted or ambiguous paths, copy headers, an
  exempt path that is not tracked, missing or version-mismatched tools, git below the
  policy floor, unreadable base/head, a base that is not an ancestor of head, a
  merge-base that differs from the declared base, upstream-read failures, and policy
  parse errors.
- **Tool binding**: ripgrep 14.1.0. The workflow pins the release tarball by sha256
  (`f84757b07f425fe5cf11d87df6644691c644a5cd2348a2c670894272999d3ba7`) and verifies it
  before extraction. The evaluator checks `rg --version` against the policy and records
  the observed binary sha256 — the musl release artifact is
  `c2feed7a376d3754958fa6235a6ef88a74bcabc9b0cfccacbd48939b5f87860d`; a local distro
  build is recorded, not pinned, because the report binds the run's actual binary. Git
  floor 2.40.0 (reference environment 2.43.0). The detector is
  `[^\x00-\x7F\p{Latin}\p{Greek}\p{Common}\p{Inherited}]`, evaluated by the default
  ripgrep engine (Unicode 15.0) over the collected added lines. The report binds the
  policy sha256, tool/git versions, base/head/merge-base SHAs, and a sha256 of the diff
  text.
- **Existing four-point wiring**: the aggregator consumes the dimension through the
  same four points as every other dimension — `needs.script-scan.result` (a skipped or
  cancelled result is UNKNOWN), `--job script-scan=<result>`, `--report
  script-scan=<report.json>`, and `--policy-file
  compliance/policy/script-scan-policy.yml`. The job runs at both the preflight and
  landing venues; a `success` result for a dimension the venue does not require is a
  BLOCKER (§2.1 invariant 4). The required context name, job id, and workflow path
  are unchanged (ADR-0044).
- **Baseline and base selection**: `baselineCommit
  db0e977f6219d33dcfc91be1f9e238a72f2dd53b` is the evaluator's default base and the
  measurement origin that freezes the pre-existing corpus — never a permanent
  exemption list. The workflow passes an explicit base per venue (the merge-queue base
  on `merge_group`; the PR base on `pull_request`; `HEAD~1` on
  `schedule`/`workflow_dispatch`), so a preflight run judges that PR's change set and
  a landing run judges that landing's change set. The report binds `baseSha`, `headSha`,
  `mergeBaseSha`, the policy `baselineCommit`, and a sha256 of the diff text; the
  aggregator rejects a `script-scan` report that lacks a bound commit (UNKNOWN) or
  binds a commit other than the gate head (BLOCKER).

### 3.7 nlid (seventh dimension; issue #359)

- Prose units (paragraph blocks) of the in-scope text are classified by the pinned
  franc-min detector (an external Node process at the I/O boundary) and adjudicated by
  the pure `tools/ci/publication_nlid_classify`. A confident non-English unit is a
  finding.
- A per-unit UNKNOWN is reported separately and is **non-blocking under Migration** and
  **blocking under Strict** (`docs/spec/english_only_policy.md` §10; decision 1). The
  criterion counters (`nonEnglish`, `unknown`, `belowConfidenceFloor`, `disallowedScript`,
  `koreanLocaleAssets`) are reported separately and never summed.
- The dimension is activated by the aggregator's `--require-nlid` seam, which the
  workflow passes on every venue; preflight requires `nlid` and the landing verdict is
  the seven-dimension judgment. Its
  report commit binding is enforced exactly like `script-scan`'s; a tree-mode NLID report
  additionally binds `treeSha`/`treeDigestSha256`.

## 4. 기존 required checks와의 직교성 (공백·중복 매트릭스)

| 검사 | 담당 | publication-integrity와의 중복 |
|---|---|---|
| admission-check | 인증 연속성·주체 무결성 (Pass 2.9x) | 0 — 판정 대상이 증거 체인이지 공개 표면 콘텐츠가 아님 |
| bsec-integrity | 외부 subject 저장소 빌드 무결성 재현 | 0 — 대상이 status-im subject지 본 저장소 트리가 아님 |
| debt-registry-gate (retired N+14) | historical theater-registry check; not a current required check | N/A — retired; no longer in the 6-context ruleset |
| generation-acceptance | 정책·검증 세대 승격 (GPA L1-L4) | 0 — 세대 적합성이지 게이트 산출물이 아님 |
| axiom-operational-slice | 제품 수직 슬라이스 종단 (prove + Lean 재생) | 0 — 검증 파이프라인 동작성, 배포 콘텐츠 무결성 아님 |
| **publication-integrity** | **Publication readiness: secrets, licenses, origin, dependencies, SBOM, Unicode Script allowlist, NLID** | New — an area none of the five checks above judges |

Gap evidence: in the 2026-11-09 local full measurement, before this gate existed, the
state was: (secrets) 1,978 detections with no audited baseline; (licenses) 45 files
with unaccounted detections; (origin) 6,548 undeclared files; (SBOM) no artifact — no
existing check blocked any of these. The gate closes that gap; its landing venue now
runs six dimensions by default (NLID is the seventh behind the `--require-nlid` seam),
with the script allowlist scoped to added diff lines (§3.6) and a tree mode available to
the evaluator (not yet invoked by the workflow).

## 5. 도구 능력 매트릭스와 선언된 한계

| 도구 | 핀 | 능력 | 선언된 한계 |
|---|---|---|---|
| gitleaks | 8.30.1 (tarball sha256 검증) | 전 이력+트리 정규식 탐지, 핑거프린트 | 정규식 탐지의 본질적 한계 — baseline 분류는 감사 근거(B2) |
| ScanCode | 32.5.0 + pluggy 1.5.0 (venv) | 라이선스 텍스트·저작권 행 탐지 | 텍스트 패턴 매칭 — 언급/부여 구분 불가 → attribution 기록이 감사 결론의 SSOT |
| osv-scanner | v2.7.1 (binary sha256 검증) | OSV 색인 생태계 취약점 | Nim/Lean 색인 부재 (매 보고서 기록) |
| syft | v1.57.0 (tarball sha256 검증) | SPDX-2.3 SBOM 생성 | Nim 카탈로거 부재 (매 보고서 기록) |
| ripgrep | 14.1.0 (`--version` + binary sha256) | Unicode Script allowlist over added diff lines (diff) or in-scope tree blobs (tree) | Script property only — Latin-script non-English prose, Greek prose, and Common/Inherited punctuation pass (§3.6) |
| franc-min | 6.2.0 (pinned NLID detector, ADR-0050 §c) | Per-unit natural-language classification (nlid) | Short/ambiguous units are UNKNOWN, never PASS; Latin-script languages can be confused (declared limits §3.7) |
| publication_* 평가기 | 동일 커밋 소스 (trustSurface 보호) | 판정은 전부 Nim 평가기가 수행 (워크플로 bash는 판정하지 않는다) | — |

툴체인 quirk 기록 (측정 2026-11-09): pluggy 1.7이 ScanCode 32.5의 플러그인
로더를 깨뜨린다(동반 핀 필수); ScanCode 32.5는 legacy `licenses` 키가 없는
신스키마를 출력한다; gitleaks `--log-opts` 문자열은 셸 전개 없이 git log에
전달된다(`--glob=refs/remotes/pr/*` 사용); syft는 `-o spdx-json=<path>`/stdout
리다이렉션으로 쓴다(`--output-file` 미지원). GitHub Actions `run:` 스텝은 기본
`bash -e`로 실행된다 — 스텝 내 `set -uo pipefail`은 상속된 errexit을 끄지
못하므로, 0이 아닌 exit code를 **판정 입력으로 캡처**하는 스텝은 `|| code=$?`
형태로만 캡처할 수 있다(裸 커맨드 라인 + `code=$?`는 캡처 전에 스텝 자체가
실패한다 — osv-scanner exit 128 실패 재현, PR #45 첫 CI 라운드 2026-11-09).
`actions/download-artifact`의 `pattern`은 **artifact명**만 매칭한다 — SBOM 차원은
Capsule 입력 묶음 artifact `publication-sbom-spdx-json`(sbom.json + report_sbom.json)에
보고서를 실어 올리므로 `publication-report-*` 글로브에 매칭되지 않는다. 명시적
name 지정 다운로드 없이는 종합 잡이 report_sbom.json을 MISSING으로 읽어 verdict가
UNKNOWN(fail-closed)으로 강등된다 (run 42602859044 job 129124683461, 2026-11-09
실측). 종합 잡은 `publication-sbom-spdx-json`을 별도 스텝으로 명시 다운로드하며,
`continue-on-error`로 차원 잡이 업로드 전 실패한 경우에도 MISSING→UNKNOWN 의미론을
유지한다.

툴체인 quirk 기록 (J1 실측 2026-11-10, 로컬 — pi-shard epoch, `workstream/pi-license-shard`
HEAD 8ab6b83b, scancode 32.5.0+pluggy 1.5.0; 전문 측정:
`data/ci_optimization/pi_shard_j1_2026-11-10/`): ScanCode의 **경로 방출은 입력 형태에
따라 3종**이다 — `.`-스캔과 **다중(≥2) 파일 인자 목록** 스캔은 모두
`<cwd-basename>/<repo-rel>` 경로를 방출하며, 다중 파일 인자 목록 스캔은 `.`-스캔과
동일하게 **디렉터리 인벤토리 전체**(실측 650엔트리)를 방출한다(단일 파일 인자는 裸
basename `MIT.txt` 방출·디렉터리 0, 디렉터리 인자는 인자 문자열을 루트로 방출 — 예:
`LICENSES/` → `LICENSES/<rel>`). `filesScanned`(=`files.len`, publication_license_eval.nim:396)
는 디렉터리 엔트리를 포함하나 판정 루프는 `type=="file"`만 소비한다(라인 310-312) —
메트릭 차이는 판정 입력이 아니다. 단, 각 shard 보고서가 디렉터리 인벤토리 전체를
방출하므로 jq concat 병합은 디렉터리 엔트리를 **중복**시킨다(실측 650×2).
다중(≥2) 파일 인자 목록은 내부적으로 "공통접두어 루트(`.`)+인자를 `--include` 패턴으로
변환"으로 처리된다(scancode-toolkit 32.5.0 `scancode/cli.py:616-649`): include 매칭
(`commoncode/fileset.py:101-148`)에서 슬래시 없는 패턴(루트 레벨 파일명)은 경로
**세그먼트**에 fnmatch 매칭되어 임의 깊이의 동일 basename에 적중하고(실측: `README.md`
인자가 트리 내 13개 README.md에 적중), 슬래시 있는 패턴(서브디렉터리 경로)은 전체
리소스 경로 `<cwd-basename>/<path>`에 매칭되어 **접두어 불일치로 전부 조용히
탈락한다(exit 0)** — 실측: 서브디렉터리 파일 인자 4개 → 0파일 스캔. shard 1건 분량의
파일 목록(~162KB)은 xargs 기본 명령 버퍼(131,072바이트)를 초과해 scancode를 2회
실행하며(커널 ARG_MAX 2,097,152바이트와 무관), 후속 실행의 `--json-pp` 출력이 이전
실행을 덮어쓴다(실측 분할 2515+773 / 2510+778 인자, 실행당 스캔 파일 33+2 / 13+1 —
include 매칭 시뮬레이션 예측과 정확 일치). `commoncode/ignore.py`의 `ignores_VCS`가
`.gitignore`·`.gitattributes`를 기본 무시한다("Git config artifact") — 어떤 스캔
토폴로지에서도 파일 엔트리로 방출되지 않는다(실측: tracked 6576 중 8개, `.`-스캔과
live 전체 스캔 보고서 동일 갭). 이 퀴크들의 파생 결과(shard 집합 완전성 FAIL·J1
판정)는 [epoch_record_pi_shard_2026-11-10.md](../evidence/epoch_record_pi_shard_2026-11-10.md)
§4.6에 기록한다.

스테이징 단일 루트 스캔 토폴로지 근거 (재구성 실측 2026-11-10,
[epoch_record_pi_shard_2026-11-10.md](../evidence/epoch_record_pi_shard_2026-11-10.md)
§2.6·§4.7): ① **단일 디렉터리 인자 스캔은 인자 문자열이 루트가 된다** — 루트
레벨·서브디렉터리 파일 전부가 `<인자>/<rel>`로 방출된다(실측). 위 다중 파일 인자
include 변환 결함을 우회하는 유일한 올바른 입력 형태여서, 각 shard는 자기 파일
집합을 **작업공간 basename(PFX)과 동일명의 루트 디렉터리에 스테이징**하고 그
디렉터리 하나를 스캔한다 — 방출 경로 `<PFX>/<rel>`이 frozen 단일 스캔(`.` →
`<cwd-basename>/<rel>`)과 **동일 형식**이므로 접두어 제거·병합·판정이 그대로
성립한다. ② `ignores_VCS` 정확한 이름 목록(commoncode/ignore.py 157-175행,
Codebase walk의 skip_ignored가 적용): 평문 이름 `.bzr` `.bzrignore` `.git`
`.gitignore` `.gitattributes` `.hg` `.hgignore` `.repo` `.svn` `.svnignore`
`.tfignore` `vssver.scc` `CVS` `.cvsignore`(임의 깊이의 basename에 소문자 비교
매칭)와 경로 패턴 `*/_MTN` `*/_darcs` `*/{arch}`(VCS 메타데이터 디렉터리용).
shard 분할·완전성 기대집합 유도는 평문 이름을 미러링한다(경로 패턴은 본 트리에
해당 경로 0건 — 실측). ③ 스테이징 토폴로지에서 각 shard 보고서는 **자기 스테이징
트리의 디렉터리만** 방출한다(전체 인벤토리가 아님) — 양 레그가 공유하는 디렉터리가
각각 방출되므로 병합 jq는 경로 기준 dedup(`sort_by(.path)` 뒤 `group_by(.path) |
map(.[0])`)으로 단일 스캔의 유니크 형태를 복원한다. 파일 엔트리는 분할상 disjoint라
dedup 대상이 아니며, 병합 후 파일 중복 경로 검사는 여전히 fail-closed다.
(v1.6 correction: that placement is unreachable — the post-merge report cannot hold a
duplicate path because the merge jq dedups by it. The file duplicate-path check now
runs on the **raw shard reports, before the merge jq**: `jq -r '.files[] |
select(.type=="file") | .path'` over every shard report, workspace-basename prefix
stripped, `LC_ALL=C sort | uniq -d`, non-empty → FAIL. See §3.2 and DEBT#573.)
④ "VCS 이름 파일만 담긴 디렉터리"(예: `.gitignore`만 트래킹된 디렉터리)는 스테이징에
부재할 수 있다(그 파일은 분할에서 이미 제외됨) — 완전성 검사는 **파일 집합**
기준이므로 무영향이다(디렉터리 엔트리 수는 판정 입력이 아니다).

## 6. UNKNOWN 규칙 (폐쇄)

UNKNOWN은 "아직 판정되지 않음"이며 항상 차단이다: 도구 다운로드/설치/실행 실패,
보고서 부재·파손, 파싱 불가 정책, 매핑 안 된 exit code, 스킵/취소된 sub-job,
missing artifact. 종합 verdict는 `unresolvedUnknownCount > 0`이면 PASS일 수 없다.

## 7. 활성화·착지 기록

1. **본 PR** (워크플로+평가기+정책+미러, merge_admission v1.20.0): trustSurface
   hit → rotation/운영자 수동 병합 경로 (v1.16.0 bootstrap 조항).
2. **ruleset PUT** (활성화): 큐 비움 확인 → ruleset "main" required_status_checks에
   `publication-integrity` context 추가 → readback 6 contexts × integration_id 15368 →
   드리프트 모니터 GREEN. 정책↔ruleset 사이의 일시적 드리프트 창은 같은 UTC 일
   내에 닫는다 (activation manifest에 기록).
3. **workflowIdObservation 등록**: 착지 후 `gh api .../actions/workflows` readback으로
   follow-up 커밋에서 채운다 (v1.7.0/v1.16.1 관례; merge_cli는 이미 (job, path)로 유효).
4. **음성 제어** (별도 브랜치·PR, 미병합 close): ①무효 가짜 secret ②GPL-3.0 전문
   파일 ③source-origin 규칙 밖 신규 파일 — 각각 publication-integrity FAILURE +
   mergeStateStatus BLOCKED 관측.
5. **실운영 병합**: 유효 소변경 PR이 6/6 required checks 통과 후 GitHub native MERGE.
6. **Capsule**: workflow_dispatch 전체 게이트 재실행 — 공개 대상 SHA == 검증 SHA
   강제, SBOM+sha256·차원별 보고서·종합 보고서 묶음 artifact.

## 8. 개정 규칙

- 정책 파일(allowlist/baseline/attribution)의 모든 변경은 PR 리뷰를 타며
  trustSurface에 의해 자동 병합이 거부된다. "스캔을 통과시키기 위한" 규칙 약화는
  극장(§0.9)으로 등록 대상이며 작업 실패다.
- 도구 핀·판정 시맨틱 변경은 본 스펙 개정과 같은 커밋에서 일어난다.

**Erratum (2026-12-15, English)**: the "6/6 required checks" in section 7 step 5 is historical. The live context count is 7 (six Actions plus `admission-check`) since the 2026-12-08 promotion of `verify-trusted-writer-set`; `config/policy/merge_admission.json` is v1.28.2. The gate's own structure, stages, and landing semantics are unchanged.
