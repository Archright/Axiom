import std/times
import gate/runners/layer_enforcement_gate

let expiry = "2026-12-12"

doAssert not dateFormExpired(expiry, dateTime(2026, mDec, 12, 0, 0, 0))
doAssert not dateFormExpired(expiry, dateTime(2026, mDec, 12, 23, 59, 59))
doAssert dateFormExpired(expiry, dateTime(2026, mDec, 13, 0, 0, 0))
doAssert not dateFormExpired("2027-01-01", dateTime(2026, mDec, 31, 23, 59, 59))
doAssert dateFormExpired("not-a-date", dateTime(2026, mDec, 12, 12, 0, 0))

echo "layer enforcement expiry tests PASS"
