import std/macros
import core/trusted/ast_to_ir
import core/utils/constants

macro checkKernelConstResolution(): untyped =
  # Kernel path: the macro supplies the constant table, so the imported
  # constants become literals in IR.
  let fn = quote do:
    func kernelConstProbe(x: int): int {.axiom, axiomImpl.} =
      if x < minDynamicTimeoutMs: minDynamicTimeoutMs else: x
  let ir = convertFuncDef(fn, @kernelConstEnv)
  doAssert ir.body.kind == irIf, "expected irIf"
  doAssert ir.body.ifThen.kind == irLit, "minDynamicTimeoutMs must be a literal"
  doAssert ir.body.ifThen.litVal == int64(minDynamicTimeoutMs)
  doAssert ir.body.ifElse.kind == irVar
  doAssert ir.body.ifElse.varName == "x"

  let maxFn = quote do:
    func kernelConstProbeMax(x: int): int {.axiom, axiomImpl.} =
      if x > maxDynamicTimeoutMs: maxDynamicTimeoutMs else: x
  let maxIr = convertFuncDef(maxFn, @kernelConstEnv)
  doAssert maxIr.body.kind == irIf
  doAssert maxIr.body.ifThen.kind == irLit
  doAssert maxIr.body.ifThen.litVal == int64(maxDynamicTimeoutMs)

  # Canon/default path: no table, so the name stays opaque.
  let raw = convertFuncDef(fn)
  doAssert raw.body.ifThen.kind == irVar
  doAssert raw.body.ifThen.varName == "minDynamicTimeoutMs"

  # Local shadowing wins over the kernel table.
  let shadow = quote do:
    func kernelConstShadow(minDynamicTimeoutMs: int): int {.axiom, axiomImpl.} =
      minDynamicTimeoutMs
  let shadowIr = convertFuncDef(shadow, @kernelConstEnv)
  doAssert shadowIr.body.kind == irVar
  doAssert shadowIr.body.varName == "minDynamicTimeoutMs"

  result = newStmtList()

checkKernelConstResolution()
echo "PASS: kernel constant resolution"