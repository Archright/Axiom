## LLBC → shared Rust canonical producer tests (feat/rust-subject-v1).
##
## Contract under test (src/verification/llbc_to_canonical.nim):
##   1. Real-probe positive — the MEASURED Charon 0.1.281 extraction
##      (/tmp/axiom-rust-probe/axiom_rust_probe.llbc) yields valid
##      RustCanonical values for the straight-line functions, with resolved
##      type interning, the AddChecked collapse and the tool-layer
##      failureMode fact.
##   2. Real-probe boolean Switch collapse — `is_zero` in the measured probe
##      lowers `a == 0 && b == 0` into nested `Switch` statements; the v1.3
##      boolean collapse folds them into `and(eq(a,0), eq(b,0))` (the
##      straight-line grammar alone would reject it).
##   3. Rejection matrix — Call / Switch / SwitchInt, u64 types, unsafe,
##      generics, unresolved interning, re-assignment, incomplete collapse:
##      every rejection names the offending node, nothing is dropped.
##   4. Fallback — when the probe file is absent, the inline fixture suites
##      below cover the same shapes without it (explicit skip, not failure).

import std/[unittest, strutils, os, json, options]

import cli/rust_lane_cli
import core/results
import core/trusted/axiom_ir
import core/trusted/rust_canonical
import verification/llbc_to_canonical
import verification/extraction_agreement
import verification/rust_ast_wire
import verification/rust_extraction_agreement
import verification/rust_obligation_render

## The committed measured extraction first (CI-reproducible), then the
## historical /tmp probe path for environments that keep it there.
let ProbePath* =
  block:
    var found = ""
    for p in @[
        currentSourcePath().parentDir / ".." / ".." / "tests" / "fixtures" /
          "rust" / "axiom_rust_probe" / "axiom_rust_probe.llbc",
        "/tmp/axiom-rust-probe/axiom_rust_probe.llbc"]:
      if fileExists(p):
        found = p
        break
    found

let probePresent = ProbePath.len > 0

proc repoRoot(): string =
  ## tests/unit/<file> -> project root (location-based, so the compiled
  ## binary resolves the fixture from any CWD).
  absolutePath("../..", currentSourcePath().parentDir)

let
  RepoRoot = repoRoot()
  lakePresent = findExe("lake").len > 0
  leanProjectBuilt = fileExists(RepoRoot / "proofs" / ".lake" / "build" /
    "lib" / "lean" / "IR" / "AxiomIRExpr.olean")
  leanExtractorBuilt = leanProjectBuilt and fileExists(RepoRoot / "proofs" /
    ".lake" / "build" / "lib" / "lean" / "IR" / "RustReferenceExtractor.olean")

if not probePresent:
  echo "SKIP: real probe not found at " & ProbePath &
    " — inline fixture suites still run (explicit skip, not a failure)"

proc countAddChecked(c: RustCanonical): int =
  for s in c.body:
    if s.kind == rskAssign and s.rvalue.kind == rrvAddChecked:
      inc result

# ─── Suite 1: real measured probe (guarded on file presence) ────────────────

if probePresent:
  suite "llbc_to_canonical — real probe (charon 0.1.281, axiom_rust_probe)":

    let f = parseLlbcFile(ProbePath)

    test "probe parses as LLBC JSON":
      check f.ok
      check not f.root.isNil

    test "extractable names, document order":
      check llbcFunctionNames(f.root) == @["add_u8", "add_u8_mutant", "is_zero"]

    test "add_u8 → valid canonical; type interning resolves BOTH params to u8":
      let r = llbcFunctionToCanonical(f.root, "add_u8")
      check r.ok
      check r.error == rceNone
      check validateRustCanonical(r.canonical) == rceNone
      check r.canonical.funcName == "add_u8"
      check r.canonical.modulePath == "axiom_rust_probe"
      # property 5: provenance from item_meta.name + span
      check r.canonical.sourceIdentity == "src/lib.rs:3:0-5:1"
      # property 1+2: identifiers AND types — inputs[0] is the inline
      # {"Value": [4, u8]} definition, inputs[1] the {"Deduplicated": 4}
      # reference; both MUST resolve to (int, 8, unsigned)
      check r.canonical.params.len == 2
      check r.canonical.params[0].name == "a"
      check r.canonical.params[1].name == "b"
      for p in r.canonical.params:
        check p.ty.kind == rtyInt
        check p.ty.widthBits == 8
        check p.ty.signedness == rsgUnsigned
      check r.canonical.retType.kind == rtyInt
      check r.canonical.retType.widthBits == 8
      check r.canonical.retType.signedness == rsgUnsigned

    test "add_u8 → checked-add collapse: one rrvAddChecked, failureMode fact":
      let c = llbcFunctionToCanonical(f.root, "add_u8").canonical
      check countAddChecked(c) == 1
      check c.failureMode == rfmPanicOnOverflowObserved
      check c.returnPlace == "_0"
      # collapsed statement: Assign(_0, AddChecked(Copy _3, Copy _4))
      var found = false
      for s in c.body:
        if s.kind == rskAssign and s.rvalue.kind == rrvAddChecked:
          found = true
          check s.dest == "_0"
          check s.rvalue.addLhs.kind == ropCopy
          check s.rvalue.addLhs.place == "_3"
          check s.rvalue.addRhs.kind == ropCopy
          check s.rvalue.addRhs.place == "_4"
      check found
      # straight-line: exactly one Return, LAST
      check c.body[c.body.len - 1].kind == rskReturn

    test "add_u8 → produced canonical flows into the existing wire codec":
      let r = llbcFunctionToCanonical(f.root, "add_u8")
      let wire = serializeCanonicalWire(r.canonical)
      check wire.ok
      let decoded = deserializeCanonicalWire(wire.bytes)
      check decoded.ok
      check validateRustCanonical(decoded.canonical) == rceNone

    test "add_u8_mutant → TWO AddChecked collapse, constant operand preserved":
      let r = llbcFunctionToCanonical(f.root, "add_u8_mutant")
      check r.ok
      check r.error == rceNone
      check validateRustCanonical(r.canonical) == rceNone
      check r.canonical.funcName == "add_u8_mutant"
      check r.canonical.sourceIdentity == "src/lib.rs:9:0-11:1"
      check r.canonical.failureMode == rfmPanicOnOverflowObserved
      check countAddChecked(r.canonical) == 2
      # second add is `+ 1`: AddChecked(Copy _3, Const 1 : u8)
      var constSeen = false
      for s in r.canonical.body:
        if s.kind == rskAssign and s.rvalue.kind == rrvAddChecked:
          if s.rvalue.addRhs.kind == ropConstant:
            constSeen = true
            check s.rvalue.addRhs.value == 1
            check s.rvalue.addRhs.ty.kind == rtyInt
            check s.rvalue.addRhs.ty.widthBits == 8
      check constSeen
      check r.canonical.body[r.canonical.body.len - 1].kind == rskReturn

    test "is_zero (real probe) → ACCEPTED by the boolean Switch collapse: " &
        "a == 0 && b == 0 becomes and(eq(a,0), eq(b,0))":
      let r = llbcFunctionToCanonical(f.root, "is_zero")
      check r.ok
      check r.error == rceNone
      check validateRustCanonical(r.canonical) == rceNone
      check r.canonical.retType.kind == rtyBool
      check r.canonical.body.len == 2
      check r.canonical.body[0].kind == rskAssign
      check r.canonical.body[0].rvalue.kind == rrvExpr
      let e = r.canonical.body[0].rvalue.expr
      check e.kind == rexBinaryOp
      check e.form == rboAnd
      check e.lhs.kind == rexBinaryOp and e.lhs.form == rboEq
      check e.rhs.kind == rexBinaryOp and e.rhs.form == rboEq

    test "llbcAllToCanonical → every fun_decl reported, none dropped":
      let all = llbcAllToCanonical(f.root)
      check all.len == 3
      check all[0].ok and all[1].ok and all[2].ok

# ─── Suite 2: inline fixtures — positives (always run; probe fallback) ──────

const AddFixture = """
{
 "charon_version": "0.1.281",
 "has_errors": false,
 "translated": {
  "crate_name": "synth",
  "files": [
   {
    "id": 0,
    "name": {
     "Local": "src/synth.rs"
    },
    "crate_name": "synth",
    "contents": "fn synth_add(a: u8, b: u8) -> u8 { a.wrapping_add(b) }\n"
   }
  ],
  "fun_decls": [
   {
    "item_meta": {
     "name": [
      {
       "Ident": [
        "synth",
        0
       ]
      },
      {
       "Ident": [
        "synth_add",
        0
       ]
      }
     ],
     "span": {
      "Untagged": {
       "data": {
        "file_id": 0,
        "beg": {
         "line": 1,
         "col": 0
        },
        "end": {
         "line": 3,
         "col": 1
        }
       },
       "generated_from_span": null
      }
     },
     "has_errors": false
    },
    "signature": {
     "is_unsafe": false,
     "abi": "Rust",
     "is_variadic": false,
     "inputs": [
      {
       "Value": [
        4,
        {
         "Scalar": {
          "Integer": {
           "Unsigned": "U8"
          }
         }
        }
       ]
      },
      {
       "Deduplicated": 4
      }
     ],
     "output": {
      "Deduplicated": 4
     },
     "generics": {
      "regions": [],
      "types": [],
      "const_generics": [],
      "trait_clauses": [],
      "regions_outlive": [],
      "types_outlive": [],
      "trait_type_constraints": []
     }
    },
    "body": {
     "Structured": {
      "locals": {
       "arg_count": 2,
       "locals": [
        {
         "index": 0,
         "name": null,
         "ty": {
          "Deduplicated": 4
         }
        },
        {
         "index": 1,
         "name": "a",
         "ty": {
          "Deduplicated": 4
         }
        },
        {
         "index": 2,
         "name": "b",
         "ty": {
          "Deduplicated": 4
         }
        },
        {
         "index": 3,
         "name": null,
         "ty": {
          "Deduplicated": 4
         }
        },
        {
         "index": 4,
         "name": null,
         "ty": {
          "Deduplicated": 4
         }
        },
        {
         "index": 5,
         "name": null,
         "ty": {
          "Deduplicated": 4
         }
        }
       ]
      },
      "body": {
       "statements": [
        {
         "kind": {
          "StorageLive": 0
         }
        },
        {
         "kind": {
          "StorageLive": 3
         }
        },
        {
         "kind": {
          "Assign": [
           {
            "kind": {
             "Local": 3
            },
            "ty": {
             "Deduplicated": 4
            }
           },
           {
            "Use": [
             {
              "Copy": {
               "kind": {
                "Local": 1
               },
               "ty": {
                "Deduplicated": 4
               }
              }
             },
             "Yes"
            ]
           }
          ]
         }
        },
        {
         "kind": {
          "StorageLive": 4
         }
        },
        {
         "kind": {
          "Assign": [
           {
            "kind": {
             "Local": 4
            },
            "ty": {
             "Deduplicated": 4
            }
           },
           {
            "Use": [
             {
              "Copy": {
               "kind": {
                "Local": 2
               },
               "ty": {
                "Deduplicated": 4
               }
              }
             },
             "Yes"
            ]
           }
          ]
         }
        },
        {
         "kind": {
          "StorageLive": 5
         }
        },
        {
         "kind": {
          "Assign": [
           {
            "kind": {
             "Local": 5
            },
            "ty": {
             "Deduplicated": 4
            }
           },
           {
            "BinaryOp": [
             "AddChecked",
             {
              "Copy": {
               "kind": {
                "Local": 3
               },
               "ty": {
                "Deduplicated": 4
               }
              }
             },
             {
              "Copy": {
               "kind": {
                "Local": 4
               },
               "ty": {
                "Deduplicated": 4
               }
              }
             }
            ]
           }
          ]
         }
        },
        {
         "kind": {
          "Assert": {
           "assert": {
            "cond": {
             "Move": {
              "kind": {
               "Projection": [
                {
                 "kind": {
                  "Local": 5
                 },
                 "ty": {
                  "Deduplicated": 5
                 }
                },
                {
                 "Field": [
                  null,
                  1
                 ]
                }
               ]
              },
              "ty": {
               "Deduplicated": 6
              }
             }
            },
            "expected": false,
            "check_kind": {
             "Overflow": [
              {
               "Add": "Wrap"
              },
              {
               "Move": {
                "kind": {
                 "Local": 3
                },
                "ty": {
                 "Deduplicated": 4
                }
               }
              },
              {
               "Move": {
                "kind": {
                 "Local": 4
                },
                "ty": {
                 "Deduplicated": 4
                }
               }
              }
             ]
            }
           },
           "on_failure": {
            "Panic": null
           },
           "on_unwind": {
            "statements": [
             {
              "kind": "UnwindResume"
             }
            ]
           }
          }
         }
        },
        {
         "kind": {
          "Assign": [
           {
            "kind": {
             "Local": 0
            },
            "ty": {
             "Deduplicated": 4
            }
           },
           {
            "Use": [
             {
              "Move": {
               "kind": {
                "Projection": [
                 {
                  "kind": {
                   "Local": 5
                  },
                  "ty": {
                   "Deduplicated": 5
                  }
                 },
                 {
                  "Field": [
                   null,
                   0
                  ]
                 }
                ]
               },
               "ty": {
                "Deduplicated": 4
               }
              }
             },
             "Yes"
            ]
           }
          ]
         }
        },
        {
         "kind": {
          "StorageDead": 3
         }
        },
        {
         "kind": {
          "StorageDead": 4
         }
        },
        {
         "kind": "Return"
        }
       ]
      }
     }
    }
   }
  ]
 }
}
"""

const EqFixture = """
{
 "charon_version": "0.1.281",
 "has_errors": false,
 "translated": {
  "crate_name": "synth",
  "files": [
   {
    "id": 0,
    "name": {
     "Local": "src/synth.rs"
    },
    "crate_name": "synth",
    "contents": "fn synth_is_zero(x: u8) -> bool { x == 0 }\n"
   }
  ],
  "fun_decls": [
   {
    "item_meta": {
     "name": [
      {
       "Ident": [
        "synth",
        0
       ]
      },
      {
       "Ident": [
        "synth_is_zero",
        0
       ]
      }
     ],
     "span": {
      "Untagged": {
       "data": {
        "file_id": 0,
        "beg": {
         "line": 5,
         "col": 0
        },
        "end": {
         "line": 7,
         "col": 1
        }
       },
       "generated_from_span": null
      }
     },
     "has_errors": false
    },
    "signature": {
     "is_unsafe": false,
     "abi": "Rust",
     "is_variadic": false,
     "inputs": [
      {
       "Value": [
        4,
        {
         "Scalar": {
          "Integer": {
           "Unsigned": "U8"
          }
         }
        }
       ]
      }
     ],
     "output": {
      "Value": [
       6,
       {
        "Scalar": "Bool"
       }
      ]
     },
     "generics": {
      "regions": [],
      "types": [],
      "const_generics": [],
      "trait_clauses": [],
      "regions_outlive": [],
      "types_outlive": [],
      "trait_type_constraints": []
     }
    },
    "body": {
     "Structured": {
      "locals": {
       "arg_count": 1,
       "locals": [
        {
         "index": 0,
         "name": null,
         "ty": {
          "Deduplicated": 6
         }
        },
        {
         "index": 1,
         "name": "x",
         "ty": {
          "Deduplicated": 4
         }
        },
        {
         "index": 3,
         "name": null,
         "ty": {
          "Deduplicated": 6
         }
        },
        {
         "index": 4,
         "name": null,
         "ty": {
          "Deduplicated": 4
         }
        }
       ]
      },
      "body": {
       "statements": [
        {
         "kind": {
          "StorageLive": 0
         }
        },
        {
         "kind": {
          "StorageLive": 3
         }
        },
        {
         "kind": {
          "StorageLive": 4
         }
        },
        {
         "kind": {
          "Assign": [
           {
            "kind": {
             "Local": 4
            },
            "ty": {
             "Deduplicated": 4
            }
           },
           {
            "Use": [
             {
              "Copy": {
               "kind": {
                "Local": 1
               },
               "ty": {
                "Deduplicated": 4
               }
              }
             },
             "Yes"
            ]
           }
          ]
         }
        },
        {
         "kind": {
          "Assign": [
           {
            "kind": {
             "Local": 3
            },
            "ty": {
             "Deduplicated": 6
            }
           },
           {
            "BinaryOp": [
             "Eq",
             {
              "Move": {
               "kind": {
                "Local": 4
               },
               "ty": {
                "Deduplicated": 4
               }
              }
             },
             {
              "Const": {
               "Value": [
                7,
                [
                 {
                  "Integer": {
                   "Unsigned": [
                    "U8",
                    "0"
                   ]
                  }
                 },
                 {
                  "Deduplicated": 4
                 }
                ]
               ]
              }
             }
            ]
           }
          ]
         }
        },
        {
         "kind": {
          "Assign": [
           {
            "kind": {
             "Local": 0
            },
            "ty": {
             "Deduplicated": 6
            }
           },
           {
            "Use": [
             {
              "Move": {
               "kind": {
                "Local": 3
               },
               "ty": {
                "Deduplicated": 6
               }
              }
             },
             "Yes"
            ]
           }
          ]
         }
        },
        {
         "kind": {
          "StorageDead": 3
         }
        },
        {
         "kind": {
          "StorageDead": 4
         }
        },
        {
         "kind": "Return"
        }
       ]
      }
     }
    }
   }
  ]
 }
}
"""

