## Lane dispatch equipped disclosure — `ax capability` authority unit tests
## (byo_agent_proposition_contract.md section 11 A13; BYOA 5.1 review defect fix;
## ADR-0107 family/adapter/instance separation).
##
## Measured here (the committed config/spec catalog is the fixture — the
## engine is the SSOT, the CLI only projects):
##   1. Distribution: exactly 8 EQUIPPED entries + SPEC-LIBP2P-VARINT-RT as
##      the sole NOT_EQUIPPED entry (the ticket-wait lane ships flipped from
##      birth; it is adapter-equipped).
##   2. All 7 equipped lanes are flipped adapter arms: the beta-composition
##      (base36 sizing relational, capBetaComposition) and term-splice
##      (base32 rem, capTermSplice) entries have flipped adapters
##      (capabilityAdapterFor some) and ARE equipped through them
##      (laneDispatchEquipped true) — the legacy overlay/remOverlay cascade
##      in prepareProofRun is removed, so dispatch is adapter-only.
##   3. The divergence set between capabilityAdapterFor and
##      laneDispatchEquipped is EMPTY — every entry's verdicts agree
##      (equipped ⇔ adapter present).
##   4. The disclosure separates four concepts as distinct keys per entry:
##      laneFamily (reusable family), adapterEquipped (dispatch truth, with
##      legacy status mirroring it), subjectReachable/subjectReachableReason
##      (declared subject symbol kinds vs the closed pre-sieve vocabulary),
##      and subjectInstance (subject-bound identity projected read-only from
##      the entry and entry.raw).
##   5. #1745: SPEC-LIBP2P-BV-SLICE stays EQUIPPED (adapterEquipped true) while
##      subjectReachable is false / reason subject-symbol-kind-unsupported
##      (its declared symbol kind is `template`); entries without a declared
##      symbolKinds map project null (never invented).

import std/[json, options, strutils, unittest]
import ../../src/core/results
import ../../src/cli/axiom_engine
import ../../src/cli/capability_cli
import ../../src/cli/external_subject_registry

proc committedCatalog(): ExternalSubjectRegistry =
  let regRes = loadExternalSubjectRegistry()
  if regRes.isErr:
    raise newException(ValueError, "committed catalog unavailable: " & regRes.error)
  regRes.get()

proc disclosure(): JsonNode =
  capabilityDisclosureJson(committedCatalog().entries)

proc entryFor(entries: seq[RegistryEntry]; specId: string): RegistryEntry =
  for entry in entries:
    if entry.specId == specId:
      return entry
  raise newException(ValueError, "registry entry not found: " & specId)

suite "lane dispatch equipped disclosure — flipped adapters are dispatch truth":
  test "committed catalog: 8 EQUIPPED + SPEC-LIBP2P-VARINT-RT sole NOT_EQUIPPED":
    let reg = committedCatalog()
    var equipped = 0
    var notEquipped: seq[string] = @[]
    for entry in reg.entries:
      if laneDispatchEquipped(entry):
        inc equipped
      else:
        notEquipped.add(entry.specId)
    check equipped == 8
    check notEquipped == @["SPEC-LIBP2P-VARINT-RT"]

  test "ticket-wait lane ships flipped from birth: adapter some, laneDispatchEquipped true":
    let reg = committedCatalog()
    var entryOpt = none(RegistryEntry)
    for entry in reg.entries:
      if entry.specRelPath == ticketWaitRegistryEntryRelPath:
        entryOpt = some(entry)
        break
    check entryOpt.isSome
    let entry = entryOpt.get
    check entry.specId == "SPEC-LIBP2P-TICKET-WAIT"
    check entry.capability == capTicketWait
    check entry.precedence == 80
    check entry.presence == ppOptional
    check capabilityAdapterFor(entry).isSome
    check laneDispatchEquipped(entry)

  test "flipped adapter arms: adapter some, laneDispatchEquipped true":
    let reg = committedCatalog()
    for relPath in [base36RelationalRegistryEntryRelPath,
                    base32RemRegistryEntryRelPath]:
      var entryOpt = none(RegistryEntry)
      for entry in reg.entries:
        if entry.specRelPath == relPath:
          entryOpt = some(entry)
          break
      check entryOpt.isSome
      let entry = entryOpt.get
      check capabilityAdapterFor(entry).isSome
      check laneDispatchEquipped(entry)

  test "adapter vs dispatch-truth divergence is empty":
    let reg = committedCatalog()
    var diverged: seq[string] = @[]
    for entry in reg.entries:
      if laneDispatchEquipped(entry) != capabilityAdapterFor(entry).isSome:
        diverged.add(entry.specRelPath)
    check diverged.len == 0

