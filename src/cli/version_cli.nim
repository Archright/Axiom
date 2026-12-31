import core/trusted/layer_declaration
axiomLayer "presentation"
{.push raises: [CatchableError].}
# axiomIoBoundary

## Version CLI — Print version, Nim toolchain, and environment info.
##
## Usage: ax version [--preflight [--json] [--lane <lane>]...
##                     [--proposals <path>] [--project <dir>]]
##
## `--preflight` evaluates the committed runtime contract
## (config/runtime/axiom.runtime-contract.json, docs/spec/runtime_contract.md)
## against the current machine and prints a machine-readable
## `axiom.runtime-preflight.v1` document. Fail-closed: an unknown contract
## schema version, an axiom version not bound to this Core build, an unknown
## lane, or any unsatisfied REQUIRED / selected / intent-required CONDITIONAL
## component yields exit 3 (INVALID_INPUT -- never a verification verdict).
## Without `--preflight` the legacy version output is unchanged.
##
## Status vocabulary (closed): OK, BLOCKED, NOT_REQUIRED, NOT_APPLICABLE,
## NOT_SELECTED. NOT_APPLICABLE = the component's condition is not triggered on
## this execution path (honest skip: ok=true, checked=false, never blocks).
## NOT_SELECTED = the component IS required by the run's execution-intent lanes
## but was not selected into the execution plan (fail-closed: ok=false ->
## NOT_READY with a named blocker). BLOCKED = selected and measured but
## unsatisfied (fail-closed). NOT_READY is the document status when any
## component is not ok or the platform is unsupported.
##
## Run intent: `--proposals <path>` (alias `--spec <path>`, a proposals schema
## v2 document, the same document `ax prove --proposals` consumes) resolves
## each lane-form proposition's `specId` against the committed catalog
## (`config/spec/**/*.json`). When any selected spec stamps a replay harness (a
## top-level `replay` JSON object), the runtime contract component that
## provides the replay harness toolchain (`nim`) is selected through the lane
## derived from the contract's own `requiredFor` graph (fewest additional
## CONDITIONAL components, lexicographic tie-break) and measured fail-closed.
## `--project <dir>` is accepted as run context; when `--proposals` is absent
## the persisted proposals document at `$AXIOM_STATE_DIR/proposals/document.json`
## (or `<project>/.axiom/proposals/document.json`) is used.
##
## `ax prove` derives the replay execution-intent lanes from its frozen
## execution plan / replay-stamping registry entries and fails closed with a
## named blocker when the selected replay prerequisite is absent.

import std/[algorithm, json, os, osproc, strutils, streams]
import cli/version
import core/axiom_pragmas
import core/results
import core/utils/repo_root

const
  runtimeContractSchemaVersion* = "axiom.runtime-contract.v1"
  runtimePreflightSchemaVersion* = "axiom.runtime-preflight.v1"
  runtimeContractRelPath* = "config/runtime/axiom.runtime-contract.json"
  rustToolchainPin* = "nightly-2026-09-17"
  replayHarnessComponent* = "nim"
  replaySpecCatalogRelPath* = "config/spec"

type
  ProbeResult* = object
    ran*: bool
    code*: int
    output*: string
  ProbeProc* = proc(kind, target: string): ProbeResult {.closure, raises: [CatchableError].}

