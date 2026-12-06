import std/[json, os, osproc, strtabs, strutils, unittest]
import ../../tools/verification/serde_preflight_cargo
import core/utils/repo_root

const
  LockText = """
version = 3

[[package]]
name = "root_crate"
version = "0.1.0"
dependencies = [
 "alpha",
]

[[package]]
name = "alpha"
version = "1.2.3"
source = "registry+https://github.com/rust-lang/crates.io-index"

[[package]]
name = "beta"
version = "4.5.6+spec-1.0"
source = "registry+https://github.com/rust-lang/crates.io-index"
"""
  AcceptanceRel = "tools/verification/serde_as_str_acceptance.sh"
  AsStrLockRel = "experiments/serde-json-contradiction-2026-12/locks/verification_scope.as_str.arbitrary_precision.lock"

proc writeExecutable(path, body: string) =
  createDir(parentDir(path))
  writeFile(path, body)
  setFilePermissions(path, {fpUserRead, fpUserWrite, fpUserExec,
    fpGroupRead, fpGroupExec, fpOthersRead, fpOthersExec})

proc freshDir(name: string): string =
  result = getTempDir() / ("axiom_serde_preflight_" &
    $getCurrentProcessId() & "_" & name)
  removeDir(result)
  createDir(result)

proc crateCache(home, name, version: string) =
  let d = home / "registry" / "cache" / "index.test"
  createDir(d)
  writeFile(d / (name & "-" & version & ".crate"), "")

proc crateSrc(home, name, version: string) =
  let d = home / "registry" / "src" / "index.test" / (name & "-" & version)
  createDir(d)
  writeFile(d / "Cargo.toml", "")

proc runPreflight(bin, subject, state, charon, cargoHome: string):
    tuple[output: string, exitCode: int] =
  var env = newStringTable(modeCaseSensitive)
  for k, v in envPairs():
    env[k] = v
  env["CARGO_NET_OFFLINE"] = "true"
  let cmd = quoteShell(bin) &
    " --subject " & quoteShell(subject) &
    " --state-root " & quoteShell(state) &
    " --lock " & quoteShell(state / "data" / "verification_scope.lock") &
    " --charon " & quoteShell(charon) &
    " --cargo-home " & quoteShell(cargoHome) & " --json"
  execCmdEx(cmd, env = env, options = {poStdErrToStdOut})

proc harnessRoot(name: string): string =
  result = freshDir(name)
  createDir(result / "subject")
  writeFile(result / "subject" / "Cargo.lock", "")
  writeFile(result / "lock.json", "[]\n")
  let bin = result / "bin"
  createDir(bin)
  writeExecutable(bin / "cargo", "#!/usr/bin/env bash\nexit 0\n")
  writeExecutable(bin / "charon",
    "#!/usr/bin/env bash\necho '0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)'\n")
  writeExecutable(bin / "gh", "#!/usr/bin/env bash\nexit 0\n")
  writeExecutable(result / "ax",
    "#!/usr/bin/env bash\ntouch " & quoteShell(result / "ax_invoked") & "\nexit 0\n")
  writeExecutable(result / "claim",
    "#!/usr/bin/env bash\ntouch " & quoteShell(result / "claim_invoked") & "\nexit 0\n")

proc runHarness(root, preflight: string): tuple[output: string, exitCode: int] =
  let script = repoRootConst() / AcceptanceRel
  var env = newStringTable(modeCaseSensitive)
  for k, v in envPairs():
    env[k] = v
  env["PATH"] = (root / "bin") & ":" & getEnv("PATH")
  let cmd = "bash " & quoteShell(script) &
    " --subject " & quoteShell(root / "subject") &
    " --work " & quoteShell(root / "work") &
    " --lock " & quoteShell(root / "lock.json") &
    " --ax " & quoteShell(root / "ax") &
    " --claim-bin " & quoteShell(root / "claim") &
    " --preflight " & quoteShell(preflight)
  execCmdEx(cmd, env = env, options = {poStdErrToStdOut})

