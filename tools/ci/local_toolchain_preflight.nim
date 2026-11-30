import core/trusted/layer_declaration
import core/trusted/axiom_pragmas_lite
axiomLayer "tools"

import std/[os, osproc, strutils]

{.push raises: [].}

## local_toolchain_preflight.nim — read-only preflight for local-lane toolchain prerequisites.
##
## Checks the machine prerequisites required to run, LOCALLY, the two unit tests
## and the whole-tree nimtry invocation documented in
## docs/spec/toolchain_prereqs_quirks.md. It performs NO writes and installs
## NOTHING: it only inspects PATH, the proofs/ build output, and the Rust
## sysroot. Deterministic: pure filesystem + process probes, no network, no
## wall-clock.
##
## Exit 0 iff every required local prerequisite is present; 1 otherwise. The
## nimtry scope note is informational and does NOT affect the exit code.
##
## Delivered as Nim (not shell) to respect the enabled language_ban_gate
## (src/gate/runners/language_ban_gate.nim): .sh/.py are banned and tools/ is
## not allowlisted. Nim is allowlisted project-wide.
##
## Run: nim c -r tools/ci/local_toolchain_preflight.nim
##      (or: nim c -d:release -o:bin/local_toolchain_preflight tools/ci/local_toolchain_preflight.nim)

const
  IrcheckRel = "proofs/.lake/build/bin/ircheck"

proc safeFind(name: string): string {.raises: [].} =
  ## findExe can raise OSError on some filesystems; fold to "" (treat as absent).
  try:
    result = findExe(name)
  except CatchableError:
    result = ""

proc findTool(name: string; extraDirs: openArray[string]): string {.raises: [].} =
  ## Resolve a tool on PATH first, then in the well-known per-user install dirs
  ## (elan -> ~/.elan/bin, rustup/cargo -> ~/.cargo/bin). The default non-login
  ## PATH often omits these; a diagnostic must see them to avoid false negatives.
  result = safeFind(name)
  if result.len > 0: return
  let home = getHomeDir()
  for d in extraDirs:
    let candidate = home / d / name
    if fileExists(candidate):
      return candidate

proc q(cmd: string): string {.raises: [].} =
  ## Best-effort capture of a command's first output line; "" on any failure.
  var output = ""
  var code = 1
  try:
    let r = execCmdEx(cmd, options = {poStdErrToStdOut, poUsePath})
    output = r.output
    code = r.exitCode
  except CatchableError:
    return ""
  if code != 0: return ""
  var firstLine = ""
  for line in output.splitLines():
    if line.strip().len > 0:
      firstLine = line.strip()
      break
  result = firstLine

proc rustSysroot(): string {.raises: [].} =
  result = q("rustc --print sysroot")

proc checkLean(lines: var seq[string]): bool {.raises: [].} =
  ## Lean prerequisite: lake AND lean resolvable (kernel lane runs
  ## `lake env lean ...`), plus the built ircheck binary.
  result = true
  let lake = findTool("lake", [".elan/bin"])
  let lean = findTool("lean", [".elan/bin"])
  if lake.len == 0:
    result = false
    lines.add "[MISSING] lake (Lean build tool) not found (PATH, ~/.elan/bin)"
    lines.add "          remedy: install elan (https://lean-lang.org) so 'lake' is available"
  else:
    lines.add "[ok] lake: " & lake
  if lean.len == 0:
    result = false
    lines.add "[MISSING] lean not found (PATH, ~/.elan/bin) — kernel lane runs 'lake env lean'"
    lines.add "          remedy: ensure ~/.elan/bin is on PATH (export PATH=\"$HOME/.elan/bin:$PATH\")"
  else:
    lines.add "[ok] lean: " & lean
  if not fileExists(IrcheckRel):
    result = false
    lines.add "[MISSING] ircheck reference extractor at " & IrcheckRel
    lines.add "          remedy: cd proofs && lake build ircheck   (Lean pin: proofs/lean-toolchain)"
  else:
    lines.add "[ok] ircheck present: " & IrcheckRel

proc checkRust(lines: var seq[string]): bool {.raises: [].} =
  ## Rust prerequisite: rustc + rustup and the readable components registry.
  result = true
  let rustc = findTool("rustc", [".cargo/bin"])
  let rustup = findTool("rustup", [".cargo/bin"])
  if rustc.len == 0:
    result = false
    lines.add "[MISSING] rustc not found (PATH, ~/.cargo/bin)"
    lines.add "          remedy: https://rustup.rs/ installer"
  else:
    lines.add "[ok] rustc: " & rustc
  if rustup.len == 0:
    result = false
    lines.add "[MISSING] rustup not found (PATH, ~/.cargo/bin) — toolchain identity unmeasurable"
    lines.add "          remedy: curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh"
  else:
    lines.add "[ok] rustup: " & rustup & " — " & q(rustup & " show active-toolchain")
    let sysroot = rustSysroot()
    let componentsFile = if sysroot.len > 0: sysroot / "lib" / "rustlib" / "components" else: ""
    if componentsFile.len == 0 or not fileExists(componentsFile):
      result = false
      lines.add "[MISSING] rust components registry at <sysroot>/lib/rustlib/components (identity unmeasurable)"
      lines.add "          remedy: rustup component add rust-src   (materializes the components file)"
    else:
      lines.add "[ok] rust components: " & componentsFile

proc main*(): int {.raises: [].} =
  var lines: seq[string]
  let leanOk = checkLean(lines)
  let rustOk = checkRust(lines)
  lines.add "[note] single-file nimtry is scope-limited (purity BFS needs the whole tree);"
  lines.add "       run at whole-tree scope: bin/nimtry src  (see docs/spec/toolchain_prereqs_quirks.md)"
  for line in lines:
    echo line
  if leanOk and rustOk:
    echo "[preflight] PASS — all required local prerequisites present"
    return 0
  echo "[preflight] FAIL — one or more local prerequisites missing (see remedy lines above)"
  return 1

when isMainModule:
  quit(main())

{.pop.}