suite "llbc_to_canonical — inline fixtures (probe-independent positives)":

  test "synthetic straight-line add: full pipeline from fixture JSON":
    let doc = parseJson(AddFixture)
    let r = llbcFunctionToCanonical(doc, "synth_add")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.modulePath == "synth"
    check r.canonical.funcName == "synth_add"
    check r.canonical.sourceIdentity == "src/synth.rs:1:0-3:1"
    check r.canonical.params.len == 2
    check r.canonical.params[0].name == "a"
    check r.canonical.params[1].name == "b"
    for p in r.canonical.params:
      check p.ty.widthBits == 8 and p.ty.signedness == rsgUnsigned
    check r.canonical.retType.widthBits == 8
    check r.canonical.failureMode == rfmPanicOnOverflowObserved
    check countAddChecked(r.canonical) == 1
    check r.canonical.body[r.canonical.body.len - 1].kind == rskReturn

  test "BinaryOp(Eq) + bool output + interned constant → valid canonical":
    let doc = parseJson(EqFixture)
    let r = llbcFunctionToCanonical(doc, "synth_is_zero")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.params.len == 1
    check r.canonical.params[0].name == "x"
    check r.canonical.params[0].ty.widthBits == 8
    # bool type resolved from {"Scalar": "Bool"} → (bool, 1, unsigned)
    check r.canonical.retType.kind == rtyBool
    check r.canonical.retType.widthBits == 1
    check r.canonical.retType.signedness == rsgUnsigned
    # no checked add in the body → NO failureMode observation
    check r.canonical.failureMode == rfmNoneObserved
    var eqSeen = false
    for s in r.canonical.body:
      if s.kind == rskAssign and s.rvalue.kind == rrvBinaryOp:
        eqSeen = true
        check s.rvalue.form == rboEq
        check s.rvalue.lhs.kind == ropMove
        check s.rvalue.rhs.kind == ropConstant
        check s.rvalue.rhs.value == 0
        check s.rvalue.rhs.ty.widthBits == 8
    check eqSeen

  test "BinaryOp(Lt) form → admitted for same-width integer operands (#1735)":
    let doc = parseJson(EqFixture.replace("\"Eq\"", "\"Lt\""))
    let r = llbcFunctionToCanonical(doc, "synth_is_zero")
    check r.ok
    check validateRustCanonical(r.canonical) == rceNone
    var sawLt = false
    for s in r.canonical.body:
      if s.kind == rskAssign and s.rvalue.kind == rrvBinaryOp:
        sawLt = true
        check s.rvalue.form == rboLt
    check sawLt

  test "BinaryOp(Sub) form → rceUnsupportedGrammar (same closed grammar)":
    let doc = parseJson(EqFixture.replace("\"Eq\"", "\"Sub\""))
    let r = llbcFunctionToCanonical(doc, "synth_is_zero")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("BinaryOp form 'Sub'")

  test "deduplicated constant reference resolves via the const intern table":
    # second Eq referencing {"Const": {"Deduplicated": 7}} — the constant
    # interned by the first Eq's {"Value": [7, …]}
    var doc = parseJson(EqFixture).copy()
    doc["translated"]["fun_decls"][0]["body"]["Structured"]["body"]["statements"] =
      parseJson("""[
 {
  "kind": {
   "StorageLive": 0
  }
 },
 {
  "kind": {
   "StorageLive": 3
  }
 },
 {
  "kind": {
   "StorageLive": 4
  }
 },
 {
  "kind": {
   "Assign": [
    {
     "kind": {
      "Local": 4
     },
     "ty": {
      "Deduplicated": 4
     }
    },
    {
     "Use": [
      {
       "Copy": {
        "kind": {
         "Local": 1
        },
        "ty": {
         "Deduplicated": 4
        }
       }
      },
      "Yes"
     ]
    }
   ]
  }
 },
 {
  "kind": {
   "Assign": [
    {
     "kind": {
      "Local": 3
     },
     "ty": {
      "Deduplicated": 6
     }
    },
    {
     "BinaryOp": [
      "Eq",
      {
       "Move": {
        "kind": {
         "Local": 4
        },
        "ty": {
         "Deduplicated": 4
        }
       }
      },
      {
       "Const": {
        "Value": [
         7,
         [
          {
           "Integer": {
            "Unsigned": [
             "U8",
             "0"
            ]
           }
          },
          {
           "Deduplicated": 4
          }
         ]
        ]
       }
      }
     ]
    }
   ]
  }
 },
 {
  "kind": {
   "Assign": [
    {
     "kind": {
      "Local": 0
     },
     "ty": {
      "Deduplicated": 6
     }
    },
    {
     "BinaryOp": [
      "Eq",
      {
       "Const": {
        "Deduplicated": 7
       }
      },
      {
       "Const": {
        "Deduplicated": 7
       }
      }
     ]
    }
   ]
  }
 },
 {
  "kind": {
   "StorageDead": 3
  }
 },
 {
  "kind": {
   "StorageDead": 4
  }
 },
 {
  "kind": "Return"
 }
]""")
    let r = llbcFunctionToCanonical(doc, "synth_is_zero")
    check r.ok
    var dedupConstSeen = false
    for s in r.canonical.body:
      if s.kind == rskAssign and s.rvalue.kind == rrvBinaryOp:
        if s.rvalue.lhs.kind == ropConstant:
          dedupConstSeen = true
          check s.rvalue.lhs.value == 0
          check s.rvalue.lhs.ty.widthBits == 8
    check dedupConstSeen

  test "synthetic enum tag — anonymous &self + Deref/Field 0/Discriminant " &
      "+ integer Switch + UB fallback collapse to one bool-value ite":
    let path = currentSourcePath().parentDir / ".." / "fixtures" / "rust" /
      "synth_enum_tag.synthetic.json"
    let r = llbcFunctionToCanonical(parseJson(readFile(path)), "synth::is_f64")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.params.len == 1
    check r.canonical.params[0].name == "self"
    check r.canonical.params[0].ty.kind == rtyInt
    check r.canonical.params[0].ty.widthBits == 64
    check r.canonical.retType.kind == rtyBool
    check r.canonical.body.len == 2
    check r.canonical.body[0].kind == rskAssign
    check r.canonical.body[0].rvalue.kind == rrvExpr
    let e = r.canonical.body[0].rvalue.expr
    check e.kind == rexIte
    check e.cond.kind == rexBinaryOp and e.cond.form == rboOr
    check e.cond.lhs.kind == rexBinaryOp and e.cond.lhs.form == rboEq
    check e.cond.rhs.kind == rexBinaryOp and e.cond.rhs.form == rboEq
    check e.cond.lhs.lhs.kind == rexOperand
    check e.cond.lhs.lhs.operand.place == "self"
    check e.cond.lhs.rhs.operand.value == 0
    check e.cond.rhs.lhs.operand.place == "self"
    check e.cond.rhs.rhs.operand.value == 1
    check e.thenExpr.kind == rexOperand and
      e.thenExpr.operand.kind == ropConstant
    check e.thenExpr.operand.value == 0
    check e.elseExpr.kind == rexBinaryOp and e.elseExpr.form == rboEq
    check e.elseExpr.lhs.operand.place == "self"
    check e.elseExpr.rhs.operand.value == 2
    let wire = serializeCanonicalWire(r.canonical)
    check wire.ok
    let decoded = deserializeCanonicalWire(wire.bytes)
    check decoded.ok
    check validateRustCanonical(decoded.canonical) == rceNone

  test "synthetic enum tag — UB fallback bool refinement collapses is_u64 " &
      "to the tag predicate":
    let path = currentSourcePath().parentDir / ".." / "fixtures" / "rust" /
      "synth_enum_tag.synthetic.json"
    var doc = parseJson(readFile(path))
    doc["translated"]["fun_decls"][0]["item_meta"]["name"] = %*[
      {"Ident": ["synth", 0]}, {"Ident": ["is_u64", 0]}
    ]
    doc["translated"]["fun_decls"][0]["body"]["Structured"]["body"]["statements"][4]["kind"]["Switch"]["data"]["branches"] = %*[
      [{"Value": [10, [{"Integer": {"Signed": ["Isize", "0"]}}, nil]]}, 0],
      [{"Value": [11, [{"Integer": {"Signed": ["Isize", "1"]}}, nil]]}, 1],
      [{"Value": [12, [{"Integer": {"Signed": ["Isize", "2"]}}, nil]]}, 1]
    ]
    doc["translated"]["fun_decls"][0]["body"]["Structured"]["body"]["statements"][4]["kind"]["Switch"]["branches"][1]["statements"] = %*[
      {"kind": {"Assign": [
        {"kind": {"Local": 0}},
        {"Use": [{"Const": {"Value": [20, [{"Bool": false},
          {"Value": [2, {"Scalar": "Bool"}]}]]}}, "Yes"]}
      ]}},
      {"kind": "Return"}
    ]
    doc["translated"]["fun_decls"][0]["body"]["Structured"]["body"]["statements"][5]["kind"] = %*{
      "Assign": [
        {"kind": {"Local": 0}},
        {"Use": [{"Const": {"Value": [21, [{"Bool": true},
          {"Value": [2, {"Scalar": "Bool"}]}]]}}, "Yes"]}
      ]
    }
    let r = llbcFunctionToCanonical(doc, "synth::is_u64")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.body.len == 2
    check r.canonical.body[0].kind == rskAssign
    check r.canonical.body[0].rvalue.kind == rrvExpr
    let e = r.canonical.body[0].rvalue.expr
    check e.kind == rexBinaryOp and e.form == rboEq
    check e.lhs.kind == rexOperand and e.lhs.operand.place == "self"
    check e.rhs.kind == rexOperand and e.rhs.operand.value == 0

  test "synthetic enum tag - null-referent &mut / negative patterns fail closed":
    let path = currentSourcePath().parentDir / ".." / "fixtures" / "rust" /
      "synth_enum_tag.synthetic.json"
    let mutDoc = parseJson(readFile(path).replace("\"Shared\"", "\"Mut\""))
    let mutR = llbcFunctionToCanonical(mutDoc, "synth::is_f64")
    check not mutR.ok
    check mutR.error == rceMalformed
    check mutR.reason.contains("reference type without a referent type")

    var negDoc = parseJson(readFile(path))
    negDoc["translated"]["fun_decls"][0]["body"]["Structured"]["body"]["statements"][4]["kind"]["Switch"]["data"]["branches"] = %*[
      [{"Value": [10, [{"Integer": {"Signed": ["Isize", "-1"]}}, nil]]}, 0],
      [{"Value": [11, [{"Integer": {"Signed": ["Isize", "1"]}}, nil]]}, 0],
      [{"Value": [12, [{"Integer": {"Signed": ["Isize", "2"]}}, nil]]}, 1]
    ]
    let negR = llbcFunctionToCanonical(negDoc, "synth::is_f64")
    check not negR.ok
    check negR.error == rceUnsupportedGrammar
    check negR.reason.contains("negative integer pattern")

  test "synthetic widening unsigned cast inside the Switch collapse is the " &
      "identity on the operand; narrowing and mismatched casts fail closed":
    let path = currentSourcePath().parentDir / ".." / "fixtures" / "rust" /
      "synth_enum_tag.synthetic.json"
    let usizeTy = %*{"Value": [2, {"Scalar": {"Integer": {"Unsigned": "Usize"}}}]}
    let u32Ty = %*{"Value": [3, {"Scalar": {"Integer": {"Unsigned": "U32"}}}]}
    var doc = parseJson(readFile(path))
    let fd = doc["translated"]["fun_decls"].elems[0]
    fd["signature"]["inputs"] = %*[u32Ty]
    fd["signature"]["output"] = usizeTy
    fd["body"]["Structured"]["locals"]["locals"].elems[0]["ty"] = usizeTy
    fd["body"]["Structured"]["locals"]["locals"].elems[1]["ty"] = u32Ty
    # single integer pattern (tag == 0) -> block 1; fallback block 0 falls through
    let stmts = fd["body"]["Structured"]["body"]["statements"]
    stmts.elems[4]["kind"]["Switch"]["data"]["branches"] = %*[
      [{"Value": [10, [{"Integer": {"Signed": ["Isize", "0"]}}, newJNull()]]}, 1]]
    stmts.elems[4]["kind"]["Switch"]["data"]["fallback"] = %*0
    # then-branch value: the usize constant 16384
    stmts.elems[4]["kind"]["Switch"]["branches"].elems[1]["statements"].elems[0] = %*{
      "kind": {"Assign": [
        {"kind": {"Local": 0}, "ty": usizeTy},
        {"Use": [{"Const": {"Value": [20, [
          {"Integer": {"Unsigned": ["U64", "16384"]}}, usizeTy]]}}, "Yes"]}]}}
    # fallthrough continuation: Assign _0 <- (configured as usize); Return
    stmts.elems[5] = %*{
      "kind": {"Assign": [
        {"kind": {"Local": 0}, "ty": usizeTy},
        {"UnaryOp": [
          {"Cast": {"Scalar": [{"Integer": {"Unsigned": "U32"}},
                               {"Integer": {"Unsigned": "Usize"}}]}},
          {"Move": {"kind": {"Local": 1}, "ty": u32Ty}}]}]}}
    let r = llbcFunctionToCanonical(doc, "synth::is_f64")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.params.len == 1
    check r.canonical.params[0].ty.kind == rtyInt and
      r.canonical.params[0].ty.widthBits == 32
    check r.canonical.retType.kind == rtyInt and
      r.canonical.retType.widthBits == 64
    check r.canonical.body.len == 2
    check r.canonical.body[0].kind == rskAssign
    check r.canonical.body[0].rvalue.kind == rrvExpr
    let e = r.canonical.body[0].rvalue.expr
    check e.kind == rexIte
    check e.thenExpr.kind == rexOperand and
      e.thenExpr.operand.kind == ropConstant and e.thenExpr.operand.value == 16384
    # widening cast erased to the operand expression (param self: u32)
    check e.elseExpr.kind == rexOperand and
      e.elseExpr.operand.place == "self"
    # narrowing cast fails closed with the named reason
    var narrow = parseJson(readFile(path))
    let nfd = narrow["translated"]["fun_decls"].elems[0]
    nfd["signature"]["inputs"] = %*[u32Ty]
    nfd["signature"]["output"] = usizeTy
    nfd["body"]["Structured"]["locals"]["locals"].elems[0]["ty"] = usizeTy
    nfd["body"]["Structured"]["locals"]["locals"].elems[1]["ty"] = u32Ty
    let nstmts = nfd["body"]["Structured"]["body"]["statements"]
    nstmts.elems[4]["kind"]["Switch"]["data"]["branches"] = %*[
      [{"Value": [10, [{"Integer": {"Signed": ["Isize", "0"]}}, newJNull()]]}, 1]]
    nstmts.elems[4]["kind"]["Switch"]["data"]["fallback"] = %*0
    nstmts.elems[5] = %*{
      "kind": {"Assign": [
        {"kind": {"Local": 0}, "ty": usizeTy},
        {"UnaryOp": [
          {"Cast": {"Scalar": [{"Integer": {"Unsigned": "Usize"}},
                               {"Integer": {"Unsigned": "U32"}}]}},
          {"Move": {"kind": {"Local": 1}, "ty": u32Ty}}]}]}}
    let nr = llbcFunctionToCanonical(narrow, "synth::is_f64")
    check not nr.ok
    check nr.error == rceUnsupportedGrammar
    check nr.reason.contains("widening unsigned integer casts only")
    # operand type that does not match the cast source type fails closed
    var mism = parseJson(readFile(path))
    let mfd = mism["translated"]["fun_decls"].elems[0]
    mfd["signature"]["inputs"] = %*[u32Ty]
    mfd["signature"]["output"] = usizeTy
    mfd["body"]["Structured"]["locals"]["locals"].elems[0]["ty"] = usizeTy
    mfd["body"]["Structured"]["locals"]["locals"].elems[1]["ty"] = u32Ty
    mfd["body"]["Structured"]["body"]["statements"].elems[4]["kind"]["Switch"]["data"]["branches"] = %*[
      [{"Value": [10, [{"Integer": {"Signed": ["Isize", "0"]}}, newJNull()]]}, 1]]
    mfd["body"]["Structured"]["body"]["statements"].elems[4]["kind"]["Switch"]["data"]["fallback"] = %*0
    mfd["body"]["Structured"]["body"]["statements"].elems[5] = %*{
      "kind": {"Assign": [
        {"kind": {"Local": 0}, "ty": usizeTy},
        {"UnaryOp": [
          {"Cast": {"Scalar": [{"Integer": {"Unsigned": "U32"}},
                               {"Integer": {"Unsigned": "Usize"}}]}},
          {"Move": {"kind": {"Local": 1}, "ty": {"Value": [4, {"Scalar": {"Integer": {"Unsigned": "U64"}}}]}}}]}]}}
    let mr = llbcFunctionToCanonical(mism, "synth::is_f64")
    check not mr.ok
    check mr.error == rceUnsupportedGrammar
    check mr.reason.contains("operand type does not match the cast source type")

# ─── issue #1735: straight-line scalar comparison BinaryOps ────────────────

proc scalarComparisonDoc(typeTag, form: string): JsonNode =
  ## EqFixture mutated to the requested integer width tag and BinaryOp form.
  parseJson(EqFixture.replace("\"U8\"", "\"" & typeTag & "\"")
                     .replace("\"Eq\"", "\"" & form & "\""))

proc comparisonOperandNodes(doc: JsonNode): JsonNode =
  ## The BinaryOp payload array [form, lhs, rhs] of the synthetic fixture.
  let stmts = doc["translated"]["fun_decls"][0]["body"]["Structured"]["body"]["statements"]
  for i in 0 ..< stmts.len:
    let k = stmts[i]["kind"]
    if k.kind == JObject and k.hasKey("Assign") and
        k["Assign"][1].hasKey("BinaryOp"):
      return k["Assign"][1]["BinaryOp"]
  nil

proc boolComparisonDoc(form: string): JsonNode =
  var doc = scalarComparisonDoc("U8", form)
  let fd = doc["translated"]["fun_decls"].elems[0]
  fd["signature"]["inputs"].elems[0]["Value"].elems[1] = %*{"Scalar": "Bool"}
  let op = comparisonOperandNodes(doc)
  op.elems[2]["Const"]["Value"].elems[1].elems[0] = %*{"Bool": true}
  doc

suite "issue #1735 — straight-line scalar comparison BinaryOps (<=, >, >=, !=)":

  let widthCases = [("U8", 8), ("U32", 32), ("U64", 64), ("Usize", 64)]
  let formCases = [
    ("Eq", rboEq, boEq, false),
    ("Ne", rboNe, boEq, true),
    ("Lt", rboLt, boLt, false),
    ("Le", rboLe, boLe, false),
    ("Gt", rboGt, boGt, false),
    ("Ge", rboGe, boGe, false)
  ]

  test "u8/u32/u64/usize six comparison forms admit, validate and lower":
    for (tag, width) in widthCases:
      for (form, rform, irOp, isNe) in formCases:
        checkpoint(tag & " " & form)
        let r = llbcFunctionToCanonical(scalarComparisonDoc(tag, form),
                                        "synth_is_zero")
        check r.ok
        if r.ok:
          check validateRustCanonical(r.canonical) == rceNone
          check r.canonical.params[0].ty.kind == rtyInt
          check r.canonical.params[0].ty.widthBits == width
          check r.canonical.params[0].ty.signedness == rsgUnsigned
          var sawCmp = false
          for s in r.canonical.body:
            if s.kind == rskAssign and s.rvalue.kind == rrvBinaryOp:
              sawCmp = true
              check s.rvalue.form == rform
          check sawCmp
          let der = rustCanonicalToIr(r.canonical)
          check der.ok
          if der.ok:
            let body = inlineLets(der.body)
            check body.kind == irIf
            check body.ifCond.typ.kind == irtBool
            if isNe:
              check body.ifCond.kind == irUnaryOp
              check body.ifCond.unaryOp == uoNot
              check body.ifCond.unaryArg.kind == irBinOp
              check body.ifCond.unaryArg.binOp == boEq
            else:
              check body.ifCond.kind == irBinOp
              check body.ifCond.binOp == irOp

  test "bool Eq/Ne admit; bool ordering fails closed with a named reason":
    for (form, rform, isNe) in [("Eq", rboEq, false), ("Ne", rboNe, true)]:
      checkpoint("bool " & form)
      let r = llbcFunctionToCanonical(boolComparisonDoc(form), "synth_is_zero")
      check r.ok
      if r.ok:
        check r.canonical.params[0].ty.kind == rtyBool
        var saw = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvBinaryOp:
            saw = true
            check s.rvalue.form == rform
        check saw
        let der = rustCanonicalToIr(r.canonical)
        check der.ok
        if der.ok:
          let body = inlineLets(der.body)
          check body.kind == irIf
          if isNe:
            check body.ifCond.kind == irUnaryOp
            check body.ifCond.unaryOp == uoNot
            check body.ifCond.unaryArg.kind == irBinOp
            check body.ifCond.unaryArg.binOp == boEq
          else:
            check body.ifCond.kind == irBinOp
            check body.ifCond.binOp == boEq
    for form in ["Lt", "Le", "Gt", "Ge"]:
      checkpoint("bool ordering " & form)
      let r = llbcFunctionToCanonical(boolComparisonDoc(form), "synth_is_zero")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("scalar comparison form '" & form & "' is not admitted")
      check r.reason.contains("bool admits Eq/Ne only")

  test "negative control: mixed widths and mixed sorts fail closed":
    var widthDoc = scalarComparisonDoc("U8", "Ge")
    let widthOp = comparisonOperandNodes(widthDoc)
    widthOp.elems[1]["Move"]["ty"] = %*{"Value": [5,
      {"Scalar": {"Integer": {"Unsigned": "U32"}}}]}
    let rw = llbcFunctionToCanonical(widthDoc, "synth_is_zero")
    check not rw.ok
    check rw.error == rceUnsupportedGrammar
    check rw.reason.contains("scalar comparison form 'Ge' is not admitted")
    check rw.reason.contains("integer operand sorts/widths differ")
    check rw.reason.contains("u32 vs u8")

    var sortDoc = scalarComparisonDoc("U8", "Le")
    let sortOp = comparisonOperandNodes(sortDoc)
    sortOp.elems[1]["Move"]["ty"] = %*{"Value": [6, {"Scalar": "Bool"}]}
    let rs = llbcFunctionToCanonical(sortDoc, "synth_is_zero")
    check not rs.ok
    check rs.error == rceUnsupportedGrammar
    check rs.reason.contains("scalar comparison form 'Le' is not admitted")
    check rs.reason.contains("mixed operand sorts")

  test "negative control: non-bool destination fails closed":
    var doc = scalarComparisonDoc("U64", "Le")
    let stmts = doc["translated"]["fun_decls"][0]["body"]["Structured"]["body"]["statements"]
    var mutated = false
    for i in 0 ..< stmts.len:
      let k = stmts[i]["kind"]
      if k.kind == JObject and k.hasKey("Assign") and
          k["Assign"][1].hasKey("BinaryOp"):
        k["Assign"].elems[0]["ty"] = %*{"Deduplicated": 4}
        mutated = true
    check mutated
    let r = llbcFunctionToCanonical(doc, "synth_is_zero")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("scalar comparison form 'Le' is not admitted")
    check r.reason.contains("destination type is not bool")


# ─── issue #1736: user/associated scalar const operands ───

let ConstProbePath = RepoRoot / "tests" / "fixtures" / "rust" /
  "axiom_const_probe" / "axiom_const_probe.llbc"

proc constProbeDoc(): JsonNode =
  let f = parseLlbcFile(ConstProbePath)
  doAssert f.ok, "cannot parse const probe fixture: " & ConstProbePath
  f.root

proc constProbeGlobal(doc: JsonNode; name: string): JsonNode =
  let gds = doc["translated"]["global_decls"]
  for i in 0 ..< gds.len:
    let g = gds[i]
    if g.kind != JObject: continue
    let nm = g["item_meta"]["name"]
    if nm.len >= 2 and nm[nm.len - 1].hasKey("Ident") and
        nm[nm.len - 1]["Ident"][0].getStr() == name:
      return g
  nil

proc constProbeFun(doc: JsonNode; name: string; initializer = false): JsonNode =
  let fds = doc["translated"]["fun_decls"]
  for i in 0 ..< fds.len:
    let fd = fds[i]
    let nm = fd["item_meta"]["name"]
    if nm.len >= 2 and nm[nm.len - 1].hasKey("Ident") and
        nm[nm.len - 1]["Ident"][0].getStr() == name:
      let isInit = fd["src"].kind == JObject and
        fd["src"].hasKey("GlobalInitializer")
      if isInit == initializer:
        return fd
  nil

proc constOperands(c: RustCanonical): seq[RustOperand] =
  for s in c.body:
    if s.kind != rskAssign: continue
    case s.rvalue.kind
    of rrvUse:
      if s.rvalue.operand.kind == ropConstant: result.add(s.rvalue.operand)
    of rrvAddChecked:
      if s.rvalue.addLhs.kind == ropConstant: result.add(s.rvalue.addLhs)
      if s.rvalue.addRhs.kind == ropConstant: result.add(s.rvalue.addRhs)
    of rrvBinaryOp:
      if s.rvalue.lhs.kind == ropConstant: result.add(s.rvalue.lhs)
      if s.rvalue.rhs.kind == ropConstant: result.add(s.rvalue.rhs)
    else: discard

proc mutateConstProbe(fnName: string; mutator: proc(doc: JsonNode): bool):
    tuple[ok, mutated: bool, reason: string] =
  let f = parseLlbcFile(ConstProbePath)
  if not f.ok: return (false, false, "parse")
  var mutated = mutator(f.root)
  if not mutated: return (false, false, "not mutated")
  let r = llbcFunctionToCanonical(f.root, "axiom_const_probe::" & fnName)
  (r.ok, true, r.reason)

proc mutateUseConstGlobalTy(doc: JsonNode): bool =
  let fd = constProbeFun(doc, "use_const", initializer = false)
  if fd.isNil: return false
  let st = fd["body"]["Structured"]["body"]["statements"]
  for j in 0 ..< st.len:
    let k = st[j]["kind"]
    if k.kind == JObject and k.hasKey("Assign"):
      let rv = k["Assign"][1]
      if rv.hasKey("Use") and rv["Use"][0].hasKey("Copy") and
          rv["Use"][0]["Copy"]["kind"].hasKey("Global"):
        rv["Use"][0]["Copy"]["ty"] = %*{"Value": [99998,
          {"Scalar": {"Integer": {"Unsigned": "U64"}}}]}
        return true
  false