proc detectNimVersion(): string {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  try:
    let p = startProcess("nim", args = ["--version"],
                         options = {poStdErrToStdOut, poUsePath})
    defer: p.close()
    var output = ""
    while not p.outputStream.atEnd:
      let line = p.outputStream.readLine()
      if output.len == 0:
        output = line
        break
    return output
  except CatchableError:
    return "Nim not found in PATH"

proc detectLeanVersion(): string {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  try:
    let p = startProcess("lean", args = ["--version"],
                         options = {poStdErrToStdOut, poUsePath})
    defer: p.close()
    var output = ""
    while not p.outputStream.atEnd:
      let line = p.outputStream.readLine()
      if output.len == 0:
        output = line
        break
    return output
  except CatchableError:
    return "Lean not found in PATH"

# ---------------------------------------------------------------------------
# P3 runtime contract preflight (docs/spec/runtime_contract.md)
# ---------------------------------------------------------------------------

func normalizePlatformTag*(os, cpu: string): string =
  ## Normalized platform id shared with the release bundle manifest
  ## (bundle_tool.Platform = "linux-x86_64"): Nim's hostCPU spells x86-64 as
  ## "amd64"/"arm64". Unknown hosts keep the raw `<os>-<cpu>` form, which the
  ## contract's supportedPlatforms list then rejects fail-closed.
  # case-converted: cpu (if/elif keeps this closure member off the runtime
  # case-dispatch chain without a registry; exact same branch semantics).
  if cpu == "amd64" or cpu == "x86_64":
    os & "-x86_64"
  elif cpu == "arm64" or cpu == "aarch64":
    os & "-aarch64"
  else:
    os & "-" & cpu

func hostPlatformTag(): string =
  normalizePlatformTag(hostOS, hostCPU)

func firstLineOf(s: string): string =
  for line in s.splitLines():
    if line.strip.len > 0:
      return line.strip()
  ""

proc runProbe(exe: string; args: seq[string]): ProbeResult {.raises: [CatchableError].} =
  ## Run one probe process (direct argv, no shell). Any spawn failure is a
  ## non-running probe (fail-closed), never an exception escaping preflight.
  if exe.len == 0 or not fileExists(exe):
    return ProbeResult(ran: false, code: 1, output: "")
  try:
    let p = startProcess(exe, args = args,
                         options = {poStdErrToStdOut, poUsePath})
    var output = ""
    try:
      output = p.outputStream.readAll()
    except CatchableError:
      output = ""
    let code = p.waitForExit()
    p.close()
    ProbeResult(ran: true, code: code, output: output.strip())
  except CatchableError:
    ProbeResult(ran: false, code: 1, output: "")

proc resolveFirstExe(candidates: seq[string]): string {.raises: [CatchableError].} =
  for c in candidates:
    if c.len == 0:
      continue
    if c.contains('/') or c.contains('\\'):
      if fileExists(c):
        return c
    else:
      let found = try: findExe(c) except CatchableError: ""
      if found.len > 0:
        return found
  ""

func z3Candidates(): seq[string] {.raises: [CatchableError].} =
  ## Candidate z3 executables: AXIOM_Z3_PATH override, ~/.local/bin/z3, PATH.
  ## Declared func: the compiler proves this candidate list has no side effects.
  result = @[]
  let envPath = getEnv("AXIOM_Z3_PATH", "").strip()
  if envPath.len > 0:
    result.add(envPath)
  let home = try: getHomeDir() except CatchableError: ""
  if home.len > 0:
    result.add(home / ".local" / "bin" / "z3")
  result.add("z3")

proc probeZ3(): ProbeResult {.raises: [CatchableError].} =
  let exe = resolveFirstExe(z3Candidates())
  if exe.len == 0:
    return ProbeResult(ran: false, code: 1, output: "")
  runProbe(exe, @["--version"])

proc probeSimple(exeName: string; args: seq[string]): ProbeResult {.raises: [CatchableError].} =
  let exe = resolveFirstExe(@[exeName])
  if exe.len == 0:
    return ProbeResult(ran: false, code: 1, output: "")
  runProbe(exe, args)

proc probeLeanToolchain(): ProbeResult {.raises: [CatchableError].} =
  ## `lake --version or lean --version`: lake first (the lane invokes
  ## `lake env lean`), then lean directly.
  let lakeExe = resolveFirstExe(@["lake"])
  if lakeExe.len > 0:
    let r = runProbe(lakeExe, @["--version"])
    if r.ran and r.code == 0:
      return r
  let leanExe = resolveFirstExe(@["lean"])
  if leanExe.len > 0:
    let r = runProbe(leanExe, @["--version"])
    if r.ran and r.code == 0:
      return r
  ProbeResult(ran: false, code: 1, output: "")

proc isExecutableFile(path: string): bool {.raises: [].} =
  if path.len == 0 or not fileExists(path):
    return false
  try:
    fpUserExec in getFilePermissions(path)
  except CatchableError:
    false

func charonCandidates(): seq[string] {.raises: [].} =
  ## Candidate charon executables: AXIOM_CHARON_BIN override,
  ## ~/.local/bin/charon, PATH.
  result = @[]
  let envPath = getEnv("AXIOM_CHARON_BIN", "").strip()
  if envPath.len > 0:
    result.add(envPath)
  let home = try: getHomeDir() except CatchableError: ""
  if home.len > 0:
    result.add(home / ".local" / "bin" / "charon")
  result.add("charon")

proc charonDriverDirs(exe: string): seq[string] {.raises: [].} =
  ## Directories where the sibling charon-driver may live: the invoked
  ## binary's directory, plus the symlink-resolved directory (an install may
  ## expose ~/.local/bin/charon -> <prefix>/bin/charon with charon-driver next
  ## to the real binary).
  result = @[parentDir(exe)]
  try:
    if symlinkExists(exe):
      let target = expandSymlink(exe)
      if target.len > 0:
        let resolved = if isAbsolute(target): target
                       else: parentDir(exe) / target
        let dir = parentDir(resolved)
        if dir.len > 0 and dir notin result:
          result.add(dir)
  except CatchableError:
    discard  # axiom:best-effort(symlink probe is advisory; missing driver fails closed)

proc probeCharon(): ProbeResult {.raises: [CatchableError].} =
  ## charon runtime probe: resolve the binary (AXIOM_CHARON_BIN >
  ## ~/.local/bin/charon > PATH), run `charon version` (charon rejects
  ## `--version` with exit 2), and require an executable sibling
  ## `charon-driver` in the same directory (or the symlink-resolved
  ## directory). The exact-line identity match against expectedVersion
  ## happens in evaluateComponent.
  let exe = resolveFirstExe(charonCandidates())
  if exe.len == 0:
    return ProbeResult(ran: false, code: 1, output: "")
  let r = runProbe(exe, @["version"])
  if not r.ran or r.code != 0:
    return r
  var hasDriver = false
  for dir in charonDriverDirs(exe):
    if isExecutableFile(dir / "charon-driver"):
      hasDriver = true
      break
  if not hasDriver:
    return ProbeResult(ran: true, code: 1,
      output: r.output & "\ncharon-driver missing or not executable next to " & exe)
  r

proc probeRustupToolchain(): ProbeResult {.raises: [CatchableError].} =
  ## rustup runtime probe for the Rust lane: rustup exists, the pinned
  ## toolchain is installed, rustc-dev / llvm-tools / rust-src are installed
  ## for that toolchain, and `rustup run <pin> rustc --version` succeeds.
  ## The first output line carries the pin so the manifest expectedVersion
  ## check is not vacuous.
  let exe = resolveFirstExe(@["rustup"])
  if exe.len == 0:
    return ProbeResult(ran: false, code: 1, output: "")
  let list = runProbe(exe, @["toolchain", "list"])
  if not list.ran or list.code != 0:
    return ProbeResult(ran: list.ran, code: 1, output: "rustup toolchain list failed")
  var hasToolchain = false
  for line in list.output.splitLines():
    if line.strip.startsWith(rustToolchainPin):
      hasToolchain = true
      break
  if not hasToolchain:
    return ProbeResult(ran: true, code: 1,
      output: "rustup toolchain " & rustToolchainPin & " is not installed")
  let comps = runProbe(exe,
    @["component", "list", "--installed", "--toolchain", rustToolchainPin])
  if not comps.ran or comps.code != 0:
    return ProbeResult(ran: comps.ran, code: 1,
      output: "rustup component list --installed --toolchain " &
        rustToolchainPin & " failed")
  for need in ["rustc-dev", "llvm-tools", "rust-src"]:
    var found = false
    for line in comps.output.splitLines():
      if need in line.strip:
        found = true
        break
    if not found:
      return ProbeResult(ran: true, code: 1,
        output: "rustup toolchain " & rustToolchainPin &
          " is missing component " & need)
  let rustc = runProbe(exe, @["run", rustToolchainPin, "rustc", "--version"])
  if not rustc.ran or rustc.code != 0:
    return ProbeResult(ran: rustc.ran, code: 1,
      output: "rustup run " & rustToolchainPin & " rustc --version failed")
  ProbeResult(ran: true, code: 0,
    output: rustToolchainPin & " " & firstLineOf(rustc.output))

proc probeLibpcre3(): ProbeResult {.raises: [CatchableError].} =
  ## Runtime dlopen dependency of the official ax binary: libpcre.so.3.
  ## Probe: `ldconfig -p` output membership; fallback to the canonical library
  ## directory paths when ldconfig is absent from PATH.
  for ldconfig in [resolveFirstExe(@["ldconfig"]), "/sbin/ldconfig", "/usr/sbin/ldconfig"]:
    if ldconfig.len == 0 or not fileExists(ldconfig):
      continue
    let r = runProbe(ldconfig, @["-p"])
    if r.ran and r.code == 0:
      for line in r.output.splitLines():
        if "libpcre.so.3" in line:
          return ProbeResult(ran: true, code: 0, output: line.strip())
  for dir in ["/lib/x86_64-linux-gnu", "/usr/lib/x86_64-linux-gnu",
              "/usr/lib64", "/usr/lib", "/lib"]:
    let candidate = dir / "libpcre.so.3"
    if fileExists(candidate):
      return ProbeResult(ran: true, code: 0, output: candidate)
  ProbeResult(ran: false, code: 1, output: "")

proc systemProbe(componentName, versionMatch: string): ProbeResult {.raises: [CatchableError].} =
  ## Default probe routing: the manifest's `probe` / `versionMatch` fields pick
  ## the measurement; nothing is inferred from a component name alone.
  # case-converted: versionMatch (if/elif chain, same branch semantics).
  if versionMatch == "output-contains":
    if componentName == "z3":
      probeZ3()
    elif componentName == "nim":
      probeSimple("nim", @["--version"])
    elif componentName == "lean":
      probeLeanToolchain()
    else:
      probeSimple(componentName, @["--version"])
  elif versionMatch == "exact-line":
    if componentName == "charon":
      probeCharon()
    else:
      probeSimple(componentName, @["--version"])
  elif versionMatch == "rustup-toolchain":
    probeRustupToolchain()
  elif versionMatch == "presence":
    probeSimple(componentName, @["--version"])
  elif versionMatch == "ldconfig-presence":
    probeLibpcre3()
  else:
    ProbeResult(ran: false, code: 1, output: "")

func knownLanesOf*(contract: JsonNode): seq[string] {.raises: [].} =
  ## Closed lane vocabulary: the union of requiredFor values declared by the
  ## contract's components (sorted for deterministic diagnostics).
  result = @[]
  let components = contract{"components"}
  if components.isNil or components.kind != JArray:
    return
  for comp in components:
    let rfNode = comp{"requiredFor"}
    if rfNode.isNil or rfNode.kind != JArray:
      continue
    for r in rfNode:
      if r.kind == JString and r.getStr("") notin result:
        result.add(r.getStr(""))
  result.sort()

func selectComponents*(contract: JsonNode; lanes: seq[string]): seq[string] =
  ## Which components are checked for the requested lanes: REQUIRED always;
  ## CONDITIONAL when any of its `requiredFor` lanes was requested;
  ## NOT_REQUIRED never.
  result = @[]
  let components = contract{"components"}
  if components.isNil or components.kind != JArray:
    return
  for comp in components:
    let req = comp{"requirement"}.getStr("")
    if req == "REQUIRED":
      result.add(comp{"name"}.getStr(""))
    elif req == "CONDITIONAL":
      let rfNode = comp{"requiredFor"}
      if rfNode.isNil or rfNode.kind != JArray:
        continue
      for r in rfNode:
        if r.kind == JString and r.getStr("") in lanes:
          result.add(comp{"name"}.getStr(""))
          break

func laneForComponent*(contract: JsonNode; componentName: string): string {.
    raises: [].} =
  ## The contract lane that selects `componentName` with the fewest additional
  ## CONDITIONAL components (lexicographic tie-break). The manifest's own
  ## `requiredFor` graph is the sole authority: no lane id or component id is
  ## hardcoded in the selection rule. Empty string when the component declares
  ## no selectable lane.
  result = ""
  let components = contract{"components"}
  if components.isNil or components.kind != JArray:
    return
  var requiredFor: seq[string] = @[]
  for comp in components:
    if comp.isNil or comp.kind != JObject:
      continue
    if comp{"name"}.getStr("") == componentName:
      let rfNode = comp{"requiredFor"}
      if not rfNode.isNil and rfNode.kind == JArray:
        for r in rfNode:
          if r.kind == JString and r.getStr("") notin requiredFor:
            requiredFor.add(r.getStr(""))
      break
  if requiredFor.len == 0:
    return
  requiredFor.sort()
  var bestLane = ""
  var bestCost = high(int)
  for lane in requiredFor:
    var cost = 0
    for comp in components:
      if comp.isNil or comp.kind != JObject:
        continue
      if comp{"requirement"}.getStr("") != "CONDITIONAL":
        continue
      let rfNode = comp{"requiredFor"}
      if rfNode.isNil or rfNode.kind != JArray:
        continue
      for r in rfNode:
        if r.kind == JString and r.getStr("") == lane:
          inc cost
          break
    if cost < bestCost:
      bestCost = cost
      bestLane = lane
  return bestLane

func replayIntentLanes*(contract: JsonNode; hasStampedReplay: bool): seq[string] {.
    raises: [].} =
  ## Derive the execution-intent lanes for a run whose frozen selection stamps
  ## a replay harness template (`SubjectParseBoundComponents.replayHarnessTemplate`
  ## on an eligible selected carrier): the replay harness toolchain component
  ## (`nim`) becomes applicable to the run, so the manifest lane that selects it
  ## becomes an intent lane. The lane id comes from the manifest's own
  ## `requiredFor` graph (laneForComponent), never from a hardcoded lane id or
  ## spec id. No stamped replay carrier -> no intent lane.
  result = @[]
  if not hasStampedReplay:
    return
  let lane = laneForComponent(contract, "nim")
  if lane.len > 0:
    result.add(lane)

func runPreflightLanes*(contract: JsonNode; explicitLanes: seq[string];
    hasStampedReplay: bool): seq[string] {.raises: [].} =
  ## The selected lanes for a run: the caller's explicit lanes in request
  ## order (consumers echo/compare that order) plus the execution-intent lanes
  ## derived for a stamped replay carrier, appended sorted and deduplicated
  ## (deterministic). Non-replay runs keep the explicit lanes unchanged.
  result = @[]
  for lane in explicitLanes:
    if lane notin result:
      result.add(lane)
  var derived = replayIntentLanes(contract, hasStampedReplay)
  derived.sort()
  for lane in derived:
    if lane notin result:
      result.add(lane)

func componentChecked(requirement: string; requiredFor: seq[string];
    lanes: seq[string]): bool {.raises: [].} =
  if requirement == "REQUIRED":
    return true
  if requirement == "CONDITIONAL":
    for r in requiredFor:
      if r in lanes:
        return true
  false

proc evaluateComponent*(comp: JsonNode; lanes: seq[string]; probe: ProbeProc;
    intentLanes: seq[string] = @[]): JsonNode {.
    raises: [CatchableError].} =
  ## Evaluate one manifest component: checked set from requirement/requiredFor,
  ## measured probe from the manifest's versionMatch rule, `ok` from the
  ## manifest's expectedVersion. Never infers satisfaction from a count.
  ## A CONDITIONAL component not selected into `lanes` is NOT_SELECTED
  ## (ok=false: applicable to the run's execution intent but not in the plan)
  ## when its requiredFor intersects `intentLanes`, and NOT_APPLICABLE
  ## (ok=true: not needed on this execution path, honest skip) otherwise.
  let name = comp{"name"}.getStr("")
  let requirement = comp{"requirement"}.getStr("")
  let condition = comp{"condition"}.getStr("")
  let expectedVersion = comp{"expectedVersion"}.getStr("")
  let versionMatch = comp{"versionMatch"}.getStr("")
  let probeDesc = comp{"probe"}.getStr("")
  let officialSource = comp{"officialSource"}.getStr("")
  let failureReason = comp{"failureReason"}.getStr("")
  var requiredFor: seq[string] = @[]
  var requiredForList = newJArray()
  let requiredForNode = comp{"requiredFor"}
  if not requiredForNode.isNil and requiredForNode.kind == JArray:
    for r in requiredForNode:
      if r.kind == JString:
        requiredFor.add(r.getStr(""))
        requiredForList.add(%r.getStr(""))
  var sourceAssets = newJArray()
  let shaNode = comp{"sha256"}
  if not shaNode.isNil and shaNode.kind == JArray:
    for a in shaNode:
      sourceAssets.add(a)
  let checked = componentChecked(requirement, requiredFor, lanes)
  var present = false
  var observed = ""
  var ok = true
  var status = "NOT_REQUIRED"
  if checked:
    # case-converted: versionMatch (if/elif chain, same branch semantics).
    if versionMatch == "output-contains":
      let p = probe(name, versionMatch)
      present = p.ran and p.code == 0
      observed = firstLineOf(p.output)
      ok = present and expectedVersion.len > 0 and expectedVersion in observed
      status = if ok: "OK" else: "BLOCKED"
    elif versionMatch == "exact-line":
      let p = probe(name, versionMatch)
      present = p.ran and p.code == 0
      observed = firstLineOf(p.output)
      ok = present and expectedVersion.len > 0 and observed == expectedVersion
      status = if ok: "OK" else: "BLOCKED"
    elif versionMatch == "rustup-toolchain":
      let p = probe(name, versionMatch)
      present = p.ran and p.code == 0
      observed = firstLineOf(p.output)
      ok = present and expectedVersion.len > 0 and expectedVersion in observed
      status = if ok: "OK" else: "BLOCKED"
    elif versionMatch == "presence":
      let p = probe(name, versionMatch)
      present = p.ran and p.code == 0
      observed = firstLineOf(p.output)
      ok = present
      status = if ok: "OK" else: "BLOCKED"
    elif versionMatch == "ldconfig-presence":
      let p = probe(name, versionMatch)
      present = p.ran and p.code == 0
      observed = p.output
      ok = present
      status = if ok: "OK" else: "BLOCKED"
    else:
      ok = false
      status = "BLOCKED"
  elif requirement == "CONDITIONAL":
    var intended = false
    for r in requiredFor:
      if r in intentLanes:
        intended = true
        break
    if intended:
      # Applicable to the run's execution intent but not selected into the
      # execution plan: fail closed, never read as a pass.
      ok = false
      status = "NOT_SELECTED"
    else:
      # Not needed on this execution path: honest skip, never blocks.
      status = "NOT_APPLICABLE"
  %*{
    "name": name,
    "requirement": requirement,
    "requiredFor": requiredForList,
    "condition": condition,
    "expectedVersion": expectedVersion,
    "versionMatch": versionMatch,
    "probe": probeDesc,
    "officialSource": officialSource,
    "sourceAssetSha256": sourceAssets,
    "failureReason": failureReason,
    "checked": checked,
    "present": present,
    "observed": observed,
    "ok": ok,
    "status": status
  }

proc loadRuntimeContract*(root: string): Result[JsonNode, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Read and bind the committed runtime contract: schema id must be the
  ## contract's v1 id and its axiomVersion must equal this Core build's
  ## version (release binding); anything else fails closed.
  let path = root / runtimeContractRelPath
  if not fileExists(path):
    return err("RUNTIME_CONTRACT_MISSING: " & runtimeContractRelPath &
      " not found under Axiom root '" & root & "' (fail-closed)")
  var doc: JsonNode
  try:
    doc = parseFile(path)
  except CatchableError as e:
    return err("RUNTIME_CONTRACT_MALFORMED: " & runtimeContractRelPath &
      " is not valid JSON: " & e.msg)
  if doc.kind != JObject:
    return err("RUNTIME_CONTRACT_MALFORMED: root is not a JSON object")
  if doc{"schemaVersion"}.getStr("") != runtimeContractSchemaVersion:
    return err("RUNTIME_CONTRACT_UNKNOWN_SCHEMA: schemaVersion '" &
      doc{"schemaVersion"}.getStr("") & "' != '" &
      runtimeContractSchemaVersion & "' (fail-closed)")
  let contractVersion = doc{"axiomVersion"}.getStr("")
  if contractVersion.len == 0 or contractVersion != axiomVersion:
    return err("RUNTIME_CONTRACT_VERSION_MISMATCH: contract axiomVersion '" &
      contractVersion & "' != this Core build '" & axiomVersion &
      "' (fail-closed: renew the runtime contract with the release)")
  let components = doc{"components"}
  if components.isNil or components.kind != JArray or components.len == 0:
    return err("RUNTIME_CONTRACT_MALFORMED: components must be a non-empty array")
  ok(doc)

proc buildPreflightDocumentWith*(contract: JsonNode; platformId: string;
    lanes: seq[string]; probe: ProbeProc;
    intentLanes: seq[string] = @[]): JsonNode {.raises: [CatchableError].} =
  ## Pure evaluation of a loaded contract against a platform id and a probe
  ## source. Domain-only; called by buildPreflightDocument after load.
  let components = contract{"components"}
  var componentDocs = newJArray()
  var blockers = newJArray()
  var supported = false
  let platformsNode = contract{"supportedPlatforms"}
  if not platformsNode.isNil and platformsNode.kind == JArray:
    for p in platformsNode:
      if p.kind == JString and p.getStr("") == platformId:
        supported = true
  var okFlag = supported
  if not supported:
    blockers.add(%*{
      "component": "platform",
      "reason": "platform '" & platformId & "' is not in the runtime contract's supportedPlatforms (" &
        $platformsNode & ") (fail-closed)"
    })
  for comp in components:
    let evaluated = evaluateComponent(comp, lanes, probe, intentLanes)
    componentDocs.add(evaluated)
    if not evaluated{"ok"}.getBool(false):
      okFlag = false
      let evalStatus = evaluated{"status"}.getStr("")
      var reason = evaluated{"failureReason"}.getStr("")
      if evalStatus == "NOT_SELECTED":
        var intentHit: seq[string] = @[]
        let rfNode = evaluated{"requiredFor"}
        if not rfNode.isNil and rfNode.kind == JArray:
          for r in rfNode:
            if r.kind == JString and r.getStr("") in intentLanes:
              intentHit.add(r.getStr(""))
        reason = "component '" & evaluated{"name"}.getStr("") &
          "' is required by execution intent lane(s) [" & intentHit.join(", ") &
          "] but was not selected into the execution plan (selected lanes: [" &
          lanes.join(", ") & "]) (fail-closed)"
      blockers.add(%*{
        "component": evaluated{"name"}.getStr(""),
        "status": evalStatus,
        "expectedVersion": evaluated{"expectedVersion"}.getStr(""),
        "reason": reason
      })
  var lanesJson = newJArray()
  for lane in lanes:
    lanesJson.add(%lane)
  var intentLanesJson = newJArray()
  for lane in intentLanes:
    intentLanesJson.add(%lane)
  var osPart = platformId
  var archPart = ""
  let dash = platformId.find('-')
  if dash >= 0:
    osPart = platformId[0 ..< dash]
    archPart = platformId[dash + 1 .. ^1]
  %*{
    "schemaVersion": runtimePreflightSchemaVersion,
    "producer": {"name": "ax", "axiomVersion": axiomVersion},
    "platform": {"os": osPart, "arch": archPart, "id": platformId},
    "contract": {
      "schemaVersion": contract{"schemaVersion"},
      "axiomVersion": contract{"axiomVersion"},
      "path": runtimeContractRelPath
    },
    "supportedPlatform": supported,
    "lanes": lanesJson,
    "intentLanes": intentLanesJson,
    "status": (if okFlag: "READY" else: "NOT_READY"),
    "ok": okFlag,
    "components": componentDocs,
    "blockers": blockers
  }

proc loadProposalSpecIds*(path: string): Result[seq[string], string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Read a proposals document and return its selected lane-form specIds
  ## (proposition order, unique). Claim-form propositions carry no catalog
  ## specId and contribute no replay-harness intent. Invalid JSON/shape and a
  ## present non-v2 schema_version fail closed.
  if path.len == 0 or not fileExists(path):
    return err("RUNTIME_PREFLIGHT_PROPOSALS_MISSING: proposals document not found: " & path)
  var doc: JsonNode
  try:
    doc = parseFile(path)
  except CatchableError as e:
    return err("RUNTIME_PREFLIGHT_PROPOSALS_MALFORMED: " & path &
      " is not valid JSON: " & e.msg)
  if doc.isNil or doc.kind != JObject:
    return err("RUNTIME_PREFLIGHT_PROPOSALS_MALFORMED: root is not a JSON object")
  let schemaVersion = doc{"schema_version"}
  if not schemaVersion.isNil and
      (schemaVersion.kind != JInt or schemaVersion.getInt() != 2):
    return err("RUNTIME_PREFLIGHT_PROPOSALS_MALFORMED: schema_version must be 2")
  let propositions = doc{"propositions"}
  if propositions.isNil or propositions.kind != JArray or propositions.len == 0:
    return err("RUNTIME_PREFLIGHT_PROPOSALS_MALFORMED: propositions must be a non-empty array")
  var ids: seq[string] = @[]
  for p in propositions:
    if p.isNil or p.kind != JObject:
      return err("RUNTIME_PREFLIGHT_PROPOSALS_MALFORMED: each proposition must be an object")
    let specIdNode = p{"specId"}
    let logicNode = p{"logic"}
    let exprNode = p{"expression"}
    if not specIdNode.isNil:
      if specIdNode.kind != JString or specIdNode.getStr("").len == 0:
        return err("RUNTIME_PREFLIGHT_PROPOSALS_MALFORMED: proposition.specId must be a non-empty string")
      if not logicNode.isNil or not exprNode.isNil:
        return err("RUNTIME_PREFLIGHT_PROPOSALS_MALFORMED: proposition must be lane-form (specId) or claim-form (logic + expression), not both")
      if specIdNode.getStr("") notin ids:
        ids.add(specIdNode.getStr(""))
    else:
      if logicNode.isNil or logicNode.kind != JString or logicNode.getStr("").len == 0 or
          exprNode.isNil or exprNode.kind != JString or exprNode.getStr("").len == 0:
        return err("RUNTIME_PREFLIGHT_PROPOSALS_MALFORMED: proposition must declare lane-form specId or claim-form logic + expression")
  ok(ids)

proc replayStampingSpecIds*(root: string): Result[seq[string], string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Scan the committed spec catalog (`<root>/config/spec/**/*.json`) for specs
  ## that stamp a replay harness (a top-level `replay` JSON object) and return
  ## their specIds (sorted, unique). Same signal as the adapter catalog helper.
  ## Fail-closed on a missing catalog directory or malformed catalog document.
  let specDir = root / replaySpecCatalogRelPath
  if not dirExists(specDir):
    return err("RUNTIME_PREFLIGHT_CATALOG_MISSING: " & replaySpecCatalogRelPath &
      " not found under Axiom root '" & root & "' (fail-closed)")
  var paths: seq[string] = @[]
  try:
    for path in walkDirRec(specDir):
      if path.endsWith(".json") and fileExists(path):
        paths.add(path)
  except CatchableError as e:
    return err("RUNTIME_PREFLIGHT_CATALOG_MISSING: cannot enumerate " &
      replaySpecCatalogRelPath & ": " & e.msg)
  paths.sort()
  var ids: seq[string] = @[]
  for path in paths:
    var node: JsonNode
    try:
      node = parseFile(path)
    except CatchableError as e:
      return err("RUNTIME_PREFLIGHT_CATALOG_MALFORMED: " & path &
        " is not valid JSON: " & e.msg)
    if node.isNil or node.kind != JObject:
      return err("RUNTIME_PREFLIGHT_CATALOG_MALFORMED: " & path &
        " root is not a JSON object")
    let replayNode = node{"replay"}
    if replayNode.isNil or replayNode.kind != JObject:
      continue
    let specIdNode = node{"specId"}
    if specIdNode.isNil or specIdNode.kind != JString or specIdNode.getStr("").len == 0:
      return err("RUNTIME_PREFLIGHT_CATALOG_MALFORMED: replay-stamping spec missing specId: " & path)
    let specId = specIdNode.getStr("")
    if specId notin ids:
      ids.add(specId)
  ids.sort()
  ok(ids)

func selectedReplaySpecIds*(proposalSpecIds, catalogReplaySpecIds: seq[string]): seq[string] {.
    raises: [].} =
  ## The proposal's selected specIds that resolve to replay-stamping catalog
  ## specs (proposition order, deterministic, unique).
  result = @[]
  for sid in proposalSpecIds:
    if sid in catalogReplaySpecIds and sid notin result:
      result.add(sid)

proc resolveProposalsInput(proposalsPath, projectDir: string): Result[string, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Resolve the run-intent proposals document. Explicit `--proposals` wins.
  ## With only `--project <dir>` the persisted run proposals document at
  ## `$AXIOM_STATE_DIR/proposals/document.json` (or
  ## `<project>/.axiom/proposals/document.json`) is used. Missing project or
  ## proposals document fails closed. Empty result = no run intent supplied.
  var proj = ""
  if projectDir.strip().len > 0:
    proj = projectDir.strip()
    try:
      proj = absolutePath(expandTilde(proj))
    except CatchableError as e:
      return err("RUNTIME_PREFLIGHT_PROJECT_MISSING: invalid --project path '" &
        projectDir & "': " & e.msg)
    if not dirExists(proj):
      return err("RUNTIME_PREFLIGHT_PROJECT_MISSING: --project directory not found: " &
        projectDir)
  if proposalsPath.strip().len > 0:
    var p = proposalsPath.strip()
    try:
      p = absolutePath(expandTilde(p))
    except CatchableError as e:
      return err("RUNTIME_PREFLIGHT_PROPOSALS_MISSING: invalid proposals path '" &
        proposalsPath & "': " & e.msg)
    if not fileExists(p):
      return err("RUNTIME_PREFLIGHT_PROPOSALS_MISSING: proposals document not found: " &
        proposalsPath)
    return ok(p)
  if proj.len == 0:
    return ok("")
  let stateRoot = getEnv("AXIOM_STATE_DIR", "").strip()
  if stateRoot.len > 0:
    let stateProposals = stateRoot / "proposals" / "document.json"
    if fileExists(stateProposals):
      return ok(stateProposals)
  let projectProposals = proj / ".axiom" / "proposals" / "document.json"
  if fileExists(projectProposals):
    return ok(projectProposals)
  err("RUNTIME_PREFLIGHT_PROPOSALS_MISSING: --project given without --proposals and no persisted proposals document found (expected $AXIOM_STATE_DIR/proposals/document.json or " &
    projectProposals & ") (fail-closed)")

proc buildPreflightDocument*(root: string; lanes: seq[string];
    intentLanes: seq[string] = @[]): Result[JsonNode, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Evaluate the committed runtime contract for the requested lanes.
  ## Returns err only for contract/lookup failures (unknown schema, version
  ## not bound to this build, malformed manifest, unknown lane); an
  ## unsatisfied component or unsupported platform is a NOT_READY document
  ## (ok=false), because it is an environment observation, not a lookup error.
  ## `intentLanes` are the run's execution-intent lanes (see
  ## buildPreflightDocumentForRun): a CONDITIONAL component required by an
  ## intent lane but not selected into `lanes` is a fail-closed NOT_SELECTED
  ## blocker (`ax version --preflight` has no run intent, so it passes none).
  let contractRes = loadRuntimeContract(root)
  if contractRes.isErr:
    return err(contractRes.error)
  let contract = contractRes.get
  let knownLanes = knownLanesOf(contract)
  for lane in lanes:
    if lane notin knownLanes:
      return err("RUNTIME_PREFLIGHT_UNKNOWN_LANE: '" & lane &
        "' is not a declared lane (known: " & knownLanes.join(", ") & ")")
  for lane in intentLanes:
    if lane notin knownLanes:
      return err("RUNTIME_PREFLIGHT_UNKNOWN_LANE: '" & lane &
        "' is not a declared lane (known: " & knownLanes.join(", ") & ")")
  try:
    ok(buildPreflightDocumentWith(contract, hostPlatformTag(), lanes, systemProbe,
      intentLanes))
  except CatchableError as e:
    err("RUNTIME_PREFLIGHT_EVALUATION_FAILED: " & e.msg)

proc buildPreflightDocumentForRun*(root: string; hasStampedReplay: bool;
    explicitLanes: seq[string] = @[]; proposalsPath: string = "";
    projectDir: string = ""): Result[JsonNode, string] {.
    raises: [], axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Runtime preflight for a run whose replay execution intent is known BEFORE
  ## the replay executes. Two intent sources share the same derivation:
  ##   - `hasStampedReplay`: `ax prove` hands its frozen selection truth here
  ##     (a selected/eligible carrier stamps `replayHarnessTemplate`);
  ##   - `proposalsPath` / `projectDir`: `ax version --preflight --proposals`
  ##     resolves the run's proposals specIds against the committed catalog and
  ##     treats selected replay-stamping specs as execution intent.
  ## Either source derives the intent lane(s) from the manifest's own
  ## `requiredFor` graph. The intent lanes are unioned with the explicit lanes
  ## (explicit order preserved, derived lanes appended sorted/deduplicated) so
  ## an intent-required prerequisite is always selected/measured and can never
  ## read as NOT_SELECTED or NOT_APPLICABLE. A missing or wrong-version
  ## component is a named blocker carrying its manifest expectedVersion. A
  ## non-replay run derives no intent lane, so replay-only components remain
  ## NOT_APPLICABLE (ok=true, never blocking).
  let contractRes = loadRuntimeContract(root)
  if contractRes.isErr:
    return err(contractRes.error)
  let contract = contractRes.get
  let knownLanes = knownLanesOf(contract)
  let resolvedProposals = resolveProposalsInput(proposalsPath, projectDir)
  if resolvedProposals.isErr:
    return err(resolvedProposals.error)
  let proposalsFile = resolvedProposals.get
  var replaySpecIds: seq[string] = @[]
  if proposalsFile.len > 0:
    let specIdsRes = loadProposalSpecIds(proposalsFile)
    if specIdsRes.isErr:
      return err(specIdsRes.error)
    let catalogRes = replayStampingSpecIds(root)
    if catalogRes.isErr:
      return err(catalogRes.error)
    replaySpecIds = selectedReplaySpecIds(specIdsRes.get, catalogRes.get)
  let hasRunReplayIntent = hasStampedReplay or replaySpecIds.len > 0
  if hasRunReplayIntent and replayIntentLanes(contract, true).len == 0:
    var detail = ""
    if replaySpecIds.len > 0:
      detail = "replay-stamping spec(s) [" & replaySpecIds.join(", ") & "] "
    return err("RUNTIME_PREFLIGHT_NO_REPLAY_LANE: " & detail &
      "require the replay harness toolchain component '" &
      replayHarnessComponent & "' but the runtime contract declares no selectable lane for it (fail-closed)")
  let intentLanes = replayIntentLanes(contract, hasRunReplayIntent)
  let lanes = runPreflightLanes(contract, explicitLanes, hasRunReplayIntent)
  for lane in lanes:
    if lane notin knownLanes:
      return err("RUNTIME_PREFLIGHT_UNKNOWN_LANE: '" & lane &
        "' is not a declared lane (known: " & knownLanes.join(", ") & ")")
  try:
    ok(buildPreflightDocumentWith(contract, hostPlatformTag(), lanes, systemProbe,
      intentLanes))
  except CatchableError as e:
    err("RUNTIME_PREFLIGHT_EVALUATION_FAILED: " & e.msg)

func intentPreflightBlockedReason*(doc: JsonNode): string {.raises: [].} =
  ## Named fail-closed reason for execution-intent components that are not
  ## satisfied in a preflight document. Empty when the document is READY or
  ## when every intent-required component is satisfied (base REQUIRED
  ## components and unrelated lanes do not gate the replay prerequisite here).
  ## A platform blocker is always relevant when intent lanes exist (the
  ## prerequisite cannot be measured, fail closed). NOT_SELECTED intent
  ## components are included: planned intent must never read as a pass.
  result = ""
  if doc.isNil or doc.kind != JObject:
    return "runtime preflight document missing (fail-closed)"
  var intentLanes: seq[string] = @[]
  for l in doc{"intentLanes"}:
    intentLanes.add(l.getStr(""))
  if intentLanes.len == 0:
    return ""
  var parts: seq[string] = @[]
  for b in doc{"blockers"}:
    let comp = b{"component"}.getStr("")
    var relevant = comp == "platform"
    if not relevant:
      for c in doc{"components"}:
        if c{"name"}.getStr("") != comp:
          continue
        for r in c{"requiredFor"}:
          if r.kind == JString and r.getStr("") in intentLanes:
            relevant = true
            break
        break
    if not relevant:
      continue
    let expected = b{"expectedVersion"}.getStr("")
    var label = comp
    if expected.len > 0:
      label.add(" (expected " & expected & ")")
    let st = b{"status"}.getStr("")
    if st.len > 0:
      label.add(" [" & st & "]")
    let why = b{"reason"}.getStr("")
    if why.len > 0:
      label.add(": " & why)
    parts.add(label)
  if parts.len > 0:
    result = "execution intent lane(s) [" & intentLanes.join(", ") &
      "] not satisfied: " & parts.join("; ") & " (fail-closed)"

func preflightTextLines(doc: JsonNode): seq[string] =
  result = @[]
  result.add("ax runtime preflight: " & doc{"status"}.getStr("NOT_READY") &
    " (axiom " & doc{"producer"}{"axiomVersion"}.getStr("") &
    ", platform " & doc{"platform"}{"id"}.getStr("") & ")")
  for c in doc{"components"}:
    result.add("  " & c{"name"}.getStr("") & " [" & c{"requirement"}.getStr("") &
      "]: " & c{"status"}.getStr("") &
      (if c{"observed"}.getStr("").len > 0: " — " & c{"observed"}.getStr("") else: ""))
  for b in doc{"blockers"}:
    result.add("  BLOCKER " & b{"component"}.getStr("") & ": " & b{"reason"}.getStr(""))

proc runPreflightCli(args: seq[string]): int {.
    axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## `ax version --preflight [--json] [--lane <lane>]... [--proposals|--spec <path>] [--project <dir>]`
  ## Exit 0 = READY; exit 3 (INVALID_INPUT) = NOT_READY or contract/input
  ## failure. Never a verification verdict.
  var asJson = false
  var lanes: seq[string] = @[]
  var proposalsPath = ""
  var projectDir = ""
  var i = 0
  while i < args.len:
    let arg = args[i]
    if arg == "--preflight":
      inc i
    elif arg == "--json":
      asJson = true
      inc i
    elif arg == "--lane":
      if i + 1 >= args.len:
        stderr.writeLine("[AXIOM] ax version --preflight: missing value: --lane")
        return 3
      lanes.add(args[i + 1])
      i += 2
    elif arg == "--proposals" or arg == "--spec":
      if i + 1 >= args.len:
        stderr.writeLine("[AXIOM] ax version --preflight: missing value: " & arg)
        return 3
      proposalsPath = args[i + 1]
      i += 2
    elif arg == "--project":
      if i + 1 >= args.len:
        stderr.writeLine("[AXIOM] ax version --preflight: missing value: --project")
        return 3
      projectDir = args[i + 1]
      i += 2
    else:
      stderr.writeLine("[AXIOM] ax version --preflight: unknown argument \"" & arg &
        "\" — usage: ax version --preflight [--json] [--lane <lane>]... [--proposals|--spec <path>] [--project <dir>]")
      return 3
  let root = findRepoRoot(getAppDir())
  let docRes = buildPreflightDocumentForRun(root, false, lanes, proposalsPath,
    projectDir)
  if docRes.isErr:
    stderr.writeLine("[AXIOM] ax version --preflight: " & docRes.error)
    return 3
  let doc = docRes.get
  if asJson:
    echo $doc
  else:
    for line in preflightTextLines(doc):
      echo line
  if doc{"ok"}.getBool(false):
    return 0
  3

proc runVersionCli*(args: seq[string]): int {.
    axiomDecision, axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  if "--preflight" in args:
    return runPreflightCli(args)
  echo "ax " & axiomVersionWithPrefix
  echo ""
  echo "Toolchain:"
  echo "  " & detectNimVersion()
  echo "  " & detectLeanVersion()
  echo ""
  echo "Platform:"
  echo "  OS: " & hostOS
  echo "  Arch: " & hostCPU
  return 0
{.pop.}
