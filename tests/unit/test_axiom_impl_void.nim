## Regression coverage for #691: void axiom bodies must not fabricate BV64 IR.

import std/unittest
import core/trusted/axiom_pragmas

proc voidAxiomImplProbe(x: int) {.axiom, axiomImpl.} =
  discard x

proc nonVoidAxiomImplProbe(x: int): int {.axiom, axiomImpl.} =
  x + 1

proc voidAxiomTryImplProbe(x: int) {.axiom, axiomTryImpl.} =
  discard x

generateAxiomInit()

proc findEntry(name: string): RuntimeAxiomEntry {.raises: [ValueError].} =
  for entry in runtimeAxiomRegistry:
    if entry.name == name:
      return entry
  raise newException(ValueError, "missing registry entry: " & name)

suite "void axiom bodies fail closed":
  test "void axiomImpl is opaque, not a fabricated kernel entry":
    let entry = findEntry("voidAxiomImplProbe")
    check entry.irSerialized == "__opaque__"
    check entry.effectKind == AxiomEffectKind.IOEffect
    check not isKernelScopeMember(entry)

  test "non-void axiomImpl still registers kernel IR":
    let entry = findEntry("nonVoidAxiomImplProbe")
    check entry.irSerialized != "__opaque__"
    check isKernelScopeMember(entry)

  test "void axiomTryImpl is opaque, not a fabricated kernel entry":
    let entry = findEntry("voidAxiomTryImplProbe")
    check entry.irSerialized == "__opaque__"
    check entry.effectKind == AxiomEffectKind.IOEffect
    check not isKernelScopeMember(entry)