# Certificate / Asset Lifecycle Contracts — 공통 Invariant

> **SSOT 문서** — 이 문서는 Canonical State / Verification State / Transient Artifact /
> Audit Metadata / Promotion 의 권한 경계를 고정한다. 이 문서의 계약을 위반하는 변경은
> architecture principle breach로 간주된다. (AGENTS.md §0 원칙과 동일 등급)

## 배경

목표는 개별 DEBT를 임시로 닫는 것이 아니라, 각 상태 도메인의 **의미와 권한을 분리**하여
결정론성(determinism)과 soundness를 **구조적으로** 보장하는 것이다.

핵심 원칙: *"결정론적이어야 하는 것은 Canonical Semantic State이고, 불변이어야 하는 것은
Verification Evidence이며, Proof Result는 Bounded/Unbounded를 구조적으로 구분해야 하고,
Audit 시간 정보는 별도의 lifecycle을 가져야 하며, 각 domain의 canonical mutation은
독립된 Promotion Boundary를 통해서만 허용한다."*

## 0. 공통 Invariant (6개)

| # | Invariant | 정의 |
|---|-----------|------|
| 1 | **Canonical semantic state** | Git-tracked SSOT. 결정론적. 임의 generator가 직접 수정하지 않음. 명시적 promotion만 mutation authority. |
| 2 | **Transient artifact** | build-local evidence/cache. canonical SSOT가 아님. 필요 시 GC 대상. stale gate 대상 여부는 lifecycle 계약으로 별도 결정. |
| 3 | **Verification state** | `Proven(Unbounded)` / `BoundedEvidence(depth=K)` / `Refuted` / `Inconclusive`를 구분. **bounded ≠ unbounded.** |
| 4 | **Audit/provenance** | timestamp, commit hash 등 허용. semantic state와 분리. 결정론성 비교에서는 **semantic state만** 비교. |
| 5 | **Promotion** | `generate → validate → inspect → authorize → atomic promote`. canonical write authority를 하나로 제한. |
| 6 | **Verification = Verdict × Scope × Provenance** | 3축 직교. K(depth)는 evidence metadata(Provenance)이며 Scope에 중첩하지 않음. |

## 1. Verification 이중축 모델

```
                  Verification
                       │
          ┌────────────┼────────────┐
          ▼            ▼            ▼
       Verdict       Scope      Provenance
          │            │            │
       Proved      Unbounded      CHC/Lean
       Refuted     Bounded        BMC/...
       Inconcl.                  evidence
```

- **Verdict** × **Scope** × **Provenance** 는 직교한다.
- `vsProved`는 "증명 성공" verdict이다. bounded/unbounded는 `proofScope`가 결정한다.
- `K`(depth)는 **semantic contract가 아니라 evidence metadata(Provenance)** 이다.
  - `stepBound`/`loopBound`/`depthK`는 solver 설정·증명 절차 제어에만 사용되며,
    검증 판정(soundness)에 소비되지 않는다 (`ir_pipeline_runner.nim:634-636`).
  - 따라서 `ProofScope`는 `{psUnbounded, psBounded}` 순수 enum이고, depth를 중첩하지 않는다.

## 2. Proof Status → VKD Predicate 격리

```
VerificationResult
        │
        ▼
   Query helper (SSOT 독립)
        ├── isProved()
        ├── isUnboundedProved()
        └── isBoundedProved()
        │
        ▼
   VKD policy (별도 정책 계층)
        └── isGenuineKernel()
```

- **`verification_result_types.nim` (SSOT)**: `isProved` / `isUnboundedProved` /
  `isBoundedProved` — 유일한 scope 축, policy 아님.
- **VKD policy (별도 모듈)**: `isGenuineKernel(f, r) = isKernel(f) ∧ isUnboundedProved(r)`.

### Query helper 의미

| Helper | 조건 |
|--------|------|
| `isProved()` | `status == vsProved` |
| `isUnboundedProved()` | `status == vsProved ∧ proofScope == psUnbounded` |
| `isBoundedProved()` | `status == vsProved ∧ proofScope == psBounded` |
| `isGenuineKernel()` | `axiom(f) ∧ pure(f) ∧ isUnboundedProved(r)` |

### vsProved raw comparison prohibition

- **`status == vsProved` is forbidden in proof-authoritative decision logic** (anti-theater rule S3).
- The only exception is the helper function bodies in `verification_result_types.nim` (SSOT).
- All consumers must use `isProved()`, `isUnboundedProved()`, or `isBoundedProved()` — never raw `status == vsProved`.
- This prevents proof-authoritative decisions that bypass scope awareness (bounded vs unbounded).
- Enforced by `anti_theater_gate` rule S3: detects `status == vsProved` / `.status == vsProved` in added lines of src/ and tools/ .nim files except `verification_result_types.nim` (helper SSOT) and `anti_theater_gate.nim` (self-reference).

### VKD 수치

- `genuineKernel` = `axiom ∧ pure ∧ status==Proved ∧ proofScope==Unbounded`.
- CHC → Proved+Unbounded → **count**.
- BMC → Proved+Bounded → **don't count**.
- 측정값(2026-11-20): `baseline.json`의 `vkdFixed4` = `0/40` (`"0.0000"`; `verifiedFunctions=0`, `kernelTotal=40`) — canonical `metrics.vkd`도 `0/23` (`vksTotal=23`).

## 3. Construction & Deserialization 경계

- **Internal construction** (factory): `scope: ProofScope`는 **compile-time mandatory argument**.
  기본값 없음 → 누락 시 컴파일 실패 (type-level invariant).
- **External input** (미래 대비): scope 누락 시 `deriveVerdict`의 기존
  `vsInconclusive + rkNone → rkEvidenceRejected` 코어스로 fail-closed 처리.
  `rkMissingScope`는 신설하지 않는다 (현재 외부 deserialization 경로 부재, YAGNI).
- **Consumer Breath**: 소비자는 raw `status == vsProved` 대신 **semantic requirement에 맞는 helper**를
  사용해야 한다. bounded 결과를 unbounded로 취급하는 consumer blindness 금지.

## 4. Asset Promotion (Canonical mutation authority)

```
Canonical C  +  Staging S  +  PromotionIntent I
        ↓
   semantic Δ = diff(C, S)
        ↓
   Δ == I ?          (intent가 선언한 add/modify와 Δ 일치)
        ↓
   policy validate   (allowed: expected add/mod; forbidden: unexpected del/schema/identity)
        ↓
   authorize → atomic replace
```

- **AssetPromotionBoundary ≠ CertificatePromotionBoundary** (도메인 경계 유지).
- generator가 canonical을 직접 수정할 수 없다 — 항상 staging을 거쳐 Intent Delta 검증.
- write를 수동으로 막는 write-guard에 예외를 추가하지 않는다 (구조적 강제).

## 5. Certificate Lifecycle

- **Canonical-only stale gate 유지**: `stale_cert_gate`는 canonical SSOT consistency만 책임.
  transient cert를 같은 gate에 강제로 넣지 않는다.
- **transient cert = immutable evidence**: 225개 transient cert는 proof evidence이며
  (`winningStrategy: lean-replay`, `verificationTier: lean-verified`),
  개별 파일에 `lifecycleStage`를 주입하지 않는다. lifecycle은 path/manifest로 표현한다.
- **GC는 별도 lifecycle 정책**: `ax clean --transient` 같은 전용 운영으로 분리한다.
- **`verifyCertificateClosure` 이중 root 규칙**: source-staleness leg는 `projectRoot`
  오버라이드가 주어지면 그 root의 모듈 바이트를 읽는다(외부 subject cert —
  `ax cert verify --project <subjectRoot> <path>`가 공식 진입점). 저널 leg
  (`trustCommitId` 해석)는 항상 AXIOM 제품 repo root의 `data/trusted/journal/`에서
  해석한다 — 저널은 제품의 소유 산출물이고 subject 모듈 바이트와 root를 공유하지 않는다.

## 6. Metadata: semantic / audit 분리

- **semantic state**: `baseline.json`의 `timestamp`(SHA-256 내용 해시) — 결정론적 semantic.
- **audit metadata**: ISO 8601 timestamp (`generatedAt`/`lastSeen`/`firstSeen`/`updated_at`) —
  semantic state에서 분리해 audit artifact로 이동. 결정론성 비교에서 제외.
- `idempotentWrite`/comparison-exclusion(`build_metadata_generator.nim:236-250`)은
  **보조 구현 기법** — 기본 설계 원칙이 아니다.

## 7. Reference Vault = Deterministic Materialized Projection (`ax cert reconcile`)

> **역할**: Reference Vault는 Canonical Proof/Evidence의 **결정론적 materialized view**다.
> 사람이 curate하는 저장소가 아니다. `src/verification/certificates/`의 reference
> certificate는 항상 `CurrentCanonicalEvidence`로부터 재계산되어야 한다.

### 7.1 상태 모델 재확정 (§0 invariant #1 개정)

§0 invariant #1("명시적 promotion만 mutation authority")은 유지되되,
`ReferenceVault`의 정의를 재확정한다:

| 구분 | 내용 |
|------|------|
| **AUTHORITATIVE** | source, proof obligations, execution evidence (TrustCommit journal — `provenance_contract_v3.md` ratify: "Journal = ledger, Certificate = projection"), toolchain identity, solver/kernel 결과 |
| **DERIVED** (materialized view) | reference certificates (`src/verification/certificates/`), VKD baseline, reports, indexes |

**핵심 불변식**: `ReferenceVault == Materialize(CurrentCanonicalEvidence)` —
같은 source + 같은 toolchain + 같은 evidence + 같은 policy → 항상 동일한
byte-level reference vault 표현. Reference certificate에 문제가 생기면
"certificate을 고친다"가 아니라 **"evidence를 재계산하고 projection을 다시 materialize한다"**.

### 7.2 현재 gap (검증 완료)

- reference vault에 새/갱신 `.json`을 쓰는 유일 경로는 `reissueReference`
  (`src/verification/cert_promotion.nim:546`)의 status 재분류뿐 —
  `sourceHash`/`irHash` 재계산 없음.
- `ax vkd sync`는 runtime canonical/transient에만 기록 (orphan step은 의도적으로
  non-destructive, ADR-0012). `tools/rebuild_assets.nim:42`는 `writeCertificates`를
  호출하나 대상이 `build/certificates`(transient)이고 `promotionActive`를 설정하지 않음.
- 따라서 **"source 변경 → reference cert 재생성 → commit"** 상태 전이 그래프에
  한 단계가 제품 프리미티브로 존재하지 않는다. `stale_cert_gate`가 포착한 것이
  정확히 이 단절이다.

### 7.3 새 프리미티브: `ax cert reconcile`

certificate lifecycle 소속. VKD는 projection/metric layer로 유지한다.
`ax vkd reconcile-reference`로 명명하지 않는다.

| 플래그 | 동작 |
|--------|------|
| `--check` | 현재 canonical evidence로부터 기대 reference projection을 결정론적으로 계산하여 tracked vault와 diff(ADDED/UPDATED/REMOVED/UNCHANGED). 파일 불변. drift 시 non-zero exit. (Terraform plan / generator-checker 분리와 동일 구조) |
| `--apply` | 동일 알고리즘 + 원자적 materialization: collect evidence → validate → compute expected vault → diff → write temp vault → fsync/validate → atomic replace → re-read → digest equality 확인 후에만 성공 |

- push CI는 `--check`만, 로컬 개발은 `--apply` (기존 VKD SOP의 generator/checker 분리 원칙 확장).

### 7.4 승격 predicate (reference vault 진입 조건 — 전부 만족해야 함)

```
sourceHash == currentSourceHash ∧ evidence 구조적 유효 ∧ proof/evidence provenance 존재
∧ 주장 status에 상응하는 solver/kernel invocation 유효 ∧ toolchain identity 기록
∧ 인증서 schema canonical (RFC 8785) ∧ obligation이 현재 proof universe에 존재
```

### 7.5 제거 의미론

사람이 무엇을 지울지 판단하는 destructive cleanup이 아니라, 현재 canonical state로
투영했을 때 존재할 수 없는 artifact만 algorithm이 제거하는 **deterministic materialization**.
ADR-0012의 non-destructive 원칙과 충돌하지 않는다 — reconcile은 prove에 절대 자동
포함되지 않는 별도 명시적 명령이다.

### 7.6 결정론성 근거 (byte-stable materialization 보장)

Ed25519 서명 RFC 8032 결정론적 (`src/infrastructure/certificate_attestation.nim:239`,
상수 seed 유도 key), 인증서 작성 경로에 wall-clock timestamp 없음,
RFC 8785 canonical JSON 직렬화, 모든 hash는 내용 유도
(`sourceHash`/`inputHash`/`solverInputDigest`/`solverResultDigest`).

### 7.7 기존 invariant와의 정합성

- **§4 Asset Promotion**의 `generate → validate → inspect → authorize → atomic promote`
  경계를 그대로 통과한다 (`reconcile --apply`가 곧 이 5단계의 인스턴스).
- **§5 강화** — `stale_cert_gate`는 canonical SSOT consistency만 책임지되,
  remediation 안내가 `ax vkd sync`에서 `ax cert reconcile --apply`로 수정된다
  (gate 자체는 mutation 수행 안 함).
- **§0 invariant #1**의 "명시적 promotion만 mutation authority"는 유지 —
  reconcile이 그 명시적 promotion 경로가 된다. write-guard 예외 추가 없음
  (reconcile은 `setPromotionActive`/`clearPromotionActive` 기존 메커니즘 사용).

### 7.8 명시적 금지사항

- **C0.4 레거시 인증서 면제/사면 없음**, `--no-verify` 불가.
- tracked cert 수동 `rm`/`cp` 금지 — 반드시 reconcile의 결과로만 제거/추가.
- fingerprint granularity 변경(module→function)은 이후 정밀화 WP의 과제 —
  invariant "certificate valid iff certificate input identity == current canonical
  input identity"는 granularity와 무관하게 유지.

### 7.9 구현 위치 참조

| 구성 요소 | 경로 |
|-----------|------|
| CLI wiring | `src/cli/cert_cli.nim` (reissue-reference 서브커맨드 패턴) |
| 재사용 빌딩 블록 | `src/verification/cert_builder.nim:43` (`writeCertificates`, `destructiveClean`) |
| orphan 정리 | `src/verification/cert_writer.nim:588` (`cleanOrphanCertificates`) |
| promotion 활성화 | `src/verification/cert_promotion.nim:131` (`setPromotionActive`) |
| vault 읽기 | `src/verification/cert_vault_role.nim:23` (`resolveCertificate(cvCanonicalRead)`) |

상세 WP 계획은 `experiments/act2-wp4g-cert-reconcile/wp4g-plan.md` (별도 문서).

### 7.10 결정론적 Materialized Projection — Result 타입 계약 (WP4-g)

> **참조**: `experiments/act2-wp4g-cert-reconcile/wp4g0-authority-audit.md` (WP4-g 권한 감사)

#### 7.10.1 Result 타입 계약

projection 함수는 failable하다. 투영은 journal-global이 아닌 **artifact-local, per-cert** 단위로 수행된다 — 하나의 tracked reference cert와 그에 바인딩된 현재 증거만을 입력으로 받는다:

```
F(TrackedReferenceCerts, SourceSnapshot, BoundCurrentEvidenceCandidate) → Result<CanonicalReferenceProjection, ProjectionError>
```

| `irHash`별 current variant 수 | 반환 값 |
|---|---|
| 0 | `NoCurrentEvidence` |
| 1 | deterministic projection (`bytes`) |
| \>1 | `Ambiguous` |

