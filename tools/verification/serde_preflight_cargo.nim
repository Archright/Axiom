import core/trusted/layer_declaration
axiomLayer "tools"

import std/[os, strutils]

## serde_preflight_cargo.nim — read-only Cargo.lock/registry-cache closure
## check for tools/verification/serde_isf64_preflight.nim.
##
## It never invokes cargo and never writes. A registry package in Cargo.lock is
## present only when the prepared Cargo home holds its `.crate` archive under
## registry/cache/*/ or its extracted source under registry/src/*/ (Cargo home
## layout: https://doc.rust-lang.org/cargo/guide/cargo-home.html#directories).

type
  RegistryPackage* = object
    name*: string
    version*: string

func quotedValue(line: string): string =
  let eq = line.find('=')
  if eq < 0:
    return ""
  var value = line[eq + 1 .. ^1].strip()
  if value.len >= 2 and value[0] == '"' and value[^1] == '"':
    value[1 .. ^2]
  else:
    ""

func parseRegistryPackages*(lockText: string): seq[RegistryPackage] =
  ## Every [[package]] that carries a `source = "registry+..."` line.
  var name = ""
  var version = ""
  var registry = false
  var inPackage = false

  template flush() =
    if inPackage and name.len > 0 and version.len > 0 and registry:
      result.add(RegistryPackage(name: name, version: version))

  for raw in lockText.splitLines():
    let line = raw.strip()
    if line == "[[package]]":
      flush()
      name = ""
      version = ""
      registry = false
      inPackage = true
    elif inPackage:
      if line.startsWith("name = "):
        name = quotedValue(line)
      elif line.startsWith("version = "):
        version = quotedValue(line)
      elif line.startsWith("source = "):
        registry = quotedValue(line).startsWith("registry+")
  flush()

proc entryPresent(cargoHome, sub, leaf: string; wantDir: bool): bool =
  let root = cargoHome / "registry" / sub
  if not dirExists(root):
    return false
  try:
    for kind, path in walkDir(root):
      if kind in {pcDir, pcLinkToDir}:
        let target = path / leaf
        let present = if wantDir: dirExists(target) else: fileExists(target)
        if present:
          return true
  except CatchableError:
    return false
  false

proc missingRegistryCrates*(cargoHome: string;
                            packages: seq[RegistryPackage]): seq[string] =
  ## `<name>-<version>` for every locked registry package that is absent from
  ## both registry/cache/*/ and registry/src/*/.
  for pkg in packages:
    let base = pkg.name & "-" & pkg.version
    if not entryPresent(cargoHome, "cache", base & ".crate", false) and
        not entryPresent(cargoHome, "src", base, true):
      result.add(base)
