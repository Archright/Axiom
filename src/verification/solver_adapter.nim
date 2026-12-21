import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}
import std/[tables, os, osproc, sequtils, strutils, times]

import core/encoding/smt_types
import core/proof/proof_budget
import core/trusted/axiom_pragmas
import core/trusted/candidate_evidence
import core/trusted/solver_invocation
import core/types/obligation_evidence

const canonicalStateRelationKey* = "state"

type
  SolverStatus* = enum
    sosUnsat
    sosSat
    sosUnknown
    sosTimeout
    sosResourceLimit
    sosProcessError
    sosParseError

  SolverStatistics* = object
    solverTimeMs*: int
    solverMemoryKb*: int

  CandidateCertificate* = object
    predicateInvariants*: OrderedTable[string, string]  ## RelationId -> Formula
    solverMetadata*: string

  SolverOutcome* = object
    status*: SolverStatus
    certificate*: CandidateCertificate
    statistics*: SolverStatistics
    diagnostics*: string
    ## S4 counterexample capture — concrete variable assignments parsed from
    ## the Z3 model output when status == sosSat. Empty on every other status.
    modelBindings*: seq[ModelBinding]

  SolverAdapter* = object
    z3Path*: string
    timeoutMs*: int
    printCertificate*: bool

proc newSolverAdapter*(z3Path: string = "z3"; timeoutMs: int = 5000; printCertificate: bool = true): SolverAdapter =
  SolverAdapter(z3Path: z3Path, timeoutMs: timeoutMs, printCertificate: printCertificate)

func extractCertificate(raw: string): string {.raises: [].} =
  ## Extract the inductive-invariant certificate printed by Z3/Spacer after a
  ## `(query ...)` command. Per Z3 source (`src/muz/fp/dl_cmds.cpp`), when the
  ## `:fp.print_certificate` option is set the `query` command handler prints
  ## the status line (`unsat`/`sat`) immediately followed by the certificate —
  ## a single paren-balanced top-level S-expression (an `inductive_property`).
  ## Returns "" if no such expression is present. Deterministic (paren-scan).
  var depth = 0
  var statusEnd = -1       # offset just past the first bare status token
  var exprStart = -1       # offset of a top-level '(' candidate
  var i = 0
  while i < raw.len:
    let c = raw[i]
    if c == '(':
      if depth == 0:
        # a top-level '(' — record start
        if exprStart < 0:
          exprStart = i
      inc depth
    elif c == ')':
      if depth > 0:
        dec depth
        if depth == 0 and exprStart >= 0:
          # closed a top-level expr; if it came after the status token, return it
          if statusEnd >= 0:
            let expr = raw[exprStart .. i]
            # `(error ...)` — e.g. Z3's "model is not available" reply to a
            # `(get-model)` issued after `unsat` — is never a certificate.
            if not expr.startsWith("(error"):
              return expr
          exprStart = -1
    elif depth == 0:
      # outside any parens — could be the status token
      if statusEnd < 0 and (c == 'u' or c == 's'):
        # candidate start of a bare status word; capture until whitespace
        var j = i
        while j < raw.len and raw[j] notin {' ', '\n', '\r', '\t'}:
          inc j
        let tok = raw[i ..< j]
        if tok.toLowerAscii() in ["unsat", "sat"]:
          statusEnd = j
          exprStart = -1
    inc i
  ""

func classifyOutput(raw: string; exitCode: int; elapsedMs: int; timeoutMs: int): SolverStatus {.raises: [].} =
  ## Determine solver status from the designated decision stream, the observed
  ## process exit code, and elapsed time. Every decision goes through the one
  ## trusted discriminator (DECISION-0824/0825/0826): `solverResponse(raw,
  ## exitCode)` holds only when the stream carries no `(error ...)` response,
  ## the first exact verdict token is sat/unsat/unknown, and the exit code is 0.
  let response = solverResponse(raw, exitCode)
  if response == srUnsat: return sosUnsat
  if response == srSat: return sosSat
  if response == srUnknown: return sosUnknown
  for line in raw.splitLines():
    let trimmed = line.strip()
    if trimmed.len == 0 or trimmed.startsWith("("):
      continue
    let lower = trimmed.toLowerAscii()
    if lower.contains("timeout"):
      return sosTimeout
    if lower.contains("resource"):
      return sosResourceLimit
  result = sosUnknown
  if elapsedMs >= timeoutMs:
    result = sosTimeout