`>1` variant는 "bad data"가 아니라 현재 계약 하에서 함수 값이 **정의되지 않은 상태**이다. `Ambiguous`는 오류가 아니라 계약의 미정의 영역이며, `ProjectionError.Ambiguous`로 명시적으로 보고된다.

**DEBT#442 pre-classification rule (`projectReferenceCertificate`)**: after NC1 selects the journal commits bound to the current staged source, every candidate is pre-classified deterministically in ascending commit-id order before any outcome is chosen. A candidate is NC3-invalid when its claim is unparseable/non-object or its non-empty recorded `trustCommitId` differs from the actual journal commit id; it is NC2-invalid when the certificate closure on the projection-time copy (with `trustCommitId` injected) does not return `ccsPass`. Only candidates passing NC1, NC3, and NC2 count as valid variants. The outcome is then: exactly one valid candidate maps to `rpoResolved` using the unchanged reconstruction recipe; more than one valid candidate maps to `rpoAmbiguousEvidence` with `variantCount` equal to the number of valid candidates (RejectMultiple unchanged); zero valid candidates map to `rpoBindingMismatch` if any binding/parse/NC3 failure exists, else to `rpoInvalidCurrentCertificate` if any NC2 closure failure exists. Binding failure takes deterministic precedence over closure failure, mirroring the NC1/parse/NC3-before-NC2 check order. `rpoNoCurrentEvidence` remains reserved for the case where no NC1-bound commit exists.

#### 7.10.2 무순서 증거 집합 세마틱스

기존 설계의 parent-chain fold는 폐기되었다. 각 journal record는 독립적인 root이며, 시간/순서 필드가 존재하지 않는다. `replayJournal`의 순서는 commitId-lexical 정렬이다 (`trust_commit.nim:399`) — 이는 해시 아티팩트이지 의미론적 순서가 아니다.

증거 수집 순서:
1. journal 레코드를 결정론적으로 열거 (`trust_commit.nim:371` `listCommitIds`)
2. 각 레코드를 독립적으로 검증
3. 독립 검증 결과를 모아 canonical evidence set 구축

**순서는 의미론적 의존성이 아니다**. 동일한 `Journal` + `SourceSnapshot` 쌍에 대해 레코드 열거 순서와 무관하게 동일한 `CanonicalReferenceProjection`이 산출되어야 한다. 이는 `computeStableSourceFingerprint` (`core/proof/source_fingerprint.nim:13`)와 `canonicalCertificateString` (`verification/canonical_certificate_payload.nim:45`)가 순서에 무관하게 결정론적이어야 한다는 원칙과 동일하다.

> **Doctrine (WP4-g.1)**: current evidence의 존재는 current verification run이 결정한다. journal은 그 결과가 persist된 저장 매체이며, 바인딩 체인(4-way identity)이 완전한 기록만 해당 정의의 current evidence 후보다. variant 계수는 evidence가 아니다.
>
> 실측 근거: journal 전체를 대상 reconciliation 시 6,824개 역사적 journal 레코드에서 variant explosion이 발생하여 15개 AMBIGUOUS가 산출되었다. 이는 역사 journal이 현재 reference materialization의 권위가 아님을 경험적으로 입증한다 — reference certificate는 현재 canonical evidence의 materialized view이며, journal은 persistence 매체일 뿐이다.

**투영은 artifact-local이다**: 각 reference cert에 대해 하나의 `BoundCurrentEvidenceCandidate`만이 투영 입력으로 유효하다. journal 전체를 스캔하여 variant를 수집하는 것은 현재 계약 하에서 정의되지 않은 동작이다.

#### 7.10.3 Variant Set 구조 및 SelectionPolicy

```
R* = { irHash → variants: Set[(certificateIdentity, bytes)] }
SelectionPolicy = RejectMultiple   # variants.size > 1 → AMBIGUOUS
```

`SelectionPolicy`는 **플러그 가능**하다. 현재 기본값은 `RejectMultiple`이며, `variants.size > 1`이면 즉시 `AMBIGUOUS`로 판정한다. 향후 Open Issue #1 해결 시 `MultiProjection` 또는 `StrongestEvidence`로 교체 가능하며, 이는 핵심 증거 수집 로직을 재작성하지 않고 `SelectionPolicy` 인터페이스만 교체하면 된다.

For artifact-local reconcile, the variant set `R*` contains only closure-filtered valid candidates (NC1 source binding, NC3 journal binding, and NC2 closure all pass). Invalid or misbound run-residue records are excluded from `variants` before `RejectMultiple` is applied, so `variantCount` in `rpoAmbiguousEvidence` reports the deterministic number of valid variants rather than the raw NC1-bound record count.

#### 7.10.4 순수성 — Case U 제거

기존 vault는 **입력이 아니다**. Case U(기존 vault에 의존하는 경로)는 완전히 제거되었다.

검증 테스트 세 가지 — 비어 있는 vault (`loadManifest` (`verification/vault_manifest.nim:41`) 반환 빈 manifest), R1 초기 vault, R2 초기 vault — 동일한 `Journal` + `SourceSnapshot`에 대해 모두 동일한 `--check` 출력을 산출해야 한다. vault의 내용이 projection 결과에 영향을 주면 안 된다. `F(TrackedReferenceCerts, SourceSnapshot, BoundCurrentEvidenceCandidate)`는 vault를 읽지 않고 오직 tracked reference certs, source snapshot, 그리고 바운드된 현재 증거 후보만으로 결정론적으로 투영을 계산한다.

> **reconcile non-verification principle**: reconcile은 검증을 수행하지 않는다. solver=0, verification execution=0, journal mutation=0, source mutation=0.

#### 7.10.5 전체 vault 원자 트랜잭션

모든 정의가 해석 가능(resolvable)하고, 모든 검증이 통과하며, 모호함(ambiguity)이 없을 때에만 적용(apply)한다. **부분 적용은 없다**.

교체는 단일 `renameat2(RENAME_EXCHANGE)` 시스템 콜로 수행한다 — 네임스페이스 전환을 원자적으로 만든다.

- **Crash durability claim 없음**: `renameat2` 자체가 crash-safe를 보장하지 않는다. 플랫폼이 `renameat2`를 지원하지 않거나 실패하면 **fail-closed**이다.
- **비원자적 폴백 없음**: `RENAME_EXCHANGE`가 실패하거나 지원되지 않는 플랫폼에서 비원자적 복사/삭제 폴백을 제공하지 않는다.
- **syscall 번호 routing**: `renameat2`는 아키텍처별 syscall 번호 상수로 호출되어야 한다. generic `syscall()`에 `AT_FDCWD=-100`을 첫 인자로 넘기면 `EINVAL`이 반환된다. 따라서 아키텍처별 `SYS_renameat2` 상수(예: `__NR_renameat2`)를 사용해야 한다.

#### 7.10.6 재구성 레시피 (이미 증명됨)

동일한 입력에 대해 항상 동일한 인증서를 산출하는 재구성 경로:

1. `parse(record.claim)` 정규화 — stray `trustCommitId`, `provenance`, `attestation` 제거
2. `trustCommitId` 추가
3. `provenance` 추가
4. Ed25519 결정론적 재서명 — 상수 seed (`signCertificatePayload` (`certificate_attestation.nim:239`), `verifyCertificateAttestation` (`certificate_attestation.nim:254`))
   - **주의**: 상수 seed의 custody는 Open Issue #3이다.
5. RFC 8785 canonical bytes 직렬화 (`canonicalCertificateString` (`verification/canonical_certificate_payload.nim:45`))
6. `verifyCertificateClosure` (`certificate_verifier.nim:207`)로 재검증 → PASS만 허용

#### 7.10.7 측정 결과 및 NC2/성축(resolution) 분리 (WP4-g0 감사에서 발췌)

> **참조**: `experiments/act2-wp4g-cert-reconcile/wp4g0-authority-audit.md` §7

**NC2/성축(resolution) 분리**: `proximityScore(topology_dependency.nim)`는 NC2(resolution) 항목으로 이제 **RESOLVED**이며 재물질화 가능(REPLACE 가능)하다. calcDynamicTimeoutCore(variants:7)/safeSpeedupRatioCore(6)/clampTimeoutMs(11)/normalizeMaxWorkers(9)/firstBoolCore(5) 5개는 run-residue AMBIGUOUS이며 MATERIALIZATION_UNDEFINED로 분류된다. 이 상태를 §7에 명시한다.

| definition | records | closure필터 후 variant | 판정 |
|---|---|---|---|
| proximityScore (NC2) | 1 | 1 | RESOLVED — 재물질화 가능 |
| safeSpeedupRatioCore | 6 | 3 | AMBIGUOUS → MATERIALIZATION_UNDEFINED |
| clampTimeoutMs | 11 | 4 | AMBIGUOUS → MATERIALIZATION_UNDEFINED |
| firstBoolCore | 5 | 3 | AMBIGUOUS → MATERIALIZATION_UNDEFINED |
| calcDynamicTimeoutCore | 7 | 3 | AMBIGUOUS → MATERIALIZATION_UNDEFINED |
| normalizeMaxWorkers | 9 | 2 | AMBIGUOUS → MATERIALIZATION_UNDEFINED |

**5 AMBIGUOUS 표현 규정**: 위 5개 항목은 proximityScore와 달리 run-residue cert에 대한 AMBIGUOUS이며, MATERIALIZATION_UNDEFINED로 분류된다. 이는 현재 canonical evidence에 대한 단일 결정론적 투영이 불가능한(run-residue) 인증서임을 의미한다.

The `closure-filtered variants` column in the table denotes candidates that pass the 7.10.1 pre-classification (NC1 + NC3 + NC2). Run-residue records that fail NC3 binding or NC2 closure are classified specifically as `BINDING_MISMATCH` or `INVALID_CERT` instead of contributing to a generic `AMBIGUOUS` count.

> **WP4-g.1**: WP4-g.1 closes the current stale sourceHash workflow. It does NOT upgrade stale_cert_gate into full provenance validation.

#### 7.10.8 Run-Residue 발견 (WP4-g0 감사에서 발췌)

> **참조**: `experiments/act2-wp4g-cert-reconcile/wp4g0-authority-audit.md` §8

현재 reference vault의 6개 인증서 중 **5개는 run-residue**이다 — journal의 결정론적 투영이 아니다. `ReferenceVault == Materialize(CurrentCanonicalEvidence)`는 5/6에 대해 실제로 실현된 적이 없다. 이 인증서들은 build/run의 부수 효과로 발행된 것이지, journal reconciliation을 통해 결정론적으로 도출된 것이 아니다. 유일하게 결정론적 투영과 일치하는 것은 `proximityScore` 신규 인증서(`891b6daee`)이며, 이 하나만이 `REPLACE` 가능하다.

#### 7.10.9 Open Issues

| # | 이슈 | 설명 |
|---|---|---|
| #1 | Vault cardinality / selection semantics (CRITICAL) | 다중 인증서 projection vs 단일 선택 규칙 vs canonical run 지정. tier comparability (Lean↔Z3↔NoObligation), 동일 tier 내 tie-break, 다른 identityDigest 처리. 해결 전까지 "latest"/"strongest" 선택 의미론 발명 금지. |
| #2 | runId / run identity 부재 | journal 레코드에 runId 필드가 없어 동일 source에 대해 서로 다른 run의 증거를 구별할 수 없다. |
| #3 | Constant-seed signing key custody | 재현성을 위한 상수 seed의 custody가 결정되지 않았다. 재구성 레시피의 4단계는 "결정론적이지만 custody가 불확실한" 서명을 산출한다. |
| #4 | Archive namespace | archived cert과 current cert의 네임스페이스 분리가 결정되지 않았다. |

> **Bound current evidence candidate**: a bound current evidence candidate is the maximum derivable from the existing schema (`axiom.certificate.v3` + `TrustCommit`). `runId`/`assuranceTier` current-run guarantees remain Open Issue until schema extension.

#### 7.10.10 명시적 금지사항 (Forbidden List)

다음은 `ax cert reconcile`의 결정론적 materialization 계약에서 **명시적으로 금지**하는 행위이다. 이 금지사항은 §7.8의 기존 금지사항을 확장하며, WP4-g0 감사 결과를 반영한다.

| # | 금지 사항 | 이유 |
|---|---|---|
| C0.4 | legacy 인증서 면제/사면 | §7.8 유지. `reissueReference`의 status 재분류만 유일한 기록 경로. |
| `--no-verify` | 검증 우회 불가 | 결정론적 materialization의 핵심은 검증이다. |
| tracked cert 수동 `rm`/`cp` | 반드시 reconcile의 결과로만 제거/추가 | §7.8 유지. |
| 자동 `prove` 호출 | reconcile이 prove에 절대 자동 포함되지 않음 | §7.5 유지. |
| fingerprint granularity 변경 | module-level 정책 유지; 후속 WP에서만 조정 가능 | §7.8 유지. |
| "latest" / "strongest" 선택 의미론 발명 | Open Issue #1 해결 전까지 어떤 multi-cert selection 규칙도 발명하지 않음 | WP4-g0 감사 §9 #1. |
| 비원자적 폴백 | `renameat2(RENAME_EXCHANGE)` 실패 시 fail-closed; 비원자적 복사/삭제 폴백 없음 | §7.10.5. |
| Case U 회귀 | 기존 vault를 입력으로 다시 도입하지 않음 | §7.10.4. |
| 부분 적용 | 모든 정의 해석 가능 ∧ 모든 검증 통과 ∧ 모호함 없을 때만 적용; 부분 적용 금지 | §7.10.5. |

이 금지 목록은 추후 Open Issue 해결 시에만 변경 가능하며, 변경 시 반드시 본 문서의 해당 항목을 갱신하고 변경 사유를 기록해야 한다.

#### 7.10.11 Kernel normalization and assurance-monotonicity gate

`ax cert reconcile` canonicalizes the `kernel` field of a reference certificate against legacy metadata:

| condition | normalized kernel |
|---|---|
| `certZ3Candidate` + `leanCompilerVerified=true` | target `kernel=false` (refused if stored `kernel=true`) |
| `certGreen` / `certLeanVerified` / `certDualVerified` + `leanCompilerVerified=true` | `kernel=true` |
| any other status or `leanCompilerVerified=false` | `kernel=false` |