suite "capability disclosure - lane family, adapter equipped, subject instance":
  test "every entry carries the three separated concepts as distinct keys":
    let doc = disclosure()
    let caps = doc["capabilities"]
    check caps.len == committedCatalog().entries.len
    for item in caps:
      check item.hasKey("laneFamily")
      check item.hasKey("adapterEquipped")
      check item.hasKey("subjectReachable")
      check item.hasKey("subjectReachableReason")
      check item.hasKey("subjectInstance")
      check item.hasKey("status")
      check item.hasKey("laneClass")
      check item.hasKey("specRelPath")
      check item.hasKey("specId")
      check item["adapterEquipped"].kind == JBool
      check item["laneFamily"].kind == JString
      check item["subjectReachable"].kind in {JBool, JNull}
      check item["subjectReachableReason"].kind in {JString, JNull}
      check item["subjectInstance"].kind == JObject
      let instance = item["subjectInstance"]
      for key in ["specRelPath", "specId", "ruleId", "precedence", "presence",
                  "repository", "commit", "module", "symbols", "sourceLines",
                  "blobSha256"]:
        check instance.hasKey(key)

  test "adapterEquipped agrees with laneDispatchEquipped and legacy status":
    let reg = committedCatalog()
    let doc = disclosure()
    let caps = doc["capabilities"]
    for i, entry in reg.entries:
      let item = caps[i]
      let equipped = laneDispatchEquipped(entry)
      check item["adapterEquipped"].getBool() == equipped
      check item["status"].getStr() ==
        (if equipped: "EQUIPPED" else: "NOT_EQUIPPED")
      check item["adapterEquipped"].getBool() ==
        (item["status"].getStr() == "EQUIPPED")

  test "laneFamily agrees with capability and legacy laneClass":
    let reg = committedCatalog()
    let doc = disclosure()
    let caps = doc["capabilities"]
    for i, entry in reg.entries:
      let item = caps[i]
      check item["laneFamily"].getStr() == $entry.capability
      check item["laneFamily"].getStr() == item["laneClass"].getStr()
      check item["specId"].getStr() == entry.specId
      check item["specRelPath"].getStr() == entry.specRelPath
      check item["laneClass"].getStr() == $entry.capability

  test "subjectInstance identity matches the registry entry":
    let reg = committedCatalog()
    let doc = disclosure()
    let caps = doc["capabilities"]
    for i, entry in reg.entries:
      let instance = caps[i]["subjectInstance"]
      check instance["specRelPath"].getStr() == entry.specRelPath
      check instance["specId"].getStr() == entry.specId
      check instance["ruleId"].getStr() == entry.ruleId
      check instance["precedence"].getInt() == entry.precedence
      check instance["presence"].getStr() == $entry.presence

  test "subjectInstance declared fields are projected from entry.raw only":
    let entries = committedCatalog().entries
    let doc = disclosure()
    for i, entry in entries:
      let instance = doc["capabilities"][i]["subjectInstance"]
      let subjectNode = entry.raw{"subject"}
      if subjectNode.isNil:
        for field in ["repository", "commit", "module", "symbols",
                      "sourceLines", "blobSha256"]:
          check instance[field].kind == JNull
      else:
        check instance["repository"].getStr() ==
          subjectNode{"repository"}.getStr()
        if subjectNode.hasKey("commit"):
          check instance["commit"].getStr() == subjectNode["commit"].getStr()
        else:
          check instance["commit"].kind == JNull
        check instance["module"].getStr() == subjectNode{"module"}.getStr()
        check instance["symbols"] == subjectNode["symbols"]
        check instance["sourceLines"].getStr() ==
          subjectNode{"sourceLines"}.getStr()
        if subjectNode.hasKey("blobSha256"):
          check instance["blobSha256"].getStr() ==
            subjectNode["blobSha256"].getStr()
        else:
          check instance["blobSha256"].kind == JNull

  test "absent subject block projects as nulls, never invented values":
    let entries = committedCatalog().entries
    let entry = entryFor(entries, "JRPC-ERRCLASS")
    let doc = capabilityDisclosureJson(@[entry])
    let instance = doc["capabilities"][0]["subjectInstance"]
    check instance["repository"].kind == JNull
    check instance["commit"].kind == JNull
    check instance["module"].kind == JNull
    check instance["symbols"].kind == JNull
    check instance["sourceLines"].kind == JNull
    check instance["blobSha256"].kind == JNull
    check instance["specId"].getStr() == "JRPC-ERRCLASS"
    check instance["precedence"].getInt() == 70
    check instance["presence"].getStr() == "optional"

  test "laneFamilies groups specRelPath values by laneFamily":
    let doc = disclosure()
    let families = doc["laneFamilies"]
    check families.kind == JObject
    for item in doc["capabilities"]:
      let family = item["laneFamily"].getStr()
      check families.hasKey(family)
      var found = false
      for member in families[family]:
        if member.getStr() == item["specRelPath"].getStr():
          found = true
      check found

  test "subjectReachable discloses the declared template kind without changing status":
    let reg = committedCatalog()
    let doc = disclosure()
    for i, entry in reg.entries:
      let item = doc["capabilities"][i]
      if entry.specId == "SPEC-LIBP2P-BV-SLICE":
        check item["status"].getStr() == "EQUIPPED"
        check item["adapterEquipped"].getBool() == true
        check item["subjectReachable"].kind == JBool
        check item["subjectReachable"].getBool() == false
        check item["subjectReachableReason"].getStr() ==
          "subject-symbol-kind-unsupported"
      else:
        check item["subjectReachable"].kind == JNull
        check item["subjectReachableReason"].kind == JNull

  test "subjectReachable projection: routine kinds true, unknown kinds null":
    let entries = committedCatalog().entries
    var routine = entryFor(entries, "SPEC-LIBP2P-BV-SLICE")
    routine.raw = routine.raw.copy()
    routine.raw["subject"]["symbolKinds"]["toOpenArray"] = %"proc"
    let routineDoc = capabilityDisclosureJson(@[routine])
    check routineDoc["capabilities"][0]["subjectReachable"].kind == JBool
    check routineDoc["capabilities"][0]["subjectReachable"].getBool() == true
    check routineDoc["capabilities"][0]["subjectReachableReason"].kind == JNull
    var unknown = entryFor(entries, "SPEC-LIBP2P-BV-SLICE")
    unknown.raw = unknown.raw.copy()
    unknown.raw["subject"]["symbolKinds"]["toOpenArray"] = %"mystery"
    let unknownDoc = capabilityDisclosureJson(@[unknown])
    check unknownDoc["capabilities"][0]["subjectReachable"].kind == JNull
    check unknownDoc["capabilities"][0]["subjectReachableReason"].kind == JNull

  test "ordering and determinism across two calls are identical":
    let first = disclosure()
    let second = disclosure()
    check $first == $second
    let reg = committedCatalog()
    let caps = first["capabilities"]
    for i, entry in reg.entries:
      check caps[i]["specRelPath"].getStr() == entry.specRelPath
      check caps[i]["specId"].getStr() == entry.specId
    check first["axiomVersion"].kind == JString

