## test_elan_installer_pin.nim -- static contract for the elan installer supply.
##
## The action must not execute the moving elan-init.sh bootstrap: that script
## downloads releases/latest/download/elan-*, so a script hash does not pin the
## installer binary. Pin the versioned release asset and verify its SHA256 for
## each runner architecture before extraction/execution.

import std/[os, strutils, unittest]

const
  ActionYml = ".github/actions/setup-axiom-toolchain/action.yml"
  StepName = "Install Lean 4.33.0 (elan)"
  X64Sha = "797beeb1244d07a6887942f85b32b5c03339c5a69adbb24ffa6ca747eb6bd5e4"
  Arm64Sha = "bcbd317af7c5b6a14c55cbaa601045f4bd2513ec36ae38cc0764bd894e270695"

proc repoRoot(): string =
  result = absolutePath(currentSourcePath())
  for _ in 0 ..< 3:
    result = result.parentDir()

proc actionStep(src, nameSubstring: string): string =
  var cur: seq[string]
  for line in src.splitLines():
    if line.startsWith("    - name:"):
      if cur.len > 0 and nameSubstring in cur[0]:
        return cur.join("\n")
      cur = @[line]
    elif cur.len > 0:
      cur.add line
  if cur.len > 0 and nameSubstring in cur[0]:
    result = cur.join("\n")

proc executableLines(src: string): string =
  for line in src.splitLines():
    let stripped = line.strip()
    if stripped.len == 0 or stripped.startsWith("#"):
      continue
    result.add line
    result.add "\n"

suite "elan installer pin contract":
  let src = readFile(repoRoot() / ActionYml)
  let step = actionStep(src, StepName)
  let code = step.executableLines

  test "the elan install step is present":
    check step.len > 0
    check step.contains(StepName)

  test "the installer version and both architecture pins are explicit":
    check code.contains("ELAN_VERSION=\"4.5.0\"")
    check code.contains("aarch64")
    check code.contains("x86_64")
    check code.contains("elan-aarch64-unknown-linux-gnu.tar.gz")
    check code.contains("elan-x86_64-unknown-linux-gnu.tar.gz")
    check code.contains(Arm64Sha)
    check code.contains(X64Sha)

  test "the versioned asset is downloaded and hash-verified before extraction":
    check code.contains("releases/download/v${ELAN_VERSION}/${ELAN_ASSET}")
    check code.contains("sha256sum -c -")
    check code.contains("tar -xzf")
    check code.contains("chmod +x \"$elan_dir/elan-init\"")

  test "the verified installer runs with the pinned Lean toolchain":
    check code.contains("\"$elan_dir/elan-init\" -y --default-toolchain leanprover/lean4:v4.33.0")
    check code.contains("check_lake_probe")

  test "the moving bootstrap and latest download paths are absent":
    check not code.contains("elan.lean-lang.org/elan-init.sh")
    check not code.contains("releases/latest")
    check not code.contains("latest/download")