**Assurance-monotonicity gate (DEBT#443).** Canonicalization must never silently lower recorded assurance. If the source record carries `kernel=true` and the normalized target is `false`, reconstruction fails closed (`ProjectionError`; no canonical bytes are emitted and no vault write occurs) instead of producing a downgraded certificate. A recorded `kernel=false` that normalizes to `true` is the legacy-metadata canonicalization of the authority fields (`status`, `leanCompilerVerified`), not a decrease.

> **This rule canonicalizes legacy metadata; it does not redefine kernel semantics.**

#### 7.10.12 --cert 스코핑 및 trackedCertName replace-in-place 세마닉스

**--cert 스코핑**: `--cert`는 on-disk 파일명 prefix(또는 content irHash prefix)와 매치한다. 매치하는 tracked reference cert가 0개이면 `CERT_NOT_FOUND` 반환코드 2.

**--cert scope selection (canonical, DEBT#441)**: `--cert <value>` selects a tracked reference certificate in the canonical vault by exact match on the tracked filename (basename without `.json`) or the certificate content `irHash`. Exact matches take precedence. If there is no exact match, a unique prefix match on either field selects the certificate. A scope resolves to at most one tracked reference certificate: multiple exact matches, or multiple prefix matches when there is no exact match, fail closed with exit code 2 before any projection, apply, or write, emitting `AMBIGUOUS_SCOPE  <value>` and `Result: MATERIALIZATION_UNDEFINED` (plus `--apply: REFUSED  exit: 2` in apply mode), and leave vault and journal bytes unchanged. Zero matches emit `CERT_NOT_FOUND  <value>` with exit code 2.

**Claim identity namespace boundary**: `--cert` only selects tracked reference certificate targets. It never changes, crosses, or aliases the claim identity namespace (`modulePath::functionName`); projection matches journal evidence only by each selected certificate's own claim identity, and `--apply` writes only selected certificates.

**trackedCertName replace-in-place semantics**: tracked reference cert 파일명은 안정적 identity이다. 재물질화(reconciliation)는 content만 교체한다 — 파일명은 변경되지 않는다. content 교체 후 irHash는 새 evidence의 irHash(`891b6daee9...`)로 갱신된다.

#### 7.10.13 Operator-selected fresh Nim attempt (DEBT#440)

Decision (2026-12-17): use the operator's designated completed attempt, not a ranking across attempts. This resolves the selection question in §7.10.9 for this mode only.

For the Nim reference vault, the operator may designate **one completed attempt**, not a time range or a certificate tier. This is a separate run receipt, not a field of `axiom.certificate.v3` or a new verification authority. No pointer to a latest run is maintained. The legacy journal projection, its ambiguity rule, and Rust issuance are unchanged.

1. Run `ax prove --fresh --run-id ID --run-attempt N` on the product checkout. The pair is an explicit local label, not a claim of CI provenance. `ID` is a 1–80 byte ASCII alphanumeric identifier (interior `-` and `_` allowed); `N` is a positive decimal of at most 20 digits with no leading zero. The file is `.axiom/runs/ID/N.json` under the active journal root (`AXIOM_STATE_DIR` if set). An attempt cannot replace an already published pair. Keep the **run ID, attempt and SHA-256 seal** printed by this invocation, independently of the receipt store.
2. The producer records the selected unit identities and the SHA-256 of the actual raw module bytes supplied to the IR worker. It records every successful `VerifiedClaim` for that identity before any report deduplication, with the matching canonical Lean evidence ID. A write observation is created only at successful certificate persistence, and retains the emitted body, its journal locator and the digest of the raw journal record. The raw orchestration request must agree with the IR input for the selected unit. A cache hit, an IR/result summary, a later vault lookup and a promotion wrapper are not write observations. Observations are not deduplicated. Final per-unit accounting and dispatch are sealed together with the inputs and writes after final state persistence. The initial slice covers repository-local Nim and refuses source-refactor retries, which do not yet carry a per-retry input snapshot. A completed attempt is not a statement that every unit succeeded.
3. `ax cert reconcile-selected --run-id ID --run-attempt N --seal HEX --cert FILENAME [--check]` checks exactly one tracked reference by its full basename (including `.json`). Repeat the command for another reference. Read the named receipt, the selected reference, its source and the directly addressed journal evidence; never enumerate a journal or certificate vault, consult another attempt, choose a strongest claim, or invoke a solver. The reference supplies identity and comparison bytes, not evidence. Both stage-0 and worktree bytes must agree for reference and source; an unstaged mismatch cannot be hidden by a staged check. The prepared kernel scope (including exemptions), the proof result's raw source digest, the raw inputs, and the v3 stable fingerprint must still match. A different or unmeasured verifier build does not qualify. Only a selected, dispatched, consistently `REQUIRED` / `SATISFIED` / `FRESH` unit with exactly one successful write and valid certificate/journal closure can resolve.
4. In check mode, exit 0 means byte-identical reference, 1 means a resolved replacement differs, and 2 means refusal (including stale/missing input, invalid or ambiguous evidence, or malformed arguments). No fall-through to legacy reconcile is permitted.
5. `ax cert reconcile-selected --run-id ID --run-attempt N --seal HEX --apply` uses that same projection for **every** tracked reference. `--cert`, `--check` and `--staged` may not be combined with `--apply`. The Git stage-0 vault and working tree must agree, and the manifest must describe the complete starting vault. All references must resolve from the same sealed attempt. For selected apply only, the old filename is an input locator: the issued body's `irHash` determines the output `<irHash>.json`. This overrides §7.10.12 for selected apply, not for legacy reconcile. Duplicate claims, output names and collisions with other input paths are refused.
6. Stage the full next vault, including its canonical v2 manifest and unchanged ancillary files. Revalidate the receipt, stage-0 inputs, working tree and evidence before a single Linux directory [`renameat2(RENAME_EXCHANGE)`](https://man7.org/linux/man-pages/man2/rename.2.html) under §7.10.5. Apply exits 0 only when the final path-and-byte digest, including the manifest, matches the plan; exit 2 denotes failure. If read-back fails, reverse the exchange when possible and verify restoration; retain recovery material and report its location if restoration cannot be verified. There is no per-file or non-atomic fallback. The Git index is not modified: review and stage the whole change together. Selected applies serialize on the vault parent; other tools and editors must not write the inputs concurrently. This is a namespace transaction, not a crash-durability claim.

Git inventory uses [`git ls-files --stage -z`](https://git-scm.com/docs/git-ls-files#_output) and reads the exact stage-0 blobs; no checkout filters or file timestamps are used as evidence.

The receipt store uses no-replace publication of a closed file (Nim [`createHardlink`](https://nim-lang.org/docs/os.html#createHardlink%2Cstring%2Cstring)); partial files are not selectable. The seal binds exact bytes and detects substitution against the operator's retained value; it does not authenticate a party who supplies both an arbitrary receipt and its seal. Work for a fixed attempt and reference depends on the selected run, not on the number of historical journal records.

## 8. Sign-Surface Guarantee Boundary (`--sign`)

**Status: normative. Class: PRODUCT.** This section states what `ax cert attest
--sign` guarantees and what it does not. It is not a trust surface: it adds no
authority, relaxes no existing invariant, and grants no new claim. It extends the
sibling statement in `docs/spec/certification_continuity_contract.md` section 4.4 - that
the closure checks only the recorded block's self-consistency and
`observationDigest` binding, and that kernel re-execution is `ax cert verify
--kernel`'s authority - to the sign surface itself.

### 8.1 The guarantee

`--sign` guarantees exactly one property: **the observation block it signs is
internally self-consistent.** Nothing more.

**(a) Presence and internal coherence of the observation block.**

`runSignWitnessCli` (`src/cli/cert_cli.nim:987`) parses the witness
(`parseWitnessBundleText`, `src/verification/attestation_witness.nim:474`) and
calls `signWitness` (`src/verification/attestation_witness.nim:543`,
DECISION-VS188-03), whose decision reason states it "performs no kernel execution
and never invents the facts it signs". The module imports no process-execution
facility: `src/verification/attestation_witness.nim:38-46` brings in
`json`/`os`/`strutils` plus core and verification modules only - no `osproc`, no
`startProcess`.

The gate both paths share is `kernelObservationValidationError`
(`src/verification/kernel_reexecution.nim:606`). It requires every recorded field
to be present and well-typed; the axiom set to be sorted, deduplicated and inside
the INV-6 allowlist; `leanSourceDigest == sha256(leanSource)`; `queryDigest ==
sha256(smtlib2)`; `optionsDigest == deterministicSolverOptionsDigest()`;
`randomSeed == Z3PinnedRandomSeed`; `rlimit == z3DeterministicBudget`;
`timeoutMs > 0`; the Lean verdict to equal the allowlist evaluation of the
**recorded** axiom set; and `verificationMode` to equal the mode implied by the
**recorded** observed flags. Every one of these compares the record against the
certificate's own bytes or against a pinned constant. None compares it against a
fresh run.

`subjectCertValidate` (`src/verification/subject_continuity_writer.nim:312`) adds
the same shape of checks, plus the anti-decoy rule at
`src/verification/subject_continuity_writer.nim:345-350` requiring
`leanProposition == observation.theoremName`. That rule is an equality between two
values that both originate in the same witness; it rejects a mangled record, not a
fabricated one.

**(b) `digest` is a data-integrity identifier, not an authenticity proof.**

`observationDigest` is the canonical-JSON hash of the observation projection
(`kernelObservationDigest`, `src/verification/kernel_reexecution.nim:484`) - a
content address. Anyone who writes the content can compute it.

The Ed25519 attestation over the payload
(`src/infrastructure/certificate_attestation.nim:239`, DECISION-0662; verified by
`verifyCertificateAttestation`, `src/infrastructure/certificate_attestation.nim:254`,
DECISION-0663) is likewise a consistency anchor. The keypair derives from the
PUBLIC in-source seed `AttestationDomainSeed`
(`src/infrastructure/certificate_attestation.nim:185`), and the module's own
honesty note (`src/infrastructure/certificate_attestation.nim:21-31`) states the
signature is "NOT a confidentiality root", is not producer authenticity, and that
any claim it protects against an adversary who controls the source tree is "FALSE
theater". Attestation verification detects accidental corruption, partial
tampering and cross-writer canonicalization drift. It does not establish who
produced the values, nor that any run produced them.

**(c) Authenticity authority is outside this surface.**

Authenticity - the claim that a proof was actually produced - is established only
by (i) cold re-execution of the embedded artifacts and (ii) the attestation /
check-run / ruleset cross-checks. Sections 8.3 and 8.4 name the code that carries
each.

### 8.2 What is not guaranteed

**A consistently forged observation passes `--sign`.** Every sign-time check is
internal to the witness, so a witness whose observation block is fabricated but
self-consistent is accepted and minted.

This is measured, not inferred. A witness was constructed claiming
`theoremName=inc3_correct`, `axiomSet=[]`, a dual pass verdict, and fabricated
`outputDigest` / `toolchainIdentity` / `binaryDigest`, over an embedded
`leanSource` that proves only `theorem decoy_true : True := by trivial` (the
claimed theorem is never stated anywhere). It was fed to the real `--sign` path:

```
ax cert attest --sign <witness>   -> exit 0, certificate minted
```

The resulting certificate records `theoremName=inc3_correct`,
`leanProposition=inc3_correct`, `axiomsUsed=[]`, `status=certGreen`,
`verified=true`, `trusted=true`, `kind=subject-continuity`, over
`leanSource="theorem decoy_true : True := by trivial"`.

**The same forged certificate also passes cold re-execution.** See 8.3. Neither
path blocks a forgery whose embedded artifacts happen to pass.

Not guaranteed, by construction:

| Not guaranteed | Reason (code fact) |
|---|---|
| That the recorded observation was produced by any run | All sign-time checks are record-internal: `src/verification/kernel_reexecution.nim:606`, `src/verification/subject_continuity_writer.nim:312` |
| That `theoremName` is the theorem the embedded source states | The decoy rule compares the record against itself: `src/verification/subject_continuity_writer.nim:345-350`; the cold path's fresh observation is derived from the source, not from the record: `src/verification/kernel_reexecution.nim:1161` |
| Producer identity | Keypair derives from a public seed: `src/infrastructure/certificate_attestation.nim:185`, `:21-31` |
| That `digest` values attest authenticity | They are content addresses: `src/verification/kernel_reexecution.nim:484` |

### 8.3 What cold re-execution adds, and what it still does not

`ax cert verify --kernel` (`src/cli/cert_cli.nim:78`, dispatched from
`verifyCert`, `src/cli/cert_cli.nim:143`) re-executes the **embedded artifacts**.
It calls `reexecuteLean` (`src/verification/kernel_reexecution.nim:1267`) and
`reexecuteZ3` (`src/verification/kernel_reexecution.nim:969`), thin verdict
wrappers over the observation-producing `reexecuteLeanObservedKernel`
(`src/verification/kernel_reexecution.nim:1161`) and `reexecuteZ3Observed`
(`src/verification/kernel_reexecution.nim:913`), plus
`checkLeanWithLeanChecker` (`src/verification/kernel_reexecution.nim:1064`),
joined by `composeKernelVerdict` (`src/verification/kernel_reexecution.nim:360`).
Without
`--kernel`, `ax cert verify` (`src/cli/cert_cli.nim:114`) runs only the structural
closure `verifyCertificateClosure` (`src/verification/certificate_verifier.nim:486`,
observe `:34`, `:268`, `:433`) and performs no kernel execution at all
(`src/cli/cert_cli.nim:134-137`, the non-`--kernel` PASS path).

Cold re-execution independently re-derives the **artifact-level** facts: the
embedded Lean source typechecks on the pinned kernel, its observed axioms are
allowlisted, and the embedded SMT query is unsat. That is strictly stronger than
`--sign`. It still is not provenance, for a specific reason: the cold path reads
`leanSource` / `smtlib2` **from the certificate** and re-runs those, then derives
its fresh observation from them. It never compares the fresh observation against
the recorded observation block - and on this path the comparison is not merely
skipped, it is structurally impossible: `reexecuteLean` returns only
`reexecuteLeanObservedKernel(...).verdict`
(`src/verification/kernel_reexecution.nim:1271`), so the freshly observed theorem
name, axiom set and output digests are computed and discarded.

Measured on the forged certificate of 8.2:

```
ax cert verify <cert>          -> exit 0  PASS (replayMatched=true, ...)
ax cert verify --kernel <cert> -> exit 0  PASS (kernel re-execution - lean=re-executed,
                                          z3=unsat, leanchecker=passed)
```

So a consistently forged observation passes **both** paths. The honest statement
is that this surface does not distinguish it, on either path.

Cold re-execution does block a forgery whose **embedded artifacts** fail. A
certificate carrying `theorem forged_claim : 1 = 2 := by rfl` (which does not
compile) is rejected:

```
ax cert verify --kernel <cert> -> exit 1
KERNEL_REEXECUTION_FAILED - leanchecker re-validation MISMATCH - independent
kernel-level re-check failed
```

That catch is artifact-level, not provenance-level: it fires because the embedded
proof does not hold, not because the record disagrees with a run.

**Reproducibility note.** The two `--kernel` observations above require a resolvable
Lean toolchain (`ELAN_TOOLCHAIN` exported). Without it the leanchecker leg reports
a mismatch for environment reasons, which is an elan artifact and not a finding.

### 8.4 The one path that compares a fresh observation to a recorded one

Exactly one verifier path performs the provenance-shaped comparison: the evidence
bundle verifier `verifyKernel`
(`src/verification/evidence_bundle/bundle_verify.nim:584`), which compares the
freshly observed axiom set against the recorded `axiomsUsed`
(`src/verification/evidence_bundle/bundle_verify.nim:659`). Its admission-side
companions are `checkAttestation` (`:684`), `checkCheckRuns` (`:711`) and
`checkRuleset` (`:752`). Its exit codes are documented at
`src/verification/evidence_bundle/bundle_verify.nim:36`: 0 pass, 1 fail, 3
`KERNEL_SKIPPED` - a skipped prerequisite is never a pass.

`ax cert verify --kernel` is already wired as a required leg of a local
verification target: `Makefile:1211` runs it and fails the target on rejection.
This is a local/CI leg; it is not, by itself, the ruleset-required admission gate.

`verifyCertBinding` (`src/cli/landing_cli.nim:108`) re-verifies the Ed25519
attestation and the exact `(base, head)` pair only. Check-run and ruleset
evaluation is GitHub's authority: `src/cli/merge_cli.nim:154-157` records that the
admission predicate deliberately does not collect check-runs.

### 8.5 Obligations on an external verifier

A certificate - however well-formed, signed, and digest-bound - is a **claim, not
a proof**. To distinguish a real proof from a consistently forged one, an external
verifier MUST:

1. Re-execute the embedded artifacts itself: `ax cert verify --kernel <cert>`, and
   additionally run the evidence-bundle kernel leg (`verifyKernel`,
   `src/verification/evidence_bundle/bundle_verify.nim:584`), which is the only
   path that compares a fresh observation against the recorded one.
2. Cross-check the attestation, check-run and ruleset legs
   (`src/verification/evidence_bundle/bundle_verify.nim:684`, `:711`, `:752`)
   against the recorded `provenanceAnchor` fields (`mergeSha`, `mergeTreeDigest`,
   `toolCommit`, `prHeadSha`, `prNumber`, `runId`, `runAttempt`, `artifact`).
3. Treat `digest` values and the Ed25519 signature as integrity evidence only
   (8.1b), never as authenticity evidence.
4. Treat PASS from `--sign`, and PASS from plain `ax cert verify` without
   `--kernel`, as statements about recorded bytes - not about a run.

Failure to perform 1 and 2 leaves the verifier unable to distinguish a real proof
from a consistently forged one. That is the gap this section documents; it does
not close it.

### 8.6 Issue #253 disposition

This section implements **option 3** of issue #253: state the guarantee /
non-guarantee split explicitly in a contract, and record that cold verification
(`--kernel`) already exists as a required leg of a local verification target.

- Option 1 (verifier-side re-execution **before** signing) remains **open**.
- Option 2 (execution receipt) remains **open**.
- Issue #253's first completion criterion - a negative-control test showing a
  forged self-consistent observation is **blocked** on at least one path - is
  **not satisfied** by this change, and this section does not claim it is. The
  measurement in 8.2 and 8.3 shows the forged certificate passing both the sign
  path and the cold path. Only the documentation half of #253 is addressed here.

### 8.7 Closure of the 8.2 / 8.3 forgery (DEBT#572)

Sections 8.2-8.6 are a historical measurement and are left verbatim. The
forgery they record is now **blocked on both kernel paths**.

8.3 named the exact cause: the fresh observation was computed and then
discarded. `reexecuteLean` returned only
`reexecuteLeanObservedKernel(...).verdict`, and the evidence-bundle replay
returned only `tuple[verdict, axes]`. Neither caller could compare a run against
a claim, so a consistently forged `theoremName` survived.

The comparison now exists and is single-sourced. It is split along the two
questions a verifier has to answer separately:

**1. What does this document claim?** `claimedTheoremIdentity`
(`src/verification/evidence_bundle/bundle_schema.nim`) resolves the claim from
the carrier the document's *shape* uses — `canonicalKaa.receiptTheoremIdentity`
(projected by `canonicalizeKaa` onto every KAA), `observation.lean.theoremName`,
or a legacy flat `theoremName`. Carriers present at once must agree; a document
with no carrier at all is an error, never "nothing to check". That distinction
matters: `CertKeys` admits neither `observation` nor `theoremName` into an
evidence-bundle certificate, so the KAA projection is the **only** carrier a
bundle certificate has.

**2. Does the fresh run reproduce it?** `theoremIdentityBindingError`
(`src/verification/kernel_reexecution.nim`) is the single theorem-axis
predicate. `freshObservationBindingError` delegates its theorem axis to it and
keeps the remaining axes: the `observed` flag, the normalized axiom set,
`leanSourceDigest`, `outputDigest` and `toolchainIdentity`. An unobserved fresh
run is rejected before any comparison, because "could not verify" is never
"verified".

Three consumers, two predicates:

| Consumer | Behaviour |
|---|---|
| `ax cert verify --kernel` (`src/cli/cert_cli.nim`) | On the PASS branch, the claim is resolved by `claimedTheoremIdentity` and bound by `theoremIdentityBindingError`; a certificate that additionally records an `observation` is bound field by field by `freshObservationBindingError`. A document with no carrier (legacy shape) is unchanged. |
| Evidence-bundle kernel leg (`src/verification/evidence_bundle/bundle_verify.nim`) | The claim is resolved from the KAA and bound by `theoremIdentityBindingError`, in addition to the existing `axiomsUsed` comparison. `src/verification/evidence_bundle/lean_replay.nim` returns `theoremName` derived from the source **before** execution, so the second operand is evidence rather than an assertion. |
| Evidence-bundle structural leg (`validateCertDoc`) | A `canonicalKaa` without `receiptTheoremIdentity`, or carriers that disagree, is a `certEvidence` failure. This runs without any toolchain, so an unresolvable claim is rejected even where Lean is unavailable. |

Correction to the earlier text in this section: it described the bundle consumer
as comparing the fresh theorem against "the certificate's `theoremName`". No
bundle certificate carries that field, so on every KAA-shaped document the guard
`recordedTheorem.len > 0` was false and the comparison silently did not run —
the axiom set was compared, the theorem identity was not. The direction was
right and the wiring was not; `ax cert verify --kernel` had the same gap for the
same reason (the vault's certificates are KAA-shaped and carry no
`observation`). Both are now bound through the claim resolver above.

The observed theorem is derived from the embedded source, never read from the
record, so the second operand is evidence rather than assertion. This is why the
fix does not need a new gate: it repairs the comparison the paths were already
positioned to make.

Negative control (issue #253 first completion criterion, now satisfied):
`tests/cli/test_evidence_bundle_v2.nim` rejects an absent KAA claim at the
`certEvidence` leg, rejects a claim of `inc3_correct` over a source declaring
`demo_f` at the kernel leg, and exercises `claimedTheoremIdentity` /
`theoremIdentityBindingError` directly without Lean.
`tests/verification/test_kernel_reexecution.nim` P13 keeps the
observation-shaped forgery pair and repeats it against the real Lean kernel when
the toolchain resolves.

Scope limits, stated because they are unchanged by this fix:

- Option 1 (verifier-side re-execution **before** signing) remains **open**. A
  consistently forged witness is still minted; it is now rejected on verification
  instead of passing.
- Option 2 (execution receipt) remains **open**.
- Producer identity is still not established; `digest` values remain content
  addresses and the Ed25519 signature remains integrity-only (8.1b, 8.5).
- The comparison is only as strong as the pinned Lean toolchain. A run that
  cannot resolve Lean fails closed rather than passing, which is why the
  reproducibility note in 8.3 still applies: export `ELAN_TOOLCHAIN`, otherwise
  the leanchecker leg reports a mismatch for environment reasons.

## Certificate closure provenance qualification (ADR-0017 / DEBT#445, 2026-12-19)

`verifyCertificateClosureNode` requires the journal record referenced by `trustCommitId` to carry the current creation-provenance qualification
(`isProvenanceQualified(commit)`, marker `axiom.trust-commit.provenance.v1` stamped by `commitVerification`). A legacy-unverified record fails closed with
the explicit status `ccsProvenanceUnqualified`; it is never accepted as a current verified-truth binding. `ccsJournalBindingAbsent` and
`ccsJournalRequired` keep their existing meanings for a missing binding and a missing journal record. `readCommit`/`replayJournal` remain able to read
historical records structurally for audit and revalidation, while trust consumers skip provenance-unqualified records. See ADR-0017 Addendum (2026-12-19).


## 9. Journal-free independent verification (`ax cert verify --independent`)

`ax cert verify --independent` runs the local structural checks without reading
the TrustCommit journal, vault, or cache: deep verification
(`isDeepVerified`), `identityDigest` recomputation, Ed25519 attestation
integrity, status-vs-evidence consistency, and the subject-continuity
observation/derived-fact consistency gate (`subjectObservationProblem`).
It skips only the journal binding and journal replay-equality stages.

A passing result prints `independent=true, replayMatched=false` and exits 0.
It establishes structural integrity and internal observation consistency only;
it does not establish provenance authenticity (the local journal is the replay
anchor and the existing Ed25519 key is integrity-only). A missing or tampered
field still fails closed with the existing exit codes (`FAIL`, `NOT CURRENT`,
or `JOURNAL_REQUIRED` in the default journal-bound mode).


## 10. Negative certificate independent verification (`certRed`)

A negative certificate (`status = "certRed"`, produced for a `clDisproved`
claim) is accepted by `ax cert verify` and by the journal-free
`ax cert verify --independent` mode only when its evidence is complete and
schema-valid:

- the raw status string is exactly `certRed` (unknown status strings that
  parse to the same enum value are rejected);
- `solverStatus` is `"sat"` (a red claim is a SAT/counterexample claim and
  never an `unsat` proof claim);
- `counterExample` is a non-empty array of strings that passes the shared
  `propositionDisprovedPayloadProblem` validator
  (`axiom.proposition-disproved.v1`: schema envelope, exact input valuation,
  `propertyViolated`, `replay.verdict=rvAgree`, subject/worktree/replay
  binding, and recomputable environment digest);
- the witness `witness.target=<module>::<symbol>` line equals the
  certificate's own `modulePath::functionName`.

The check runs inside `isDeepVerified` (via the status/provenance coherence
gate) before the closure stages, so a `certRed` certificate cannot pass by
attestation alone. `certRed` remains non-promotion-eligible and never
contributes to VKD (whose admission also requires dual positive evidence).
\n
## 11. Claim-bound certificate identity (`claim-v1`)

Claim-derived certificates written from a `VerifiedClaim` carry the
`claimBindingContract = "claim-v1"` marker and project an extended
`identityDigest` over the 13 base fields plus, in order:

- `claimId` (the claim identity derived from subject, outcome, assurance,
  specification, policy, evidence, and dependency snapshot),
- `specificationId` (the specification identity digest),
- `policyId`,
- `subjectCommit` (the 40-hex subject git commit bound in the
  `certRed` witness `replay.subjectGitRef` line; empty when the claim has no
  witness),
- `witnessDigest` (`sha256:` over the certificate's `counterExample` witness
  lines joined by newline; empty when the claim has no witness).

Legacy certificates without the marker keep their existing identityDigest and
remain readable; a stray `subjectCommit` without the marker is rejected.
Under the marker, `claimId`, `specificationId`, and `policyId` must be
non-empty strings; when `counterExample` is present, `subjectCommit` must
equal the witness `replay.subjectGitRef` line and `witnessDigest` is
recomputed from the witness bytes. Both writer and verifier route through the
single `compV3Identity`/`v3IdentityFromJson` projection. A re-signed
certificate whose claim id, witness payload, or subject commit was altered
therefore fails closure independently with `ccsIdentityDigestMismatch` (or
the preceding deep-verification witness gate), even though the Ed25519
attestation was re-signed. `certRed` remains non-promotion-eligible and
excluded from VKD.

## 12. Evidence capsule manifest digest wire

`src/verification/cert_export.nim` implements the pure structural encoding and
digest wire from `docs/spec/evidence_capsule_contract.md` sections 3.2 and 8:
`capsuleDigest` (tag `capsule`), `certificateSetDigest` (tag
`certificate-set`), and `modelBindingDigest` (tag `model-binding`) over the
domain `axiom.evidence-capsule.v1` and the length-framed `enc` encoding, plus
capsule-relative path normalization and structural manifest validation.

`capsuleManifestProblem` fails closed on an unrecognized schema version,
unexpected or missing manifest fields, malformed inventory entries or
unsorted/duplicate paths, invalid certificate-set ordering or digest,
unsupported required-axis floors, unresolved evidence references, mixed
`modelBindingDigest` values, malformed toolchain/replay records, invalid
`modelBindingDigest`, and any `capsuleDigest` recompute mismatch. An optional
manifest `signature` object (`algorithm`, `publicKeyId`, `signature`) is
verified over `UTF8("axiom.evidence-capsule.v1") || 0x00 || UTF8(capsuleDigest)`
against the pinned Axiom attestation key; an invalid signature is a structural
failure (section 5.5), and a valid signature remains integrity-only, never
sufficient for `provenanceAuthenticity` `PASS`.


### 12.1 Capsule directory inventory verification

`capsuleDirectoryProblem(capsuleRoot)` reads `<capsuleRoot>/manifest.json`,
validates it with `capsuleManifestProblem`, and verifies the on-disk capsule:
every capsule file except the root `manifest.json` must be an inventory-listed
regular file (no symlinks or non-regular entries), no listed path may be
missing, no extra file may exist, and each inventory file's byte size and
SHA-256 must match its manifest entry. It also resolves every `certificateSet`
entry to an inventoried certificate body: the body bytes must recompute
`bodySha256`, the parsed certificate's stored `identityDigest` must recompute
through `v3IdentityFromJson`, and that digest must equal the manifest entry's
`identityDigest`. The procedure only reads capsule-relative paths and never
writes.

### 12.2 Capsule per-claim axis assessment

`capsuleEffectiveRequiredAxes(claim)` computes the required-axis floor from
the claim kind (`direct_proof`: `proofValidity`, `reproducibility`,
`provenanceAuthenticity`; `adopted_model` and `replay_observation`:
`reproducibility` and `provenanceAuthenticity`), plus `proofValidity` when the
claim declaration asks for it. A narrower declared `requiredAxes` list never
narrows this floor.

`capsuleResolveModelBinding(claimBinding, manifestBinding)` resolves a
claim-level `modelBinding` against the manifest-level binding (evidence
capsule contract section 3.3): a full binding object resolves to itself, a
`{"modelBindingDigest": ...}` reference resolves to the manifest-level
full binding when the digests agree, returns state `mismatch` when the
reference digest disagrees with the manifest-level binding, and state
`unresolved` when the manifest-level value is null, not a full binding, or
its own digest does not recompute.

`capsuleClaimAssessment(claim, observedAxes, manifestBinding = nil)`
recomputes one claim's per-axis assessment from verifier-supplied
observations. Each required axis
observation must be an object with exactly `status` (`PASS`, `FAIL`, or
`UNKNOWN`) and a non-empty string array `evidence`; malformed, missing, or
evidence-free entries project to `UNKNOWN`. The projected claim `status` is
`FAIL` when any required axis is `FAIL` or when a `direct_proof` carries a
non-null `modelBinding`, `PASS` only when every required axis is `PASS` and the
kind-specific binding is complete, and `UNKNOWN` otherwise. For
`adopted_model` and `replay_observation` claims the claim-level
`modelBinding` is resolved with `capsuleResolveModelBinding`: a reference
mismatch projects `FAIL`, and an unresolvable reference (including a null
`manifestBinding` argument) projects `UNKNOWN`. Unknown claim kinds are
`UNKNOWN` and emit no axes. The exported assessment is unchanged when the
claim carries a full binding object; the optional `manifestBinding`
argument has no effect on `direct_proof` claims. The helper is a pure library projection:
it adds no CLI surface, verdict, gate, or authority, and it does not produce
the underlying observations or resolve external anchors.

The claim proposition digest is bound to the resolved binding: for
`adopted_model` and `replay_observation` claims, `claim.proposition.digest`
must equal the resolved `modelBinding.propositionDigest`. A digest mismatch
projects `proofValidity = FAIL` (when `proofValidity` is required) and claim
`status = FAIL`; a missing binding or missing digest projects
`proofValidity = UNKNOWN` and claim `status = UNKNOWN`. This mirrors contract
section 6 row 9 rather than folding the failure into `status` alone.

`capsuleCertificatePropositionProblem(claim, cert)` binds the capsule claim
digest to the certificate proposition it denotes: `cert.leanProposition` must
be non-empty, a present `cert.propositionHash` must equal `sha256(leanProposition)`,
and `claim.proposition.digest` must equal `sha256:` plus that same hash. A
digest that matches nothing is rejected fail-closed.

`theoremIdentityOf` uses the same fail-closed target resolver as fresh kernel
execution (`leanObservationTarget`): an explicit `#print axioms <name>` wins,
otherwise exactly one `theorem`/`lemma` declaration is required. A `def` or an
ambiguous source resolves to no theorem identity.

`isPassingLeanObservation(observation, leanSource)` (in `cert_export.nim`) is
the Lean-only certificate-grade check used for capsule `proofValidity`: the
observation must be self-consistent (`kernelObservationValidationError` with an
absent Z3 observation), the mandatory plain `leanchecker` replay must have run
(no `leanchecker:unavailable` marker), and `verdict` must be `krPassed`.

### 12.3 Capsule Lean proof-axis observation projection

`capsuleLeanProofValidityObservation(observation, leanSource, manifest)`
projects a fresh `LeanObservation` and the manifest toolchain pins into the
`proofValidity` axis observation shape `{status, evidence}`. It returns `PASS`
with evidence `kernel-accept`, `leanchecker-plain`, and `axioms-observation`
only when the observation is self-consistent, observed, `krPassed`, and free
of the `leanchecker:unavailable` marker; the observed `theoremName` equals the
`leanObservationTarget` resolver result for `leanSource`; the manifest carries
exactly one `lean` toolchain entry whose version token matches the
observation's Lean version line; and exactly one `leanchecker` toolchain entry
whose `binarySha256` equals the checker SHA-256 recorded in the observation
`toolchainIdentity`. Axiom violations, `sorry`, kernel rejection, invalid
observations, theorem-target mismatch, malformed or ambiguous toolchain pins,
Lean version mismatch, and checker digest mismatch project `FAIL`. Unobserved
runs, timeout, missing input, internal error, an unavailable checker, a
missing checker digest, and missing toolchain pins project `UNKNOWN`. The
helper is a pure library projection and adds no CLI surface, verdict, gate, or
authority. The helper `capsuleObservedAxesFromLean(observation, leanSource,
manifest)` returned the `{"proofValidity": ...}` observedAxes subset for
`capsuleClaimAssessment`; it was unexported when the module reached the
exported-function ceiling (section 12.18), so callers now project the
`proofValidity` axis with `capsuleLeanProofValidityObservation` directly. The
reproducibility and provenance axes remain separate observations from their
own producers.


### 12.4 Observation envelope canonical digest and validator

`src/verification/cert_export.nim` implements the pure data-model leg of
`docs/spec/observation_envelope_contract.md` section 3 (`axiom.observation.v1`)
without changing existing certificate or capsule wires.
`ObservationEnvelopeSchema` and `ObservationDigestDomain` name the schema and
digest domain. `observationEnvelopeDigest(envelope)` returns `sha256:` plus the
SHA-256 of `"axiom.observation.v1\n"` followed by the canonical JSON (existing
RFC 8785 helper) of the envelope without `observationDigest`; a non-object
returns the empty string.

`observationEnvelopeProblem(envelope)` validates the closed envelope shape and
returns the empty string only when valid. It rejects unknown or missing
top-level fields and any forbidden assessment field (`status`, `verdict`,
`axes`, `proofValidity`, `reproducibility`, `provenanceAuthenticity`,
`trusted`, `requiredAxes`); enforces closed tokens for `kind`, `producer.mode`,
`input.inputKind`, `checker.mode`, `unavailableReason`, `queryForm`,
`rawSolverAnswer`, `replayResult`, and `unsupportedReason`; requires the
envelope `kind` and `inputKind` to agree (`lean_kernel`/`lean_source`,
`solver_query`/`smtlib2_query`, `replay_witness`/`replay_fixture`); requires
`sha256:` digests on identity-bearing fields; rejects unknown keys inside
producer, claim, input, toolchain entries, checker, and each kind-specific
outcome; requires unique toolchain names, a checker name matching exactly one
toolchain entry, `lean` plus `leanchecker` toolchain entries and a `plain` or
`fresh` `leanchecker` mode for `lean_kernel`, and `z3` with mode `solver` for
`solver_query`; validates the closed kind-specific outcome shapes with an
explicit boolean `checkerReplay` for `lean_kernel` and sorted deduplicated
`axiomSet`; requires `outcome.observed` to agree with `unavailableReason`, a
sha256 `outputDigest` when observed, and a closed `unavailableReason` plus
`unavailable` replay result when unobserved; requires `nonClaims` to be a
non-empty string array; validates `skippedChecks` namespaces and replay-skip
token agreement; rejects non-capsule-relative `input.evidenceRef` paths; and
recomputes `observationDigest` fail-closed. The validator is a pure library
function: it adds no CLI surface, verdict, gate, or authority and does not
produce observations or compute assessments.


### 12.5 Assessment record and supporting observation binding

`src/verification/cert_export.nim` also implements the structural validator
for the consumer-side `axiom.assessment.v1` record defined by
`docs/spec/observation_envelope_contract.md` section 5, exporting
`AssessmentSchema`, `assessmentRecordProblem`, and
`assessmentObservationBindingsProblem`. Existing certificate and capsule
wires are unchanged.

`assessmentRecordProblem(assessment)` returns the empty string only when the
record is structurally valid. It rejects unknown or missing top-level fields;
requires `schemaVersion` to be `axiom.assessment.v1`; validates the claim
triple (`specIdentity`, `propositionDigest`, `subjectBindingDigest`) with
sha256 digests for the latter two; validates `supportingObservations` as an
object whose keys are closed axis names and whose values are arrays of sha256
observation digests; validates `axes` as an object keyed by the same closed
axis names with each value containing exactly `status` (`PASS`, `FAIL`, or
`UNKNOWN`) and a non-empty-string `evidence` array (PASS and FAIL require at
least one evidence token); requires every axis present in `axes` to have a
matching key in `supportingObservations`; and rejects contradictory top-level
status projections: any axis `FAIL` requires `status` `FAIL`, and `status`
`PASS` requires at least one axis and every axis to be `PASS`. A `FAIL` or
`UNKNOWN` top-level status with all axes `PASS` remains structurally valid so
kind-specific contradictions or incomplete bindings can be represented
without erasing the axis distinction.

`assessmentObservationBindingsProblem(assessment, observations)` validates
the assessment record, validates every supplied `axiom.observation.v1`
envelope with `observationEnvelopeProblem`, indexes envelopes by their
recomputed `observationDigest`, and requires every digest listed in
`supportingObservations` to resolve to an envelope whose claim triple equals
the assessment claim. A missing digest, a non-binding claim, a duplicate
digest with a conflicting claim, or an invalid envelope returns a non-empty
reason; consumers fail closed by projecting the affected axis to `UNKNOWN`
and never use a non-empty result as positive evidence. The functions are pure
data-model checks: they add no CLI surface, verdict, gate, producer adapter,
or authority and do not compute axis observations.


### 12.6 Observation reproducibility projection and axis

`src/verification/cert_export.nim` implements the pure reproducibility
comparison helpers from `docs/spec/observation_envelope_contract.md` sections
5.2 and 6: `observationReproducibilityDigest` and
`reproducibilityAxisObservation`, with the internal
`observationReproducibilityProjection` helper. Existing certificate and
capsule wires are unchanged.

`observationReproducibilityProjection(envelope)` validates the envelope with
`observationEnvelopeProblem` and returns the identity-bearing projection
object containing `schemaVersion`, `kind`, `claim`, `input`, `toolchain`,
`checker`, `outcome`, and `skippedChecks`; it excludes `observationDigest`,
`producer`, `outputDigest`, `unavailableReason`, and `nonClaims` (plus
wall-clock timestamps, run IDs, hostnames, and producer-local paths, which
are not identity-bearing envelope fields). Invalid envelopes return nil.
`observationReproducibilityDigest(envelope)` returns the sha256 of the
canonical JSON of that projection, or the empty string when the envelope is
invalid.

`reproducibilityAxisObservation(first, second, firstRef, secondRef)` derives
the reproducibility axis observation shape `{status, evidence}`. It returns
PASS with evidence `fresh-runs-equal` only when both envelopes are valid and
observed, both producer modes are `fresh-process`, neither carries
`skippedChecks`, both evidence references are non-empty and distinct, both
observations bind the same claim triple, the two sealed observation digests
are distinct, and their reproducibility projection digests are equal. A
deterministic projection divergence with matching claim returns FAIL with
evidence `deterministic-divergence`. Two inputs with the same sealed
`observationDigest` return UNKNOWN with evidence
`observation-records-not-distinct`, so a single record copied twice cannot
establish reproducibility. Missing, invalid, unobserved, non-fresh, skipped,
copied-record, or indistinct evidence returns UNKNOWN and can never satisfy
reproducibility; `PASS` never implies `proofValidity`. The helper is a pure
library function and adds no CLI surface, verdict, gate, or authority.


### 12.7 Capsule projection from assessment records

`src/verification/cert_export.nim` projects a valid consumer-side
`axiom.assessment.v1` record into the existing capsule claim output wire
(`docs/spec/observation_envelope_contract.md` section 5.4, itself matching the
`capsuleClaimAssessment` shape). The existing `axiom.observation.v1` and
`axiom.assessment.v1` data models, certificate payloads, and the capsule
manifest wire are unchanged.

`capsuleObservedAxesFromAssessment(assessment)` returns an object containing
only the `proofValidity`, `reproducibility`, and `provenanceAuthenticity`
axis objects present in a structurally valid assessment
(`assessmentRecordProblem` empty); an invalid record returns an empty object
so every required axis fails closed to `UNKNOWN`.

`capsuleClaimAssessmentFromAssessment(claim, assessment, manifestBinding = nil,
observations = nil)` returns the existing `capsuleClaimAssessment` wire shape.
It projects the assessment's axes into `observedAxes` only when the
assessment is structurally valid, the assessment claim's `propositionDigest`
equals the claim proposition digest, and (when a non-nil `observations` array
is supplied) `assessmentObservationBindingsProblem(assessment, observations)`
is empty. Any failure projects empty `observedAxes`, leaving required axes
`UNKNOWN`; otherwise the existing `capsuleClaimAssessment` helper recomputes
the claim-kind axis floor, `modelBinding` resolution, and projected claim
status. The helpers add no axis computation, producer adapter, CLI surface,
verdict, gate, or authority.


### 12.8 Proof validity axis projection from Lean observation envelopes

`src/verification/cert_export.nim` implements
`proofValidityAxisObservation(envelope, manifest, expectedTheoremName = "")`,
the pure `lean_kernel` leg of the observation envelope contract sections 4 and
5.2. It returns the axis observation shape `{status, evidence}` and changes no
existing wire or adds authority.

The helper requires a structurally valid `axiom.observation.v1` envelope with
`kind = "lean_kernel"`, `outcome.observed = true`, no `lean-hazard:` or
`lean-target:` skip markers, no `leanchecker:unavailable` skip marker,
`outcome.kernelAccepted = true`, `outcome.checkerReplay = true`,
`checker.mode = "plain"`, equal non-empty `claim.propositionDigest` and
`outcome.propositionDigest`, a non-empty `outcome.theoremName` matching the
optional `expectedTheoremName`, and an `outcome.axiomSet` whose every member
is in `{propext, Classical.choice, Quot.sound}`. The capsule manifest must
carry exactly one `lean` and one `leanchecker` toolchain identity entry with
valid sha256 binary digests; the envelope's measured toolchain entries must
match their version and binary digest pins. `PASS` carries evidence
`kernel-accept`, `leanchecker-plain`, and `axioms-observation`.

Hazard and target rejections, kernel rejection, checker replay failure,
proposition or theorem target mismatch, disallowed axioms (including
`sorryAx`), and pin mismatches project `FAIL`. Invalid, non-lean, unobserved,
checker-unavailable, missing-digest, missing-target, fresh-only checker mode,
or missing-pin evidence projects `UNKNOWN`. Solver and replay observations
never receive `proofValidity = PASS`, and `PASS` here never implies
`reproducibility` or `provenanceAuthenticity`.


### 12.9 Replay witness observation binding and replay-unsupported recording

`src/verification/cert_export.nim` implements the consumer-side
`replay_witness` binding legs of
`docs/spec/observation_envelope_contract.md` sections 3.2, 7.2, and 7.3 for
#1174. Existing certificate, witness, observation, and capsule wires are
unchanged; the helpers add no gate, verdict, CLI surface, producer adapter, or
authority.

`replayWitnessBindingProblem(envelope, witnessPayload)` returns the empty
string only when the envelope is a structurally valid observed
`replay_witness` record with `replayResult = agreed`, the referenced
`axiom.proposition-disproved.v1` payload passes the shared witness validator,
and the envelope binds the payload: `outcome.witnessDigest` equals
`sha256:` plus SHA-256 of the payload lines joined by newline (the claim-v1
witness digest preimage), `outcome.replayEnvDigest` equals `sha256:` plus
`replay.envDigest`, and `outcome.stubStatus` / `outcome.assumptionStatus`
equal the payload's `replay.stubStatus` / `replay.assumptionStatus` lines.
Invalid, unobserved, disagreed, missing-payload, invalid-payload, or
mismatched evidence returns a non-empty reason and never confirms a
counterexample.

The replay-unsupported leg returns the empty string only when the envelope
is a structurally valid unobserved `replay_witness` record
with `replayResult = unavailable`, a closed `unsupportedReason` token
(`no-adapter`, `unsupported-call-shape`, `unsupported-type`,
`unsupported-toolchain`, `fixture-missing`, `subject-unavailable`,
`model-incomplete`), empty `witnessDigest` and `replayEnvDigest`, and a
matching `replay:<reason>` entry in `skippedChecks`. This is the explicit
replay-unsupported recording path; it never confirms `DISPROVED`.

`disprovedReplayObservationProblem(envelope, witnessPayload = @[])` applies
the structural negative-result rule of contract section 7.3: a
`DISPROVED`/`clDisproved` observation must be either an observed
replay-agreed witness bound to its payload or an explicit
replay-unsupported record. Disagreed, silent, invalid, or mismatched
observations return a non-empty reason. An empty return for an unobserved
record records replay-unsupported only and confirms nothing.


### 12.10 Provenance authenticity axis projection from an external anchor

`src/verification/cert_export.nim` implements the pure consumer-side
`provenanceAuthenticity` axis projection for #1174 (evidence capsule contract
sections 2.3, 5.1, and 5.2; observation envelope contract section 5.2). The
caller resolves the anchor externally (GitHub API or pinned policy) and passes
the record in; these helpers perform no network call and add no gate, verdict,
CLI surface, or authority.

The validator `provenanceAnchorProblem(anchor)` validates the externally
resolved anchor record whose schema is `axiom.external-anchor.v1`. The exact
fields are repository with id and fullName, run with id, attempt, path,
headSha, and referencedWorkflows entries of path and sha, artifact with id,
digest, and expired, mergeIdentity with sha, parent1, parent2, and tree, and
jobs with mintPrepare and mintPublish. Positive integer ids, 40-hex lowercase
OIDs, sha256 artifact digests, and non-empty strings are required.

`provenanceAnchorAxisObservation(manifest, resolvedAnchor, anchorClaim = nil,
expectedMintWorkflow = nil)` returns the axis shape `{status, evidence}`. A passing
result (`anchor-verified`, `mint-jobs-success`, `merge-identity-bound`) requires a
structurally valid manifest and anchor, a non-expired artifact, `success` for
both mint jobs, `repository.fullName == manifest.subject.repository`,
`manifest.subject.commit == run.headSha`, `mergeIdentity.sha == run.headSha`,
`mergeIdentity.tree == manifest.subject.tree`, the optional expected mint
workflow `{path, sha}` present in `referencedWorkflows`, and (when supplied)
`anchorClaim` structurally valid and equal to the resolved anchor on every
identity-bearing field (repository id/fullName, run id/attempt/path/headSha,
referenced-workflow path+sha set, artifact id/digest, mint job conclusions).
Missing or structurally invalid resolved anchor evidence, or an expired
artifact, is `UNKNOWN`; a valid anchor contradicting the manifest, jobs,
workflow pin, merge relation, or claim is `FAIL`. The helper never yields PASS
from a signature and never resolves the anchor itself.


### 12.11 Replay-unsupported observation builder

`src/verification/cert_export.nim` implements
`replayUnsupportedObservation(claim, input, toolchain, unsupportedReason)`,
the pure producer-side builder for an explicit replay-unsupported
`axiom.observation.v1` record (`docs/spec/observation_envelope_contract.md`
sections 3.1, 3.2, 7.2, and 7.3). It adds no replay execution, gate, verdict,
CLI surface, or authority.

The builder accepts only a closed
`unsupportedReason` token (`no-adapter`, `unsupported-call-shape`,
`unsupported-type`, `unsupported-toolchain`, `fixture-missing`,
`subject-unavailable`, `model-incomplete`) and a single-entry toolchain whose
entry name becomes the `fresh`-mode checker name. It emits a sealed unobserved
`replay_witness` envelope binding the supplied claim and input, with
`outcome.observed = false`, `outcome.replayResult = unavailable`, the closed
reason and matching `replay:<reason>` `skippedChecks` marker, empty
`witnessDigest`, `replayEnvDigest`, and `outputDigest`, fixed
`unavailableReason = unsupported-kind`, and `nonClaims`
`observation-is-not-assessment` plus `producer-identity-is-not-authority`.
The function recomputes `observationDigest` and validates the result with
`observationEnvelopeProblem`; an open reason, multi-entry or malformed
toolchain, or invalid claim/input returns nil. The record feeds
`disprovedReplayObservationProblem` as the explicit replay-unsupported leg:
it records that replay was not available and never confirms a disproof.


### 12.12 Replay witness observation builder

`src/verification/cert_export.nim` implements
`replayWitnessObservation(claim, input, toolchain, witnessPayload)`, the pure
producer-side projector of an observed replay-agreed
`axiom.observation.v1` record from an existing
`axiom.proposition-disproved.v1` witness payload
(`docs/spec/observation_envelope_contract.md` sections 3.1, 3.2, and 7.3). It
performs no replay and adds no gate, verdict, CLI surface, or authority.

The projector accepts only a valid claim and input object, a single-entry
toolchain whose entry name becomes the `fresh`-mode checker name, a non-empty
witness payload passing `propositionDisprovedPayloadProblem`, and payload
lines with a 64-hex `replay.envDigest`, non-empty `replay.stubStatus` and
`replay.assumptionStatus`, and a 64-hex `replay.outputDigest`. It emits a
sealed observed `replay_witness` envelope with
`outcome.replayResult = agreed`, `outcome.witnessDigest` equal to `sha256:`
plus the SHA-256 of the payload lines joined by newline,
`outcome.replayEnvDigest`, `outcome.stubStatus`, and
`outcome.assumptionStatus` copied from the payload lines, `outputDigest` from
`replay.outputDigest`, empty `unsupportedReason` and `skippedChecks`,
`unavailableReason` empty, and `nonClaims` `observation-is-not-assessment`
plus `producer-identity-is-not-authority`. The function recomputes
`observationDigest` and validates the result with
`observationEnvelopeProblem`; an inadmissible payload or malformed part
returns nil. The emitted record feeds `replayWitnessBindingProblem` and
`disprovedReplayObservationProblem` as the observed replay-agreed leg.


### 12.13 Assessment record builder from axis observations

`src/verification/cert_export.nim` implements
`assessmentRecordFromAxes(claim, supportingObservations, observedAxes)`, the
pure consumer-side constructor for the `axiom.assessment.v1` record of
`docs/spec/observation_envelope_contract.md` section 5.1. It computes no axis
observation itself and adds no gate, verdict, CLI surface, or authority.

The builder requires a structurally valid claim triple and a
`supportingObservations` object containing each of the three closed axes
(`proofValidity`, `reproducibility`, `provenanceAuthenticity`) mapped to an
array of sha256 observation digests; any missing axis, unknown axis, non-array
value, or non-digest entry returns nil. Each axis is projected with
`capsuleAxisObservation` semantics: a missing, malformed, non-closed-status,
or empty-evidence PASS/FAIL observation becomes `UNKNOWN` with empty evidence;
otherwise the supplied status and evidence are copied. The top-level `status`
is `FAIL` when any axis is `FAIL`, `PASS` only when all three axes are `PASS`,
and `UNKNOWN` otherwise. The result is re-validated with
`assessmentRecordProblem` and nil is returned if it would be structurally
invalid. Claim-to-observation digest binding remains the separate
`assessmentObservationBindingsProblem` step.


### 12.14 Lean observation envelope producer

`src/verification/cert_export.nim` implements
`leanObservationEnvelope(observation, leanSource, claim, toolchain,
propositionDigest = "", evidenceRef = "")`, the pure data-model projection from
an existing fresh `LeanObservation` into the producer-side
`axiom.observation.v1` `lean_kernel` envelope of
`docs/spec/observation_envelope_contract.md` sections 3 and 4. It runs no
process and adds no gate, verdict, CLI surface, or authority.

The projector requires a non-empty source whose sha256 equals
`observation.leanSourceDigest`, a structurally valid claim triple, an optional
sha256 `propositionDigest`, an optional capsule-relative `evidenceRef`, a
valid non-empty toolchain array of exact entries carrying `lean` and
`leanchecker`, and a parsed `toolchainIdentity` whose Lean version token
matches the `lean` entry and whose checker SHA-256 (when present) matches the
`leanchecker` `binarySha256` pin. Observed runs require a theorem name, a
sorted deduplicated axiom set, and a 64-hex output digest; unobserved runs
must not claim a theorem or axioms and carry a closed `unavailableReason`
(`timeout` for `krTimeout`, `input-missing` for `krMissingInput` without
skipped checks, `unsupported-kind` for source rejection, `internal-error`
otherwise).

The envelope uses producer `axiom-kernel-reexecution` with capability
`lean-kernel-replay` and mode `fresh-process`, `checker` `leanchecker` in
`plain` mode, `checkerReplay` true only for an observed `krPassed` run without
the `leanchecker:unavailable` marker, `kernelAccepted` equal to `observed`,
`outcome.propositionDigest` equal to the supplied digest when observed (empty
otherwise, so an incomplete observation cannot pass `proofValidity`), and
`input.probeInputDigest` set to the sha256 of the source plus the appended
`#print axioms <theoremName>` probe line only when the source has no explicit
`#print axioms` target. Observed `outputDigest` is `sha256:` plus the
observation output digest. The function recomputes `observationDigest` and
validates with `observationEnvelopeProblem`, returning nil on any
inadmissible observation, toolchain, claim, or input.


### 12.15 Solver observation envelope producer

`src/verification/cert_export.nim` implements `solverObservationEnvelope(o,
smtlib2Query, claim, toolchain, queryForm, rawSolverAnswer, evidenceRef = "")`,
the pure data-model projection from an existing fresh `Z3Observation` into the
producer-side `axiom.observation.v1` `solver_query` envelope of
`docs/spec/observation_envelope_contract.md` sections 3 and 4. It runs no
process and adds no gate, verdict, CLI surface, or authority.

The projector requires the exact smtlib2 query bytes whose sha256 equals
`o.queryDigest` (a digest without query bytes is rejected), a structurally
valid claim triple, an optional capsule-relative `evidenceRef`, a `queryForm`
of `query-error` or `check-sat`, a `rawSolverAnswer` of `sat`, `unsat`,
`unknown`, or `error` (observed `error` is rejected; unobserved runs accept
only `unknown` or `error`), a valid toolchain array carrying the `z3` entry
whose `binarySha256` equals `"sha256:"` plus the measured `o.binaryDigest`,
and, for observed runs, non-empty 64-hex `queryDigest`, `outputDigest`, and
`binaryDigest`. The raw answer is a recorded measured fact and is never
interpreted into a global polarity; assessments must read it through the
query form.

The envelope uses producer `axiom-z3-query` with capability `solver-query` and
mode `fresh-process`, `checker` `z3` in `solver` mode, `input.inputKind =
smtlib2_query` with `checkerInputDigest` equal to the query digest, observed
`outputDigest` equal to `"sha256:"` plus `o.outputDigest`, and a closed
`unavailableReason` for unobserved runs (`timeout` for `krTimeout`,
`input-missing` for `krMissingInput`, `checker-unavailable` for
`krZ3Error`/`krZ3Mismatch`, `internal-error` otherwise). The function
recomputes `observationDigest` and validates with `observationEnvelopeProblem`,
returning nil on any inadmissible input.


### 12.16 Provenance anchor resolver contract

`src/verification/cert_export.nim` implements
`ProvenanceAnchorResolverContractV1` (an exported const of type
`ProvenanceAnchorResolverContract`), `ProvenanceAnchorResolverEndpoints`, and
`provenanceAnchorResolutionProblem(contract, resolvedAnchor)`, the pure
description and result classifier for the caller-side resolution that produces
an `axiom.external-anchor.v1` record for `provenanceAnchorAxisObservation`
(evidence capsule contract sections 2.3, 5.1, and 5.2; ADR-0094). The
module performs no network call, file read, or credential access and adds no
gate, verdict, or authority.

The contract fixes a schema tag `axiom.anchor-resolver-contract.v1`, the
resolved anchor schema `axiom.external-anchor.v1`, the seven required endpoints
(`github.run`, `github.run.attempt`, `github.referencedWorkflows`,
`github.artifact`, `github.job.mintPrepare`, `github.job.mintPublish`,
`git.mergeIdentity`), caller-side-only resolution, no offline acceptance, and a
maximum of two attempts. The classifier returns `resolver-contract-invalid`
when any contract row is violated, `anchor-unavailable` when no resolved
anchor was supplied, `anchor-invalid: <reason>` when
`provenanceAnchorProblem` rejects the record, and the empty string only for a
valid contract plus valid anchor. The classifier decides nothing about
authenticity; `provenanceAnchorAxisObservation` remains the only axis
projection, and an offline consumer stays `UNKNOWN`.


### 12.17 Provenance anchor resolver

`src/verification/admission_artifact.nim` implements
`resolveProvenanceAnchor(fetch, repo, runId, runAttempt, artifactId)`, the
injected-transport resolver that produces the `axiom.external-anchor.v1`
record consumed by `provenanceAnchorProblem` and
`provenanceAnchorAxisObservation` (evidence capsule contract sections 2.3,
5.1, and 5.2; ADR-0094, ADR-0100). The transport is the injectable
`JsonFetcher` from `verification/ledger_side_ref` (`liveFetcher(token)` is the
live GitHub REST client; tests inject fakes). The module reads no credentials
itself and adds no gate, verdict, or authority.

Resolution performs five external reads through the fetcher: the repository
endpoint (`id`, `full_name`), the run attempt endpoint (`path`, `head_sha`,
`referenced_workflows`), the paginated attempt job list (the unique
`mint-prepare / prepare` and `mint-publish / publish` wrapper conclusions,
with `mint-prepare`/`mint-publish` accepted as alternate names; zero matches
become `missing`, more than one match fails closed as ambiguous, and an empty
conclusion becomes `incomplete`), the paginated run artifact list (the entry
with the requested artifact id, its `sha256:` digest and `expired` flag), and
the git commit object behind `run.head_sha` (`tree` and the two-parent
merge-queue shape `G^1`, `G^2`). `referenced_workflows[].path` must carry a
matching `@<sha>` suffix and a `.github/workflows/` segment, normalized to the
repository-relative `.github/workflows/<file>` path; the record lists the
seven-endpoint contract in `ProvenanceAnchorResolverContractV1`. Pagination
stops at `total_count` and fails closed when the bound of 20 pages or the
declared total is not met. Every missing, ambiguous, or malformed external
fact returns an error; a successful result is a structurally valid anchor
record whose `jobs` conclusions are still evaluated by
`provenanceAnchorAxisObservation` (an expired artifact resolves but projects
`UNKNOWN`, and a failed mint job projects `FAIL`).


### 12.18 Replay lane observation producer

`src/verification/cert_export.nim` implements
`replayLaneObservation(claim, input, toolchain, agreed, witnessPayload,
diagnostics)`, the pure language-neutral bridge from a replay lane attempt
result to the `axiom.observation.v1` `replay_witness` envelope
(`docs/spec/observation_envelope_contract.md` sections 3.1, 3.2, and 7.3;
ADR-0102). It performs no replay and adds no gate, verdict, CLI surface, or
authority.

An agreed attempt must carry empty diagnostics and is projected through
`replayWitnessObservation`, which requires a valid witness payload and emits
the observed replay-agreed record. A non-agreed attempt must carry an empty
witness payload; its diagnostics are classified into the closed
replay-unsupported taxonomy by a deterministic substring mapping and the
explicit unobserved record is built through `replayUnsupportedObservation`.
The closed mapping assigns diagnostics as follows:

- A diagnostic that names an unbound model parameter, a request for exactly
  one value parameter, or a missing composite model binding classifies as
  `model-incomplete`.
- A diagnostic that names a d2-agent value-parameter count, a d2-agent claim
  shape, or a harness compile failure classifies as `unsupported-call-shape`.
- A diagnostic that names an unparsable input literal, an unparsable observed
  result, a property outside the certified subset, or a harness render failure
  classifies as `unsupported-type`.
- A diagnostic that names a missing toolchain on PATH, a missing pinned Rust
  toolchain, a declared toolchain pin, or a measured toolchain channel
  classifies as `unsupported-toolchain`.
- A diagnostic that names missing harness output, a failed subject
  dependency resolution, or a non-directory replay dependency override
  classifies as `fixture-missing`.
- A diagnostic that names a missing or unreadable subject source, an
  undiscoverable subject repository root, unavailable subject git identity,
  subject tree drift during replay, or a replay build invocation mismatch
  classifies as `subject-unavailable`.

A disagreed replay (`rvDisagree:`), an empty diagnostic string, and any
diagnostic outside the closed mapping return nil, so a contradicted model is
never mislabeled as unsupported and an unrecognized failure produces no
record. Inconsistent attempts (agreement with diagnostics, or a non-empty
payload on a non-agreed attempt) also return nil. The projected record is
validated by `observationEnvelopeProblem` and accepted by
`disprovedReplayObservationProblem` as either the observed replay-agreed leg
or the explicit replay-unsupported leg.

To stay within the verification layer exported-function ceiling of 40, the
test-only `capsuleObservedAxesFromLean` helper was unexported when
`replayLaneObservation` was added; the section 12.3 projection remains
available through `capsuleLeanProofValidityObservation`.


### 12.19 Ticket-shaped cross-function call-sequence witness

`src/verification/counterexample_replay.nim` extends the language-neutral
`axiom.proposition-disproved.v1` witness with an optional, canonical
cross-function call sequence (ADR-0103). The extension is carried by three
witness lines and one input-line namespace:

- `witness.targets` lists the distinct step target symbols in first-use order,
  each as `<module>::<symbol>`, sharing one module path;
- `witness.callSequence.<index>` lines are contiguous from index `0`, each
  `variable = symbol(param=value, ...)` with identifier variable and parameter
  names, unique variables and parameters, and argument values that are either
  decimal/boolean literals or result variables of an earlier step;
- `witness.observedVar` equals the final step variable, and `witness.call`
  equals the final step call text;
- `input.<step>.<param>=<literal>` lines match the literal arguments exactly,
  one line per literal argument and none for variable-referencing arguments.

`propositionDisprovedPayloadProblem` validates the extension in a
fail-closed way. An absent extension passes unchanged, so every existing
single-call witness stays byte-identical. Any extension line requires the
complete shape: at least two steps and at least two distinct target symbols,
contiguous indices, no forward or unknown variable references, and the exact
target, observed-variable, final-call, and input-line agreement. Truncated,
reordered, or tampered sequences return a non-empty reason and are refused by
the negative-certificate writer and independent verification.

`replayConfirmedCallSequence(subjectRepoRoot, sourcePath, steps, postconditions)`
is the ticket-shaped replay adapter. It renders the harness with
`callSequenceHarnessSource(moduleName, steps)` (pure, deterministic): an
`include <module>` splice, one ordered `let` per step with collision-free
replay-local names mapped from the step variables, and the final observed
value echoed between the existing `AXIOM_REPLAY_BEGIN` and `AXIOM_REPLAY_END`
markers. No hand-written per-case Nim repro is added to the proof path. The
adapter reuses `runCounterexampleReplay`, so subject git/tree binding, the
GateEnvLock toolchain triple, worktree-stability predicate v2, and the
record/environment/output digests are the existing ones; the final observed
value is bound to `result` and the supplied postconditions are evaluated
concretely. Agreement returns a witness payload that carries the existing
envelope, the `witness.targets`, `witness.callSequence.<n>`, and
`witness.observedVar` lines, and the `input.<step>.<param>` lines. Any
non-agreement returns `agreed = false` with diagnostics and never produces a
payload; a malformed or non-replayable sequence returns the diagnostic
`rvUnavailable:call sequence witness is not replayable`, which
`replayLaneObservation` classifies as `unsupported-call-shape`. Authority
stays 0: the adapter observes and never promotes a verdict, and a replay
cannot turn a failed observation into a proof.

The adapter is language-neutral in its witness shape; `replayConfirmedCallSequence`
is the Nim replay path, and the Rust lane binding remains a follow-up slice.
To stay within the verification layer exported-function ceiling of 40, the
internal-only helpers `tokenNamesPackage` and `pkgRootProvidesModule` were
unexported when `callSequenceHarnessSource` and `replayConfirmedCallSequence`
were added.

### 12.20 Rust ticket-shaped call-sequence witness adapter

`src/verification/rust_replay_adapter.nim` binds the language-neutral
call-sequence witness (section 12.19, ADR-0103) to the Rust replay lane
(ADR-0105). The shared `CallSequenceStep` data model and the pure validation
helpers `isWitnessIdentifier`, `isWitnessLiteral`, `renderCallSequenceCall`,
and `witnessModulePath` are exported from `counterexample_replay.nim`; the
internal-only helpers `depPathEnvOverride`, `evalConcreteUnaryOp`, and
`nimbleStoreRoots` were unexported to keep the module at the exported-function
ceiling of 40.

`RustReplayConfig` gains an optional `harnessSource` field. When non-empty,
the replay path uses that source verbatim instead of the single-call
`renderRustReplayHarness` wrapper and folds its digest into the harness
directory seed; an empty value preserves every existing single-call replay
byte-for-byte. The pure `rustCallSequenceHarnessSource` renderer takes the
subject source path, the steps, and optional per-step boolean flags, and
returns an `include!` splice of the subject source, ordered `let` bindings
with collision-free replay-local names, the final observed value echoed
between the shared replay markers, and boolean call-site rendering driven by
the per-step flags. The `normalizeRustCallSequenceSteps` helper validates the
sequence and normalizes `0`/`1` boolean literals to `false`/`true`, so the
harness and the witness payload carry the same canonical values; anything not
replayable returns an empty sequence and the caller fails closed.

The `replayConfirmedRustCallSequence` adapter takes the subject repository
root, the subject source path, the steps, the postconditions, an optional
pinned channel, and per-step boolean flags, and replays the sequence through
`runRustCounterexampleReplay`, so subject git/tree binding, the measured Rust
toolchain identity, the pinned compile profile, worktree-stability predicate
v2, and the record/environment/output digests are the existing ones. The final
observed value is bound to `result` and the supplied postconditions are
evaluated concretely. Agreement returns the shared
`axiom.proposition-disproved.v1` payload with `witness.adapter=rust-replay-v1`
extended with `witness.targets`, `witness.callSequence.<n>`,
`witness.observedVar`, and `input.<step>.<param>` lines plus the Rust replay
record. Any non-agreement returns `agreed = false` with diagnostics and never
produces a payload; a malformed or non-replayable sequence returns
`rvUnavailable:call sequence witness is not replayable`, which
`replayLaneObservation` classifies as `unsupported-call-shape`. Authority
stays 0: the adapter observes and never promotes a verdict.

### 12.21 Portable evidence-capsule manifest emission builder

`src/verification/cert_export.nim` adds the pure builder
`capsuleManifestFrom(subject, claims, certificateSet, inventory, policyScope, toolchainIdentity, replayInputs, modelBinding, nonClaims)`
(ADR-0106). It assembles a complete `axiom.evidence-capsule.v1` manifest in the
contract field order of `evidence_capsule_contract.md` section 3.2, sets
`schemaVersion` and emits `signature: null`, sorts `certificateSet` ascending
by the raw bytes of `identityDigest` (section 8.3) and recomputes
`certificateSetDigest`, then recomputes `capsuleDigest` through the existing
`capsuleDigestOfManifest` encoding (section 8). It never reorders or repairs
`inventory`: the caller must supply entries already strictly sorted by unique
path, and an unsorted or duplicate inventory fails closed. Duplicate
`certificateSet` identity digests are rejected rather than deduplicated. The
builder returns nil when any part is nil, the certificate set is malformed, or
the assembled manifest fails `capsuleManifestProblem`; it performs no
filesystem access, adds no capsule writer or verifier change, no verdict, no
gate, no CLI surface, and no authority, and it is deterministic: the same
inputs produce byte-identical canonical JSON and the same digests. To stay
within the verification layer exported-function ceiling of 40, the
internal-only `certCasKey` helper was unexported and its single test caller now
uses a local test-side mirror.

`capsuleEmitDirectory(capsuleRoot, manifest, files)` (ADR-0106) emits one
capsule directory from caller-supplied file contents. The target root must be
absent or an existing empty directory; a non-empty root, symlink, or
non-directory is rejected without modification. Paths are validated with
`capsulePathProblem`, files must be strictly sorted by unique path and free of
directory-prefix conflicts, and the caller's manifest inventory is ignored:
the inventory is rebuilt from the supplied bytes with byte length and
`sha256:` digests, `capsuleDigest` is recomputed, `signature` is reset to null,
and the rebuilt manifest must pass `capsuleManifestProblem` before any write.
After writing the files and `manifest.json`, the directory is verified with
`capsuleDirectoryProblem`; if verification fails, the emitted directory tree
is removed (an existing empty root is restored empty) and the problem string
is returned, so no partial capsule is left behind. To stay within the
verification layer exported-function ceiling of 40, the internal-only
`capsuleSignatureProblem` helper was unexported and the signature negative
tests now exercise it through `capsuleManifestProblem`.

### 12.22 Evidence-capsule fresh-process verification CLI

`ax cert capsule-verify --capsule <dir> [--json]` exposes the existing
`capsuleDirectoryProblem` verifier as a read-only CLI surface so a fresh
process can re-verify one emitted evidence-capsule directory (manifest digest,
exact regular-file inventory, per-file size and sha256, and certificate body
identity binding) without any in-process state. Exit codes follow the `ax cert`
convention: 0 PASS, 1 FAIL, 2 usage.

**A1 amendment (ADR-0125 D7, v0.8.0)**: `--json` prints the closed schema
`axiom.cert-capsule-verify.v1`
(`docs/spec/schemas/axiom.cert-capsule-verify.v1.schema.json`,
`tests/specs/cert_capsule_verify_*.json`, contract test
`tests/cli/test_cert_capsule_verify_contract.nim`) with required fields
`schema`, `verdict`, `detail`, `capsuleIntegrity`, `claimAssessments`,
`claimStatus`, `assessmentCompleteness`, and `provenanceAnchorStatus`.
`capsuleIntegrity` reports the structural directory verification.
`claimAssessments` is the per-claim verifier projection (non-empty only after
the extended consumer recomputation succeeds); `claimStatus` is the projected
single-claim status (`UNKNOWN` when no assessment completed);
`assessmentCompleteness` is `COMPLETE` only when every claim assessment was
produced and the recomputation passed; `provenanceAnchorStatus` is the claim's
`provenanceAuthenticity` axis status (`UNKNOWN` with `anchor-missing` on the
offline path, never promoted to `PASS` without an external anchor, D8). The
optional `assessments` and `claims` arrays remain for existing extended-capsule
consumers. The subcommand adds no verdict, gate, authority, digest rotation, or
new verdict authority: extended verification recomputes the existing
`assessmentRecordFromAxes` / `capsuleClaimAssessmentFromAssessment` records
from capsule evidence and refuses unsupported claim kinds explicitly
(`direct_proof`/`adopted_model`/multi-claim capsules are unsupported, D2). It
lives in `src/cli/cert_cli.nim` and is dispatched outside the case-branch OCP
surface, beside `verify-export`.

### 12.30 Evidence-capsule export command and replay-material persistence (A1)

`ax prove` no longer accepts `--capsule-out` (ADR-0125 D1). It persists the
replay material for a replay-agreed disproof under the state root as a
best-effort sidecar (`<state>/capsule-replay/<unitKeySha256>.json` with the
witness payload, replay harness source, capsule-relative command template,
effective dependency search paths, and toolchain/host fields; plus
`<state>/capsule-replay/subject-fingerprint`). The sidecar never enters the
report schema or any verdict, and its write failure never changes the prove exit
or `runOutcome`. `ReplayRecord` gains additive `commandTemplate`,
`harnessSource`, and `depSearchPaths` fields; `replayConfirmedDisproof` returns
the record in an additive named tuple field.

`ax cert capsule-export --state-file <state> --out <dir> [--proposals <path>]
[--json]` is a separate follow-up command in `src/cli/cert_cli.nim`
(`emitCapsuleFromState`). It loads `<state>/logs/ax_proof_state.json` (or the
given state file), finds the single `clDisproved` row with a non-empty
`counterExample`, locates the matching claim-v1 `certRed` certificate by
`(claimId, specificationId)` with a recomputed v3 identity, loads the persisted
replay material whose payload equals the certificate witness payload, re-executes
the recorded replay harness once to confirm the recorded output digest, loads the
adopted spec overlay and the stored proposal document, reads the actual policy
(`config/policy/merge_admission.json`) and effective scope-lock bytes, and emits
one capsule via `capsuleManifestFrom`/`capsuleEmitDirectory`. Exit 0 emitted, 1
refusal, 2 usage. The emitter refuses zero or multiple disproved claims. The
verify-side extended path binds `policyScope` to the capsule policy/scope file
bytes (D5), requires a capsule-relative replay command template referencing
`<capsule-root>/inputs/replay_harness.nim`, verifies the harness bytes against
the witness fixture digest, and requires the replay dependency pin file to be a
well-formed JSON array (D4).

### 12.31 v0.8.0 release bump (A1 closure)

A1 changes the public CLI surface (`ax prove --capsule-out` removed; `ax cert
capsule-export` added), the public capsule-verify JSON surface, evaluation
semantics (D3/D4/D5/D7), and the contracts amended in §12.30, §12.31, and
`evidence_capsule_contract.md` §3.4/§4.4; productization contract §1c records
DC4/DC5/DC6 and the D2/D6/D8 amendments. The product version is bumped to
`0.8.0` in `axiom.nimble`, `lakefile.toml`, and
`config/runtime/axiom.runtime-contract.json`, and
`config/trusted_checker_closure.json` is re-anchored to the resulting tree.

### 12.32 v0.8.1 patch release (capsule policy bytes in the §1b bundle)

v0.8.0 shipped `ax cert capsule-export`, whose D5 `policyScope.policySha256`
binds the actual `config/policy/merge_admission.json` bytes read from the
bundle/repo root. The v0.8.0 release bundle did not carry that file, so on the
official immutable release assets export failed closed (`policy file
unreadable (config/policy/merge_admission.json)`) and a capsule could not be
produced from the published distribution. v0.8.1 is a patch release: no CLI,
JSON schema, verdict, or evaluation semantics change. It adds
`config/policy/merge_admission.json` (unmodified) to the §1b bundle inputs
(`tools/release/bundle_tool.nim`: `BundleInputPaths`, `BundleRequiredFiles`,
verify-time presence + JSON check; the `--repo-root` tree-equality leg covers
it as a tracked input) and records the package-surface amendment in
productization contract §1b. `axiom.nimble`, `lakefile.toml`, and
`config/runtime/axiom.runtime-contract.json` carry `0.8.1`; the trusted
checker closure is re-anchored to the resulting tree.

### 12.33 v0.9.0 release (Evidence Bundle v2: canonical export wiring + verifier distribution bundle)

v0.9.0 makes the run-scoped Evidence Bundle v2 surface operational end to end.
No admission verdict, gate, ruleset, required check, or merge authority
changes; `config/policy/**` bytes are untouched.

- **B1 canonical export wiring** (`evidence_bundle_v2.md` §2/§3/§11.2,
  `tools/ci/` workflow `axiom-operational-slice.yml`): the real producer run
  now executes `bin/ax cert export --vault <runtime vault> --out logs/cert-export
  --target src/core/orchestrator/orchestrator_api.nim::normalizeMaxWorkers --json`
  and `bin/ax cert verify-export --bundle logs/cert-export/vault --json`, records
  `logs/cert-export-verification.json`, uploads the export set inside
  `axiom-operational-slice-evidence`, and fails closed when either verdict is
  not PASS. `evidence-verify export` consumes the canonical export set
  (`--canonical-export <root>/vault`, required): it re-runs the canonical
  verifier `verifyBundle` (the same code `ax cert verify-export` runs) before
  reading any body, then selects the run's certificate by the existing
  run-scoped selection (`unitEvidenceRefs` + `runAccounting` SATISFIED/FRESH).
  The transitional `--vault` direct vault walk (`loadVaultCerts` /
  `findVaultCert` over a raw vault directory) is removed.
- **B2 verifier distribution bundle** (`evidence_bundle_v2.md` §12,
  `tools/release/evidence_verify_bundle.nim`, `release-ship.yml`,
  `productization_contract.md` §1b): the official release now carries a fifth
  asset `axiom-evidence-verify-vX.Y.Z-linux-x86_64.tar.gz`: the `evidence-verify`
  binary plus `manifest.json` (`axiom.evidence-verify-bundle.manifest.v1`),
  `SHA256SUMS`, and the runtime/policy/toolchain boundary files unmodified
  (`proofs/lean-toolchain`, `data/policy/z3_binary_checksums.json`,
  `config/runtime/axiom.runtime-contract.json`,
  `config/policy/merge_admission.json`, `config/policy/trust_surface_manifest.json`)
  plus the exporter boundary (`.axiom_root`, `data/verification_scope.lock`,
  `config/policy/epoch_manifest.json`,
  `config/policy/landing_required_gateway_tests.json`,
  `config/decision_binding.waiver.json`, `config/trusted_checker_closure.json`,
  `config/trusted_writer_set.json`) so the extracted kit is a complete
  `AXIOM_ROOT` for both `verify` and `export`.
  The manifest classifies each boundary file (`runtime`/`policy`/`toolchain`)
  and binds the set by `runtimeDigest`; assemble checks the two-assembly byte
  determinism self-check and the contract/release version binding (runtime
  contract `axiomVersion` == tag version). `attest-bundle` attests both tarballs
  and appends the verifier attestation to the same `attestation-bundle.jsonl`,
  verifying both offline via `gh attestation verify --bundle`; `publish`
  uploads, byte-verifies, and asserts five assets.
- **B2 required-leg profile** (`evidence_bundle_v2.md` §7): `evidence-verify
  verify --profile structure|kernel|admission` evaluates a required-leg
  profile over the reported leg statuses. A required leg that is `NOT_CHECKED`
  or `SKIPPED` makes the profile `INCOMPLETE`, which can never exit 0; leg
  statuses are reported verbatim (never relabeled) in the `--json` `profile`
  object (`name`, `required`, `missing`, `requiredLegStatus`, `complete`,
  `verdict`). Without `--profile` the documented 0/1/2/3 exit semantics are
  unchanged; a requested kernel leg whose prerequisites are absent keeps
  `KERNEL_SKIPPED` exit 3.

`axiom.nimble`, `lakefile.toml`, and `config/runtime/axiom.runtime-contract.json`
carry `0.9.0`. The verifier is outside the Tier C `ax` closure
(`src/verification/evidence_bundle/**`, `src/cli/evidence_verify.nim`,
`tools/release/evidence_verify_bundle.nim` are not checker-closure members);
the closure pin is unchanged (no member changed).

### 12.23 Claim-bound certificate binding on the sequential batch UAP path

The batch UAP sequential loop now carries the IR pipeline's `VerifiedClaim`
from the proof stage into the persisted certificate (ADR-0110).
`FinalReportCertInput` and `BudgetedPayload` gain a `verifiedClaim` field
defaulting to `none(VerifiedClaim)`. `stage2Budget` fills it only through the
private pure guard `attachableCertificateClaim(claim, evidence)`: the claim is
attached when `evidence` is present and the claim has outcome `clProved`, a
`kernelChecking` assurance profile, and non-empty `claimId`,
`specificationId`, and `policyId`. Solver-only pipeline claims (for example a
`clProved` claim whose assurance is not kernel-checked and that carries no
canonical evidence), `clUnknown` claims, and non-proved claims are withheld
and keep the legacy unbound certificate, so the writer's S2 consistency gate
is never handed a claim it would refuse. `stage3Proof` passes the carried claim
to `buildFinalNodeReport`, and `persistProvenCertificate` forwards it to
`writeCertificateFromUapResult` together with the claim's `semanticProfileId`.
`writeParallelCertificate` in `loop_depth_scheduler.nim` also forwards its
`FinalReportCertInput.verifiedClaim` and `semanticProfileId`, but the parallel
depth scheduler does not consume IR pipeline evidence today and constructs its
report with no claim, so parallel certificates remain unbound; parallel
claim binding is follow-up work.

For a bound proven claim the writer emits the existing claim-v1 fields:
`claimBindingContract=claim-v1`, `claimId`, `specificationId`, `policyId`, an
empty `subjectCommit` for non-disproof claims, `schemaVersion` promoted to
`axiom.certificate.v3`, and the claim's semantics hash in
`semanticProfileId`. Because the claim-derived status is written before the
canonical kernel and solver meta fields are populated, the P0 consistency
correction runs and records `reason=claim-derived-evidence-corrected`; the
final status and tier match the legacy projection for the same evidence
(`certGreen` with `dual-verified` when Z3 and Lean both passed). The
`identityDigest` is recomputed by `v3IdentityFromJson` over the extended
identity field set, and the closure verifier's `claimBindingProblem` and
identity recomputation accept the emitted certificate. Negative claim binding
(claim-v1 emission for a disproved claim) and parallel claim binding are not
part of this step; no verdict vocabulary, gate, authority, or claim rule
changes.


### 12.24 Claim-bound certificates for solver-only, disproof, and parallel paths

This extends 12.23 without changing any verdict vocabulary, claim derivation,
gate, or authority:

- **Solver-only `clProved`.** `prepareUapCertificateWrite` requires the
  evidence named by the claim's assurance profile. A kernel-checked `clProved`
  claim still requires `CanonicalLeanEvidence`. A solver-only `clProved`
  claim (`kernelChecking = false`, `solverEvidence = true`) requires a
  generated obligation (`obligationId` with the `obl:` prefix) and an actually
  executed `unsat` solver run (`solverHasExecuted(solverStatus, smtlib2)` and
  `solverStatus == "unsat"`). The writer projects such a claim to the canonical
  candidate status `certZ3Candidate` (`reason=claim-derived`), never to
  `certGreen` or the legacy `certZ3Verified` spelling. A
  `clInvalidEvidence` claim is always refused.
- **Negative certificate from a replay-confirmed disproof.** The sequential
  IR disproof terminal returns its payload immediately (no later terminal
  branch may overwrite it) and attaches the derived `clDisproved` claim through
  `attachableDisproofClaim` only when the witness payload is non-empty. The
  stage-2 failed-node path calls the shared `stages.writeDisprovedCertificate`
  helper, which persists a claim-bound `certRed` certificate. The helper
  resolves the certificate target from the witness `witness.target=<module>::<symbol>`
  line (so a carrier rename such as the ticket-wait lane still satisfies
  `negativeCertificateProblem`), loads the subject module from the configured
  source root when available, and calls the existing writer. Node status,
  report schema, and exit code are unchanged (the disproof still fails the
  node with exit code 1).
- **Parallel parity.** The parallel depth scheduler receives a per-node
  `ParallelClaimBinding` (claim, canonical evidence, witness payload, solver
  script, obligation verdict) built from the same scoped IR results as the
  sequential lane instead of the full IR result map. `applyParallelUapOutcome`
  passes those bindings into `buildFinalNodeReport`; `writeParallelCertificate`
  forwards the claim, canonical evidence, Lean proposition, obligation verdict,
  and witness payload to the writer. Disproof terminals (both the pre-sieve
  carve-out and the admitted `vsDisproved` terminal) attach the same claim and
  witness payload and persist the negative certificate on the main thread.
- **Replay toolchain stdlib hash.** `counterexample_replay.nim` measures the
  Nim stdlib `system.nim` at both `<nimdir>/lib/system.nim` and
  `<nimdir>/../lib/system.nim`, so a standard `bin/nim` + sibling `lib/` install
  records a non-empty `replay.stdlibHash` in the GateEnvLock fingerprint and
  the PROPOSITION_DISPROVED payload validates without environment-specific
  exceptions.


### 12.25 Fresh-process reproducibility record producer

`src/verification/cert_export.nim` implements
`reproducibilityRecordFrom(first, second, firstRef, secondRef)` and
`reproducibilityRecordProblem(record)`, the pure producer and validator for
the sealed `axiom.reproducibility-record.v1` record over two fresh-process
`axiom.observation.v1` envelopes
(`docs/spec/observation_envelope_contract.md` sections 5.2 and 6; ADR-0111).
It runs no process and adds no gate, verdict, CLI surface, or authority.

The record object has exactly `schemaVersion`, `recordDigest`, `claim`,
`runs`, and `axis`. The `claim` object is the assessment-shaped triple
(`specIdentity`, `propositionDigest`, `subjectBindingDigest`). `runs` is an
array of exactly two entries, each with exactly `evidenceRef`, `observation`,
and `projectionDigest`, where `observation` is the complete sealed
`axiom.observation.v1` envelope and `projectionDigest` is the canonical
reproducibility projection digest of that envelope. `axis` is the
`reproducibilityAxisObservation` result derived from the two envelopes and
their evidence references. `recordDigest` is `sha256:` plus the SHA-256 of
`"axiom.reproducibility-record.v1\n"` followed by the canonical JSON of the
record without `recordDigest`.

The producer validates both envelopes with `observationEnvelopeProblem`,
requires both producer modes to be `fresh-process`, requires capsule-relative
evidence references that are valid, non-empty, and distinct, requires the
same claim triple, and rejects a single observation record copied twice by
requiring distinct `observationDigest` values. The derived axis carries PASS
with `fresh-runs-equal` for two observed runs with equal identity-bearing
projection, FAIL with `deterministic-divergence` for a deterministic
projection divergence, and UNKNOWN for unobserved or skipped evidence. Any
inadmissible pairing or any assembled record that fails the validator returns
nil. The validator recomputes each run claim binding, projection digest,
distinctness, the axis, and the record digest, returning the empty string only
for a valid record.

To stay within the verification layer exported-function ceiling of 40, the
test-only `observationReproducibilityProjection` and
`capsuleObservedAxesFromAssessment` helpers were unexported; both remain
module-internal, and the reproducibility digest and capsule assessment
projection stay available through the exported APIs. The existing
`reproducibilityAxisObservation` helper now also returns UNKNOWN with
`observation-records-not-distinct` when both inputs are the same sealed
observation record, closing the copied-record case required by section 6 rule
1 of the observation envelope contract.

### 12.26 Three-axis assessment assembly from evidence inputs

`src/verification/cert_export.nim` adds
`assessmentRecordFromEvidence(claim, manifest, leanEnvelope,
reproducibilityRecord, anchor, expectedTheoremName = "")` (ADR-0114), a pure
consumer-side assembly of one `axiom.assessment.v1` record from the three axis
evidence inputs defined by `docs/spec/observation_envelope_contract.md`
section 5. It runs no process, reads no filesystem, and adds no verdict, gate,
CLI surface, or authority.

The `claim` argument is the assessment claim triple (`specIdentity`,
`propositionDigest`, `subjectBindingDigest`); any other shape returns nil. The
`proofValidity` axis is projected by `proofValidityAxisObservation` from a
sealed `axiom.observation.v1` envelope only when the envelope passes
`observationEnvelopeProblem` and its claim triple equals the assessment claim.
The `reproducibility` axis is taken from a sealed
`axiom.reproducibility-record.v1` record only when the record passes
`reproducibilityRecordProblem` and its claim triple equals the assessment
claim; both run observation digests are listed as supporting observations. The
`provenanceAuthenticity` axis is projected by
`provenanceAnchorAxisObservation(manifest, anchor)` and lists no supporting
observation digest because an external anchor is not an observation envelope.

Missing, invalid, or claim-mismatched evidence leaves the affected axis UNKNOWN
with `observation-missing`, `observation-invalid`, or `claim-mismatch`
respectively and does not list its digest in `supportingObservations`. Every
listed digest resolves through `assessmentObservationBindingsProblem` against
the supplied observations, and the assembled record is re-validated with
`assessmentRecordProblem`; nil is returned when either check fails. The
existing projections keep their own rules, so a claim-bound Lean envelope with
mismatching pins or theorem target produces FAIL, deterministic reproducibility
divergence stays FAIL, and a valid anchor that contradicts the manifest stays
FAIL.

To stay within the verification layer exported-function ceiling of 40, the
internal-only `capsuleModelBindingDigest` helper was unexported; the capsule
manifest validator still enforces the full-binding digest recomputation, and
the negative tests cover a tampered full binding through
`capsuleManifestProblem`.

### 12.27 Rust lane kernel-accepted verifiedClaim binding

`src/verification/rust_obligation_render.nim` adds
`rustKernelClaim(canonical, specPost)` (ADR-0115), the Rust lane counterpart
of `deriveKernelClaim`. It captures one `SpecificationArtifact` from the same
precondition set the renderer emits (`buildWidthPreconditions` over the
inlined derivation body) plus the caller's spec postcondition, captures the
evidence bundle, and derives the claim through `deriveClaim` with proof signal
`psKernelAccepted` (`assurance.kernelChecking=true`, never `psUnsat`). It
returns none when the postcondition is nil, the canonical fails validation,
the derivation fails, or the function has no parameters; the renderer's
zero-parameter refusal stays the same.

`src/verification/rust_rust_pipeline.nim` passes the derived claim to
`writeCertificateFromUapResult` as `verifiedClaim` with its
`semanticProfileId`. A kernel-accepted Rust certificate therefore carries
`claimBindingContract=claim-v1`, `claimId`, `specificationId`, and `policyId`,
and it projects the evidence-corrected Lean-only `certLeanVerified` status
with reason `claim-derived-evidence-corrected` instead of the legacy
`uap-lean-verified` reason. The extraction-bounded `rustBoundedClaim` gate is
kept unchanged; both the claim consistency gate and the bounded-claim gate
must succeed before the certificate is written.

`rustCanonicalToIrFuncDef` became a `func` so the claim derivation stays
compiler-proven pure. No new certificate field, wire digest, gate, verdict,
or authority is added.

### 12.28 Rust lane replay-confirmed disproof claim binding

`src/verification/rust_obligation_render.nim` adds
`rustDisproofClaim(canonical, specPost)` (ADR-0117), the negative counterpart
of `rustKernelClaim`. It shares the claim construction through a private
helper: the specification artifact is captured from the same precondition set
and postcondition as the kernel claim (so both claims over one obligation
share one `specificationId`), and the proof signal is `psCounterexample`,
which derives `clDisproved` with `assurance.solverEvidence=true`,
`kernelChecking=false`, and `replayability=false`. The function returns none
when the shared derivation fails or the derived outcome is not `clDisproved`,
so no non-disproved claim can reach the negative certificate writer.

`confirmRustKernelCounterexample` in
`src/verification/rust_rust_pipeline.nim` now also returns the SMT script
that produced the SAT model. When the kernel decline is replay-confirmed,
`rustSubjectIssuance` derives the disproof claim and calls the private
`writeRustDisproofCertificate` helper before the existing kernel block. The
helper mirrors `batch_uap/stages.writeDisprovedCertificate`: the witness
target line selects the certificate module and symbol so
`negativeCertificateProblem` target binding holds, the subject source is
read from the subject root when present (otherwise the carried source is
used), `irHash` is `sha256(module & symbol & source)`, and
`writeCertificateFromUapResult` is called with `solverStatus="sat"`, the
confirmed SMT script, the disproof claim, and the confirmed witness payload.
The emitted certificate carries `status=certRed`, `reason=claim-derived`,
`claimBindingContract=claim-v1`, `claimId`, `specificationId`, `policyId`,
`subjectCommit` equal to the witness `replay.subjectGitRef`, and the
confirmed `counterExample` payload; it passes journal-free closure
verification when the source root contains the witness module file.

`RustIssuanceRecord` gains additive `disproofCertPath` and
`disproofCertProblem` fields. A written certificate sets
`disproofCertPath`; a writer refusal records the refusal text in
`disproofCertProblem`. The existing blocking stage `kernel`, the confirmed
block reason, the lane status `failed`, and the exit contract are unchanged,
and no manifest row is added for the negative certificate. The Rust lane
report entry for a non-issued target carries `disproofCertPath` when present
(and `disproofCertProblem` on writer refusal), and the lane log records a
`DISPROVED certificate persisted` line.

No new certificate field, wire digest, gate, verdict, or authority is added;
the negative certificate is projected through the existing writer and closure
verifier.

### 12.29 Claim-path replay witness record for DISPROVED claim IR v2 results

`src/cli/proposition_intake.nim` adds an additive `replayWitness` object to
the `claim-output-v1` record when the derived claim outcome is `clDisproved`
(ADR-0120). The record binds `claimId`, `specDigest`, `subjectRepository`,
`subjectCommit`, `claimOutcome`, `solverStatus`, `modelComplete`, and
`modelDigest` (`sha256:` followed by the SHA-256 of the deterministic sorted
model JSON), plus `observed`, `replayResult`, `unsupportedReason`,
`witnessDigest`, and `witnessPayload`. Claim IR v2 targets are opaque labels
with no bound subject replay adapter, so the record carries
`observed=false`, `replayResult="unavailable"`, `unsupportedReason` equal to
the closed token `model-incomplete` when `modelComplete` is false or
`no-adapter` when the model is complete, an empty `witnessDigest`, and an
empty `witnessPayload`; no adapter observation is fabricated and missing
replay is never silent. A future adapter that observes a replay supplies
`observed=true`, `replayResult="agreed"`, the shared
`axiom.proposition-disproved.v1` payload, and its digest; disagreed or
unavailable replay stays `replay-unsupported`. Non-disproved outputs omit the
field. The record is deterministic (no timing or path fields) and leaves the
existing `claimCertificate`, verdict display, and lane replay wires unchanged.