func decisionInputFor(adapter: SolverAdapter; chcScript: string): string {.raises: [].} =
  result = chcScript
  if adapter.printCertificate and chcScript.contains("(query ") and
      not chcScript.contains(":fp.print_certificate"):
    result = "(set-option :fp.print_certificate true)\n" & chcScript
  # Prepend every pinned option the caller has not already set. Mirrors
  # buildZ3QueryEnvelope's missing-option rule so the one-shot adapter carries
  # the same determinism projection and recorded-option SSOT as the persistent
  # pool instead of leaving Z3 at its implicit defaults.
  for spec in deterministicSolverOptions(z3DeterministicBudget, z3SafetyNetMs):
    if result.find("(set-option :" & spec.name) < 0:
      result = solverOptionDirective(spec) & "\n" & result

proc solve*(adapter: SolverAdapter; chcScript: string): SolverOutcome {.raises: [].} =
  ## Run the Spacer CHC pipeline via `adapter.z3Path -in -smt2`.
  ## Produces a SolverOutcome. The Z3/Spacer output format is fully hidden
  ## inside this proc (SolverAdapter bound, C9).
  ##
  ## Certificate retrieval — per Z3 source (`src/muz/fp/dl_cmds.cpp`,
  ## `print_certificate` gate; `fp_params.pyg` `print_certificate` param): the
  ## inductive-invariant certificate is emitted by the `(query ...)` command
  ## when `:fp.print_certificate` is set. It is NOT retrieved via `(get-answer)`.
  ## So we set the option and rely on a `(query ...)` command being present.
  let fullInput = decisionInputFor(adapter, chcScript)
  let start = getTime()
  var output = ""
  var exitCode: int
  try:
    (output, exitCode) = execCmdEx(
      adapter.z3Path & " -in -smt2",
      input = fullInput,
      options = {poStdErrToStdOut}
    )
  except OSError, IOError:
    return SolverOutcome(
      status: sosProcessError,
      statistics: SolverStatistics(solverTimeMs: int((getTime() - start).inMilliseconds)),
      diagnostics: "z3 launch failed"
    )
  let elapsedMs = int((getTime() - start).inMilliseconds)

  var outcome = SolverOutcome(statistics: SolverStatistics(solverTimeMs: elapsedMs))

  if output.len == 0 and exitCode == QuitFailure:
    outcome.status = sosProcessError
    outcome.diagnostics = "empty output, exit code " & $exitCode
    return outcome

  let status = classifyOutput(output, exitCode, elapsedMs, adapter.timeoutMs)
  outcome.status = status

  if status == sosUnsat:
    let cert = extractCertificate(output)
    if cert.len > 0:
      # Keep the raw inductive-property expression for the canonical state relation.
      outcome.certificate.predicateInvariants[canonicalStateRelationKey] = cert
  var evidenceOutput = output
  if status == sosSat and fullInput.contains("(check-sat)") and
      not fullInput.contains("(get-model)"):
    var modelOutput = ""
    var modelExit = 0
    try:
      (modelOutput, modelExit) = execCmdEx(
        adapter.z3Path & " -in -smt2",
        input = fullInput & '\n' & "(get-model)", options = {poStdErrToStdOut})
    except OSError, IOError:
      modelExit = QuitFailure
    evidenceOutput = if solverResponse(modelOutput, modelExit) == srSat:
      modelOutput else: ""
  if status == sosSat:
    outcome.modelBindings = parseModelBindings(evidenceOutput)
  outcome.certificate.solverMetadata = evidenceOutput
  outcome.diagnostics = if evidenceOutput.len > 0: evidenceOutput else: output
  outcome

func toCandidateEvidence*(oc: SolverOutcome): CandidateEvidence {.raises: [].} =
  ## SAT outcomes carry the raw solver blob (incl. the `(get-model)` reply) as
  ## `model` even when no UNSAT predicate invariant exists — the P4 I3
  ## promotion gate (evidenceVerdict) re-validates that model concretely before
  ## any DISPROVED verdict, so dropping it here would make the promotion
  ## unreachable for every BMC SAT (dead path = theater). UNSAT without a
  ## certificate still yields empty evidence.
  if oc.certificate.predicateInvariants.len == 0 and
     not (oc.status == sosSat and oc.certificate.solverMetadata.len > 0):
    return CandidateEvidence()
  var invs: seq[(string, string)] = @[]
  for k, v in oc.certificate.predicateInvariants:
    invs.add((k, v))
  let modelStr = if oc.status == sosSat: oc.certificate.solverMetadata else: ""
  candidateEvidence(cesSolver, invs, provenance="solver:" & $oc.status, fingerprint="", model=modelStr)

func parseSatModelBindings*(rawOutput: string): seq[ModelBinding] {.raises: [].} =
  ## S4 wrapper — the pipeline consumes model capture through this adapter
  ## boundary (obligation_evidence stays a solver-layer detail here).
  parseModelBindings(rawOutput)