suite "serde preflight — Cargo.lock registry closure":

  test "only registry-sourced packages are locked for the cache check":
    let packages = parseRegistryPackages(LockText)
    check packages.len == 2
    check packages[0].name == "alpha"
    check packages[0].version == "1.2.3"
    check packages[1].name == "beta"
    check packages[1].version == "4.5.6+spec-1.0"

  test "empty cargo home reports every locked crate":
    let home = freshDir("empty")
    createDir(home / "registry" / "cache")
    createDir(home / "registry" / "src")
    check missingRegistryCrates(home, parseRegistryPackages(LockText)) ==
      @["alpha-1.2.3", "beta-4.5.6+spec-1.0"]
    removeDir(home)

  test "registry/cache .crate archives satisfy the closure":
    let home = freshDir("cache")
    crateCache(home, "alpha", "1.2.3")
    crateCache(home, "beta", "4.5.6+spec-1.0")
    check missingRegistryCrates(home, parseRegistryPackages(LockText)).len == 0
    removeDir(home)

  test "registry/src extracted sources satisfy the closure":
    let home = freshDir("src")
    crateSrc(home, "alpha", "1.2.3")
    crateSrc(home, "beta", "4.5.6+spec-1.0")
    check missingRegistryCrates(home, parseRegistryPackages(LockText)).len == 0
    removeDir(home)

  test "mixed cache and extracted sources satisfy the closure":
    let home = freshDir("mixed")
    crateCache(home, "alpha", "1.2.3")
    crateSrc(home, "beta", "4.5.6+spec-1.0")
    check missingRegistryCrates(home, parseRegistryPackages(LockText)).len == 0
    removeDir(home)

  test "a single absent crate is reported exactly":
    let home = freshDir("partial")
    crateCache(home, "alpha", "1.2.3")
    check missingRegistryCrates(home, parseRegistryPackages(LockText)) ==
      @["beta-4.5.6+spec-1.0"]
    removeDir(home)

suite "serde acceptance — executable preflight is fail-closed":

  test "a missing preflight binary is rejected":
    let root = harnessRoot("missing")
    let r = runHarness(root, root / "does-not-exist")
    check r.exitCode != 0
    check "preflight not executable" in r.output
    check not fileExists(root / "ax_invoked")
    removeDir(root)

  test "a preflight exit 1 is rejected before any lane work":
    let root = harnessRoot("exit1")
    let pf = root / "preflight_exit1"
    writeExecutable(pf, "#!/usr/bin/env bash\nexit 1\n")
    let r = runHarness(root, pf)
    check r.exitCode != 0
    check "preflight exited 1" in r.output
    check not fileExists(root / "ax_invoked")
    check not fileExists(root / "claim_invoked")
    removeDir(root)

  test "PASS-exit 0 with status FAIL is rejected":
    let root = harnessRoot("status_fail")
    let pf = root / "preflight_fail"
    writeExecutable(pf,
      "#!/usr/bin/env bash\nprintf '{\"status\":\"FAIL\"}\\n'\nexit 0\n")
    let r = runHarness(root, pf)
    check r.exitCode != 0
    check "preflight status is not PASS" in r.output
    check not fileExists(root / "ax_invoked")
    removeDir(root)

  test "PASS-exit 0 with unparsable JSON is rejected":
    let root = harnessRoot("bad_json")
    let pf = root / "preflight_bad_json"
    writeExecutable(pf, "#!/usr/bin/env bash\nprintf 'not json\\n'\nexit 0\n")
    let r = runHarness(root, pf)
    check r.exitCode != 0
    check "preflight status is not PASS" in r.output
    check not fileExists(root / "ax_invoked")
    removeDir(root)

suite "serde preflight — prepared-host negative controls":

  test "prepared cache PASSes; empty cache and wrong charon do not":
    let pf = getEnv("AXIOM_SERDE_PREFLIGHT",
      repoRootConst() / "bin" / "serde_isf64_preflight")
    let subject = getEnv("AXIOM_SERDE_SUBJECT",
      "/tmp/serde_determinism_audit/subject")
    let cargoHome = getEnv("CARGO_HOME", getHomeDir() / ".cargo")
    let charon = findExe("charon")
    let lock = repoRootConst() / AsStrLockRel
    if not fileExists(pf) or not dirExists(subject) or charon.len == 0 or
        not dirExists(cargoHome / "registry") or not fileExists(lock):
      echo "[skip] prepared host unavailable (preflight/subject/charon/cargo-home/lock)"
    else:
      let root = freshDir("prepared")
      let state = root / "state"
      createDir(state / "data")
      copyFile(lock, state / "data" / "verification_scope.lock")

      let prepared = runPreflight(pf, subject, state, charon, cargoHome)
      check prepared.exitCode == 0
      if prepared.exitCode == 0:
        check parseJson(prepared.output)["status"].getStr == "PASS"

      let empty = root / "empty_cargo"
      createDir(empty / "registry" / "cache")
      createDir(empty / "registry" / "src")
      let emptyRun = runPreflight(pf, subject, state, charon, empty)
      check emptyRun.exitCode != 0
      check parseJson(emptyRun.output)["status"].getStr != "PASS"
      check "locked crates missing" in emptyRun.output

      when defined(posix):
        if fileExists("/bin/false"):
          let wrong = runPreflight(pf, subject, state, "/bin/false", cargoHome)
          check wrong.exitCode != 0
          check parseJson(wrong.output)["status"].getStr != "PASS"

      removeDir(root)
