import core/trusted/layer_declaration
axiomLayer "trusted.core.pragmas"

import core/trusted/axiom_pragmas_lite
export axiom_pragmas_lite.axiomDecision

import core/trusted/effect_bridge
export effect_bridge
import core/crypto/hash_consolidation
export hash_consolidation

import core/trusted/axiom_pragmas_types
export axiom_pragmas_types
from core/trusted/axiom_pragmas_vm_helpers import getDomainPrefix, tokenizeImports, countNestingDepth
export getDomainPrefix, tokenizeImports, countNestingDepth
import core/trusted/axiom_pragmas_macros
export axiom_pragmas_macros

{.experimental: "codeReordering".}

import core/trusted/axiom_pragmas_procs
export axiom_pragmas_procs
