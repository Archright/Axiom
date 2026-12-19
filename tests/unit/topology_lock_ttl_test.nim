## Unit tests for TopologyLock transitional TTL timestamp handling.
import std/[tables, times, unittest]
import core/topology/lock
import core/types/hubs/topology_hub

proc makeLock(createdAt: string): TopologyLock =
  result.schema = "test"
  result.modules = initTable[string, ModuleEntry]()
  result.shards = initTable[string, ShardEntry]()
  result.transitionalModules = initTable[string, TransitionalEntry]()
  result.modules["mod-1"] = ModuleEntry(
    currentPath: "src/core/sample.nim",
    initialPath: "src/core/sample.nim",
    history: @[])
  result.transitionalModules["mod-1"] = TransitionalEntry(
    createdAt: createdAt,
    resolvedAt: "")

suite "TopologyLock transitional TTL timestamp parsing":
  let reference = dateTime(2026, mJan, 11, 0, 0, 0, 0, utc())

  test "UTC Z timestamp at exact boundary is not expired":
    let v = checkTransitionalTTLWithTime(
      makeLock("2026-01-01T00:00:00Z"), 10, reference)
    check v.len == 0

  test "UTC timestamp one day over max age is expired":
    let v = checkTransitionalTTLWithTime(
      makeLock("2026-01-01T00:00:00Z"), 9, reference)
    check v.len == 1
    check v[0].kind == vkTransitionalExpired
    check v[0].moduleId == "mod-1"
    check v[0].path == "src/core/sample.nim"

  test "positive and negative offsets normalize to UTC":
    let plus = checkTransitionalTTLWithTime(
      makeLock("2026-01-01T00:00:00+00:00"), 9, reference)
    let minus = checkTransitionalTTLWithTime(
      makeLock("2025-12-31T19:00:00-05:00"), 9, reference)
    check plus.len == 1
    check minus.len == 1

  test "leap day is accepted and non-leap Feb 29 is rejected":
    let leapRef = dateTime(2024, mMar, 1, 0, 0, 0, 0, utc())
    check checkTransitionalTTLWithTime(
      makeLock("2024-02-29T00:00:00Z"), 0, leapRef).len == 1
    check checkTransitionalTTLWithTime(
      makeLock("2025-02-29T00:00:00Z"), 0, reference).len == 0

  test "invalid timestamps are skipped":
    let v = checkTransitionalTTLWithTime(
      makeLock("not-a-timestamp"), 0, reference)
    check v.len == 0

  test "resolved transitional entries are skipped":
    var lock = makeLock("2020-01-01T00:00:00Z")
    lock.transitionalModules["mod-1"].resolvedAt = "2020-01-02T00:00:00Z"
    check checkTransitionalTTLWithTime(lock, 0, reference).len == 0
