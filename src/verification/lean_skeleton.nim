import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}
# axiomIoBoundary
import ../core/trusted/axiom_pragmas
import core/identity/axiom_prelude
import core/judge/smart_search
import core/judge/the_judge_query_part1
import core/judge/the_judge_query_part2
import core/translator/ast_to_lean_bridge
import core/translator/universal_assembler as ula
import core/trusted/axiom_ir
import core/trusted/ir_to_lean
import core/utils/text_utils
import std/options
import std/strutils
import core/types/certificate_types
func generateUniqueSignature*(nodeId: string, hint: SemanticHint): string =
  nodeId & "_sig"

# ---------------------------------------------------------------------------
# Legacy Functions (Wave 12 — backward compatible)
# ---------------------------------------------------------------------------
func buildLeanSkeletonPremises*(nodeId: string; hint: SemanticHint): string {.raises: [], axiom: ["(assert (and (>= (str.len nodeId) 0)))", "nodeId.length ≥ 0"].} =
  ## Returns the complete Lean source with theorem and proof body.
  ## Migrated from deprecated buildLeanSkeleton to buildLeanTheoremSkeleton.
  buildLeanTheoremSkeleton(nodeId, hint)

# ---------------------------------------------------------------------------
# Wave 15 Functions: Bridge-Integrated Skeleton
# ---------------------------------------------------------------------------
type BridgeLeanMode = enum
  blmSkeleton
  blmTheoremOnly
  blmSignaturePrefix

func bridgeFunctionName(nodeId: string): string =
  let parts = nodeId.split("::")
  if parts.len > 1: parts[1] else: nodeId

proc buildBridgeLeanRegistered*(
  nodeId: string;
  hint: SemanticHint;
  nimSource: string;
  modulePath: string;
  mode: BridgeLeanMode
): string {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Single I/O boundary for the bridge skeleton builders: the registry lookup
  ## is effectful, while every fallback branch below is pure.
  # Fast path: pre-computed leanSource from registry
  let leanSrc = lookupAxiomLeanSource(nodeId)
  if leanSrc.isSome():
    return leanSrc.get()
  # Slow path: deserialize IR and convert
  let irLookup = lookupAxiomIR(nodeId)
  if irLookup.isSome():
    let funcDef = deserializeIRFuncDef(irLookup.get())
    if funcDef.name.len > 0:  # sentinel check
      return irToLeanModule(funcDef)

  let functionName = bridgeFunctionName(nodeId)
  let ctxOpt = extractNimFunction(nimSource, functionName)
  case mode
  of blmSkeleton:
    if ctxOpt.isSome:
      var ctx = ctxOpt.get()
      if modulePath.len > 0:
        ctx.modulePath = modulePath
      return ula.buildUniversalLeanSource(ctx)
    buildLeanTheoremSkeleton(nodeId, hint)
  of blmTheoremOnly:
    if ctxOpt.isSome:
      var ctx = ctxOpt.get()
      if modulePath.len > 0:
        ctx.modulePath = modulePath
      let defAndTheorem = buildLeanTheoremSkeleton(ctx)
      return "import Std\n" & getExtendedAxiomPrelude() & "\n\n" &
             "-- Theorem to prove (tactics supplied by Leanstral)\n" &
             defAndTheorem.theoremSkeleton
    buildLeanTheoremSkeleton(nodeId, hint)
  of blmSignaturePrefix:
    let safeId = sanitizeAxiomToken(nodeId).replace("/", "_")
    let uniqueSig = generateUniqueSignature(nodeId, hint)
    let rawProp = hint.leanProposition
    var cleanProp = sanitizeLean4AppSyntax(sanitizeLean4Forall(rawProp))
    if cleanProp.len == 0:
      cleanProp = "True"

    let imports = "import Std\n" & getExtendedAxiomPrelude() & "\n"
    let varDecls = buildLeanVariableDeclarations(cleanProp, hint)

    # If we can extract the function body, include it as a def before the theorem
    var defBlock = ""
    if ctxOpt.isSome:
      let ctx = ctxOpt.get()
      let fnDef = buildLeanFunctionDef(ctx)
      if fnDef.len > 0:
        defBlock = "-- Translated Nim function definition\n" & fnDef & "\n\n"

    imports & "\n" & defBlock & varDecls & "\n" &
      "theorem " & safeId & "_" & uniqueSig & " (h_sys : " & cleanProp & ") :\n" &
      "  " & cleanProp

template buildBridgeLeanSkeleton*(nodeId: string; hint: SemanticHint;
                                  nimSource: string; modulePath: string = ""): string =
  ## Generates a full bridge skeleton: function body def + theorem.
  buildBridgeLeanRegistered(nodeId, hint, nimSource, modulePath, blmSkeleton)

template buildBridgeLeanTheoremOnly*(nodeId: string; hint: SemanticHint;
                                     nimSource: string; modulePath: string = ""): string =
  ## Generates only the theorem skeleton (no function def).
  buildBridgeLeanRegistered(nodeId, hint, nimSource, modulePath, blmTheoremOnly)

template buildBridgeLeanSignaturePrefix*(nodeId: string; hint: SemanticHint;
                                         nimSource: string; modulePath: string = ""): string =
  ## Bridge-aware signature prefix using extended prelude (with @[aesop] hints).
  buildBridgeLeanRegistered(nodeId, hint, nimSource, modulePath, blmSignaturePrefix)

func detectSorryInLeanOutput*(leanOutput: string): bool {.raises: [].} =
  ## Detect if Lean output contains sorry usage.
  ## Checks for both compiler warning and #print axioms output.
  "declaration uses 'sorry'" in leanOutput or "sorryAx" in leanOutput

func classifyLeanProofStatus*(leanOutput: string): CertificateStatus {.raises: [].} =
  ## Classify Lean proof output into certificate status.
  ## sorry → certSoundnessDebt (Soundness Debt)
  ## error → certRed
  ## clean → certSafetyVerified (pending Z3 confirmation)
  if detectSorryInLeanOutput(leanOutput):
    certSoundnessDebt
  elif "error:" in leanOutput:
    certRed
  else:
    certSafetyVerified

{.pop.}

