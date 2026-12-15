import std/[os, osproc, streams, strutils]
import core/utils/repo_root

## G4: the compiler must reach the receipt initializer and reject its private
## field. A broken build or unavailable compiler is not a rejection witness.
## https://nim-lang.org/2.2.10/nimc.html#compiler-usage-commandminusline-switches

proc runCompiler(exe, root: string; args: openArray[string]):
    tuple[output: string, status: int] =
  let child = startProcess(exe, workingDir = root, args = args,
                           options = {poStdErrToStdOut})
  defer: child.close()
  child.inputStream.close()
  result.output = child.outputStream.readAll()
  result.status = child.waitForExit()

proc main() =
  if paramCount() != 2 or paramStr(1).len == 0 or paramStr(2).len == 0:
    quit("Usage: check_forge_receipt_reject <nim-executable> <nimcache-dir>", 2)

  let compiler = findExe(paramStr(1))
  if compiler.len == 0:
    quit("G4 FAIL: compiler not found: " & paramStr(1), 1)
  let exe = absolutePath(compiler)
  const root = repoRootConst()
  let fixture = currentSourcePath().parentDir / "forge_receipt_external.nim"
  try:
    let version = runCompiler(exe, root, ["--version"])
    if version.status != 0 or not version.output.startsWith("Nim Compiler Version 2.2.10 ["):
      quit("G4 FAIL: expected the pinned Nim 2.2.10 compiler, got:\n" & version.output, 1)

    let expected = fixture & "(15, 5) Error: the field 'actualExecutableDigest' is not accessible."
    let observed = runCompiler(exe, root, ["c", "--compileOnly:on", "--errorMax:1",
      "--colors:off", "--filenames:abs", "--hints:off", "--skipUserCfg:on",
      "--nimcache:" & absolutePath(paramStr(2)), fixture])
    if observed.status != 1 or expected notin observed.output.splitLines():
      quit("G4 FAIL: compiler exit " & $observed.status & "; expected exit 1 and:\n" &
        expected & "\nCompiler output:\n" & observed.output, 1)
    echo "G4 PASS (", exe, ", compiler exit 1): ", expected
  except OSError as e:
    quit("G4 FAIL: cannot run compiler: " & e.msg, 1)

when isMainModule:
  main()
