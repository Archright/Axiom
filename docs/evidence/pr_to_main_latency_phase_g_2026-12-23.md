# PR to main latency: Phase G measurement log (draft)

This record collects real latency measurements for the 10-minute target
(first push -> PR green -> merge queue required green -> native merge)
after the scoped B/G func-first oracle (#1514) and the verify-contract lane
optimization (#1516).

Measurements are appended as they are taken; this is a documentation-only
change used to exercise the scoped func-first path (expected: mode=scoped,
affected_modules=0).