type
  ChcCertKind* = enum
    cckAbsent      ## no certificate text followed the `unsat` verdict
    cckInvariant   ## a single state-relation invariant was normalized
    cckRejected    ## text followed the verdict but is not a usable invariant

  ChcCertificate* = object
    kind*: ChcCertKind
    invariant*: string   ## predicate over the model's state variable names
    raw*: string         ## the certificate text as printed (diagnostics only)
    detail*: string      ## rejection reason (diagnostics only)

const chcStateRelation* = "state"

func verdictTail(raw: string): string {.raises: [].} =
  ## Text after the FIRST exact `unsat` line. The loop encoders append
  ## `(check-sat)` after `(query error)`, so the stream can be
  ## `unsat\n<cert>\n<second-verdict>`; only the first verdict is the query
  ## answer and only the text up to the next verdict token belongs to it.
  var seen = false
  var start = -1
  var i = 0
  while i < raw.len:
    var j = i
    while j < raw.len and raw[j] notin {'\n', '\r'}:
      inc j
    let line = raw[i ..< j]
    if not seen:
      if line.strip() == "unsat":
        seen = true
        start = j
    else:
      let t = line.strip()
      if t in ["sat", "unsat", "unknown"]:
        return raw[start ..< i]
    i = j
    while i < raw.len and raw[i] in {'\n', '\r'}:
      inc i
  if seen and start >= 0:
    return raw[start .. ^1]
  ""

func isSimpleSymbol(s: string): bool {.raises: [].} =
  if s.len == 0: return false
  if s[0] in {'0'..'9'}: return false
  for c in s:
    if c notin {'a'..'z', 'A'..'Z', '0'..'9', '_', '.', '!', '-', '+', '*', '/', '=', '<', '>', '&', '|', '^', '%', '~'}:
      return false
  true

func atom(n: SExprNode): string {.raises: [].} =
  if n.isList: "" else: n.atom

func isListWithHead(n: SExprNode; head: string): bool {.raises: [].} =
  n.isList and n.children.len >= 1 and not n.children[0].isList and
    n.children[0].atom == head

func substitute(n: SExprNode; mapping: Table[string, string]): SExprNode {.raises: [].} =
  ## Structural alpha-renaming: replace free atom occurrences of a binder name
  ## with the model state name. Binding forms are rejected before this runs, so
  ## there is nothing to capture.
  if not n.isList:
    let mapped = mapping.getOrDefault(n.atom, "")
    if mapped.len > 0:
      return SExprNode(isList: false, atom: mapped)
    return n
  var kids: seq[SExprNode] = @[]
  for c in n.children:
    kids.add(substitute(c, mapping))
  SExprNode(isList: true, children: kids)

func render(n: SExprNode): string {.raises: [].} =
  if not n.isList:
    return n.atom
  var parts: seq[string] = @[]
  for c in n.children:
    parts.add(render(c))
  "(" & parts.join(" ") & ")"

func containsBindingForm(n: SExprNode): bool {.raises: [].} =
  ## Narrow slice: nested binders/quantifiers are rejected, so positional
  ## substitution can never capture a variable.
  if n.isList:
    if n.children.len > 0 and not n.children[0].isList and
       n.children[0].atom in ["let", "forall", "exists", "lambda", "!"]:
      return true
    for c in n.children:
      if containsBindingForm(c): return true
  false