suite "capability disclosure - reachability field (issue #1750)":

  test "every entry carries reachability.reachable == adapterEquipped and a reason":
    let doc = disclosure()
    for item in doc["capabilities"]:
      check item.hasKey("reachability")
      let reach = item["reachability"]
      check reach.kind == JObject
      check reach["reachable"].kind == JBool
      check reach["reachable"].getBool() == item["adapterEquipped"].getBool()
      check reach["reason"].kind == JString
      check reach["reason"].getStr().len > 0

  test "an unreachable (not-equipped) spec is never claimed reachable":
    for item in disclosure()["capabilities"]:
      if item["specId"].getStr() == "SPEC-LIBP2P-VARINT-RT":
        check not item["adapterEquipped"].getBool()
        check not item["reachability"]["reachable"].getBool()
        check item["reachability"]["reason"].getStr().contains("adapter not equipped")

  test "bytesview declares constructed-only intake and is reachable through it":
    let reg = committedCatalog()
    let entry = entryFor(reg.entries, "SPEC-LIBP2P-BV-SLICE")
    check entry.subjectIntake.isSome
    let doc = capabilityDisclosureJson(@[entry])
    let item = doc["capabilities"][0]
    check item["adapterEquipped"].getBool()
    check item["reachability"]["reachable"].getBool()
    check item["reachability"]["reason"].getStr().contains("constructed-only")

