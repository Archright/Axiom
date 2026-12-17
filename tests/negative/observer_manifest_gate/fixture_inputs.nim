import std/[json, os]

proc writeObserverManifestInputs*(repo, tree: string; withSchema: bool) =
  const
    id = "observer-fixture-gate"
    entry = "src/gate/runners/observer_fixture_gate.nim"
    schema = "src/gate/gate_manifest.schema.json"

  doAssert fileExists(tree / entry), "missing fixture runner: " & entry
  let manifestDir = tree / "src/gate/manifest.d"
  createDir(manifestDir)
  let gate = %*{
    "id": id, "name": "Observer fixture gate", "layer": "meta",
    "entry": entry, "stages": ["manual"], "weight": "light"
  }
  let manifest = manifestDir / (id & ".json")
  let index = manifestDir / "_index.json"
  writeFile(manifest, $gate & "\n")
  writeFile(index, id & "\n")
  doAssert fileExists(manifest) and fileExists(index), "missing fixture manifest or index"
  createDir(tree / ".github/workflows")
  if withSchema:
    copyFile(repo / schema, tree / schema)
