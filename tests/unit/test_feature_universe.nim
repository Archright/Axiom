## Unit tests for the feature universe cardinality policy:
## explicit @executable opt-in, generated subdirectory discovery, and
## runner/feature matching.

import std/[unittest, os, tempfiles]
import gate/nimtry/feature_universe

suite "feature universe cardinality policy":
  var root, featuresDir, gatewayDir, coverageDir: string

  setup:
    root = createTempDir("axiom_feature_universe_", "")
    featuresDir = root / "tests" / "features"
    gatewayDir = root / "tests" / "gateway"
    coverageDir = root / "tests" / "gateway_coverage"
    createDir(featuresDir)
    createDir(featuresDir / "generated")
    createDir(gatewayDir)
    createDir(coverageDir)

  teardown:
    removeDir(root)

  test "untagged feature without runner is documentation only":
    writeFile(featuresDir / "doc_spec.feature",
      "Feature: Doc Spec\n  Scenario: described\n")
    check scanFeatureUniverse(featuresDir, gatewayDir, coverageDir).len == 0

  test "@executable feature without runner is a missing-runner violation":
    writeFile(featuresDir / "live_spec.feature",
      "@executable\nFeature: Live Spec\n  Scenario: runs\n")
    let vs = scanFeatureUniverse(featuresDir, gatewayDir, coverageDir)
    check vs.len == 1
    check vs[0].rule == "FEATURE-missing-runner"

  test "@executable feature with runner passes":
    writeFile(featuresDir / "live_spec.feature",
      "@executable\nFeature: Live Spec\n  Scenario: runs\n")
    writeFile(gatewayDir / "live_spec_feature_test.nim", "# runner\n")
    check scanFeatureUniverse(featuresDir, gatewayDir, coverageDir).len == 0

  test "untagged feature with runner is not a zombie":
    writeFile(featuresDir / "doc_spec.feature",
      "Feature: Doc Spec\n  Scenario: documented\n")
    writeFile(gatewayDir / "doc_spec_feature_test.nim", "# runner\n")
    check scanFeatureUniverse(featuresDir, gatewayDir, coverageDir).len == 0

  test "generated subdirectory features are recognized":
    writeFile(featuresDir / "generated" / "gen_spec.feature",
      "@generated\nFeature: Gen\n  Scenario: g\n")
    writeFile(gatewayDir / "gen_spec_feature_test.nim", "# runner\n")
    check scanFeatureUniverse(featuresDir, gatewayDir, coverageDir).len == 0

  test "@legacy feature with runner is a zombie runner":
    writeFile(featuresDir / "old_spec.feature",
      "@legacy\nFeature: Old\n  Scenario: o\n")
    writeFile(gatewayDir / "old_spec_feature_test.nim", "# runner\n")
    let vs = scanFeatureUniverse(featuresDir, gatewayDir, coverageDir)
    check vs.len == 1
    check vs[0].rule == "FEATURE-zombie-runner"

  test "runner without any matching feature is a zombie runner":
    writeFile(gatewayDir / "orphan_feature_test.nim", "# runner\n")
    let vs = scanFeatureUniverse(featuresDir, gatewayDir, coverageDir)
    check vs.len == 1
    check vs[0].rule == "FEATURE-zombie-runner"
