# PR-venue text-gate acceptance fixture (2026-12-04)

This file is a deliberate acceptance fixture for the publication-integrity
PR preflight introduced by PR #995. The first revision adds one non-ASCII
prose line. The required `publication-integrity` check must fail and the
pull request must produce zero `merge_group` runs. The second revision
replaces the line with English text so the same pull request can proceed
through the merge queue.

Fixture line (intentionally non-ASCII):
이 줄은 PR preflight가 비ASCII 추가 줄을 거부하는지 확인하는 fixture입니다.

Expected observation: publication-integrity FAILURE, zero merge_group runs.
