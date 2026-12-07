import core/trusted/layer_declaration
axiomLayer "tools"

import std/[json, os, osproc, strutils]
import core/crypto/hash_kernel
import ./serde_preflight_cargo

## serde_isf64_preflight.nim — read-only fail-closed preflight for the
## external replay claim lane (docs/spec/external_replay_claim_contract.md §6).
##
## It performs no writes and no network access. It checks the subject identity,
## offline Cargo availability, Charon identity, and the external state lock.
## Exit: 0 = PASS, 1 = FAIL, 2 = UNKNOWN.

const
  ExpectedCommit = "f51fa15a7015c7d02817a46d2db44c899a0016e8"
  ExpectedTree = "a428bd2128316e398abdf3eec298a208833adf3c"
  ExpectedModuleSha = "5cf1e7e46001fd46860c906d9c353d950632af742cbb7c154049ca22d3925073"
  ExpectedCharon = "0.1.281 (798016509139eb51f0d764645f76d068d34ba5f6)"
  SubjectModule = "src/number.rs"

type
  CheckStatus = enum
    csPass = "PASS"
    csFail = "FAIL"
    csUnknown = "UNKNOWN"

  Check = object
    name: string
    status: CheckStatus
    detail: string

  Report = object
    status: CheckStatus
    checks: seq[Check]

proc add(report: var Report; name: string; status: CheckStatus; detail: string) =
  report.checks.add(Check(name: name, status: status, detail: detail))

func anyFail(report: Report): bool =
  for c in report.checks:
    if c.status == csFail:
      return true
  false

func anyUnknown(report: Report): bool =
  for c in report.checks:
    if c.status == csUnknown:
      return true
  false

proc runCapture(command: string; workingDir = ""): tuple[output: string, code: int] =
  try:
    let r = execCmdEx(command, options = {poStdErrToStdOut, poUsePath},
                      workingDir = workingDir)
    result = (r.output, r.exitCode)
  except CatchableError as e:
    result = ("", -1)
    result.output = e.msg

proc readText(path: string): tuple[ok: bool, text: string] =
  try:
    (true, readFile(path))
  except CatchableError:
    (false, "")

proc fileSha(path: string): tuple[ok: bool, sha: string] =
  let r = readText(path)
  if not r.ok:
    return (false, "")
  (true, sha256Hex(r.text))

proc checkSubject(report: var Report; subject, subjectModule,
    subjectModuleSha: string) =
  if not dirExists(subject):
    report.add("subject.exists", csFail, "subject directory does not exist: " & subject)
    return
  report.add("subject.exists", csPass, subject)

  let head = runCapture("git -C " & quoteShell(subject) & " rev-parse HEAD")
  if head.code != 0:
    report.add("subject.commit", csUnknown, "git rev-parse failed: " & head.output.strip)
  else:
    let actual = head.output.strip
    report.add("subject.commit",
      if actual == ExpectedCommit: csPass else: csFail,
      "expected " & ExpectedCommit & "; actual " & actual)

  let tree = runCapture("git -C " & quoteShell(subject) & " rev-parse HEAD^{tree}")
  if tree.code != 0:
    report.add("subject.tree", csUnknown, "git rev-parse tree failed: " & tree.output.strip)
  else:
    let actual = tree.output.strip
    report.add("subject.tree",
      if actual == ExpectedTree: csPass else: csFail,
      "expected " & ExpectedTree & "; actual " & actual)

  let modulePath = subject / subjectModule
  let moduleSha = fileSha(modulePath)
  if not moduleSha.ok:
    report.add("subject.moduleSha256", csFail, "cannot read " & modulePath)
  else:
    report.add("subject.moduleSha256",
      if moduleSha.sha == subjectModuleSha: csPass else: csFail,
      "expected " & subjectModuleSha & "; actual " & moduleSha.sha)

  let status = runCapture("git -C " & quoteShell(subject) & " status --porcelain=v1")
  if status.code != 0:
    report.add("subject.clean", csUnknown, "git status failed: " & status.output.strip)
  elif status.output.strip.len > 0:
    report.add("subject.clean", csFail, "subject worktree is dirty")
  else:
    report.add("subject.clean", csPass, "clean")

  let tracked = runCapture("git -C " & quoteShell(subject) & " ls-files --error-unmatch " & subjectModule)
  report.add("subject.moduleTracked",
    if tracked.code == 0: csPass else: csFail,
    if tracked.code == 0: "tracked" else: "not tracked")

proc checkOffline(report: var Report; cargoHome, subject: string) =
  let offline = getEnv("CARGO_NET_OFFLINE", "")
  report.add("cargo.offlineEnv",
    if offline == "true": csPass else: csFail,
    "CARGO_NET_OFFLINE=" & (if offline.len == 0: "<unset>" else: offline))

  if subject.len == 0:
    report.add("cargo.lock", csFail, "--subject is required to read Cargo.lock")
    report.add("cargo.registry", csFail, "cannot verify registry closure")
    return
  let lockPath = subject / "Cargo.lock"
  let lock = readText(lockPath)
  if not lock.ok:
    report.add("cargo.lock", csFail, "cannot read " & lockPath)
    report.add("cargo.registry", csFail, "cannot verify registry closure")
    return
  let packages = parseRegistryPackages(lock.text)
  if packages.len == 0:
    report.add("cargo.lock", csFail, "no registry packages in " & lockPath)
    report.add("cargo.registry", csFail, "cannot verify registry closure")
    return
  report.add("cargo.lock", csPass, $packages.len & " registry packages")

  let missing = missingRegistryCrates(cargoHome, packages)
  if missing.len == 0:
    report.add("cargo.registry", csPass,
      "all " & $packages.len & " locked crates present under " &
      (cargoHome / "registry"))
  else:
    report.add("cargo.registry", csFail,
      $missing.len & " of " & $packages.len & " locked crates missing: " &
      missing.join(", "))