func parseForall(node: SExprNode; raw: string;
                 stateNames: openArray[string]): ChcCertificate {.raises: [].} =
  if node.children.len != 3:
    return ChcCertificate(kind: cckRejected, raw: raw,
      detail: "forall has unexpected arity")
  let binders = node.children[1]
  if not binders.isList:
    return ChcCertificate(kind: cckRejected, raw: raw,
      detail: "forall binder list is not a list")
  let bodyNode = node.children[2]
  if not bodyNode.isList or bodyNode.children.len < 2 or
     not isListWithHead(bodyNode, "!"):
    return ChcCertificate(kind: cckRejected, raw: raw,
      detail: "certificate body is not an annotated term")
  # Attributes: only `:weight <numeral>` is accepted.
  if bodyNode.children.len != 4 or
     bodyNode.children[2].isList or bodyNode.children[2].atom != ":weight":
    return ChcCertificate(kind: cckRejected, raw: raw,
      detail: "unsupported certificate annotation (only :weight is accepted)")
  let core = bodyNode.children[1]
  if binders.children.len != stateNames.len:
    return ChcCertificate(kind: cckRejected, raw: raw,
      detail: "forall arity " & $binders.children.len &
        " != model state arity " & $stateNames.len)
  var binderNames: seq[string] = @[]
  for b in binders.children:
    if not b.isList or b.children.len != 2 or b.children[0].isList:
      return ChcCertificate(kind: cckRejected, raw: raw,
        detail: "malformed forall binder")
    let name = b.children[0].atom
    if not isSimpleSymbol(name):
      return ChcCertificate(kind: cckRejected, raw: raw,
        detail: "unsupported forall binder name")
    binderNames.add(name)
  if not core.isList or core.children.len != 3 or
     (not isListWithHead(core, "=") and not isListWithHead(core, "=>")):
    return ChcCertificate(kind: cckRejected, raw: raw,
      detail: "certificate core is not (= (state ...) BODY) or (=> (state ...) BODY)")
  let app = core.children[1]
  if not app.isList or app.children.len != stateNames.len + 1 or
     app.children[0].isList or app.children[0].atom != chcStateRelation:
    return ChcCertificate(kind: cckRejected, raw: raw,
      detail: "certificate does not define the canonical 'state' relation at model arity")
  for i, arg in app.children[1 .. ^1]:
    if arg.isList or arg.atom != binderNames[i]:
      return ChcCertificate(kind: cckRejected, raw: raw,
        detail: "certificate relation arguments are not the forall binders in order")
  let invNode = core.children[2]
  if containsBindingForm(invNode):
    return ChcCertificate(kind: cckRejected, raw: raw,
      detail: "certificate body contains a binding form (let/forall/exists/lambda)")
  var mapping = initTable[string, string]()
  for i, name in binderNames:
    mapping[name] = stateNames[i]
  let normalized = render(substitute(invNode, mapping))
  if normalized.len == 0:
    return ChcCertificate(kind: cckRejected, raw: raw, detail: "empty invariant body")
  ChcCertificate(kind: cckInvariant, invariant: normalized, raw: raw,
    detail: "normalized state-relation invariant")

func isTrailingSolverNoise(tail: string): bool {.raises: [].} =
  ## Z3 4.13.3 may answer a `(check-sat)` that follows `(query error)` with
  ## `true` and then `sat` when the fixedpoint options are pinned. Those lines
  ## are responses to the trailing check-sat, never part of the certificate.
  ## Only exact verdict tokens and a stray `true` are tolerated; any other
  ## trailing text rejects the whole stream (fail closed).
  for line in tail.splitLines():
    let t = line.strip()
    if t.len == 0:
      continue
    if t notin ["true", "sat", "unsat", "unknown"]:
      return false
  true

func parseChcCertificate*(raw: string; stateNames: openArray[string]): ChcCertificate {.axiomDecision(
  id = "DECISION-0843",
  reason = "Narrow fail-closed CHC certificate classifier: distinguishes absent from rejected certificate text and normalizes a single state-relation forall onto the lowered model state names before independent 3-PO validation (#985)",
  adr = "docs/adr/0079-chc-outcome-semantics.md",
  introduced = "v39"), raises: [].} =
  ## Classify the certificate emitted after a CHC `unsat` verdict.
  ##
  ## `cckAbsent` and `cckRejected` are distinct on purpose: an absent
  ## certificate means the solver printed nothing to check; a rejected one
  ## means it printed something this narrow parser does not understand. Both
  ## must fail closed, but they are different observability facts.
  if raw.len == 0:
    return ChcCertificate(kind: cckAbsent, detail: "empty solver stream")
  if solverStreamHasErrorResponse(raw):
    return ChcCertificate(kind: cckRejected, raw: raw,
      detail: "solver stream carries an (error ...) response")
  let tail = verdictTail(raw)
  if tail.len == 0:
    return ChcCertificate(kind: cckAbsent, raw: raw,
      detail: "no certificate text after the unsat verdict")
  let text = tail.strip()
  if text.len == 0:
    return ChcCertificate(kind: cckAbsent, raw: raw,
      detail: "no certificate text after the unsat verdict")
  let res = consumeSExpr(text)
  let node = res.node
  if not isTrailingSolverNoise(res.remainder):
    return ChcCertificate(kind: cckRejected, raw: raw,
      detail: "unexpected trailing text after the certificate")
  if not node.isList:
    if node.atom == "true":
      # A bare `true` invariant is legitimate but vacuous. It is still checked
      # by the obligation validator (PO3 at the exit), never assumed.
      return ChcCertificate(kind: cckInvariant, invariant: "true", raw: raw,
        detail: "trivial true certificate")
    return ChcCertificate(kind: cckRejected, raw: raw,
      detail: "certificate is not an s-expression")
  if node.children.len == 0:
    return ChcCertificate(kind: cckRejected, raw: raw,
      detail: "empty certificate expression")
  if not node.children[0].isList and node.children[0].atom == "forall":
    return parseForall(node, raw, stateNames)
  return ChcCertificate(kind: cckRejected, raw: raw,
    detail: "multi-relation or proof-term certificate is not supported")

{.pop.}