suite "issue #1736 — scalar integer/bool const operands (fixture end-to-end)":

  test "module literal consts resolve to typed literal operands":
    let doc = constProbeDoc()
    let cases = [("use_const", rtyInt, 32, 16'i64),
                 ("use_u8", rtyInt, 8, 7'i64),
                 ("use_u64", rtyInt, 64, 5'i64),
                 ("use_usize", rtyInt, 64, 4'i64),
                 ("use_direct_max", rtyInt, 8, 28'i64),
                 ("use_bool", rtyBool, 1, 1'i64)]
    for (fn, kind, width, val) in cases:
      checkpoint(fn)
      let r = llbcFunctionToCanonical(doc, "axiom_const_probe::" & fn)
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        let ops = constOperands(r.canonical)
        check ops.len >= 1
        if ops.len >= 1:
          check ops[0].kind == ropConstant
          check ops[0].ty.kind == kind
          if kind == rtyInt:
            check ops[0].ty.widthBits == width
          check ops[0].value == val

  test "const operands compose with arithmetic and comparison forms":
    let doc = constProbeDoc()
    let rAdd = llbcFunctionToCanonical(doc,
      "axiom_const_probe::use_const_add")
    check rAdd.ok
    if rAdd.ok:
      check validateRustCanonical(rAdd.canonical) == rceNone
      var sawAdd = false
      for s in rAdd.canonical.body:
        if s.kind == rskAssign and s.rvalue.kind == rrvAddChecked:
          sawAdd = true
          check s.rvalue.addRhs.kind == ropConstant
          check s.rvalue.addRhs.value == 16
      check sawAdd
    for (fn, rform, irOp, val) in [
        ("axiom_const_probe::use_const_ge", rboGe, boGe, 16'i64),
        ("axiom_const_probe::S::use_assoc", rboLe, boLe, 28'i64),
        ("axiom_const_probe::S::use_assoc_ge", rboGe, boGe, 28'i64)]:
      checkpoint(fn)
      let r = llbcFunctionToCanonical(doc, fn)
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        var sawCmp = false
        for s in r.canonical.body:
          if s.kind == rskAssign and s.rvalue.kind == rrvBinaryOp:
            sawCmp = true
            check s.rvalue.form == rform
            check s.rvalue.rhs.kind == ropConstant
            check s.rvalue.rhs.value == val
        check sawCmp
        let der = rustCanonicalToIr(r.canonical)
        check der.ok
        if der.ok:
          let body = inlineLets(der.body)
          check body.kind == irIf
          check body.ifCond.kind == irBinOp
          check body.ifCond.binOp == irOp

  test "associated const, alias and widening cast chain resolve":
    let doc = constProbeDoc()
    for (fn, width, val) in [("use_assoc_path", 32, 28'i64),
                             ("use_alias", 32, 16'i64),
                             ("use_direct_max_u32", 32, 28'i64),
                             ("use_chain", 32, 28'i64)]:
      checkpoint(fn)
      let r = llbcFunctionToCanonical(doc, "axiom_const_probe::" & fn)
      check r.ok
      if r.ok:
        check validateRustCanonical(r.canonical) == rceNone
        let ops = constOperands(r.canonical)
        check ops.len >= 1
        if ops.len >= 1:
          check ops[0].ty.kind == rtyInt
          check ops[0].ty.widthBits == width
          check ops[0].value == val

  test "computed const, static and unadmitted forms fail closed without f64 misdiagnosis":
    let doc = constProbeDoc()
    let rComp = llbcFunctionToCanonical(doc,
      "axiom_const_probe::use_computed")
    check not rComp.ok
    check rComp.error == rceUnsupportedGrammar
    check rComp.reason.contains(
      "integer/bool constant operand outside the closed scalar-const grammar")
    check rComp.reason.contains("const initializer outside the closed grammar")
    check not rComp.reason.contains("f64")
    let rStat = llbcFunctionToCanonical(doc, "axiom_const_probe::use_static")
    check not rStat.ok
    check rStat.error == rceUnsupportedGrammar
    check rStat.reason.contains("global_kind")
    check rStat.reason.contains("Static")
    check not rStat.reason.contains("f64")
    let rFlags = llbcFunctionToCanonical(doc, "axiom_const_probe::flags")
    check not rFlags.ok
    check not rFlags.reason.contains("f64 constant operand")

  test "negative controls: mismatch, narrowing cast, malformed path, alias depth and output mismatch":
    let (ok1, mut1, reason1) = mutateConstProbe("use_const",
      mutateUseConstGlobalTy)
    check mut1
    check not ok1
    check reason1.contains(
      "integer/bool constant operand outside the closed scalar-const grammar")
    check reason1.contains("operand type does not match the declared global type")
    check not reason1.contains("f64")

    let (ok2, mut2, reason2) = mutateConstProbe("use_alias",
      proc(doc: JsonNode): bool =
        let fd = constProbeFun(doc, "ALIAS_U32", initializer = true)
        if fd.isNil: return false
        let st = fd["body"]["Structured"]["body"]["statements"]
        for j in 0 ..< st.len:
          let k = st[j]["kind"]
          if k.kind == JObject and k.hasKey("Assign"):
            let rv = k["Assign"][1]
            if rv.hasKey("Use") and rv["Use"][0].hasKey("Copy") and
                rv["Use"][0]["Copy"]["kind"].hasKey("Global"):
              rv["Use"][0]["Copy"]["ty"] = %*{"Value": [99997,
                {"Scalar": {"Integer": {"Unsigned": "U64"}}}]}
              return true
        false)
    check mut2
    check not ok2
    check reason2.contains("const alias operand type does not match the global type")

    let (ok7, mut7, reason7) = mutateConstProbe("use_alias",
      proc(doc: JsonNode): bool =
        let gds = doc["translated"]["global_decls"]
        var aliasId = -1
        for i in 0 ..< gds.len:
          let g = gds[i]
          if g.kind != JObject: continue
          let nm = g["item_meta"]["name"]
          if nm.len >= 2 and nm[nm.len - 1].hasKey("Ident") and
              nm[nm.len - 1]["Ident"][0].getStr() == "ALIAS_U32":
            aliasId = g["def_id"].getInt()
        if aliasId < 0: return false
        let fd = constProbeFun(doc, "ALIAS_U32", initializer = true)
        if fd.isNil: return false
        let st = fd["body"]["Structured"]["body"]["statements"]
        for j in 0 ..< st.len:
          let k = st[j]["kind"]
          if k.kind == JObject and k.hasKey("Assign"):
            let rv = k["Assign"][1]
            if rv.hasKey("Use") and rv["Use"][0].hasKey("Copy") and
                rv["Use"][0]["Copy"]["kind"].hasKey("Global"):
              rv["Use"][0]["Copy"]["kind"]["Global"]["id"] = %*aliasId
              return true
        false)
    check mut7
    check not ok7
    check reason7.contains("alias chain exceeds the closed depth bound (8)")

    let (ok3, mut3, reason3) = mutateConstProbe("use_direct_max_u32",
      proc(doc: JsonNode): bool =
        let fd = constProbeFun(doc, "MAX_SCALE_U32", initializer = true)
        if fd.isNil: return false
        let st = fd["body"]["Structured"]["body"]["statements"]
        for j in 0 ..< st.len:
          let k = st[j]["kind"]
          if k.kind == JObject and k.hasKey("Assign"):
            let rv = k["Assign"][1]
            if rv.hasKey("UnaryOp") and rv["UnaryOp"][0].hasKey("Cast"):
              let scalars = rv["UnaryOp"][0]["Cast"]["Scalar"]
              scalars.elems[0] = %*{"Integer": {"Unsigned": "U32"}}
              scalars.elems[1] = %*{"Integer": {"Unsigned": "U8"}}
              return true
        false)
    check mut3
    check not ok3
    check reason3.contains("const initializer cast outside the closed grammar (unsigned widening only)")

    let (ok4, mut4, reason4) = mutateConstProbe("use_const",
      proc(doc: JsonNode): bool =
        let g = constProbeGlobal(doc, "SCALE_SHIFT")
        if g.isNil: return false
        let nm = g["item_meta"]["name"]
        nm[nm.len - 1]["Ident"].elems[0] = %*""
        true)
    check mut4
    check not ok4
    check reason4.contains("final global name-path element is not an Ident const name")

    let (ok5, mut5, reason5) = mutateConstProbe("use_alias",
      proc(doc: JsonNode): bool =
        let gds = doc["translated"]["global_decls"]
        var aliasId = -1
        for i in 0 ..< gds.len:
          let g = gds[i]
          if g.kind != JObject: continue
          let nm = g["item_meta"]["name"]
          if nm.len >= 2 and nm[nm.len - 1].hasKey("Ident") and
              nm[nm.len - 1]["Ident"][0].getStr() == "ALIAS_U32":
            aliasId = g["def_id"].getInt()
        if aliasId < 0: return false
        let fd = constProbeFun(doc, "ALIAS_U32", initializer = true)
        if fd.isNil: return false
        let st = fd["body"]["Structured"]["body"]["statements"]
        for j in 0 ..< st.len:
          let k = st[j]["kind"]
          if k.kind == JObject and k.hasKey("Assign"):
            let rv = k["Assign"][1]
            if rv.hasKey("Use") and rv["Use"][0].hasKey("Copy") and
                rv["Use"][0]["Copy"]["kind"].hasKey("Global"):
              rv["Use"][0]["Copy"]["kind"]["Global"]["id"] = %*aliasId
              return true
        false)
    check mut5
    check not ok5
    check reason5.contains("alias chain exceeds the closed depth bound (8)")

    let (ok6, mut6, reason6) = mutateConstProbe("use_const",
      proc(doc: JsonNode): bool =
        let fd = constProbeFun(doc, "SCALE_SHIFT", initializer = true)
        if fd.isNil: return false
        fd["signature"]["output"] = %*{"Value": [99996,
          {"Scalar": {"Integer": {"Unsigned": "U64"}}}]}
        true)
    check mut6
    check not ok6
    check reason6.contains("initializer output type does not match the global type")

# ─── Suite 3: inline fixtures — the rejection matrix (fail-closed) ──────────

proc withStatements(stmts: string): JsonNode =
  ## The Add fixture with its statement list replaced.
  var doc = parseJson(AddFixture).copy()
  doc["translated"]["fun_decls"][0]["body"]["Structured"]["body"]["statements"] =
    parseJson(stmts)
  doc

proc withDecl(mutate: proc (fd: JsonNode)): JsonNode =
  ## The Add fixture with its fun_decl mutated (generics live at decl level
  ## in the measured charon 0.1.281 shape).
  var doc = parseJson(AddFixture).copy()
  mutate(doc["translated"]["fun_decls"][0])
  doc

suite "llbc_to_canonical — rejection matrix (fail-closed, nothing dropped)":

  test "standalone Assert outside the checked-add pattern → " &
      "rceUnsupportedGrammar naming the pattern":
    let r = llbcFunctionToCanonical(withStatements("""[
 {
  "kind": {
   "StorageLive": 0
  }
 },
 {
  "kind": {
   "Assert": {
    "assert": {
     "cond": {
      "Copy": {
       "kind": {
        "Local": 3
       },
       "ty": {
        "Deduplicated": 4
       }
      }
     },
     "expected": true,
     "check_kind": {
      "Overflow": [
       {
        "Add": "Wrap"
       }
      ]
     }
    },
    "on_failure": {
     "Panic": null
    }
   }
  }
 },
 {
  "kind": "Return"
 }
]"""), "synth_add")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("Assert outside the checked-add pattern")

  test "Call statement → rceUnsupportedGrammar naming the kind":
    let r = llbcFunctionToCanonical(withStatements("""[
 {
  "kind": {
   "Call": {
    "call": {
     "func": {
      "Regular": {
       "kind": {
        "Fun": 0
       },
       "generics": {
        "regions": [],
        "types": [],
        "const_generics": [],
        "trait_refs": []
       }
      }
     },
     "args": [
      {
       "Copy": {
        "kind": {
         "Local": 1
        },
        "ty": {
         "Deduplicated": 4
        }
       }
      }
     ],
     "dest": {
      "kind": {
       "Local": 0
      },
      "ty": {
       "Deduplicated": 4
      }
     },
     "safety": "Inherit"
    },
    "on_unwind": {
     "span": {
      "Deduplicated": 0
     },
     "id": 0,
     "statements": [
      {
       "span": {
        "Deduplicated": 0
       },
       "id": 0,
       "kind": "UnwindResume",
       "comments_before": []
      }
     ]
    }
   }
  }
 },
 {
  "kind": "Return"
 }
]"""), "synth_add")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("self-recursive Call")
    check r.reason.contains("structural-recursion shape")

  test "Loop statement → rceUnsupportedGrammar naming the kind":
    let r = llbcFunctionToCanonical(withStatements("""[
 {
  "kind": {
   "Loop": {
    "span": {
     "Deduplicated": 0
    },
    "id": 0,
    "statements": []
   }
  }
 },
 {
  "kind": "Return"
 }
]"""), "synth_add")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("Loop without a loop-carried local state variable")
    check r.reason.contains("outside the admitted while shape")

  test "generic type parameter in declaration generics → " &
      "rceUnsupportedGrammar naming the parameter (monomorphic only)":
    let r = llbcFunctionToCanonical(withDecl(proc (fd: JsonNode) =
      fd["generics"] = %*{
        "regions": [],
        "types": [
          {
           "index": 0,
           "name": "T",
           "variance": "Invariant"
          }
        ],
        "const_generics": [],
        "trait_clauses": [],
        "regions_outlive": [],
        "types_outlive": [],
        "trait_type_constraints": []
      }), "synth_add")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("generic parameter 'types'")
    check r.reason.contains("monomorphic only")

  test "Return not last → rceMalformed (validation re-check after production)":
    let r = llbcFunctionToCanonical(withStatements("""[
      {"kind": {"StorageLive": 0}},
      {"kind": "Return"},
      {"kind": {"StorageDead": 3}}]"""), "synth_add")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("validation")

  test "unknown function name → not found (explicit, not a default)":
    let doc = parseJson(AddFixture)
    let r = llbcFunctionToCanonical(doc, "no_such_function")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("not found")

  test "top-level has_errors → rejected for every extraction":
    var doc = parseJson(AddFixture)
    doc["has_errors"] = newJBool(true)
    let r = llbcFunctionToCanonical(doc, "synth_add")
    check not r.ok
    check r.reason.contains("has_errors")

  test "parseLlbcFile on a missing path → explicit not-ok (never raises)":
    let f = parseLlbcFile("/tmp/axiom_llbc_no_such_file.llbc")
    check not f.ok
    check f.root.isNil
    check f.reason.len > 0

  test "llbcAllToCanonical on the fixture → exactly the one declaration":
    let all = llbcAllToCanonical(parseJson(AddFixture))
    check all.len == 1
    check all[0].ok

# ─── Suite 2: impl identity (axiom_impl_probe fixture, 2026-11-02) ───────────
#
# The committed fixture (tests/fixtures/rust/axiom_impl_probe/) pins the
# DEBT#510 closure and the Q11/Q12 quirks: cross-module same-last-segment
# free functions (m1::add_u8 / m2::add_u8), inherent-impl methods with
# intern-resolved Adt owners (Dog/Cat), a scalar-owner prototype
# (core::num::<impl u8>::wrapping_add), and the layout-expression type-id
# pollution (Q12) that the intern collector must skip.

const ImplFixturePath = currentSourcePath().parentDir().parentDir() /
    "fixtures" / "rust" / "axiom_impl_probe" / "axiom_impl_probe.llbc"

suite "llbc_to_canonical — impl identity (axiom_impl_probe fixture)":

  let f = parseLlbcFile(ImplFixturePath)

  test "fixture parses as LLBC JSON":
    check f.ok
    check not f.root.isNil

  test "llbcFunDeclNamePaths: impl methods exposed with owner-qualified " &
      "structured names, document order; scalar-owner prototype skipped":
    let paths = llbcFunDeclNamePaths(f.root)
    var fullNames: seq[string] = @[]
    for p in paths: fullNames.add(p.fullName)
    check fullNames == @[
      "axiom_impl_probe::free_add_u8",
      "axiom_impl_probe::m1::add_u8",
      "axiom_impl_probe::m2::add_u8",
      "axiom_impl_probe::m1::Dog::new",
      "axiom_impl_probe::m1::Dog::speak",
      "axiom_impl_probe::m2::Cat::new",
      "axiom_impl_probe::m2::Cat::speak"]
    # the scalar-owner impl (core::num::<impl u8>::wrapping_add) has no
    # nominal owner path (Q11) — unaddressable, skipped, never invented
    for p in paths:
      check not p.fullName.contains("wrapping_add")
    # lastSegment is the bare word for every entry
    check paths[3].lastSegment == "new"
    check paths[4].lastSegment == "speak"
    # issue #977: the documented <impl> alias is exposed per inherent-impl
    # method; free functions carry no alias
    check paths[0].implSpelling == ""
    check paths[3].implSpelling == "axiom_impl_probe::m1::<impl>::new"
    check paths[4].implSpelling == "axiom_impl_probe::m1::<impl>::speak"
    check paths[5].implSpelling == "axiom_impl_probe::m2::<impl>::new"
    check paths[6].implSpelling == "axiom_impl_probe::m2::<impl>::speak"

  test "(issue #219) llbcFunDeclCoverage: the ledger of the decls the " &
      "structured-name filter skipped — 8 fun_decls, 7 addressable, 1 " &
      "scalar-owner impl":
    let cover = llbcFunDeclCoverage(f.root)
    check cover.measured
    check cover.funDecls == 8
    check cover.names.len == 7
    check cover.funDecls - cover.names.len == 1
    var buckets: seq[string] = @[]
    var skippedTotal = 0
    for s in cover.skippedByReason:
      buckets.add(s.reason & "=" & $s.count)
      skippedTotal += s.count
    # the ledger explains the skip: a scalar/primitive owner has no nominal
    # path — documented UNADDRESSABLE scope, not a defect to be widened
    check buckets == @["impl-owner-unaddressable=1"]
    check skippedTotal == cover.funDecls - cover.names.len

  test "(issue #219) the ledger's addressable set IS llbcFunDeclNamePaths — " &
      "one enumeration, document order (the two can never diverge)":
    let cover = llbcFunDeclCoverage(f.root)
    var viaLedger: seq[(string, string)] = @[]
    for p in cover.names:
      viaLedger.add((p.fullName, p.lastSegment))
    var viaPaths: seq[(string, string)] = @[]
    for p in llbcFunDeclNamePaths(f.root):
      viaPaths.add((p.fullName, p.lastSegment))
    check viaLedger == viaPaths
    check viaLedger.len == 7
    check viaLedger[0] == ("axiom_impl_probe::free_add_u8", "free_add_u8")
    check viaLedger[3] == ("axiom_impl_probe::m1::Dog::new", "new")

  test "(issue #219) synthetic document: two DIFFERENT filters fire, the " &
      "tally is per-reason and the arithmetic closes":
    # A minimal translated document — no intern tables, no type_decls: the
    # walk only needs item_meta.name shapes. Decl 2 is a non-Ident path
    # element (the else branch), decl 3 carries no name path at all (the
    # entry guard) — a case the committed fixture cannot produce.
    let doc = %*{
      "translated": {
        "crate_name": "synth",
        "type_decls": [],
        "item_names": {"types": {}},
        "fun_decls": [
          {"item_meta": {"name": [
            {"Ident": ["synth", 0]}, {"Ident": ["free_fn", 0]}]}},
          {"item_meta": {"name": [
            {"Ident": ["synth", 0]}, {"Builtin": {"Impl": ["f64"]}}]}},
          {"item_meta": {}}
        ]
      }
    }
    let cover = llbcFunDeclCoverage(doc)
    check cover.measured
    check cover.funDecls == 3
    check cover.names.len == 1
    check cover.names[0].fullName == "synth::free_fn"
    check cover.names[0].lastSegment == "free_fn"
    check cover.funDecls - cover.names.len == 2
    var buckets: seq[string] = @[]
    for s in cover.skippedByReason:
      buckets.add(s.reason & "=" & $s.count)
    check buckets == @["no-name-path=1", "non-ident-element=1"]

  test "(issue #219) a document with no fun_decls array is UNMEASURED, not " &
      "a measured zero — never enumeration it did not perform":
    let noTranslated = newJObject()
    check not llbcFunDeclCoverage(noTranslated).measured
    check llbcFunDeclCoverage(noTranslated).funDecls == 0
    let noArray = %*{"translated": {"crate_name": "synth"}}
    check not llbcFunDeclCoverage(noArray).measured
    # an EMPTY array IS enumerated: measured zero, empty ledger
    let emptyArray = %*{"translated": {"fun_decls": []}}
    let emptyCover = llbcFunDeclCoverage(emptyArray)
    check emptyCover.measured
    check emptyCover.funDecls == 0
    check emptyCover.names.len == 0
    check emptyCover.skippedByReason.len == 0

  test "DEBT#510: bare add_u8 → EXPLICIT Ambiguous naming both candidates " &
      "(never the first document-order m1 match)":
    let r = llbcFunctionToCanonical(f.root, "add_u8")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("ambiguous target 'add_u8'")
    check r.reason.contains("axiom_impl_probe::m1::add_u8")
    check r.reason.contains("axiom_impl_probe::m2::add_u8")
    check r.reason.contains("DEBT#510")

  test "exact structured name axiom_impl_probe::m1::add_u8 → the m1 decl " &
      "(modulePath/sourceIdentity m1, NOT m2)":
    let r = llbcFunctionToCanonical(f.root, "axiom_impl_probe::m1::add_u8")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.modulePath == "axiom_impl_probe::m1"
    check r.canonical.funcName == "add_u8"
    check r.canonical.sourceIdentity == "src/m1.rs:12:0-14:1"
    # Q12 regression: the u8 intern id 0 resolves THROUGH the type space
    # (item_names), not the shadowing Dog layout Constant — the params
    # decode as u8 and the body collapses to one AddChecked
    check r.canonical.params.len == 2
    for p in r.canonical.params:
      check p.ty.kind == rtyInt
      check p.ty.widthBits == 8
      check p.ty.signedness == rsgUnsigned
    check r.canonical.retType.kind == rtyInt
    check r.canonical.retType.widthBits == 8
    check countAddChecked(r.canonical) == 1
    check r.canonical.failureMode == rfmPanicOnOverflowObserved
    check r.canonical.body[r.canonical.body.len - 1].kind == rskReturn

  test "exact structured name axiom_impl_probe::m2::add_u8 → the m2 decl " &
      "(the identity is DISTINCT — the selection is not first-match)":
    let r = llbcFunctionToCanonical(f.root, "axiom_impl_probe::m2::add_u8")
    check r.ok
    check r.error == rceNone
    check r.canonical.modulePath == "axiom_impl_probe::m2"
    check r.canonical.funcName == "add_u8"
    check r.canonical.sourceIdentity == "src/m2.rs:12:0-14:1"
    check countAddChecked(r.canonical) == 1

  test "impl method exact name Dog::speak - SELECTED and ADMITTED with the " &
      "typed shared reference handle &Dog (issue #977); the body is constant, " &
      "so no projection is needed":
    let r = llbcFunctionToCanonical(f.root, "axiom_impl_probe::m1::Dog::speak")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.funcName == "speak"
    check r.canonical.modulePath == "axiom_impl_probe::m1"
    check r.canonical.params.len == 1
    check r.canonical.params[0].name == "self"
    check r.canonical.params[0].ty.kind == rtyRef
    check r.canonical.params[0].ty.typeTag == "&axiom_impl_probe::m1::Dog"
    check r.canonical.params[0].ty.widthBits == 64
    check r.canonical.params[0].ty.signedness == rsgUnsigned
    check r.canonical.retType.kind == rtyInt
    check r.canonical.retType.widthBits == 32
    check r.canonical.body[r.canonical.body.len - 1].kind == rskReturn
    var constSeen = false
    for s in r.canonical.body:
      if s.kind == rskAssign and s.rvalue.kind == rrvUse and
          s.rvalue.operand.kind == ropConstant:
        constSeen = true
        check s.rvalue.operand.value == 1
        check s.rvalue.operand.ty.widthBits == 32
    check constSeen

  test "issue #977: documented <impl> alias resolves the inherent-impl " &
      "method uniquely (m1 -> Dog::speak, m2 -> Cat::speak)":
    let dog = llbcFunctionToCanonical(f.root,
      "axiom_impl_probe::m1::<impl>::speak")
    check dog.ok
    check validateRustCanonical(dog.canonical) == rceNone
    check dog.canonical.funcName == "speak"
    check dog.canonical.modulePath == "axiom_impl_probe::m1"
    check dog.canonical.params.len == 1
    check dog.canonical.params[0].name == "self"
    let cat = llbcFunctionToCanonical(f.root,
      "axiom_impl_probe::m2::<impl>::speak")
    check cat.ok
    check cat.canonical.funcName == "speak"
    check cat.canonical.modulePath == "axiom_impl_probe::m2"
    let doc = prepareLlbcDocument(f.root)
    let aliasNew = resolveInLlbcDocument(doc,
      "axiom_impl_probe::m1::<impl>::new")
    check aliasNew.kind == ldmUnique
    check doc.fullNames[aliasNew.index] == "axiom_impl_probe::m1::Dog::new"
    check doc.implSpellings.len == doc.decls.elems.len

  test "issue #977: an <impl> alias shared by two owners is an EXPLICIT " &
      "Ambiguous rejection naming both owner-qualified full names":
    var mutated = parseJson(readFile(ImplFixturePath))
    # Retarget the Cat::speak name prefix from m2 to m1 so both Dog::speak
    # and Cat::speak present the alias axiom_impl_probe::m1::<impl>::speak.
    var catNameNode = mutated["translated"]["fun_decls"].elems[7]["item_meta"]["name"]
    catNameNode.elems[1] = %*{"Ident": ["m1", 0]}
    let r = llbcFunctionToCanonical(mutated,
      "axiom_impl_probe::m1::<impl>::speak")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("ambiguous target " &
      "'axiom_impl_probe::m1::<impl>::speak'")
    check r.reason.contains("axiom_impl_probe::m1::Dog::speak")
    check r.reason.contains("axiom_impl_probe::m2::Cat::speak")

  test "bare speak → EXPLICIT Ambiguous across impl owners":
    let r = llbcFunctionToCanonical(f.root, "speak")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("ambiguous target 'speak'")
    check r.reason.contains("axiom_impl_probe::m1::Dog::speak")
    check r.reason.contains("axiom_impl_probe::m2::Cat::speak")

  test "bare new → EXPLICIT Ambiguous (Dog::new / Cat::new)":
    let r = llbcFunctionToCanonical(f.root, "new")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("ambiguous target 'new'")

  test "single-bare-name fallback survives: free_add_u8 selected, honest " &
      "Call rejection (wrapping_add body is out-of-subset)":
    let r = llbcFunctionToCanonical(f.root, "free_add_u8")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("Call")

  test "scalar-owner prototype by bare name → extern prototype (unaddressable " &
      "by structured name; last-segment fallback still reports it honestly)":
    let r = llbcFunctionToCanonical(f.root, "wrapping_add")
    check not r.ok
    check r.reason.contains("no Structured body")

  test "unknown structured name → NotFound unchanged":
    let r = llbcFunctionToCanonical(f.root, "axiom_impl_probe::m3::add_u8")
    check not r.ok
    check r.reason.contains("not found")

# --- Suite: trait impl admission (issue #983) --------------------------------

const TraitImplFixture = """
{
 "charon_version": "0.1.281",
 "has_errors": false,
 "translated": {
  "crate_name": "synth",
  "files": [
   {
    "id": 0,
    "name": {"Local": "src/synth.rs"},
    "crate_name": "synth",
    "contents": "pub trait Marker { fn tag(&self) -> u32; }\npub struct Dog { pub age: u8 }\nimpl Marker for Dog { fn tag(&self) -> u32 { 7 } }\n"
   }
  ],
  "item_names": [],
  "type_decls": [
   null,
   {
    "def_id": 1,
    "item_meta": {
     "name": [{"Ident": ["synth", 0]}, {"Ident": ["Dog", 0]}],
     "span": {"Untagged": {"data": {"file_id": 0,
       "beg": {"line": 2, "col": 0}, "end": {"line": 2, "col": 29}},
       "generated_from_span": null}},
     "has_errors": false
    }
   }
  ],
  "trait_decls": [
   {
    "def_id": 0,
    "item_meta": {
     "name": [{"Ident": ["synth", 0]}, {"Ident": ["Marker", 0]}],
     "span": {"Untagged": {"data": {"file_id": 0,
       "beg": {"line": 1, "col": 0}, "end": {"line": 1, "col": 39}},
       "generated_from_span": null}},
     "has_errors": false
    }
   }
  ],
  "trait_impls": [
   {
    "def_id": 0,
    "item_meta": {
     "name": [{"Ident": ["synth", 0]}, {"Impl": {"Trait": 0}}],
     "span": {"Untagged": {"data": {"file_id": 0,
       "beg": {"line": 3, "col": 0}, "end": {"line": 3, "col": 47}},
       "generated_from_span": null}},
     "has_errors": false
    },
    "impl_trait": {
     "id": 0,
     "generics": {
      "regions": [],
      "types": [{"Deduplicated": 3}],
      "const_generics": [],
      "trait_refs": []
     }
    },
    "is_negative": false,
    "generics": {
     "regions": [],
     "types": [],
     "const_generics": [],
     "trait_clauses": [],
     "regions_outlive": [],
     "types_outlive": [],
     "trait_type_constraints": []
    }
   }
  ],
  "fun_decls": [
   {
    "def_id": 0,
    "item_meta": {
     "name": [
      {"Ident": ["synth", 0]},
      {"Impl": {"Trait": 0}},
      {"Ident": ["tag", 0]}
     ],
     "span": {"Untagged": {"data": {"file_id": 0,
       "beg": {"line": 3, "col": 27}, "end": {"line": 3, "col": 46}},
       "generated_from_span": null}},
     "has_errors": false
    },
    "generics": {
     "regions": [{"index": 0, "name": null, "variance": "Covariant", "mutability": "Unknown"}],
     "types": [],
     "const_generics": [],
     "trait_clauses": [],
     "regions_outlive": [],
     "types_outlive": [],
     "trait_type_constraints": []
    },
    "signature": {
     "is_unsafe": false,
     "abi": "Rust",
     "is_variadic": false,
     "inputs": [
      {"Value": [2, {"Ref": [{"Body": 1},
        {"Value": [3, {"Adt": {"id": 1, "generics": {
          "regions": [], "types": [], "const_generics": [], "trait_refs": []},
          "builtin": null}}]}, "Shared"]}]}
     ],
     "output": {"Value": [4, {"Scalar": {"Integer": {"Unsigned": "U32"}}}]}
    },
    "body": {
     "Structured": {
      "locals": {
       "arg_count": 1,
       "locals": [
        {"index": 0, "name": null, "ty": {"Deduplicated": 4}},
        {"index": 1, "name": "self", "ty": {"Deduplicated": 2}}
       ]
      },
      "body": {
       "statements": [
        {"kind": {"StorageLive": 0}},
        {"kind": {"Assign": [
          {"kind": {"Local": 0}, "ty": {"Deduplicated": 4}},
          {"Use": [{"Const": {"Value": [4, [
            {"Integer": {"Unsigned": ["U32", "7"]}},
            {"Deduplicated": 4}]]}}, "Yes"]}
        ]}},
        {"kind": "Return"}
       ]
      }
     }
    }
   }
  ]
 }
}
"""

proc traitImplDoc(): JsonNode =
  parseJson(TraitImplFixture)

proc traitImplSkipBuckets(cover: LlbcFunDeclCoverage): seq[string] =
  for s in cover.skippedByReason:
    result.add(s.reason & "=" & $s.count)

suite "llbc_to_canonical - trait impl admission (issue #983)":

  let fullTraitName = "synth::Dog::synth::Marker::tag"

  test "structured name: monomorphic Self-only trait impl method is addressable":
    let doc = traitImplDoc()
    let paths = llbcFunDeclNamePaths(doc)
    check paths.len == 1
    check paths[0].fullName == fullTraitName
    check paths[0].lastSegment == "tag"
    check paths[0].implSpelling == ""
    let cover = llbcFunDeclCoverage(doc)
    check cover.measured
    check cover.funDecls == 1
    check cover.names.len == 1
    check cover.names[0].fullName == fullTraitName
    check cover.skippedByReason.len == 0

  test "extraction: exact structured name and unique bare name extract; no <impl> alias":
    let doc = traitImplDoc()
    let r = llbcFunctionToCanonical(doc, fullTraitName)
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.modulePath == "synth"
    check r.canonical.funcName == "tag"
    check r.canonical.sourceIdentity == "src/synth.rs:3:27-3:46"
    check r.canonical.params.len == 1
    check r.canonical.params[0].name == "self"
    check r.canonical.params[0].ty.kind == rtyRef
    check r.canonical.params[0].ty.typeTag == "&synth::Dog"
    check r.canonical.params[0].ty.widthBits == 64
    check r.canonical.params[0].ty.signedness == rsgUnsigned
    check r.canonical.retType.kind == rtyInt
    check r.canonical.retType.widthBits == 32
    var constSeen = false
    for s in r.canonical.body:
      if s.kind == rskAssign and s.rvalue.kind == rrvUse and
          s.rvalue.operand.kind == ropConstant:
        constSeen = true
        check s.rvalue.operand.value == 7
        check s.rvalue.operand.ty.widthBits == 32
    check constSeen
    let bare = llbcFunctionToCanonical(doc, "tag")
    check bare.ok
    check bare.canonical.funcName == "tag"
    check bare.canonical.modulePath == "synth"
    let tagPost = parseClosedSpecPost("result == 7",
      @[(name: "self", ty: r.canonical.params[0].ty)], r.canonical.retType)
    check tagPost.ok
    let tagRender = renderRustObligationLean(r.canonical,
      "0".repeat(64), tagPost.expr)
    check tagRender.ok
    check rustTemplateInFamily(tagRender.leanSource)
    check tagRender.proposition.contains("tag")
    let alias = resolveInLlbcDocument(prepareLlbcDocument(doc), "synth::<impl>::tag")
    check alias.kind == ldmNotFound

  test "generic impl block: skip ledger + named extraction rejection via bare fallback":
    var doc = traitImplDoc()
    doc["translated"]["trait_impls"][0]["generics"]["types"] =
      %*[{"index": 0, "name": "T", "variance": "Unknown"}]
    check llbcFunDeclNamePaths(doc).len == 0
    check traitImplSkipBuckets(llbcFunDeclCoverage(doc)) ==
      @["impl-owner-unaddressable=1"]
    let byFull = llbcFunctionToCanonical(doc, fullTraitName)
    check not byFull.ok
    check byFull.reason.contains("not found")
    let byBare = llbcFunctionToCanonical(doc, "tag")
    check not byBare.ok
    check byBare.error == rceUnsupportedGrammar
    check byBare.reason.contains("trait impl block generic parameter 'types'")

  test "impl-block lifetime rule matches methods: named rejected, anonymous admitted":
    var named = traitImplDoc()
    named["translated"]["trait_impls"][0]["generics"]["regions"] =
      %*[{"index": 0, "name": "'a", "variance": "Unknown", "mutability": "Unknown"}]
    check llbcFunDeclNamePaths(named).len == 0
    let r = llbcFunctionToCanonical(named, "tag")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("named lifetime parameter on a trait impl block")
    var anon = traitImplDoc()
    anon["translated"]["trait_impls"][0]["generics"]["regions"] =
      %*[{"index": 0, "name": newJNull(), "variance": "Covariant", "mutability": "Unknown"}]
    check llbcFunDeclNamePaths(anon).len == 1
    check llbcFunctionToCanonical(anon, fullTraitName).ok

  test "trait impl reference outside the Self-only slice stays unaddressable":
    var t = traitImplDoc()
    t["translated"]["trait_impls"][0]["impl_trait"]["generics"]["types"].add(
      %*{"Value": [5, {"Scalar": {"Integer": {"Unsigned": "U8"}}}]})
    check traitImplSkipBuckets(llbcFunDeclCoverage(t)) ==
      @["impl-owner-unaddressable=1"]
    let rt = llbcFunctionToCanonical(t, "tag")
    check not rt.ok
    check rt.error == rceUnsupportedGrammar
    check rt.reason.contains("trait impl with 2 trait type arguments")
    check rt.reason.contains("Self-only trait references only")
    let byFull = llbcFunctionToCanonical(t, fullTraitName)
    check not byFull.ok
    check byFull.reason.contains("not found")
    for key in ["regions", "const_generics", "trait_refs"]:
      var d = traitImplDoc()
      d["translated"]["trait_impls"][0]["impl_trait"]["generics"][key] = %*[1]
      check llbcFunDeclNamePaths(d).len == 0
      check traitImplSkipBuckets(llbcFunDeclCoverage(d)) ==
        @["impl-owner-unaddressable=1"]
      let r = llbcFunctionToCanonical(d, "tag")
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("trait impl reference with " & key &
        " outside the closed v1 grammar (Self-only trait references only)")

  test "negative trait impl stays unaddressable":
    var doc = traitImplDoc()
    doc["translated"]["trait_impls"][0]["is_negative"] = %true
    check traitImplSkipBuckets(llbcFunDeclCoverage(doc)) ==
      @["impl-owner-unaddressable=1"]
    let r = llbcFunctionToCanonical(doc, "tag")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("negative trait impl")

  test "non-Adt Self is unaddressable, not invented":
    var doc = traitImplDoc()
    doc["translated"]["trait_impls"].elems[0]["impl_trait"]["generics"]["types"].elems[0] =
      %*{"Value": [3, {"Scalar": {"Integer": {"Unsigned": "U8"}}}]}
    check traitImplSkipBuckets(llbcFunDeclCoverage(doc)) ==
      @["impl-owner-unaddressable=1"]
    let r = llbcFunctionToCanonical(doc, "tag")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("is not an Adt")

  test "malformed trait impl metadata is malformed (ledger + named reason)":
    var badPin = traitImplDoc()
    badPin["translated"]["trait_impls"][0]["def_id"] = %1
    check traitImplSkipBuckets(llbcFunDeclCoverage(badPin)) ==
      @["impl-owner-malformed=1"]
    let pinR = llbcFunctionToCanonical(badPin, "tag")
    check not pinR.ok
    check pinR.error == rceMalformed
    check pinR.reason.contains("trait_impls[0] carries def_id 1")

    var badTraitPin = traitImplDoc()
    badTraitPin["translated"]["trait_decls"][0]["def_id"] = %2
    let tpinR = llbcFunctionToCanonical(badTraitPin, "tag")
    check tpinR.error == rceMalformed
    check tpinR.reason.contains("trait_decls[0] carries def_id 2")

    var badTraitId = traitImplDoc()
    badTraitId["translated"]["trait_impls"][0]["impl_trait"]["id"] = %5
    let tidR = llbcFunctionToCanonical(badTraitId, "tag")
    check tidR.error == rceMalformed
    check tidR.reason.contains("trait decl id 5 outside the trait_decls range")

    var noImpls = traitImplDoc()
    noImpls["translated"]["trait_impls"] = %*[]
    check traitImplSkipBuckets(llbcFunDeclCoverage(noImpls)) ==
      @["impl-owner-malformed=1"]
    let noImplsR = llbcFunctionToCanonical(noImpls, "tag")
    check noImplsR.error == rceMalformed
    check noImplsR.reason.contains("outside the trait_impls range")

    var badSelfId = traitImplDoc()
    badSelfId["translated"]["trait_impls"].elems[0]["impl_trait"]["generics"]["types"].elems[0] =
      %*{"Deduplicated": 99}
    let sidR = llbcFunctionToCanonical(badSelfId, "tag")
    check sidR.error == rceMalformed
    check sidR.reason.contains("unresolved trait impl Self type id 99")

    var badTraitIndex = traitImplDoc()
    badTraitIndex["translated"]["fun_decls"].elems[0]["item_meta"]["name"].elems[1] =
      %*{"Impl": {"Trait": "x"}}
    check traitImplSkipBuckets(llbcFunDeclCoverage(badTraitIndex)) ==
      @["impl-owner-malformed=1"]
    let bidxR = llbcFunctionToCanonical(badTraitIndex, "tag")
    check bidxR.error == rceMalformed
    check bidxR.reason.contains("malformed Trait index")

  test "non-Ident nominal trait name is unaddressable, not invented":
    var badTraitName = traitImplDoc()
    badTraitName["translated"]["trait_decls"].elems[0]["item_meta"]["name"].elems[1] =
      %*{"Builtin": ["X", 0]}
    check traitImplSkipBuckets(llbcFunDeclCoverage(badTraitName)) ==
      @["impl-owner-unaddressable=1"]
    let btnR = llbcFunctionToCanonical(badTraitName, "tag")
    check btnR.error == rceUnsupportedGrammar
    check btnR.reason.contains("Ident-only paths")

  test "trait Impl name-path element must be penultimate in extraction too":
    var doc = traitImplDoc()
    doc["translated"]["fun_decls"][0]["item_meta"]["name"] =
      %*[{"Ident": ["synth", 0]}, {"Impl": {"Trait": 0}},
          {"Ident": ["inner", 0]}, {"Ident": ["tag", 0]}]
    check traitImplSkipBuckets(llbcFunDeclCoverage(doc)) ==
      @["impl-not-penultimate=1"]
    let r = llbcFunctionToCanonical(doc, "tag")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("not at the measured penultimate position")

  test "generic trait method on monomorphic impl: addressable name, named extraction reject":
    var doc = traitImplDoc()
    doc["translated"]["fun_decls"][0]["generics"]["types"] =
      %*[{"index": 0, "name": "T", "variance": "Unknown"}]
    check llbcFunDeclNamePaths(doc).len == 1
    let r = llbcFunctionToCanonical(doc, fullTraitName)
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("generic parameter 'types' outside the closed v1 grammar")

  test "duplicate trait impl structured names: explicit Ambiguous rejection":
    var doc = traitImplDoc()
    doc["translated"]["fun_decls"].add(doc["translated"]["fun_decls"][0].copy())
    let prepared = prepareLlbcDocument(doc)
    let m = resolveInLlbcDocument(prepared, fullTraitName)
    check m.kind == ldmAmbiguousFullName
    let r = llbcFunctionToCanonical(doc, fullTraitName)
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("share the structured name")
    let bare = llbcFunctionToCanonical(doc, "tag")
    check not bare.ok
    check bare.reason.contains("ambiguous target 'tag'")

  test "Self Adt resolves through item_names owner map first, general interns fallback second":
    # The base fixture exercises the general-intern fallback (item_names is
    # empty). Here item_names defines type id 3 as Other while the later
    # fun_decl signature redefines id 3 as Dog in the general map: the owner
    # map must win (Q11 collision discipline).
    var doc = traitImplDoc()
    doc["translated"]["type_decls"].add(%*{
      "def_id": 2,
      "item_meta": {
        "name": [{"Ident": ["synth", 0]}, {"Ident": ["Other", 0]}],
        "span": {"Untagged": {"data": {"file_id": 0,
          "beg": {"line": 1, "col": 0}, "end": {"line": 1, "col": 1}},
          "generated_from_span": newJNull()}},
        "has_errors": false}})
    let otherPayload = %*{"Value": [3, {"Adt": {"id": 2, "generics": {
      "regions": [], "types": [], "const_generics": [], "trait_refs": []},
      "builtin": newJNull()}}]}
    doc["translated"]["item_names"] = %*[
      {"key": {"Fun": 0}, "value": [
        {"Ident": ["synth", 0]},
        {"Impl": {"Ty": {"kind": "InherentImplBlock",
          "skip_binder": otherPayload}}},
        {"Ident": ["probe", 0]}]}]
    let paths = llbcFunDeclNamePaths(doc)
    check paths.len == 1
    check paths[0].fullName == "synth::Other::synth::Marker::tag"
    check llbcFunctionToCanonical(doc,
      "synth::Other::synth::Marker::tag").ok

# ─── Suite 3: u64 boundary types (axiom_u64_probe fixture, 2026-11-02) ───────
#
# The committed fixture (tests/fixtures/rust/axiom_u64_probe/) pins the ③
# u64 full-domain slice (docs/spec/rust_certified_subset.md §1 v1.2):
# echo (boundary passthrough — params/returns certified), seven /
# seven_mutant (u64 constant operands — the decodeConstOperand U64
# admission), and add / add_mutant (full-width '+' — v1.2 RETIRED the
# producer wall: the no-overflow obligation discharges in the equivalent
# closed form `lhs + rhs ≤ 2^64−1` via the two-part literal form; the
# retired refusal reason stays greppable as `retiredWidth64WallReason` so
# a regression back to the wall is machine-detectable).

const U64FixturePath = currentSourcePath().parentDir().parentDir() /
    "fixtures" / "rust" / "axiom_u64_probe" / "axiom_u64_probe.llbc"

suite "llbc_to_canonical — u64 boundary types (axiom_u64_probe fixture)":

  let f = parseLlbcFile(U64FixturePath)

  test "fixture parses as LLBC JSON":
    check f.ok
    check not f.root.isNil

  test "llbcFunctionNames, document order":
    check llbcFunctionNames(f.root) ==
      @["u64_echo", "u64_seven", "u64_seven_mutant", "u64_add",
        "u64_add_mutant"]

  test "u64_echo → valid canonical; the param AND the return are u64 " &
      "(the boundary row certifies identity/params/returns)":
    let r = llbcFunctionToCanonical(f.root, "u64_echo")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.funcName == "u64_echo"
    check r.canonical.modulePath == "axiom_u64_probe"
    check r.canonical.sourceIdentity == "src/lib.rs:1:0-3:1"
    check r.canonical.params.len == 1
    check r.canonical.params[0].name == "x"
    for t in [r.canonical.params[0].ty, r.canonical.retType]:
      check t.kind == rtyInt
      check t.widthBits == 64
      check t.signedness == rsgUnsigned
    check countAddChecked(r.canonical) == 0
    check r.canonical.failureMode == rfmNoneObserved
    # body: one collapsed Assign(_0, Use(Copy x)) — the operand keeps the
    # source-level local name (measured: local 1 is "x"), + Return LAST
    var found = false
    for s in r.canonical.body:
      if s.kind == rskAssign and s.rvalue.kind == rrvUse:
        found = true
        check s.dest == "_0"
        check s.rvalue.operand.kind == ropCopy
        check s.rvalue.operand.place == "x"
    check found
    check r.canonical.body[r.canonical.body.len - 1].kind == rskReturn

  test "u64_echo → the produced canonical flows through the wire codec " &
      "(isSupportedRustType admits width 64 on both codec sides)":
    let r = llbcFunctionToCanonical(f.root, "u64_echo")
    let wire = serializeCanonicalWire(r.canonical)
    check wire.ok
    let decoded = deserializeCanonicalWire(wire.bytes)
    check decoded.ok
    check validateRustCanonical(decoded.canonical) == rceNone
    check decoded.canonical.retType.widthBits == 64

  test "u64_seven → constant operand 7 typed u64 (the decodeConstOperand " &
      "U64 admission — the inline {\"Integer\": {\"Unsigned\": [\"U64\", …]}})":
    let r = llbcFunctionToCanonical(f.root, "u64_seven")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.funcName == "u64_seven"
    check r.canonical.sourceIdentity == "src/lib.rs:5:0-7:1"
    check r.canonical.retType.widthBits == 64
    var constSeen = false
    for s in r.canonical.body:
      if s.kind == rskAssign and s.rvalue.kind == rrvUse and
          s.rvalue.operand.kind == ropConstant:
        constSeen = true
        check s.rvalue.operand.value == 7
        check s.rvalue.operand.ty.kind == rtyInt
        check s.rvalue.operand.ty.widthBits == 64
        check s.rvalue.operand.ty.signedness == rsgUnsigned
    check constSeen
    # the constant flows through the wire codec too
    let wire = serializeCanonicalWire(r.canonical)
    check wire.ok

  test "u64_seven_mutant → constant operand 8 typed u64 (the negative " &
      "control's spec result == 7 is falsified by THIS 8)":
    let r = llbcFunctionToCanonical(f.root, "u64_seven_mutant")
    check r.ok
    check r.error == rceNone
    check r.canonical.funcName == "u64_seven_mutant"
    check r.canonical.sourceIdentity == "src/lib.rs:9:0-11:1"
    var constSeen = false
    for s in r.canonical.body:
      if s.kind == rskAssign and s.rvalue.kind == rrvUse and
          s.rvalue.operand.kind == ropConstant:
        constSeen = true
        check s.rvalue.operand.value == 8
        check s.rvalue.operand.ty.widthBits == 64
    check constSeen
    # distinct wire bytes from u64_seven — the mutant IS a distinct subject
    let seven = llbcFunctionToCanonical(f.root, "u64_seven").canonical
    let wMut = serializeCanonicalWire(r.canonical)
    let wSeven = serializeCanonicalWire(seven)
    check wMut.ok and wSeven.ok
    check wMut.bytes != wSeven.bytes

  test "u64_add → ADMITTED (v1.2 wall retirement): full-width '+' collapses " &
      "to AddChecked; the retired refusal reason stays greppable as the " &
      "named constant (a regression back to the wall is machine-detectable)":
    let r = llbcFunctionToCanonical(f.root, "u64_add")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.funcName == "u64_add"
    check r.canonical.params.len == 2
    check r.canonical.retType.widthBits == 64
    check countAddChecked(r.canonical) >= 1
    # the retired wall reason is preserved VERBATIM (exported constant —
    # the string must stay greppable in source per docs/spec §1)
    check retiredWidth64WallReason.len > 0
    check retiredWidth64WallReason.contains("full-width '+' outside the closed v1 set")
    check retiredWidth64WallReason.contains("unrepresentable in the IR literal domain")
    check retiredWidth64WallReason.contains("boundary-type-only")
    check retiredWidth64WallReason.contains("wraparound/checked semantics are the declared follow-up")

  test "u64_add_mutant → distinct admitted canonical (the negative " &
      "control: a + b + 1 yields its own AddChecked shape)":
    let r = llbcFunctionToCanonical(f.root, "u64_add_mutant")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.funcName == "u64_add_mutant"
    check countAddChecked(r.canonical) >= 1
    # distinct wire bytes from u64_add — the mutant IS a distinct subject
    let add = llbcFunctionToCanonical(f.root, "u64_add").canonical
    let wMut = serializeCanonicalWire(r.canonical)
    let wAdd = serializeCanonicalWire(add)
    check wMut.ok and wAdd.ok
    check wMut.bytes != wAdd.bytes

  proc sevenConstValue(doc: JsonNode): JsonNode =
    doc["translated"]["fun_decls"][1]["body"]["Structured"]["body"]["statements"][1]["kind"]["Assign"][1]["Use"][0]["Const"]["Value"][1]

  test "u64 constant 16-digit literal (old 15-digit cap) → accepted over " &
      "the full u64 range (signed-domain value, exact)":
    var doc = f.root.copy()
    let constArr = sevenConstValue(doc)
    constArr[0]["Integer"]["Unsigned"].elems[1] = %"1234567890123456"
    let r = llbcFunctionToCanonical(doc, "u64_seven")
    check r.ok
    check r.error == rceNone
    var constSeen = false
    for s in r.canonical.body:
      if s.kind == rskAssign and s.rvalue.kind == rrvUse and
          s.rvalue.operand.kind == ropConstant:
        constSeen = true
        check s.rvalue.operand.value == 1234567890123456
        check s.rvalue.operand.valueU64 == 0'u64  # signed domain active
    check constSeen

  test "u64 constant 2^63 exactly → the u64-domain two-part form " &
      "(valueU64 carries it; never a signed reinterpretation)":
    var doc = f.root.copy()
    let constArr = sevenConstValue(doc)
    constArr[0]["Integer"]["Unsigned"].elems[1] = %"9223372036854775808"
    let r = llbcFunctionToCanonical(doc, "u64_seven")
    check r.ok
    check r.error == rceNone
    var constSeen = false
    for s in r.canonical.body:
      if s.kind == rskAssign and s.rvalue.kind == rrvUse and
          s.rvalue.operand.kind == ropConstant:
        constSeen = true
        check s.rvalue.operand.value == 0
        check s.rvalue.operand.valueU64 == 9223372036854775808'u64
    check constSeen
    # the two-part form survives the wire codec byte-exactly
    let wire = serializeCanonicalWire(r.canonical)
    check wire.ok
    let decoded = deserializeCanonicalWire(wire.bytes)
    check decoded.ok
    var decodedSeen = false
    for s in decoded.canonical.body:
      if s.kind == rskAssign and s.rvalue.kind == rrvUse and
          s.rvalue.operand.kind == ropConstant:
        decodedSeen = true
        check s.rvalue.operand.value == 0
        check s.rvalue.operand.valueU64 == 9223372036854775808'u64
    check decodedSeen

  test "u64 constant 2^64−1 (real boundary) → accepted, u64-domain form":
    var doc = f.root.copy()
    let constArr = sevenConstValue(doc)
    constArr[0]["Integer"]["Unsigned"].elems[1] = %"18446744073709551615"
    let r = llbcFunctionToCanonical(doc, "u64_seven")
    check r.ok
    check r.error == rceNone
    var constSeen = false
    for s in r.canonical.body:
      if s.kind == rskAssign and s.rvalue.kind == rrvUse and
          s.rvalue.operand.kind == ropConstant:
        constSeen = true
        check s.rvalue.operand.value == 0
        check s.rvalue.operand.valueU64 == 18446744073709551615'u64
    check constSeen

  test "u64 constant beyond the 20-digit parse cap → malformed":
    var doc = f.root.copy()
    let constArr = sevenConstValue(doc)
    constArr[0]["Integer"]["Unsigned"].elems[1] = %"123456789012345678901"
    let r = llbcFunctionToCanonical(doc, "u64_seven")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("20-digit cap")

  test "u64 constant 20 digits but > 2^64−1 → malformed (full u64 range " &
      "check — the accepted domain is [0, 2^64−1], nothing wider)":
    var doc = f.root.copy()
    let constArr = sevenConstValue(doc)
    constArr[0]["Integer"]["Unsigned"].elems[1] = %"99999999999999999999"
    let r = llbcFunctionToCanonical(doc, "u64_seven")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("exceeds u64 range")

  test "u64 constant tag vs a u8 interned/inline type → width mismatch " &
      "malformed (type/width agreement still enforced at width 64)":
    var doc = f.root.copy()
    let constArr = sevenConstValue(doc)
    constArr.elems[1] = %*{"Scalar": {"Integer": {"Unsigned": "U8"}}}
    let r = llbcFunctionToCanonical(doc, "u64_seven")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("integer constant typed U64 but its interned type is not u64")


suite "issue #977 - <impl> spelling target alias candidates":

  let paths = llbcFunDeclNamePaths(parseJson(readFile(ImplFixturePath)))

  test "documented <impl> alias resolves to the single owner-qualified fullName":
    check laneTargetCandidates(paths,
      "axiom_impl_probe::m1::<impl>::speak") ==
        @["axiom_impl_probe::m1::Dog::speak"]
    check laneTargetCandidates(paths,
      "axiom_impl_probe::m2::<impl>::new") ==
        @["axiom_impl_probe::m2::Cat::new"]

  test "existing fullName, lastSegment, and unknown behavior unchanged":
    check laneTargetCandidates(paths,
      "axiom_impl_probe::m1::Dog::speak") ==
        @["axiom_impl_probe::m1::Dog::speak"]
    check laneTargetCandidates(paths, "speak") == @[
      "axiom_impl_probe::m1::Dog::speak",
      "axiom_impl_probe::m2::Cat::speak"]
    check laneTargetCandidates(paths, "no_such_decl").len == 0

# --- issue #977: typed &mut references and opaque ADT signatures -------------

proc opaqueTypeValue(id: int; payload: JsonNode): JsonNode =
  %*{"Value": [id, payload]}

proc unsignedScalarPayload(tag: string): JsonNode =
  %*{"Scalar": {"Integer": {"Unsigned": tag}}}

proc adtPayload(id: int; args: seq[JsonNode]; builtin: JsonNode): JsonNode =
  %*{"Adt": {
    "id": id,
    "generics": {
      "regions": [],
      "types": args,
      "const_generics": [],
      "trait_refs": []
    },
    "builtin": builtin
  }}

proc opaqueFunDecl(name: string; inputRef, outputRef: JsonNode;
                   paramName: string; statements: JsonNode): JsonNode =
  %*{
    "item_meta": {
      "name": [{"Ident": ["synth", 0]}, {"Ident": [name, 0]}],
      "span": {"Untagged": {"data": {
        "file_id": 0,
        "beg": {"line": 1, "col": 0},
        "end": {"line": 1, "col": 1}
      }, "generated_from_span": newJNull()}},
      "has_errors": false
    },
    "signature": {
      "is_unsafe": false,
      "abi": "Rust",
      "is_variadic": false,
      "inputs": [inputRef],
      "output": outputRef,
      "generics": {
        "regions": [],
        "types": [],
        "const_generics": [],
        "trait_clauses": []
      }
    },
    "generics": {
      "regions": [{
        "index": 0,
        "name": newJNull(),
        "variance": "Covariant",
        "mutability": "Unknown"
      }],
      "types": [],
      "const_generics": [],
      "trait_clauses": []
    },
    "body": {"Structured": {
      "locals": {"arg_count": 1, "locals": [
        {"index": 0, "name": newJNull(), "ty": outputRef},
        {"index": 1, "name": paramName, "ty": inputRef}
      ]},
      "body": {"statements": statements}
    }}
  }

proc opaqueSignatureDoc(): JsonNode =
  let usizeRef = opaqueTypeValue(120, unsignedScalarPayload("Usize"))
  let tuplePayload = adtPayload(1, @[
    usizeRef, opaqueTypeValue(121, unsignedScalarPayload("Usize"))],
    %"Tuple")
  let optionPayload = adtPayload(0, @[
    opaqueTypeValue(122, tuplePayload)], newJNull())
  let stringPayload = adtPayload(2, @[], newJNull())
  let optionRef = opaqueTypeValue(110, optionPayload)
  let refMutRef = opaqueTypeValue(111, %*{
    "Ref": [newJNull(), opaqueTypeValue(112, stringPayload), "Mut"]})
  let boolRef = opaqueTypeValue(113, %*{"Scalar": "Bool"})
  let boolConst = %*{"Const": {"Value": [130, [
    {"Bool": true}, opaqueTypeValue(113, %*{"Scalar": "Bool"})]]}}
  let optIdBody = %*[
    {"kind": {"Assign": [{"kind": {"Local": 0}},
      {"Use": [{"Copy": {"kind": {"Local": 1}}}, "Yes"]}]}},
    {"kind": "Return"}
  ]
  let refHoldBody = %*[
    {"kind": {"Assign": [{"kind": {"Local": 0}},
      {"Use": [boolConst, "Yes"]}]}},
    {"kind": "Return"}
  ]
  var doc = parseJson(AddFixture)
  doc["translated"]["type_decls"] = %*[
    {"def_id": 0, "item_meta": {"name": [
      {"Ident": ["core", 0]}, {"Ident": ["option", 0]},
      {"Ident": ["Option", 0]}]}},
    {"def_id": 1, "item_meta": {"name": [
      {"Builtin": [{"Tuple": 2}, 0]}]}},
    {"def_id": 2, "item_meta": {"name": [
      {"Ident": ["alloc", 0]}, {"Ident": ["string", 0]},
      {"Ident": ["String", 0]}]}}
  ]
  doc["translated"]["fun_decls"] = %*[
    opaqueFunDecl("opt_id", optionRef, optionRef, "x", optIdBody),
    opaqueFunDecl("ref_hold", refMutRef, boolRef, "r", refHoldBody)
  ]
  doc

suite "issue #977 - typed &mut references and opaque ADT signatures":

  let doc = opaqueSignatureDoc()

  test "opt_id: Option<(usize, usize)> admitted as an opaque rtyAdt handle":
    let r = llbcFunctionToCanonical(doc, "synth::opt_id")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.params.len == 1
    check r.canonical.params[0].ty.kind == rtyAdt
    check r.canonical.params[0].ty.typeTag ==
      "core::option::Option<(usize, usize)>"
    check r.canonical.retType.kind == rtyAdt
    check r.canonical.retType.typeTag == r.canonical.params[0].ty.typeTag
    let w = serializeCanonicalWire(r.canonical)
    check w.ok
    let decoded = deserializeCanonicalWire(w.bytes)
    check decoded.ok
    check decoded.canonical.params[0].ty.kind == rtyAdt
    check decoded.canonical.params[0].ty.typeTag ==
      r.canonical.params[0].ty.typeTag
    check decoded.canonical.retType.typeTag == r.canonical.retType.typeTag

  test "ref_hold: &mut String admitted as an opaque rtyRef handle":
    let r = llbcFunctionToCanonical(doc, "synth::ref_hold")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.params[0].ty.kind == rtyRef
    check r.canonical.params[0].ty.typeTag ==
      "&mut alloc::string::String"
    check r.canonical.retType.kind == rtyBool
    let w = serializeCanonicalWire(r.canonical)
    check w.ok
    let decoded = deserializeCanonicalWire(w.bytes)
    check decoded.ok
    check decoded.canonical.params[0].ty.kind == rtyRef
    check decoded.canonical.params[0].ty.typeTag ==
      r.canonical.params[0].ty.typeTag

  test "opaque signatures render a closed-template Lean obligation":
    let optR = llbcFunctionToCanonical(doc, "synth::opt_id")
    check optR.ok
    let optPost = parseClosedSpecPost("result == x",
      @[(name: "x", ty: optR.canonical.params[0].ty)],
      optR.canonical.retType)
    check optPost.ok
    let optRender = renderRustObligationLean(optR.canonical,
      "0".repeat(64), optPost.expr)
    check optRender.ok
    check rustTemplateInFamily(optRender.leanSource)
    check optRender.proposition.contains("opt_id")

    let refR = llbcFunctionToCanonical(doc, "synth::ref_hold")
    check refR.ok
    let refPost = parseClosedSpecPost("result == true",
      @[(name: "r", ty: refR.canonical.params[0].ty)],
      refR.canonical.retType)
    check refPost.ok
    let refRender = renderRustObligationLean(refR.canonical,
      "0".repeat(64), refPost.expr)
    check refRender.ok
    check rustTemplateInFamily(refRender.leanSource)
    check refRender.proposition.contains("ref_hold")

  test "opaque spec comparison is identity-only and type-tag-matched":
    let optTy = rustAdtType("core::option::Option<(usize, usize)>")
    let okEq = parseClosedSpecPost("result == x",
      @[(name: "x", ty: optTy)], optTy)
    check okEq.ok
    check not parseClosedSpecPost("result < x",
      @[(name: "x", ty: optTy)], optTy).ok
    check not parseClosedSpecPost("result == 0",
      @[(name: "x", ty: optTy)], optTy).ok
    let dogTy = rustAdtType("synth::Dog")
    check not parseClosedSpecPost("result == x",
      @[(name: "x", ty: dogTy)], optTy).ok
    let refTy = rustRefType("&mut alloc::string::String")
    check parseClosedSpecPost("result == x",
      @[(name: "x", ty: refTy)], refTy).ok
    check not parseClosedSpecPost("result == x",
      @[(name: "x", ty: refTy)], optTy).ok

  test "opaque handles reject constants and malformed tags fail closed":
    var badDoc = opaqueSignatureDoc()
    badDoc["translated"].delete("type_decls")
    let missing = llbcFunctionToCanonical(badDoc, "synth::opt_id")
    check not missing.ok
    check missing.error == rceMalformed
    check missing.reason.contains("outside the type_decls range")
    check not isSupportedRustType(rustAdtType(""))
    check not isSupportedRustType(rustRefType(""))

suite "issue #1734 - Slice type intern resolves to a named out-of-subset reason":

  test "&mut [u8] and &mut [u32] parameters are interned, not unresolved":
    let u8Ref = opaqueTypeValue(4, unsignedScalarPayload("U8"))
    let u32Ref = opaqueTypeValue(5, unsignedScalarPayload("U32"))
    let sliceU8 = %*{"Slice": [u8Ref, newJNull()]}
    let sliceU32 = %*{"Slice": [u32Ref, newJNull()]}
    let mutSliceU8 = %*{"Value": [90, {"Ref": [
      newJNull(), {"Deduplicated": 35}, "Mut"]}]}
    let mutSliceU32 = %*{"Value": [91, {"Ref": [
      newJNull(), {"Deduplicated": 36}, "Mut"]}]}
    var doc = parseJson(AddFixture)
    doc["translated"]["type_decls"] = %*[
      {"def_id": 0, "ty": {"Value": [35, sliceU8]}},
      {"def_id": 1, "ty": {"Value": [36, sliceU32]}}
    ]
    doc["translated"]["fun_decls"] = %*[
      opaqueFunDecl("write_digit_pair", mutSliceU8, u8Ref, "buffer",
                    %*[{"kind": "Return"}]),
      opaqueFunDecl("shl1_internal", mutSliceU32, u32Ref, "bits",
                    %*[{"kind": "Return"}])
    ]
    for (name, sliceTag) in [("synth::write_digit_pair", "Slice"),
                             ("synth::shl1_internal", "Slice")]:
      let r = llbcFunctionToCanonical(doc, name)
      check not r.ok
      check r.error == rceUnsupportedGrammar
      check r.reason.contains("type shape '" & sliceTag & "'")
      check r.reason.contains("outside the closed signature type tag grammar")
      check not r.reason.contains("unresolved interned type id")

  test "direct Slice and PtrMetadata payloads resolve to named unsupported reasons":
    let u8Ref = opaqueTypeValue(4, unsignedScalarPayload("U8"))
    let sliceRef = opaqueTypeValue(95, %*{"Slice": [u8Ref, newJNull()]})
    let metaRef = opaqueTypeValue(96, %*{"PtrMetadata": u8Ref})
    var doc = parseJson(AddFixture)
    doc["translated"]["fun_decls"] = %*[
      opaqueFunDecl("slice_direct", sliceRef, u8Ref, "xs",
                    %*[{"kind": "Return"}]),
      opaqueFunDecl("meta_direct", metaRef, u8Ref, "xs",
                    %*[{"kind": "Return"}])
    ]
    let sr = llbcFunctionToCanonical(doc, "synth::slice_direct")
    check not sr.ok
    check sr.error == rceUnsupportedGrammar
    check sr.reason.contains("type shape 'Slice'")
    check sr.reason.contains("outside the closed v1 set")
    check not sr.reason.contains("unresolved interned type id")
    let mr = llbcFunctionToCanonical(doc, "synth::meta_direct")
    check not mr.ok
    check mr.error == rceUnsupportedGrammar
    check mr.reason.contains("type shape 'PtrMetadata'")
    check mr.reason.contains("outside the closed v1 set")
    check not mr.reason.contains("unresolved interned type id")

suite "issue #977 - opaque type tag grammar (domain SSOT in rust_canonical)":

  test "nominal path and non-tuple ADT tag spelling":
    check rustNominalPath(@["core", "option", "Option"]) ==
      "core::option::Option"
    check rustNominalTypeTag("synth::Dog", @[]) == "synth::Dog"
    check rustNominalTypeTag("core::option::Option", @["usize"]) ==
      "core::option::Option<usize>"
    check rustNominalTypeTag("synth::Pair", @["u8", "bool"]) ==
      "synth::Pair<u8, bool>"

  test "tuple tag spelling keeps the one-element trailing comma":
    check rustTupleTypeTag(@[]) == "()"
    check rustTupleTypeTag(@["u8"]) == "(u8,)"
    check rustTupleTypeTag(@["usize", "usize"]) == "(usize, usize)"

  test "reference tag spelling distinguishes shared from mutable":
    check rustRefTypeTag(true, "alloc::string::String") ==
      "&mut alloc::string::String"
    check rustRefTypeTag(false, "alloc::string::String") ==
      "&alloc::string::String"

  test "tag grammar limits are the single authority":
    check rustTypeTagMaxLen == 512
    check rustTypeTagMaxDepth == 6
    let atCap = "a".repeat(rustTypeTagMaxLen)
    check atCap.len == rustTypeTagMaxLen
    check not rustTypeTagExceedsLimit(atCap)
    check rustTypeTagExceedsLimit(atCap & "a")
    check isSupportedRustType(rustAdtType(atCap))
    check not isSupportedRustType(rustAdtType(atCap & "a"))
    check not rustTypeTagDepthExceeded(rustTypeTagMaxDepth)
    check rustTypeTagDepthExceeded(rustTypeTagMaxDepth + 1)

  test "producer tags are exactly the domain-spelled strings":
    let doc = opaqueSignatureDoc()
    let optR = llbcFunctionToCanonical(doc, "synth::opt_id")
    check optR.ok
    ## Option<(usize, usize)> - a nominal path plus one tuple argument.
    check optR.canonical.params[0].ty.typeTag ==
      rustNominalTypeTag("core::option::Option",
        @[rustTupleTypeTag(@["usize", "usize"])])
    let refR = llbcFunctionToCanonical(doc, "synth::ref_hold")
    check refR.ok
    check refR.canonical.params[0].ty.typeTag ==
      rustRefTypeTag(true, rustNominalPath(@["alloc", "string", "String"]))

# --- issue #977: typed Ref Shared T handle and discriminant literal equality --

proc sharedRefDoc(): JsonNode =
  let tagAdt = opaqueTypeValue(2, adtPayload(1, @[], newJNull()))
  let sharedRef = opaqueTypeValue(111, %*{
    "Ref": [newJNull(), tagAdt, "Shared"]})
  let boolRef = opaqueTypeValue(113, %*{"Scalar": "Bool"})
  let boolConst = %*{"Const": {"Value": [130, [
    {"Bool": true}, opaqueTypeValue(113, %*{"Scalar": "Bool"})]]}}
  let holdBody = %*[
    {"kind": {"Assign": [{"kind": {"Local": 0}},
      {"Use": [boolConst, "Yes"]}]}},
    {"kind": "Return"}
  ]
  var doc = parseJson(AddFixture)
  doc["translated"]["type_decls"] = %*[
    {"def_id": 0, "item_meta": {"name": [{"Ident": ["synth", 0]}]}},
    {"def_id": 1, "item_meta": {"name": [
      {"Ident": ["synth", 0]}, {"Ident": ["Tag", 0]}]}}
  ]
  doc["translated"]["fun_decls"] = %*[
    opaqueFunDecl("shared_hold", sharedRef, boolRef, "r", holdBody)
  ]
  doc

proc typedEnumTagDoc(): JsonNode =
  let path = currentSourcePath().parentDir / ".." / "fixtures" / "rust" /
    "synth_enum_tag.synthetic.json"
  var doc = parseJson(readFile(path))
  doc["translated"]["type_decls"] = %*[
    {"def_id": 0, "item_meta": {"name": [
      {"Ident": ["synth", 0]}, {"Ident": ["N", 0]}]}}
  ]
  let innerRef = %*{"Value": [9, {"Adt": {"id": 0, "generics": {
    "regions": [], "types": [], "const_generics": [], "trait_refs": []},
    "builtin": newJNull()}}]}
  let typedRef = %*{"Value": [1, {"Ref": [newJNull(), innerRef, "Shared"]}]}
  doc["translated"]["fun_decls"][0]["signature"]["inputs"] = %*[typedRef]
  doc["translated"]["fun_decls"][0]["body"]["Structured"]["locals"]["locals"][1]["ty"] =
    typedRef
  doc

suite "issue #977 - typed Ref Shared handle and discriminant literal equality":

  test "shared_hold: &Tag admitted as a typed rtyRef handle tagged &synth::Tag":
    let doc = sharedRefDoc()
    let r = llbcFunctionToCanonical(doc, "synth::shared_hold")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.params[0].ty.kind == rtyRef
    check r.canonical.params[0].ty.typeTag == "&synth::Tag"
    check r.canonical.params[0].ty.widthBits == 64
    let w = serializeCanonicalWire(r.canonical)
    check w.ok
    let decoded = deserializeCanonicalWire(w.bytes)
    check decoded.ok
    check decoded.canonical.params[0].ty.kind == rtyRef
    check decoded.canonical.params[0].ty.typeTag == "&synth::Tag"

  test "shared handle spec: equality with an integer literal admitted, variable rejected":
    let doc = sharedRefDoc()
    let r = llbcFunctionToCanonical(doc, "synth::shared_hold")
    check r.ok
    let env = @[(name: "r", ty: r.canonical.params[0].ty)]
    let lit = parseClosedSpecPost("result == (r == 2)", env, r.canonical.retType)
    check lit.ok
    check not parseClosedSpecPost("result == (r == k)",
      env & @[(name: "k", ty: rustU64Type())], r.canonical.retType).ok
    check not parseClosedSpecPost("result == (r == true)",
      env, r.canonical.retType).ok
    let rend = renderRustObligationLean(r.canonical, "0".repeat(64), lit.expr)
    check rend.ok
    check rustTemplateInFamily(rend.leanSource)

  test "null-referent shared reference keeps the legacy u64 tag erasure":
    var doc = sharedRefDoc()
    let nullSharedRef = %*{"Value": [115, {"Ref": [newJNull(), newJNull(), "Shared"]}]}
    doc["translated"]["fun_decls"][0]["signature"]["inputs"] = %*[nullSharedRef]
    doc["translated"]["fun_decls"][0]["body"]["Structured"]["locals"]["locals"][1]["ty"] =
      nullSharedRef
    let r = llbcFunctionToCanonical(doc, "synth::shared_hold")
    check r.ok
    check r.error == rceNone
    check r.canonical.params[0].ty.kind == rtyInt
    check r.canonical.params[0].ty.widthBits == 64
    check r.canonical.params[0].ty.typeTag == ""

  test "shared reference with a structural non-tag referent fails closed":
    var doc = sharedRefDoc()
    let typeVarRef = %*{"Value": [117, {"Ref": [newJNull(),
      {"TypeVar": {"Bound": [0, 0]}}, "Shared"]}]}
    doc["translated"]["fun_decls"][0]["signature"]["inputs"] = %*[typeVarRef]
    let r = llbcFunctionToCanonical(doc, "synth::shared_hold")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("outside the closed signature type tag grammar")
    var f32Doc = sharedRefDoc()
    let f32Ref = %*{"Value": [118, {"Ref": [newJNull(),
      {"Value": [119, {"Scalar": {"Float": "F32"}}]}, "Shared"]}]}
    f32Doc["translated"]["fun_decls"][0]["signature"]["inputs"] = %*[f32Ref]
    let f32R = llbcFunctionToCanonical(f32Doc, "synth::shared_hold")
    check not f32R.ok
    check f32R.error == rceUnsupportedGrammar
    check f32R.reason.contains("float type 'F32'")

  test "typed shared handle tag read compares against the discriminant literal":
    let doc = typedEnumTagDoc()
    let r = llbcFunctionToCanonical(doc, "synth::is_f64")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.params[0].ty.kind == rtyRef
    check r.canonical.params[0].ty.typeTag == "&synth::N"
    let ir = rustCanonicalToIr(r.canonical)
    check ir.ok
    let e = r.canonical.body[0].rvalue.expr
    check e.kind == rexIte
    check e.cond.kind == rexBinaryOp and e.cond.form == rboOr
    check e.cond.lhs.kind == rexBinaryOp and e.cond.lhs.form == rboEq
    check e.cond.lhs.lhs.kind == rexOperand
    check e.cond.lhs.lhs.operand.place == "self"
    check e.cond.lhs.rhs.operand.kind == ropConstant
    check e.cond.lhs.rhs.operand.value == 0

  test "typed shared tag canonical agrees on BOTH INV-4 differential legs":
    if not (lakePresent and leanProjectBuilt):
      echo "  [SKIP] typed shared tag INV-4 differential (lake or proofs/.lake unavailable) - environment skip, not a failure"
    else:
      let doc = typedEnumTagDoc()
      let r = llbcFunctionToCanonical(doc, "synth::is_f64")
      check r.ok
      let verdict = runRustExtractionAgreement(r.canonical, projectRoot = RepoRoot)
      check verdict.verdict == eaAgree
      check verdict.nimDigest.len == 64
      check verdict.nimDigest == verdict.leanDigest

# --- issue #984: f64 bit-pattern token signatures ----------------------------

proc f64SignatureDoc(): JsonNode =
  let f64Ref = opaqueTypeValue(140, %*{"Scalar": {"Float": "F64"}})
  let boolRef = opaqueTypeValue(141, %*{"Scalar": "Bool"})
  let boolConst = %*{"Const": {"Value": [142, [
    {"Bool": true}, opaqueTypeValue(141, %*{"Scalar": "Bool"})]]}}
  let idBody = %*[
    {"kind": {"Assign": [{"kind": {"Local": 0}},
      {"Use": [{"Copy": {"kind": {"Local": 1}}}, "Yes"]}]}},
    {"kind": "Return"}
  ]
  let boolBody = %*[
    {"kind": {"Assign": [{"kind": {"Local": 0}},
      {"Use": [boolConst, "Yes"]}]}},
    {"kind": "Return"}
  ]
  var doc = parseJson(AddFixture)
  doc["translated"]["fun_decls"] = %*[
    opaqueFunDecl("f64_id", f64Ref, f64Ref, "x", idBody),
    opaqueFunDecl("f64_hold", f64Ref, boolRef, "x", boolBody)
  ]
  doc

suite "issue #984 - f64 bit-pattern token signatures":

  let doc = f64SignatureDoc()

  test "f64_id: F64 signature admitted as width-64 rtyFloat token":
    let r = llbcFunctionToCanonical(doc, "synth::f64_id")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.params.len == 1
    check r.canonical.params[0].ty.kind == rtyFloat
    check r.canonical.params[0].ty.widthBits == 64
    check r.canonical.params[0].ty.signedness == rsgUnsigned
    check r.canonical.params[0].ty.typeTag == ""
    check r.canonical.retType.kind == rtyFloat
    let w = serializeCanonicalWire(r.canonical)
    check w.ok
    let decoded = deserializeCanonicalWire(w.bytes)
    check decoded.ok
    check decoded.canonical.params[0].ty.kind == rtyFloat
    check decoded.canonical.params[0].ty.widthBits == 64
    check decoded.canonical.retType.kind == rtyFloat

  test "f64 signatures render closed-template Lean obligations":
    let idR = llbcFunctionToCanonical(doc, "synth::f64_id")
    check idR.ok
    let idPost = parseClosedSpecPost("result == x",
      @[(name: "x", ty: idR.canonical.params[0].ty)],
      idR.canonical.retType)
    check idPost.ok
    let idRender = renderRustObligationLean(idR.canonical,
      "0".repeat(64), idPost.expr)
    check idRender.ok
    check rustTemplateInFamily(idRender.leanSource)
    check idRender.proposition.contains("f64_id")

    let holdR = llbcFunctionToCanonical(doc, "synth::f64_hold")
    check holdR.ok
    check holdR.canonical.retType.kind == rtyBool
    let holdPost = parseClosedSpecPost("result == true",
      @[(name: "x", ty: holdR.canonical.params[0].ty)],
      holdR.canonical.retType)
    check holdPost.ok
    let holdRender = renderRustObligationLean(holdR.canonical,
      "0".repeat(64), holdPost.expr)
    check holdRender.ok
    check rustTemplateInFamily(holdRender.leanSource)
    check holdRender.proposition.contains("f64_hold")

  test "f64 spec grammar admits IEEE-754 equality/ordering and fails closed elsewhere":
    let f = rustF64Type()
    check parseClosedSpecPost("result == x",
      @[(name: "x", ty: f)], f).ok
    check parseClosedSpecPost("result < x",
      @[(name: "x", ty: f)], f).ok
    check parseClosedSpecPost("result <= x",
      @[(name: "x", ty: f)], f).ok
    check not parseClosedSpecPost("result + x == x",
      @[(name: "x", ty: f)], f).ok
    check not parseClosedSpecPost("result == 0",
      @[(name: "x", ty: f)], f).ok
    check not parseClosedSpecPost("result == true",
      @[(name: "x", ty: f)], f).ok
    check not parseClosedSpecPost("result == x",
      @[(name: "x", ty: rustU64Type())], f).ok
    check not parseClosedSpecPost("result == x",
      @[(name: "x", ty: f)], rustU64Type()).ok
    check parseClosedSpecPost("result != x",
      @[(name: "x", ty: f)], f).ok
    check isSupportedRustType(f)
    check not isSupportedRustType(RustType(kind: rtyFloat, widthBits: 32,
      signedness: rsgUnsigned))
    check not isSupportedRustType(RustType(kind: rtyFloat, widthBits: 64,
      signedness: rsgSigned))

  test "f64_id Nim/Lean INV-4 extraction differential agrees":
    if not (lakePresent and leanProjectBuilt):
      echo "  [SKIP] f64 INV-4 differential (lake or proofs/.lake unavailable) - environment skip, not a failure"
    else:
      let idR = llbcFunctionToCanonical(doc, "synth::f64_id")
      check idR.ok
      let verdict = runRustExtractionAgreement(idR.canonical, projectRoot = RepoRoot)
      check verdict.verdict == eaAgree
      check verdict.nimDigest.len == 64
      check verdict.nimDigest == verdict.leanDigest

  test "F32 and non-exact or malformed float constants fail closed with named reasons":
    let idBody = %*[
      {"kind": {"Assign": [{"kind": {"Local": 0}},
        {"Use": [{"Copy": {"kind": {"Local": 1}}}, "Yes"]}]}},
      {"kind": "Return"}
    ]
    let f32Ref = opaqueTypeValue(150, %*{"Scalar": {"Float": "F32"}})
    var f32Doc = parseJson(AddFixture)
    f32Doc["translated"]["fun_decls"] = %*[
      opaqueFunDecl("f32_id", f32Ref, f32Ref, "x", idBody)
    ]
    let f32R = llbcFunctionToCanonical(f32Doc, "synth::f32_id")
    check not f32R.ok
    check f32R.error == rceUnsupportedGrammar
    check f32R.reason.contains("float type 'F32'")

    let f64Ref = opaqueTypeValue(140, %*{"Scalar": {"Float": "F64"}})
    let f64TypeRef = opaqueTypeValue(140, %*{"Scalar": {"Float": "F64"}})
    # v1.21: the measured float constant shape is {"Float": {"value": ...,
    # "ty": "F64"}}; the legacy bare string form is malformed.
    let bareStringConst = %*{"Const": {"Value": [151, [
      {"Float": "1.5"}, f64TypeRef]]}}
    let bareBody = %*[
      {"kind": {"Assign": [{"kind": {"Local": 0}},
        {"Use": [bareStringConst, "Yes"]}]}},
      {"kind": "Return"}
    ]
    var bareDoc = parseJson(AddFixture)
    bareDoc["translated"]["fun_decls"] = %*[
      opaqueFunDecl("f64_bare", f64Ref, f64Ref, "x", bareBody)
    ]
    let bareR = llbcFunctionToCanonical(bareDoc, "synth::f64_bare")
    check not bareR.ok
    check bareR.error == rceMalformed

    # A 17-significant-digit decimal that lies off the binary64 grid (the
    # shortest form of 0.1 rounded to 17 digits) is decoded with IEEE-754
    # round-to-nearest-even since v1.50 (the bit pattern rustc produces).
    let inexactConst = %*{"Const": {"Value": [152, [
      {"Float": {"value": "0.10000000000000001", "ty": "F64"}},
      f64TypeRef]]}}
    let inexactBody = %*[
      {"kind": {"Assign": [{"kind": {"Local": 0}},
        {"Use": [inexactConst, "Yes"]}]}},
      {"kind": "Return"}
    ]
    var inexactDoc = parseJson(AddFixture)
    inexactDoc["translated"]["fun_decls"] = %*[
      opaqueFunDecl("f64_inexact", f64Ref, f64Ref, "x", inexactBody)
    ]
    let inexactR = llbcFunctionToCanonical(inexactDoc, "synth::f64_inexact")
    check inexactR.ok
    check inexactR.error == rceNone

    # An overflowing literal (1e309) rounds to infinity and stays fail-closed.
    let overflowConst = %*{"Const": {"Value": [154, [
      {"Float": {"value": "1e309", "ty": "F64"}}, f64TypeRef]]}}
    let overflowBody = %*[
      {"kind": {"Assign": [{"kind": {"Local": 0}},
        {"Use": [overflowConst, "Yes"]}]}},
      {"kind": "Return"}
    ]
    var overflowDoc = parseJson(AddFixture)
    overflowDoc["translated"]["fun_decls"] = %*[
      opaqueFunDecl("f64_overflow", f64Ref, f64Ref, "x", overflowBody)
    ]
    let overflowR = llbcFunctionToCanonical(overflowDoc, "synth::f64_overflow")
    check not overflowR.ok
    check overflowR.error == rceUnsupportedGrammar
    check overflowR.reason.contains("rounds outside the finite binary64 range")

    # The measured exact shape ("1.5" = 0x3FF8000000000000) is admitted.
    let exactConst = %*{"Const": {"Value": [153, [
      {"Float": {"value": "1.5", "ty": "F64"}}, f64TypeRef]]}}
    let exactBody = %*[
      {"kind": {"Assign": [{"kind": {"Local": 0}},
        {"Use": [exactConst, "Yes"]}]}},
      {"kind": "Return"}
    ]
    var exactDoc = parseJson(AddFixture)
    exactDoc["translated"]["fun_decls"] = %*[
      opaqueFunDecl("f64_exact", f64Ref, f64Ref, "x", exactBody)
    ]
    let exactR = llbcFunctionToCanonical(exactDoc, "synth::f64_exact")
    check exactR.ok

# --- issue #977: relational spec operators (!, !=, <=, >=, >) ----------------

suite "issue #977 - relational spec operators":

  let addDoc = parseJson(AddFixture)

  test "integer ordering <=, >=, > and != parse to the expected IR":
    let addRes = llbcFunctionToCanonical(addDoc, "synth_add")
    check addRes.ok
    let envA = @[(name: "a", ty: addRes.canonical.params[0].ty),
                 (name: "b", ty: addRes.canonical.params[1].ty)]
    let intTy = rustU64Type()
    let r1 = parseClosedSpecPost("result >= a", envA, intTy)
    check r1.ok
    check r1.isProp
    let r2 = parseClosedSpecPost("result <= a", envA, intTy)
    check r2.ok
    let r3 = parseClosedSpecPost("result > a", envA, intTy)
    check r3.ok
    let r4 = parseClosedSpecPost("result != a", envA, intTy)
    check r4.ok
    check r4.isProp
    let r5 = parseClosedSpecPost("result >= a && result >= b && result != a", envA, intTy)
    check r5.ok

  test "bool negation and != are admitted; typed wrong uses fail closed":
    let boolTy = rustBoolType()
    let n1 = parseClosedSpecPost("!result", @[], boolTy)
    check n1.ok
    check n1.isProp
    let n2 = parseClosedSpecPost("!(result == x)", @[(name: "x", ty: boolTy)], boolTy)
    check n2.ok
    let n3 = parseClosedSpecPost("result != x", @[(name: "x", ty: boolTy)], boolTy)
    check n3.ok
    check not parseClosedSpecPost("!x", @[(name: "x", ty: rustU64Type())], boolTy).ok
    check parseClosedSpecPost("!!result", @[], boolTy).ok
    check not parseClosedSpecPost("!1", @[], boolTy).ok
    check not parseClosedSpecPost("result < x", @[(name: "x", ty: boolTy)], boolTy).ok
    let f = rustF64Type()
    check parseClosedSpecPost("result != x", @[(name: "x", ty: f)], f).ok
    check parseClosedSpecPost("result <= x", @[(name: "x", ty: f)], f).ok
    check parseClosedSpecPost("result > x", @[(name: "x", ty: f)], f).ok
    let optTy = rustAdtType("core::option::Option<(usize, usize)>")
    check parseClosedSpecPost("result != x", @[(name: "x", ty: optTy)], optTy).ok
    check not parseClosedSpecPost("result >= x", @[(name: "x", ty: optTy)], optTy).ok

  test "relational specs render closed-template Lean obligations":
    let addRes = llbcFunctionToCanonical(addDoc, "synth_add")
    check addRes.ok
    let envA = @[(name: "a", ty: addRes.canonical.params[0].ty),
                 (name: "b", ty: addRes.canonical.params[1].ty)]
    let post = parseClosedSpecPost("result >= a && result != b", envA, addRes.canonical.retType)
    check post.ok
    let rendered = renderRustObligationLean(addRes.canonical,
      "0".repeat(64), post.expr)
    check rendered.ok
    check rustTemplateInFamily(rendered.leanSource)
    check rendered.proposition.contains("synth_add")

# --- issue #977: signature-stage declared-spec decode attempt -----------------

proc signatureStageFixture(): JsonNode =
  let path = currentSourcePath().parentDir / ".." / "fixtures" / "rust" /
    "synth_parse_line_col.synthetic.json"
  parseJson(readFile(path))

suite "issue #977 - signature-stage declared-spec decode attempt (v1.93)":

  test "synthetic parse_line_col shape: signature admitted, body Ref fails closed":
    let doc = signatureStageFixture()
    let r = llbcFunctionToCanonical(doc, "synth::parse_line_col")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.sigAdmitted
    check r.sigParams.len == 1
    check r.sigParams[0].name == "msg"
    check r.sigParams[0].ty.kind == rtyRef
    check r.sigParams[0].ty.typeTag == "&mut alloc::string::String"
    check r.sigRetType.kind == rtyAdt
    check r.sigRetType.typeTag == "core::option::Option<(usize, usize)>"
    check r.reason.contains("rvalue kind 'Ref'")

  test "admitted signature names its labels; named lifetime is erased":
    let doc = signatureStageFixture()
    let r = llbcFunctionToCanonical(doc, "synth::parse_line_col")
    check signatureTypeLabel(r.sigParams[0].ty) == "ref &mut alloc::string::String"
    check signatureTypeLabel(r.sigRetType) == "adt core::option::Option<(usize, usize)>"
    # v2.14 (issue #1731): a named lifetime parameter (`'a`) and its outlives
    # constraint are erased like the anonymous `&self` region: the signature
    # is admitted and the body still fails closed at the Ref rvalue.
    var named = signatureStageFixture()
    named["translated"]["fun_decls"][0]["generics"]["regions"][0]["name"] = %"'a"
    named["translated"]["fun_decls"][0]["generics"]["regions_outlive"] =
      %*[{"regions": [], "skip_binder": [{"Var": {"Bound": [0, 0]}},
                                          {"Var": {"Bound": [0, 1]}}]}]
    let n = llbcFunctionToCanonical(named, "synth::parse_line_col")
    check not n.ok
    check n.sigAdmitted
    check n.sigParams.len == 1
    check n.reason.contains("rvalue kind 'Ref'")

  test "named lifetime admission keeps non-region generics fail-closed":
    var typed = signatureStageFixture()
    typed["translated"]["fun_decls"][0]["generics"]["types"] =
      %*[{"index": 0, "name": "T", "variance": "Unknown"}]
    let t = llbcFunctionToCanonical(typed, "synth::parse_line_col")
    check not t.ok
    check not t.sigAdmitted
    check t.reason.contains("generic parameter 'types'")
    var outl = signatureStageFixture()
    outl["translated"]["fun_decls"][0]["generics"]["types_outlive"] =
      %*[{"regions": [], "skip_binder": [{"Var": {"Bound": [0, 0]}}]}]
    let o = llbcFunctionToCanonical(outl, "synth::parse_line_col")
    check not o.ok
    check not o.sigAdmitted
    check o.reason.contains("generic parameter 'types_outlive'")

  test "Adt type regions are erased from the tag; unknown region shapes fail closed":
    let base = signatureStageFixture()
    let baseR = llbcFunctionToCanonical(base, "synth::parse_line_col")
    let baseTag = baseR.sigRetType.typeTag
    for region in [%*{"Var": {"Bound": [0, 0]}}, %*{"Body": 2},
                   %"Erased", %"Static"]:
      var doc = signatureStageFixture()
      doc["translated"]["fun_decls"][0]["signature"]["output"]["Value"][1]["Adt"]["generics"]["regions"] = %*[region]
      let r = llbcFunctionToCanonical(doc, "synth::parse_line_col")
      check not r.ok
      check r.sigAdmitted
      check r.sigRetType.typeTag == baseTag
      check r.reason.contains("rvalue kind 'Ref'")
    var bad = signatureStageFixture()
    bad["translated"]["fun_decls"][0]["signature"]["output"]["Value"][1]["Adt"]["generics"]["regions"] =
      %*[{"Var": {"Free": [0, 0]}}]
    let b = llbcFunctionToCanonical(bad, "synth::parse_line_col")
    check not b.ok
    check not b.sigAdmitted
    check b.reason.contains("Adt type with non-empty 'regions'")

  test "closed spec decoder refuses the prose parse_line_col post with its named reason":
    let r = llbcFunctionToCanonical(signatureStageFixture(), "synth::parse_line_col")
    let prose = "parse_line_col(msg) == Some((line, column)) implies " &
      "line >= 1 and column >= 1"
    let stage = signatureStageDecode(prose, r.sigParams, r.sigRetType)
    check not stage.ok
    check stage.reason.contains("unknown identifier 'parse_line_col'")
    let stage2 = signatureStageDecode("result == msg", r.sigParams, r.sigRetType)
    check not stage2.ok
    check stage2.reason.contains("incompatible sorts")

  test "closed spec decoder accepts an expressible post over the admitted signature":
    let r = llbcFunctionToCanonical(signatureStageFixture(), "synth::parse_line_col")
    let okMsg = signatureStageDecode("msg == msg", r.sigParams, r.sigRetType)
    check okMsg.ok
    check okMsg.isProp
    check okMsg.sort.kind == rtyBool
    let okRes = signatureStageDecode("result == result", r.sigParams, r.sigRetType)
    check okRes.ok
    check okRes.isProp

  test "signatureStageReason composes the unchanged body reason and decode outcome":
    let r = llbcFunctionToCanonical(signatureStageFixture(), "synth::parse_line_col")
    let bodyReason = "out-of-scope subject grammar -- fail-closed UNKNOWN " &
      "(not verified, not an internal error): " & r.reason
    let composed = signatureStageReason(bodyReason, "result == msg",
      r.sigParams, r.sigRetType)
    check composed.startsWith("out-of-subset grammar (fail-closed): signature-stage spec-decode attempt: ")
    check composed.contains("signature admitted (1 param[s], return adt core::option::Option<(usize, usize)>)")
    check composed.contains("spec 'post' NOT expressible in the closed grammar: ")
    check composed.contains("incompatible sorts")
    check composed.contains("body: " & bodyReason)
    let okComposed = signatureStageReason(bodyReason, "msg == msg",
      r.sigParams, r.sigRetType)
    check okComposed.contains("spec 'post' decoded (sort bool, prop)")

suite "issue #1725 - rust lane target selection (mode-bound, no batch fallback)":

  let paths = llbcFunDeclNamePaths(parseJson(readFile(ImplFixturePath)))
  let batch = @["axiom_impl_probe::m1::Dog::speak",
                "axiom_impl_probe::free_add_u8"]

  test "batch request (none) binds the declared manifest verbatim":
    let r = resolveRustLaneTargets(none(string), batch, paths)
    check r.isOk
    let sel = r.get()
    check selectionKind(sel) == rltsBatch
    check batchTargets(sel) == batch
    check singleTarget(sel) == ""

  test "empty declared manifest is not representable as a batch selection":
    let r = resolveRustLaneTargets(none(string), @[], paths)
    check r.isErr
    check r.error.kind == rlteEmptyBatch
    check rustLaneTargetRefusalMessage(r.error,
      "state/data/verification_scope.lock").contains(
        "batch mode (no --target) requires a non-empty declared rust_targets " &
        "manifest (fail-closed): state/data/verification_scope.lock declares no batch targets")

  test "explicit empty target is an INVALID_INPUT-class refusal, not batch":
    let r = resolveRustLaneTargets(some(""), batch, paths)
    check r.isErr
    check r.error.kind == rlteEmptyTarget
    check rustLaneTargetRefusalMessage(r.error).contains(
      "--target requires a non-empty symbol name")

  test "single request resolves exactly the requested declaration (never batchSymbols)":
    let exact = resolveRustLaneTargets(some("axiom_impl_probe::m1::Dog::speak"),
      batch, paths)
    check exact.isOk
    check selectionKind(exact.get()) == rltsSingle
    check singleTarget(exact.get()) == "axiom_impl_probe::m1::Dog::speak"
    check batchTargets(exact.get()).len == 0
    let alias = resolveRustLaneTargets(some("axiom_impl_probe::m1::<impl>::speak"),
      batch, paths)
    check alias.isOk
    check selectionKind(alias.get()) == rltsSingle
    check singleTarget(alias.get()) == "axiom_impl_probe::m1::Dog::speak"
    let bare = resolveRustLaneTargets(some("free_add_u8"), batch, paths)
    check bare.isOk
    check selectionKind(bare.get()) == rltsSingle
    check singleTarget(bare.get()) == "axiom_impl_probe::free_add_u8"

  test "ambiguous request refuses with every candidate named":
    let r = resolveRustLaneTargets(some("speak"), batch, paths)
    check r.isErr
    check r.error.kind == rlteAmbiguous
    check r.error.candidates == @["axiom_impl_probe::m1::Dog::speak",
                                  "axiom_impl_probe::m2::Cat::speak"]
    check rustLaneTargetRefusalMessage(r.error).contains(
      "--target speak resolved to more than one extraction target (Ambiguous): " &
      "axiom_impl_probe::m1::Dog::speak, axiom_impl_probe::m2::Cat::speak. " &
      "The rust lane requires exactly one match.")

  test "NotFound refuses with the canonical wording regardless of the batch manifest":
    let manifests: seq[seq[string]] = @[@[], batch]
    for manifest in manifests:
      let r = resolveRustLaneTargets(some("no_such_decl"), manifest, paths)
      check r.isErr
      check r.error.kind == rlteNotFound
      check r.error.target == "no_such_decl"
      let msg = rustLaneTargetRefusalMessage(r.error)
      check msg.contains("--target no_such_decl resolved to no extraction targets (NotFound or Ambiguous)")
      check msg.contains("Refusing an implicit verification run on an unresolved target.")

  test "workspace hint is pure diagnostic text":
    check rustLaneWorkspaceHint("[workspace]\nmembers = [\"m\"]\n").contains(
      "The subject root declares a [workspace] table")
    check rustLaneWorkspaceHint("[workspace]\n").contains("issue #1292")
    check rustLaneWorkspaceHint("[workspace.dependencies]\n").len > 0
    check rustLaneWorkspaceHint("[package]\nname = \"x\"\n") == ""
    check rustLaneWorkspaceHint("") == ""



# ─── issue #1731: typed read-only field projection (v2.21) ─────────────────

proc fieldReadDoc(fieldIdx = 1; nested = false; fieldScalar = "U64";
                  mutability = "Shared"; stepKind = "Field";
                  variantFirst = false; ownerKind = "Struct";
                  positional = false; genericOwner = false;
                  resultMismatch = false; multiField = false;
                  ownerAdtId = 0): JsonNode =
  ## Synthetic LLBC for the measured rustls accessor shape
  ##   Assign _0 <- Use(Copy Projection(Projection(Local self, Deref),
  ##                                    Field [null, k]))
  ## against a typed owner struct in `type_decls` (fields head: u64,
  ## processed: <fieldScalar>, discard: u64).
  let structRef = opaqueTypeValue(50, adtPayload(ownerAdtId, @[], newJNull()))
  let recvRef = opaqueTypeValue(51, %*{
    "Ref": [newJNull(), structRef, mutability]})
  let fieldTy =
    if fieldScalar == "Bool": opaqueTypeValue(52, %*{"Scalar": "Bool"})
    else: opaqueTypeValue(52, unsignedScalarPayload(fieldScalar))
  let otherTy = opaqueTypeValue(54,
    if fieldScalar == "Bool": unsignedScalarPayload("U64")
    else: %*{"Scalar": "Bool"})
  var place = %*{"kind": {"Local": 1}, "ty": recvRef}
  place = %*{"kind": {"Projection": [place, "Deref"]}, "ty": structRef}
  if nested:
    # a Field step over the struct before the outer Field (nested chain)
    place = %*{"kind": {"Projection": [place, %*{"Field": [newJNull(), 0]}]},
               "ty": structRef}
  if stepKind == "Field":
    let first = if variantFirst: %*1 else: newJNull()
    place = %*{"kind": {"Projection": [place,
      %*{"Field": [first, fieldIdx]}]}, "ty": fieldTy}
  elif stepKind == "Index":
    place = %*{"kind": {"Projection": [place, "Index"]}, "ty": fieldTy}
  if resultMismatch:
    # the place claims a different result sort than the declared field sort
    place["ty"] = otherTy
  let stmts = %*[
    {"kind": {"StorageLive": 0}},
    {"kind": {"Assign": [
      {"kind": {"Local": 0}, "ty": fieldTy},
      {"Use": [{"Copy": place}, "Yes"]}]}},
    {"kind": "Return"}
  ]
  let fieldTyRef = if resultMismatch: otherTy else: fieldTy
  var doc = parseJson(AddFixture)
  var f0: seq[JsonNode] = @[
    %*{"name": "head", "is_positional": false,
       "ty": opaqueTypeValue(55, unsignedScalarPayload("U64"))}
  ]
  if multiField:
    f0.add %*{"name": "processed", "is_positional": false, "ty": fieldTy}
    f0.add %*{"name": "discard", "is_positional": false,
              "ty": opaqueTypeValue(56, unsignedScalarPayload("U64"))}
  else:
    f0.add %*{"name": "processed", "is_positional": positional,
              "ty": fieldTy}
    f0.add %*{"name": "discard", "is_positional": false,
              "ty": opaqueTypeValue(56, unsignedScalarPayload("U64"))}
  let ownerName = if genericOwner: "State<T>" else: "State"
  var tdecls = %*[]
  for j in 0 ..< ownerAdtId:
    tdecls.add %*{
      "def_id": j,
      "item_meta": {"name": [
        {"Ident": ["synth", 0]}, {"Ident": ["Dummy" & $j, 0]}]},
      "generics": {"regions": [], "types": [], "const_generics": [],
                   "trait_clauses": []},
      "kind": {"Struct": [
        {"name": "x", "is_positional": false,
         "ty": opaqueTypeValue(70 + j, unsignedScalarPayload("U64"))}]}}
  tdecls.add %*{
    "def_id": ownerAdtId,
    "item_meta": {"name": [
      {"Ident": ["synth", 0]}, {"Ident": [ownerName, 0]}]},
    "generics": {"regions": [], "types": [], "const_generics": [],
                 "trait_clauses": []},
    "kind": {ownerKind: f0}}
  doc["translated"]["type_decls"] = tdecls
  doc["translated"]["fun_decls"] = %*[
    opaqueFunDecl("read_field", recvRef, fieldTyRef, "self", stmts)]
  doc

proc fieldReadOwnerPayload(genericOwner = false): JsonNode =
  ## The owner Adt payload with an optional generic type argument.
  let arg = %*{"Value": [60, {"Scalar": {"Integer": {"Unsigned": "U64"}}}]}
  let args = if genericOwner: @[arg] else: @[]
  adtPayload(0, args, newJNull())

proc fieldReadDocG(ownerGeneric = false): JsonNode =
  ## Owner struct referenced through a GENERIC Adt payload (generic owner
  ## negative control) while the struct declaration itself stays plain.
  let structRef = opaqueTypeValue(50, fieldReadOwnerPayload(ownerGeneric))
  let recvRef = opaqueTypeValue(51, %*{
    "Ref": [newJNull(), structRef, "Shared"]})
  let fieldTy = opaqueTypeValue(52, unsignedScalarPayload("U64"))
  var place = %*{"kind": {"Local": 1}, "ty": recvRef}
  place = %*{"kind": {"Projection": [place, "Deref"]}, "ty": structRef}
  place = %*{"kind": {"Projection": [place,
    %*{"Field": [newJNull(), 1]}]}, "ty": fieldTy}
  let stmts = %*[
    {"kind": {"StorageLive": 0}},
    {"kind": {"Assign": [
      {"kind": {"Local": 0}, "ty": fieldTy},
      {"Use": [{"Copy": place}, "Yes"]}]}},
    {"kind": "Return"}
  ]
  var doc = parseJson(AddFixture)
  doc["translated"]["type_decls"] = %*[
    {"def_id": 0, "item_meta": {"name": [
      {"Ident": ["synth", 0]}, {"Ident": ["State", 0]}]},
     "generics": {"regions": [], "types": [], "const_generics": [],
                  "trait_clauses": []},
     "kind": {"Struct": [
       {"name": "head", "is_positional": false,
        "ty": opaqueTypeValue(55, unsignedScalarPayload("U64"))},
       {"name": "processed", "is_positional": false, "ty": fieldTy}
     ]}}
  ]
  doc["translated"]["fun_decls"] = %*[
    opaqueFunDecl("read_field", recvRef, fieldTy, "self", stmts)]
  doc

suite "issue #1731 - typed read-only field projection (v2.21)":

  test "straight-line &State field read canonicalizes to the structured typed selector":
    let r = llbcFunctionToCanonical(fieldReadDoc(), "synth::read_field")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.params.len == 1
    check r.canonical.params[0].ty.kind == rtyRef
    check r.canonical.params[0].ty.typeTag == "&synth::State"
    check r.canonical.retType.kind == rtyInt
    check r.canonical.retType.widthBits == 64
    check r.canonical.body.len == 3
    check r.canonical.body[1].kind == rskAssign
    let rv = r.canonical.body[1].rvalue
    check rv.kind == rrvFieldRead
    check rv.fieldReadOperand.kind == ropCopy
    check rv.fieldReadOperand.place == "self"
    # structured identity derived from the LLBC type tables
    let id = rv.fieldReadIdentity
    check id.ownerType.kind == rtyAdt
    check id.ownerType.widthBits == 64
    check id.ownerType.signedness == rsgUnsigned
    check id.ownerType.typeTag == "synth::State"
    check id.receiverType.kind == rtyRef
    check id.receiverType.widthBits == 64
    check id.receiverType.signedness == rsgUnsigned
    check id.receiverType.typeTag == "&synth::State"
    check id.ownerAdtId == 0
    check id.fieldName == "processed"
    check id.fieldPath == @[1]
    check id.fieldType.kind == rtyInt
    check id.fieldType.widthBits == 64
    check id.fieldType.signedness == rsgUnsigned
    check id.fieldType.typeTag == ""
    check rv.fieldReadRetType.kind == rtyInt
    check rv.fieldReadRetType.widthBits == 64
    check rv.fieldReadRetType.signedness == rsgUnsigned
    check rustFieldSelectorOwnerSupported(id.ownerType.typeTag)
    check rustFieldSelectorFieldSupported(id.fieldName)
    check rustFieldSelectorKeySupported(
      rustFieldSelectorKey(id.ownerType.typeTag, id.fieldName))
    # wire round-trip keeps every structured identity component
    check rwFieldReadStructured == 0x55'u8
    check rwFieldRead == 0x54'u8
    check rwFieldReadStructured != rwFieldRead
    let w = serializeCanonicalWire(r.canonical)
    check w.ok
    let decoded = deserializeCanonicalWire(w.bytes)
    check decoded.ok
    check validateRustCanonical(decoded.canonical) == rceNone
    let did = decoded.canonical.body[1].rvalue.fieldReadIdentity
    check decoded.canonical.body[1].rvalue.kind == rrvFieldRead
    check did.ownerType.kind == rtyAdt
    check did.ownerType.typeTag == "synth::State"
    check did.receiverType.kind == rtyRef
    check did.receiverType.typeTag == "&synth::State"
    check did.ownerAdtId == 0
    check did.fieldName == "processed"
    check did.fieldPath == @[1]
    check did.fieldType.kind == rtyInt
    check did.fieldType.widthBits == 64
    check decoded.canonical.body[1].rvalue.fieldReadRetType.kind == rtyInt
    # Nim-leg IR image: the typed selector application over the receiver
    let ir = rustCanonicalToIr(r.canonical)
    check ir.ok
    check ir.body.kind == irCall
    check ir.body.callName == "fieldSel|synth::State|processed"
    check ir.body.callArgs.len == 1
    check ir.body.callArgs[0].kind == irVar
    check ir.body.callArgs[0].varName == "self"
    # text spec selector `self.processed` matches the admitted body-read identity
    let env = @[(name: "self", ty: r.canonical.params[0].ty)]
    let admitted = specAdmittedFieldReads(r.canonical)
    check admitted.len == 1
    check admitted[0].receiver == "self"
    check admitted[0].identity.ownerAdtId == 0
    check admitted[0].identity.fieldName == "processed"
    check admitted[0].identity.fieldPath == @[1]
    let term = parseClosedSpecPost("self.processed", env,
      r.canonical.retType, admitted)
    check term.ok
    check term.sort.kind == rtyInt
    check term.sort.widthBits == 64
    check not term.isProp
    let spec = parseClosedSpecPost("result == self.processed", env,
      r.canonical.retType, admitted)
    check spec.ok
    check spec.expr.kind == irBinOp
    check spec.expr.binRhs.kind == irCall
    check spec.expr.binRhs.callName == "fieldSel|synth::State|processed"
    check spec.expr.binRhs.callArgs.len == 1
    check spec.expr.binRhs.callArgs[0].kind == irVar
    check spec.expr.binRhs.callArgs[0].varName == "self"
    # the legacy field(self, processed) term requires the same admission
    let legacyNoAdmit = parseClosedSpecPost(
      "result == field(self, processed)", env, r.canonical.retType)
    check not legacyNoAdmit.ok
    check legacyNoAdmit.reason.contains("does not match any admitted body-read identity")
    let legacy = parseClosedSpecPost("result == field(self, processed)", env,
      r.canonical.retType, admitted)
    check legacy.ok
    check legacy.expr.kind == irBinOp
    check legacy.expr.binRhs.kind == irCall
    check legacy.expr.binRhs.callName == "fieldSel|synth::State|processed"
    # renderer: the selector key is bound as an explicit Int -> Int function
    let rendered = renderRustObligationLean(r.canonical, "0".repeat(64),
      spec.expr)
    check rendered.ok
    check rendered.leanSource.contains(
      "def read_field : (Int → Int) → Int → Int :=")
    check rendered.leanSource.contains(
      "fun fieldSel_synth__State_processed self => " &
      "(fieldSel_synth__State_processed self)")
    check rendered.leanSource.contains(
      "∀ (fieldSel_synth__State_processed : Int → Int) (self : Int), ")
    check rendered.leanSource.contains(
      "intro fieldSel_synth__State_processed self")
    check rendered.leanSource.contains(
      "((read_field fieldSel_synth__State_processed self) = " &
      "(fieldSel_synth__State_processed self))")
    check rustTemplateSkeleton(rendered.leanSource) ==
      "def;fun;thm;prop;intro;unfold;omega"
    check rendered.templateHash in rustBoundedTemplateFamilyHashes()
    check rustPropositionFromSource(rendered.leanSource) ==
      rendered.proposition
    let renderedLegacy = renderRustObligationLean(r.canonical, "0".repeat(64),
      legacy.expr)
    check renderedLegacy.ok
    check renderedLegacy.leanSource == rendered.leanSource

  test "owner type_decls index, path and declared field type are real LLBC identity":
    let r = llbcFunctionToCanonical(
      fieldReadDoc(ownerAdtId = 1, multiField = true), "synth::read_field")
    check r.ok
    check validateRustCanonical(r.canonical) == rceNone
    let id = r.canonical.body[1].rvalue.fieldReadIdentity
    check id.ownerAdtId == 1
    check id.ownerType.kind == rtyAdt
    check id.ownerType.typeTag == "synth::State"
    check id.receiverType.kind == rtyRef
    check id.receiverType.typeTag == "&synth::State"
    check id.fieldName == "processed"
    check id.fieldPath == @[1]
    check id.fieldType.kind == rtyInt
    check id.fieldType.widthBits == 64
    let w = serializeCanonicalWire(r.canonical)
    check w.ok
    let decoded = deserializeCanonicalWire(w.bytes)
    check decoded.ok
    check decoded.canonical.body[1].rvalue.fieldReadIdentity.ownerAdtId == 1
    check decoded.canonical.body[1].rvalue.fieldReadIdentity.fieldPath == @[1]
    # def_id != type_decls index (Q11 pin violated) fails closed
    let q11 = fieldReadDoc(ownerAdtId = 1, multiField = true)
    q11["translated"]["type_decls"].elems[1]["def_id"] = %*0
    let q11R = llbcFunctionToCanonical(q11, "synth::read_field")
    check not q11R.ok
    check q11R.reason.contains("Q11 pin violated")

  test "bool field read keeps the closed family shape and typed bool selector sort":
    let r = llbcFunctionToCanonical(
      fieldReadDoc(fieldScalar = "Bool"), "synth::read_field")
    check r.ok
    check validateRustCanonical(r.canonical) == rceNone
    let rv = r.canonical.body[1].rvalue
    check rv.fieldReadIdentity.fieldName == "processed"
    check rv.fieldReadIdentity.fieldType.kind == rtyBool
    check rv.fieldReadIdentity.fieldType.widthBits == 1
    check rv.fieldReadRetType.kind == rtyBool
    let ir = rustCanonicalToIr(r.canonical)
    check ir.ok
    check ir.body.callName == "fieldSel|synth::State|processed"
    let env = @[(name: "self", ty: r.canonical.params[0].ty)]
    let admitted = specAdmittedFieldReads(r.canonical)
    let term = parseClosedSpecPost("self.processed", env,
      r.canonical.retType, admitted)
    check term.ok
    check term.sort.kind == rtyBool
    check not term.isProp
    let spec = parseClosedSpecPost("result == self.processed", env,
      r.canonical.retType, admitted)
    check spec.ok
    check spec.expr.kind == irBinOp
    check spec.expr.binRhs.kind == irCall
    check spec.expr.binRhs.callName == "fieldSel|synth::State|processed"
    let rendered = renderRustObligationLean(r.canonical, "0".repeat(64),
      spec.expr)
    check rendered.ok
    check rustTemplateSkeleton(rendered.leanSource) ==
      "def;fun;thm;prop;intro;unfold;omega"
    check rustTemplateInFamily(rendered.leanSource)

  test "multiple named fields keep independent selector identities":
    let r = llbcFunctionToCanonical(fieldReadDoc(multiField = true),
      "synth::read_field")
    check r.ok
    check r.canonical.body[1].rvalue.kind == rrvFieldRead
    check r.canonical.body[1].rvalue.fieldReadIdentity.fieldPath == @[1]
    check r.canonical.body[1].rvalue.fieldReadIdentity.fieldName == "processed"
    check r.canonical.body[1].rvalue.fieldReadIdentity.ownerType.typeTag ==
      "synth::State"
    # field index 0 in the same owner is a DISTINCT typed identity
    var other = r.canonical
    other.body[1].rvalue.fieldReadIdentity.fieldName = "head"
    other.body[1].rvalue.fieldReadIdentity.fieldPath = @[0]
    check validateRustCanonical(other) == rceNone
    let irA = rustCanonicalToIr(r.canonical)
    let irB = rustCanonicalToIr(other)
    check irA.ok and irB.ok
    check irA.body.callName == "fieldSel|synth::State|processed"
    check irB.body.callName == "fieldSel|synth::State|head"
    check irA.body.callName != irB.body.callName

  test "selector-key grammar and structured canonical validation fail closed":
    check not rustFieldSelectorOwnerSupported("")
    check not rustFieldSelectorOwnerSupported("State")
    check not rustFieldSelectorOwnerSupported("synth::")
    check not rustFieldSelectorOwnerSupported("synth::1State")
    check not rustFieldSelectorOwnerSupported("synth::State|bad")
    check not rustFieldSelectorFieldSupported("")
    check not rustFieldSelectorFieldSupported("1processed")
    check not rustFieldSelectorFieldSupported("processed bad")
    check not rustFieldSelectorKeySupported("fieldSel|synth::State")
    check not rustFieldSelectorKeySupported("fieldSel|State|processed")
    check not rustFieldSelectorKeySupported("fieldSel|synth::State|")
    check not rustFieldSelectorKeySupported("fieldSel|synth::State|a|b")
    check rustFieldSelectorKeySupported("fieldSel|synth::State|processed")
    let r = llbcFunctionToCanonical(fieldReadDoc(), "synth::read_field")
    check r.ok
    # owner / receiver type identity checks
    var bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.ownerType = rustAdtType("State")
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.ownerType = rustRefType("&synth::State")
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.ownerType.typeTag = "synth::Other"
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.receiverType = rustAdtType("synth::State")
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.receiverType =
      rustRefType("&mut synth::State")
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.receiverType.typeTag = "&synth::Other"
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    # type_decls id cap
    bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.ownerAdtId = -1
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.ownerAdtId = 1_000_001
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    # field name / layout path / path depth caps
    bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.fieldName = "pro-cessed"
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.fieldPath = @[64]
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.fieldPath = @[-1]
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.fieldPath = @[1, 0]
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    # declared field type / result sort agreement
    bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.fieldType = rustRefType("&synth::State")
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.body[1].rvalue.fieldReadIdentity.fieldType = rustBoolType()
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.body[1].rvalue.fieldReadRetType = rustRefType("&synth::State")
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.body[1].rvalue.fieldReadRetType = rustBoolType()
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.body[1].rvalue.fieldReadOperand = RustOperand(kind: ropConstant,
      value: 0, ty: rustU64Type())
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    # receiver parameter declared type must carry the identity receiver tag
    bad = r.canonical
    bad.params[0].ty = rustRefType("&synth::Other")
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    bad = r.canonical
    bad.params[0].ty = rustAdtType("synth::State")
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    # IR derivation refuses a mismatched identity as well
    var mism = r.canonical
    mism.body[1].rvalue.fieldReadIdentity.ownerType.typeTag = "synth::Other"
    check validateRustCanonical(mism) == rceUnsupportedGrammar
    let ir = rustCanonicalToIr(mism)
    check not ir.ok

  test "producer negative controls: &mut, Index, nested chain, variant downcast, owner":
    let mutR = llbcFunctionToCanonical(
      fieldReadDoc(mutability = "Mut"), "synth::read_field")
    check not mutR.ok
    check mutR.error == rceUnsupportedGrammar
    check mutR.reason.contains("mutable reference &mut")
    let idxR = llbcFunctionToCanonical(
      fieldReadDoc(stepKind = "Index"), "synth::read_field")
    check not idxR.ok
    check idxR.error == rceUnsupportedGrammar
    check idxR.reason.contains("(Deref + Field only)")
    let varR = llbcFunctionToCanonical(
      fieldReadDoc(variantFirst = true), "synth::read_field")
    check not varR.ok
    check varR.error == rceUnsupportedGrammar
    check varR.reason.contains("variant downcast Field")
    let clear = llbcFunctionToCanonical(
      fieldReadDoc(fieldIdx = 64, multiField = true), "synth::read_field")
    check not clear.ok
    check clear.error == rceUnsupportedGrammar
    check clear.reason.contains("over the closed cap 63")
    let nestedR = llbcFunctionToCanonical(
      fieldReadDoc(nested = true), "synth::read_field")
    check not nestedR.ok
    check nestedR.error == rceUnsupportedGrammar
    check nestedR.reason.contains("base projection 'Field' (Deref only)")
    let posR = llbcFunctionToCanonical(
      fieldReadDoc(positional = true), "synth::read_field")
    check not posR.ok
    check posR.error == rceUnsupportedGrammar
    check posR.reason.contains("positional or unnamed struct field")
    let genR = llbcFunctionToCanonical(
      fieldReadDocG(ownerGeneric = true), "synth::read_field")
    check not genR.ok
    check genR.error == rceUnsupportedGrammar
    check genR.reason.contains("generic Adt owner")
    let misR = llbcFunctionToCanonical(
      fieldReadDoc(resultMismatch = true), "synth::read_field")
    check not misR.ok
    check misR.error == rceUnsupportedGrammar
    check misR.reason.contains("does not match the declared struct field type")
    let offR = llbcFunctionToCanonical(
      fieldReadDoc(fieldIdx = 5), "synth::read_field")
    check not offR.ok
    check offR.error == rceUnsupportedGrammar
    check offR.reason.contains("outside the owner struct field count")
    # a non-struct owner (the enum-tag type) fails closed
    let base = fieldReadDoc()
    let td = base["translated"]["type_decls"].elems[0]
    td["kind"] = %*{"Enum": []}
    let enumR = llbcFunctionToCanonical(base, "synth::read_field")
    check not enumR.ok
    check enumR.error == rceUnsupportedGrammar
    check enumR.reason.contains("plain structs only")
    # a field write (destination place is a Projection) stays refused
    let baseW = fieldReadDoc()
    let fd = baseW["translated"]["fun_decls"].elems[0]
    let stmts = fd["body"]["Structured"]["body"]["statements"]
    let assignNode = stmts.elems[1]["kind"]["Assign"]
    let place = assignNode.elems[1]["Use"].elems[0]["Copy"]["kind"]
    assignNode.elems[0] = %*{"kind": place, "ty": fd["signature"]["output"]}
    let wr = llbcFunctionToCanonical(baseW, "synth::read_field")
    check not wr.ok
    check wr.error == rceUnsupportedGrammar
    check wr.reason.contains("place kind 'Projection'")

  test "spec selector self.<field> / self.<a>.<b> is admitted only against body identities":
    let r = llbcFunctionToCanonical(fieldReadDoc(), "synth::read_field")
    check r.ok
    let env = @[(name: "self", ty: r.canonical.params[0].ty)]
    let admitted = specAdmittedFieldReads(r.canonical)
    let okSpec = parseClosedSpecPost("result == self.processed", env,
      r.canonical.retType, admitted)
    check okSpec.ok
    check okSpec.sort.kind == rtyBool
    check okSpec.expr.kind == irBinOp
    check okSpec.expr.binRhs.kind == irCall
    check okSpec.expr.binRhs.callName == "fieldSel|synth::State|processed"
    check okSpec.expr.binRhs.callArgs.len == 1
    check okSpec.expr.binRhs.callArgs[0].kind == irVar
    check okSpec.expr.binRhs.callArgs[0].varName == "self"
    let term = parseClosedSpecPost("self.processed", env,
      r.canonical.retType, admitted)
    check term.ok
    check term.sort.kind == rtyInt
    check term.sort.widthBits == 64
    check not term.isProp
    # no admitted body identity -> parse-time rejection (no looser input)
    let noAdmit = parseClosedSpecPost("result == self.processed", env,
      r.canonical.retType)
    check not noAdmit.ok
    check noAdmit.reason.contains("does not match any admitted body-read identity")
    let legacyNoAdmit = parseClosedSpecPost("result == field(self, processed)",
      env, r.canonical.retType)
    check not legacyNoAdmit.ok
    check legacyNoAdmit.reason.contains("does not match any admitted body-read identity")
    # wrong field names are parse-time rejected (not just kernel-declined)
    for wrong in ["self.head", "self.read_seq", "self.device"]:
      let p = parseClosedSpecPost("result == " & wrong, env,
        r.canonical.retType, admitted)
      check not p.ok
      check p.reason.contains("does not match any admitted body-read identity")
    let envDevice = env & @[(name: "device", ty: rustU64Type())]
    let deviceSpec = parseClosedSpecPost("device == self.read_seq", envDevice,
      r.canonical.retType, admitted)
    check not deviceSpec.ok
    check deviceSpec.reason.contains("does not match any admitted body-read identity")
    # tag mismatch: receiver env tag differs from admitted body-read identity
    let otherEnv = @[(name: "self", ty: rustRefType("&synth::Other"))]
    let tagMismatch = parseClosedSpecPost("result == self.processed", otherEnv,
      r.canonical.retType, admitted)
    check not tagMismatch.ok
    check tagMismatch.reason.contains("does not match any admitted body-read identity")
    # &mut receiver and value receiver fail closed
    let mutEnv = @[(name: "self", ty: rustRefType("&mut synth::State"))]
    let mutSpec = parseClosedSpecPost("result == self.processed", mutEnv,
      r.canonical.retType, admitted)
    check not mutSpec.ok
    check mutSpec.reason.contains("shared reference &Owner")
    let valEnv = @[(name: "self", ty: rustAdtType("synth::State"))]
    let valSpec = parseClosedSpecPost("result == self.processed", valEnv,
      r.canonical.retType, admitted)
    check not valSpec.ok
    check valSpec.reason.contains("shared reference &Owner")
    # non-parameter receiver
    let nonParam = parseClosedSpecPost("result == other.processed", env,
      r.canonical.retType, admitted)
    check not nonParam.ok
    check nonParam.reason.contains("not a declared subject parameter")
    # two-segment nested selector parses as the closed grammar but fails the
    # single-step body-read path cap; deeper paths fail the closed grammar
    let nested = parseClosedSpecPost("result == self.a.b", env,
      r.canonical.retType, admitted)
    check not nested.ok
    check nested.reason.contains("single-step")
    let tooDeep = parseClosedSpecPost("result == self.a.b.c", env,
      r.canonical.retType, admitted)
    check not tooDeep.ok
    check tooDeep.reason.contains("at most two segments")
    let dangling = parseClosedSpecPost("result == self.", env,
      r.canonical.retType, admitted)
    check not dangling.ok
    let badSeg = parseClosedSpecPost("result == self.1processed", env,
      r.canonical.retType, admitted)
    check not badSeg.ok
    # index/path/type mismatches in the admitted identity fail closed
    var badIdx = admitted
    badIdx[0].identity.fieldPath = @[64]
    let idxSpec = parseClosedSpecPost("result == self.processed", env,
      r.canonical.retType, badIdx)
    check not idxSpec.ok
    check idxSpec.reason.contains("does not match any admitted body-read identity")
    var badPath = admitted
    badPath[0].identity.fieldPath = @[0, 1]
    let pathSpec = parseClosedSpecPost("result == self.processed", env,
      r.canonical.retType, badPath)
    check not pathSpec.ok
    var badType = admitted
    badType[0].identity.fieldType = rustBoolType()
    let typeSpec = parseClosedSpecPost("result == self.processed", env,
      r.canonical.retType, badType)
    check not typeSpec.ok
    # conflicting admitted identities for the same selector fail closed
    var conflicting = admitted & admitted
    conflicting[1].identity.ownerAdtId = 1
    let ambSpec = parseClosedSpecPost("result == self.processed", env,
      r.canonical.retType, conflicting)
    check not ambSpec.ok
    check ambSpec.reason.contains("conflicting admitted body-read identities")
    # the legacy field(...) term keeps its named refusal boundaries
    let nonParamF = parseClosedSpecPost("result == field(other, processed)", env,
      r.canonical.retType, admitted)
    check not nonParamF.ok
    check nonParamF.reason.contains("not a declared subject parameter")
    let nonSharedF = parseClosedSpecPost("result == field(x, processed)",
      @[(name: "x", ty: rustU64Type())], r.canonical.retType, admitted)
    check not nonSharedF.ok
    check nonSharedF.reason.contains("shared reference &Owner")
    let mutParamF = parseClosedSpecPost("result == field(x, processed)",
      @[(name: "x", ty: rustRefType("&mut synth::State"))],
      r.canonical.retType, admitted)
    check not mutParamF.ok
    check mutParamF.reason.contains("shared reference &Owner")
    let badField = parseClosedSpecPost("result == field(self, 1processed)", env,
      r.canonical.retType, admitted)
    check not badField.ok
    let missingComma = parseClosedSpecPost("result == field(self processed)", env,
      r.canonical.retType, admitted)
    check not missingComma.ok
    check missingComma.reason.contains("expected ','")
    let missingClose = parseClosedSpecPost("result == field(self, processed",
      env, r.canonical.retType, admitted)
    check not missingClose.ok
    check missingClose.reason.contains("expected ')'")
    let bare = parseClosedSpecPost("result == field", env,
      r.canonical.retType, admitted)
    check not bare.ok

  test "typed field-selector canonical agrees on BOTH INV-4 differential legs":
    check lakePresent
    check leanExtractorBuilt
    if lakePresent and leanExtractorBuilt:
      for scalar in ["U64", "Bool"]:
        let r = llbcFunctionToCanonical(
          fieldReadDoc(fieldScalar = scalar), "synth::read_field")
        check r.ok
        let verdict = runRustExtractionAgreement(r.canonical,
          projectRoot = RepoRoot)
        check verdict.verdict == eaAgree
        check verdict.nimDigest.len == 64
        check verdict.nimDigest == verdict.leanDigest
      # negative controls: a selector/identity outside the closed grammar is
      # refused by the Nim leg (INV-4 legs agree on the refusal boundary)
      let r0 = llbcFunctionToCanonical(fieldReadDoc(), "synth::read_field")
      check r0.ok
      var bad = r0.canonical
      bad.body[1].rvalue.fieldReadIdentity.fieldName = "bad-field"
      let irBad = rustCanonicalToIr(bad)
      check not irBad.ok
      var badPath = r0.canonical
      badPath.body[1].rvalue.fieldReadIdentity.fieldPath = @[1, 0]
      check validateRustCanonical(badPath) == rceUnsupportedGrammar

# --- Suite: v2.24 fixed-array parameter type admission (issue #1784) ---
#
# Inline LLBC fixture: one function whose single parameter is a fixed-size
# array [u8; 16] (the measured charon 0.1.281 TyKind::Array(elem, len,
# sized) payload shape) and whose body is a trivial constant return, so the
# slice tests the SIGNATURE-GATE admission without needing body element
# semantics (those land in the element-reads slice of issue #1784).

const ArrayParamFixture = """{"charon_version":"0.1.281","has_errors":false,"translated":{"crate_name":"synth","files":[{"id":0,"name":{"Local":"src/synth.rs"},"crate_name":"synth","contents":"fn synth_array_type_source() -> [u8; 16] { [7] }\nfn synth_array_param(bytes: [u8; 16]) -> u8 { 7 }\n"}],"fun_decls":[{"item_meta":{"name":[{"Ident":["synth",0]},{"Ident":["synth_array_type_source",0]}],"span":{"Untagged":{"data":{"file_id":0,"beg":{"line":1,"col":0},"end":{"line":1,"col":40},"generated_from_span":null}}},"has_errors":false},"signature":{"is_unsafe":false,"abi":"Rust","is_variadic":false,"inputs":[{"Deduplicated":21}],"output":{"Value":[5,{"Array":[{"Deduplicated":21},{"Deduplicated":16},{"Deduplicated":8}]}]},"generics":{"regions":[],"types":[],"const_generics":[],"trait_clauses":[],"regions_outlive":[],"types_outlive":[],"trait_type_constraints":[]}},"body":{"Structured":{"locals":{"arg_count":1,"locals":[{"index":0,"name":null,"ty":{"Deduplicated":21}},{"index":1,"name":"x","ty":{"Deduplicated":21}}]},"body":{"statements":[{"kind":"Return"}]},"comments":[]}}},{"item_meta":{"name":[{"Ident":["synth",0]},{"Ident":["synth_array_param",0]}],"span":{"Untagged":{"data":{"file_id":0,"beg":{"line":1,"col":0},"end":{"line":1,"col":40},"generated_from_span":null}}},"has_errors":false},"signature":{"is_unsafe":false,"abi":"Rust","is_variadic":false,"inputs":[{"Deduplicated":5}],"output":{"Deduplicated":21},"generics":{"regions":[],"types":[],"const_generics":[],"trait_clauses":[],"regions_outlive":[],"types_outlive":[],"trait_type_constraints":[]}},"body":{"Structured":{"locals":{"arg_count":1,"locals":[{"index":0,"name":null,"ty":{"Deduplicated":21}},{"index":1,"name":"bytes","ty":{"Deduplicated":5}}]},"body":{"statements":[{"kind":{"StorageLive":0}},{"kind":{"Assign":[{"kind":{"Local":0},"ty":{"Deduplicated":21}},{"Use":[{"Const":{"Value":[40,[{"Integer":{"Unsigned":["U8","7"]}},{"Deduplicated":21}]]}},"Yes"]}]}},{"kind":"Return"}]},"comments":[]}}}],"type_decls":[{"def_id":0,"layout":[{"value":{"size":{"chosen":{"Value":[27,{"Constant":{"Value":[16,[{"Integer":{"Unsigned":["Usize","16"]}},{"Deduplicated":7}]]}}]}}}}]},{"def_id":1,"kind":{"Alias":{"Value":[21,{"Scalar":{"Integer":{"Unsigned":"U8"}}}]}}},{"def_id":2,"kind":{"Alias":{"Value":[7,{"Scalar":{"Integer":{"Unsigned":"Usize"}}}]}}},{"def_id":3,"kind":{"Struct":[{"ty":{"Value":[8,{"kind":{"BuiltinOrAuto":{"builtin_data":"Sized","parent_trait_refs":[{"Value":[9,{"kind":{"BuiltinOrAuto":{"builtin_data":"MetaSized","parent_trait_refs":[],"types":[],"vtable":{"id":35,"generics":{"regions":[],"types":[{"Deduplicated":21}],"const_generics":[],"trait_refs":[]}}}},"trait_decl_ref":{"regions":[],"skip_binder":{"id":1,"generics":{"regions":[],"types":[{"Deduplicated":21}],"const_generics":[],"trait_refs":[]}}}}]}],"types":[],"vtable":null}},"trait_decl_ref":{"regions":[],"skip_binder":{"id":0,"generics":{"regions":[],"types":[{"Deduplicated":21}],"const_generics":[],"trait_refs":[]}}}}]}}]}}],"trait_decls":[{"def_id":0,"item_meta":{"name":[{"Ident":["core",0]},{"Ident":["marker",0]},{"Ident":["Sized",0]}],"has_errors":false}},{"def_id":1,"item_meta":{"name":[{"Ident":["core",0]},{"Ident":["marker",0]},{"Ident":["MetaSized",0]}],"has_errors":false}}]}}"""

func replaceOnceAscii(data: var seq[byte]; oldText, newText: string): bool =
  ## Replace one equal-length ASCII needle in a wire buffer. The negative
  ## control changes only a parameter name and preserves all wire offsets.
  if oldText.len == 0 or newText.len != oldText.len or
      data.len < oldText.len:
    return false
  for i in 0 .. data.len - oldText.len:
    var matches = true
    for j in 0 ..< oldText.len:
      if data[i + j] != byte(oldText[j]):
        matches = false
        break
    if matches:
      for j in 0 ..< newText.len:
        data[i + j] = byte(newText[j])
      return true
  false

suite "llbc_to_canonical - v2.24 fixed-array parameter type admission":

  test "inline [u8; 16] parameter admits with the SSOT tag spelling":
    let doc = parseJson(ArrayParamFixture)
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check r.ok
    check r.error == rceNone
    check validateRustCanonical(r.canonical) == rceNone
    check r.canonical.modulePath == "synth"
    check r.canonical.funcName == "synth_array_param"
    check r.canonical.params.len == 1
    check r.canonical.params[0].name == "bytes"
    let ty = r.canonical.params[0].ty
    check ty.kind == rtyArray
    check ty.typeTag == "[u8;16]"
    check ty.widthBits == 64
    check ty.signedness == rsgUnsigned
    check isSupportedRustType(ty)
    check r.canonical.retType.kind == rtyInt
    check r.canonical.retType.widthBits == 8
    check r.canonical.body[r.canonical.body.len - 1].kind == rskReturn

  test "rtyArray parameter flows into the wire codec round-trip":
    let doc = parseJson(ArrayParamFixture)
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check r.ok
    let wire = serializeCanonicalWire(r.canonical)
    check wire.ok
    let decoded = deserializeCanonicalWire(wire.bytes)
    check decoded.ok
    check validateRustCanonical(decoded.canonical) == rceNone
    check decoded.canonical.params[0].ty.kind == rtyArray
    check decoded.canonical.params[0].ty.typeTag == "[u8;16]"

  test "rtyArray tag grammar: SSOT parse accepts and rejects closed shapes":
    check rustArrayTagSupported("[u8;16]")
    check rustArrayTagSupported("[u32;4]")
    check rustArrayTagSupported("[bool;1]")
    check rustArrayTagSupported("[u64;1024]")
    check not rustArrayTagSupported("[u8;0]")
    check not rustArrayTagSupported("[u8;016]")
    check not rustArrayTagSupported("[i8;16]")
    check not rustArrayTagSupported("[f64;16]")
    check not rustArrayTagSupported("[u8;1025]")
    check not rustArrayTagSupported("u8;16")
    check not rustArrayTagSupported("[u8;16]x")

  test "hand-built rtyArray with a malformed tag fails validation":
    let badTy = RustType(kind: rtyArray, widthBits: 64,
      signedness: rsgUnsigned, typeTag: "not-an-array-tag")
    check not isSupportedRustType(badTy)
    let r = llbcFunctionToCanonical(parseJson(ArrayParamFixture),
      "synth_array_param")
    check r.ok
    var bad = r.canonical
    bad.params[0].ty = badTy
    check validateRustCanonical(bad) == rceUnsupportedGrammar

  test "rtyArray parameter agrees on BOTH INV-4 differential legs":
    check lakePresent
    check leanExtractorBuilt
    if lakePresent and leanExtractorBuilt:
      let r = llbcFunctionToCanonical(parseJson(ArrayParamFixture),
        "synth_array_param")
      check r.ok
      let verdict = runRustExtractionAgreement(r.canonical,
        projectRoot = RepoRoot)
      check verdict.verdict == eaAgree
      check verdict.nimDigest.len == 64
      check verdict.nimDigest == verdict.leanDigest

  test "duplicate parameter names are refused by both raw-wire decoders":
    let r = llbcFunctionToCanonical(parseJson(ArrayParamFixture),
      "synth_array_param")
    check r.ok
    var twoParams = r.canonical
    twoParams.params.add(RustParam(name: "other", ty: rustU8Type()))
    check validateRustCanonical(twoParams) == rceNone
    let wire = serializeCanonicalWire(twoParams)
    check wire.ok
    var duplicate = wire.bytes
    check replaceOnceAscii(duplicate, "other", "bytes")
    let decoded = deserializeCanonicalWire(duplicate)
    check not decoded.ok
    check decoded.error == rweMalformed
    check lakePresent
    check leanExtractorBuilt
    if lakePresent and leanExtractorBuilt:
      let lean = runRustReferenceExtractorOnWire(duplicate,
        projectRoot = RepoRoot)
      check lean.exitCode == 1
      check lean.output.contains("RustReferenceExtractor: FAIL")

  test "array element f64 is refused (closed element set)":
    let doc = parseJson(ArrayParamFixture.replace(
      """{"Scalar":{"Integer":{"Unsigned":"U8"}}}""",
      """{"Scalar":{"Float":"F64"}}"""))
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("array element type outside the closed v2.24 set")

  test "array length 0 is refused (closed 1..cap range)":
    let doc = parseJson(ArrayParamFixture.replace(
      "\"Usize\",\"16\"", "\"Usize\",\"0\""))
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("array length 0 outside the closed v2.24 cap")

  test "array length above the closed cap is refused":
    let doc = parseJson(ArrayParamFixture.replace(
      "\"Usize\",\"16\"", "\"Usize\",\"1025\""))
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("array length 1025 outside the closed v2.24 cap")

  test "non-integer array length constant is refused":
    let doc = parseJson(ArrayParamFixture.replace(
      """{"Integer":{"Unsigned":["Usize","16"]}}""",
      """{"Bool":true}"""))
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("array length constant kind")

  test "non-Sized array trait bound is refused":
    let doc = parseJson(ArrayParamFixture.replace(
      "\"builtin_data\":\"Sized\"", "\"builtin_data\":\"Copy\""))
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("builtin trait 'Copy' outside the closed v2.24 set")

  test "nested array element type is refused (scalar elements only)":
    let nested = """{"Value":[21,{"Array":[
      {"Deduplicated":21},{"Deduplicated":16},{"Deduplicated":8}
    ]}]}"""
    let doc = parseJson(ArrayParamFixture.replace(
      """{"Value":[21,{"Scalar":{"Integer":{"Unsigned":"U8"}}}]}""",
      nested))
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("array type outside the closed signature-parameter set")

  test "array return type is refused outside the signature-parameter slice":
    let doc = parseJson(ArrayParamFixture.replace(
      """{"Deduplicated":21},"generics""",
      """{"Value":[5,{"Array":[{"Deduplicated":21},{"Deduplicated":16},{"Deduplicated":8}]}]},"generics"""))
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("array type outside the closed signature-parameter set")

  test "array parameter body use is refused before either body pipeline":
    let doc = parseJson(ArrayParamFixture.replace(
      """{"kind":{"Local":0},"ty":{"Deduplicated":21}}""",
      """{"kind":{"Local":1},"ty":{"Deduplicated":5}}"""))
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.sigAdmitted
    check r.reason.contains("array parameter body use outside")

  test "malformed Array payload with an extra element is refused":
    let doc = parseJson(ArrayParamFixture.replace(
      """{"Array":[{"Deduplicated":21}""",
      "{\"Array\":[{\"Deduplicated\":21},\"extra\""))
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("expected [elem, len, sized]")

  test "non-integer inline Value id is refused":
    let doc = parseJson(ArrayParamFixture.replace(
      "\"inputs\":[{\"Deduplicated\":5}]",
      "\"inputs\":[{\"Value\":[\"5\",{\"Scalar\":{\"Integer\":{\"Unsigned\":\"U8\"}}}]}]"))
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("malformed inline type reference")

  test "single-key trait payload is refused during intern resolution":
    let doc = parseJson(ArrayParamFixture.replace(
      "\"trait_decl_ref\":", "\"trait_decl_ref_extra\":"))
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("unresolved interned trait id 8")

  test "malformed trait_decl_ref shape is refused":
    let doc = parseJson(ArrayParamFixture.replace(
      "\"trait_decl_ref\":{\"regions\":",
      "\"trait_decl_ref\":{\"regions_extra\":"))
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("malformed trait_decl_ref")

  test "array operand use is refused by the Nim INV-4 leg":
    let r = llbcFunctionToCanonical(parseJson(ArrayParamFixture),
      "synth_array_param")
    check r.ok
    var bad = r.canonical
    bad.body[1].rvalue = RustRvalue(kind: rrvUse,
      operand: RustOperand(kind: ropCopy, place: "bytes"))
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    check not serializeCanonicalWire(bad).ok
    let irBad = rustCanonicalToIr(bad)
    check not irBad.ok
    check irBad.error.contains("canonical failed validation")

  test "hand-built canonical array parameter storage and destination are refused":
    let r = llbcFunctionToCanonical(parseJson(ArrayParamFixture),
      "synth_array_param")
    check r.ok
    var storage = r.canonical
    storage.body[0] = RustStmt(kind: rskStorageLive, place: "bytes")
    check validateRustCanonical(storage) == rceUnsupportedGrammar
    check not serializeCanonicalWire(storage).ok
    var destination = r.canonical
    destination.body[1].dest = "bytes"
    check validateRustCanonical(destination) == rceUnsupportedGrammar
    check not serializeCanonicalWire(destination).ok

  test "loop state cannot shadow an array parameter":
    let r = llbcFunctionToCanonical(parseJson(ArrayParamFixture),
      "synth_array_param")
    check r.ok
    let boolTrue = RustExpr(kind: rexOperand,
      operand: RustOperand(kind: ropConstant, value: 1, ty: rustBoolType()))
    let u8Zero = RustExpr(kind: rexOperand,
      operand: RustOperand(kind: ropConstant, value: 0, ty: rustU8Type()))
    let u8One = RustExpr(kind: rexOperand,
      operand: RustOperand(kind: ropConstant, value: 1, ty: rustU8Type()))
    var bad = r.canonical
    bad.body = @[
      RustStmt(kind: rskAssign, dest: bad.returnPlace,
        rvalue: RustRvalue(kind: rrvExpr,
          expr: RustExpr(kind: rexLoop, loopGuard: boolTrue,
            loopVars: @["bytes"], loopVarTys: @[rustU8Type()],
            loopInits: @[u8Zero], loopNext: @[u8One], loopResultIdx: 0))),
      RustStmt(kind: rskReturn)]
    check validateRustCanonical(bad) == rceUnsupportedGrammar
    check not serializeCanonicalWire(bad).ok
    check not rustCanonicalToIr(bad).ok

  test "malformed collapse tag sibling keys are refused before extraction":
    let placeDoc = parseJson(ArrayParamFixture)
    placeDoc["translated"]["fun_decls"][1]["body"]["Structured"]["body"]["statements"].elems[0]["kind"] =
      %*{"PlaceMention": {"kind": {"Local": 1, "extra": 0},
        "ty": {"Deduplicated": 5}}}
    let pr = llbcFunctionToCanonical(placeDoc, "synth_array_param")
    check not pr.ok
    check pr.error == rceMalformed
    check pr.reason.contains("multiple keys")
    let storageDoc = parseJson(ArrayParamFixture)
    storageDoc["translated"]["fun_decls"][1]["body"]["Structured"]["body"]["statements"].elems[0]["kind"] =
      %*{"StorageLive": 1, "extra": 0}
    let sr = llbcFunctionToCanonical(storageDoc, "synth_array_param")
    check not sr.ok
    check sr.error == rceMalformed
    check sr.reason.contains("multiple keys")
    let payloadDoc = parseJson(ArrayParamFixture)
    payloadDoc["translated"]["fun_decls"][1]["body"]["Structured"]["body"]["statements"].elems[0]["kind"] =
      %*{"PlaceMention": {"kind": {"Local": 1},
        "ty": {"Deduplicated": 5}, "extra": 0}}
    let pr2 = llbcFunctionToCanonical(payloadDoc, "synth_array_param")
    check not pr2.ok
    check pr2.error == rceMalformed
    check pr2.reason.contains("unknown key")
    let wrapperDoc = parseJson(ArrayParamFixture)
    wrapperDoc["translated"]["fun_decls"][1]["body"]["Structured"]["body"]["statements"].elems[0]["extra"] = %*0
    let wr = llbcFunctionToCanonical(wrapperDoc, "synth_array_param")
    check not wr.ok
    check wr.error == rceMalformed
    check wr.reason.contains("unknown key")

  test "storage index on an array parameter is refused":
    let doc = parseJson(ArrayParamFixture)
    doc["translated"]["fun_decls"][1]["body"]["Structured"]["body"]["statements"][0]["kind"] = %*{"StorageLive": 1}
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.sigAdmitted
    check r.reason.contains("StorageLive on array local index 1")

  test "non-parameter array local declaration is refused":
    let doc = parseJson(ArrayParamFixture)
    let fd = doc["translated"]["fun_decls"][1]
    fd["signature"]["inputs"].elems[0] = %*{"Deduplicated": 21}
    let locals = fd["body"]["Structured"]["locals"]["locals"]
    locals.elems[1]["ty"] = %*{"Deduplicated": 21}
    locals.elems.add(%*{"index": 2, "name": "tmp",
      "ty": %*{"Deduplicated": 5}})
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("array local 2 outside")

  test "unresolved scalar local declaration is refused":
    let doc = parseJson(ArrayParamFixture)
    let fd = doc["translated"]["fun_decls"][1]
    fd["signature"]["inputs"].elems[0] = %*{"Deduplicated": 21}
    fd["body"]["Structured"]["locals"]["locals"].elems[1]["ty"] =
      %*{"Deduplicated": 999999}
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("unresolved interned type id 999999")

  test "nested unresolved local type reference is refused":
    let doc = parseJson(ArrayParamFixture)
    let fd = doc["translated"]["fun_decls"][1]
    fd["signature"]["inputs"].elems[0] = %*{"Deduplicated": 21}
    fd["body"]["Structured"]["locals"]["locals"].elems[1]["ty"] = %*{
      "Value": [10000, {"Ref": [newJNull(), {"Deduplicated": 999999}, "Mut"]}]}
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("unresolved interned type id 999999")

  test "place type annotation must match the local declaration":
    let doc = parseJson(ArrayParamFixture)
    doc["translated"]["fun_decls"][1]["body"]["Structured"]["body"]["statements"][1]["kind"]["Assign"][0]["ty"] = %*{"Deduplicated": 5}
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("place type annotation does not match")

  test "negative inline type id is refused":
    let doc = parseJson(ArrayParamFixture)
    doc["translated"]["fun_decls"][1]["signature"]["inputs"].elems[0] =
      %*{"Value": [-1, {"Scalar": {"Integer": {"Unsigned": "U8"}}}]}
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("malformed inline type reference")

  test "negative inline length constant id is refused":
    let doc = parseJson(ArrayParamFixture)
    doc["translated"]["type_decls"][0]["layout"][0]["value"]["size"]["chosen"]["Value"].elems[1]["Constant"]["Value"].elems[0] = %*(-2)
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("unresolved interned constant id 16")

  test "trait declaration id must resolve to Sized":
    let doc = parseJson(ArrayParamFixture)
    let traitPayload = doc["translated"]["type_decls"][3]["kind"]["Struct"][0]["ty"]["Value"].elems[1]
    traitPayload["trait_decl_ref"]["skip_binder"]["id"] = %*999
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("does not resolve to builtin Sized")

  test "parent trait kind must be MetaSized":
    let doc = parseJson(ArrayParamFixture)
    let parent = doc["translated"]["type_decls"][3]["kind"]["Struct"][0]["ty"]["Value"].elems[1]["kind"]["BuiltinOrAuto"]["parent_trait_refs"][0]["Value"].elems[1]
    parent["kind"]["BuiltinOrAuto"]["builtin_data"] = %*"Copy"
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("MetaSized only")

  test "negative inline length constant id is refused at the reference":
    let doc = parseJson(ArrayParamFixture)
    doc["translated"]["fun_decls"][0]["signature"]["output"]["Value"].elems[1]["Array"].elems[1] = parseJson("""{"Value":[-2,[{"Integer":{"Unsigned":["Usize","16"]}},{"Deduplicated":7}]]}""")
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("malformed constant payload")

  test "trait declaration path must be the builtin Sized path":
    let doc = parseJson(ArrayParamFixture)
    doc["translated"]["trait_decls"][0]["item_meta"]["name"].elems[^1]["Ident"].elems[0] = %*"Other"
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("does not resolve to builtin Sized")

  test "trait binder regions and element generics are closed":
    let doc = parseJson(ArrayParamFixture)
    let payload = doc["translated"]["type_decls"][3]["kind"]["Struct"][0]["ty"]["Value"].elems[1]
    payload["trait_decl_ref"]["regions"] = %*[{"Body": 0}]
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    payload["trait_decl_ref"]["regions"] = %*[]
    payload["trait_decl_ref"]["skip_binder"]["generics"]["types"] = %*[]
    let r2 = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r2.ok
    check r2.error == rceMalformed

  test "parent vtable must have the measured closed shape":
    let doc = parseJson(ArrayParamFixture)
    let parent = doc["translated"]["type_decls"][3]["kind"]["Struct"][0]["ty"]["Value"].elems[1]["kind"]["BuiltinOrAuto"]["parent_trait_refs"][0]["Value"].elems[1]
    parent["kind"]["BuiltinOrAuto"]["vtable"] = %*{}
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("parent MetaSized trait payload")

  test "parent trait kind must have exactly one tag":
    let doc = parseJson(ArrayParamFixture)
    let parent = doc["translated"]["type_decls"][3]["kind"]["Struct"][0]["ty"]["Value"].elems[1]["kind"]["BuiltinOrAuto"]["parent_trait_refs"][0]["Value"].elems[1]
    parent["kind"]["extra"] = %*0
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceUnsupportedGrammar
    check r.reason.contains("parent trait kind")

  test "trait declaration with errors is refused":
    let doc = parseJson(ArrayParamFixture)
    doc["translated"]["trait_decls"][0]["item_meta"]["has_errors"] = %*true
    let r = llbcFunctionToCanonical(doc, "synth_array_param")
    check not r.ok
    check r.error == rceMalformed
    check r.reason.contains("does not resolve to builtin Sized")