proc checkCharon(report: var Report; charon: string) =
  var exe = charon
  if exe.len == 0:
    exe = findExe("charon")
  if exe.len == 0 or not fileExists(exe):
    report.add("charon.binary", csFail, "charon binary not found")
    return
  report.add("charon.binary", csPass, exe)

  let version = runCapture(quoteShell(exe) & " version")
  let actual = version.output.strip
  if version.code != 0:
    report.add("charon.identity", csUnknown,
      "charon version failed: " & actual)
  else:
    report.add("charon.identity",
      if actual.contains(ExpectedCharon): csPass else: csFail,
      "expected " & ExpectedCharon & "; actual " & actual)

proc checkState(report: var Report; subject, stateRoot, lockPath,
    subjectModule: string) =
  if stateRoot.len == 0 and lockPath.len == 0:
    report.add("state.scopeLock", csUnknown, "no --state-root/--lock supplied")
    return

  if stateRoot.len > 0:
    let absSubject = absolutePath(subject)
    let absState = absolutePath(stateRoot)
    if absState == absSubject or
        absState.startsWith(absSubject & $DirSep):
      report.add("state.outsideSubject", csFail,
        "state root is inside the subject tree: " & absState)
    else:
      report.add("state.outsideSubject", csPass, absState)

  let path =
    if lockPath.len > 0: lockPath
    else: stateRoot / "data" / "verification_scope.lock"
  let lock = readText(path)
  if not lock.ok:
    report.add("state.scopeLock", csFail, "scope lock is missing/unreadable: " & path)
    return
  try:
    let node = parseJson(lock.text)
    if node.kind == JArray:
      if node.len == 0:
        report.add("state.scopeLock", csFail, "scope lock is empty: " & path)
      else:
        report.add("state.scopeLock", csPass, path)
    elif node.kind == JObject:
      let targets = node{"rust_targets"}
      if targets.isNil or targets.kind != JArray or targets.len == 0:
        report.add("state.scopeLock", csFail,
          "scope lock has no non-empty rust_targets: " & path)
      else:
        var matched = false
        for target in targets:
          if target{"commit"}.getStr("") == ExpectedCommit and
              target{"module"}.getStr("") == subjectModule:
            matched = true
        report.add("state.scopeLock",
          if matched: csPass else: csFail,
          if matched: path
          else: "scope lock does not pin the expected subject target: " & path)
    else:
      report.add("state.scopeLock", csFail,
        "scope lock is not a JSON array/object: " & path)
  except CatchableError as e:
    report.add("state.scopeLock", csFail, "scope lock is invalid JSON: " & e.msg)

proc main(): int =
  var subject = ""
  var charon = ""
  var stateRoot = ""
  var lockPath = ""
  var cargoHome = getEnv("CARGO_HOME", getHomeDir() / ".cargo")
  var subjectModule = SubjectModule
  var subjectModuleSha = ExpectedModuleSha
  var asJson = false
  var i = 1
  while i <= paramCount():
    case paramStr(i)
    of "--subject": inc i; subject = paramStr(i)
    of "--charon": inc i; charon = paramStr(i)
    of "--state-root": inc i; stateRoot = paramStr(i)
    of "--lock": inc i; lockPath = paramStr(i)
    of "--cargo-home": inc i; cargoHome = paramStr(i)
    of "--module": inc i; subjectModule = paramStr(i)
    of "--module-sha256": inc i; subjectModuleSha = paramStr(i)
    of "--json": asJson = true
    else:
      stderr.writeLine("unknown argument: " & paramStr(i))
      return 1
    inc i

  var report: Report
  if subject.len == 0:
    report.add("subject.argument", csFail, "--subject is required")
  else:
    report.checkSubject(subject, subjectModule, subjectModuleSha)
  report.checkOffline(cargoHome, subject)
  report.checkCharon(charon)
  if subject.len > 0:
    report.checkState(subject, stateRoot, lockPath, subjectModule)

  report.status =
    if report.anyFail: csFail
    elif report.anyUnknown: csUnknown
    else: csPass

  if asJson:
    let checks = report.checks
    var arr = newJArray()
    for c in checks:
      arr.add(%*{"name": c.name, "status": $c.status, "detail": c.detail})
    echo $(%*{"schema": "axiom.serde-isf64-preflight.v1",
             "status": $report.status, "checks": arr})
  else:
    echo "serde_isf64_preflight: ", report.status
    for c in report.checks:
      echo "  ", $c.status, "  ", c.name, " — ", c.detail

  case report.status
  of csPass: 0
  of csFail: 1
  of csUnknown: 2

when isMainModule:
  quit(main())
