import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}

## Text utilities compatibility module.
##
## The canonical implementations live in core/utils/text_utils. Each function
## here is a thin delegating wrapper so existing `core/text/text_utils`
## importers keep the same public API without duplicating function bodies
## (dry-duplicates).

import core/utils/text_utils as canonicalTextUtils
import std/options
import std/sequtils

export options, sequtils

func sanitizeToken*(raw: string): string {.noSideEffect, raises: [].} =
  canonicalTextUtils.sanitizeToken(raw)

func sanitizeAxiomToken*(input: string): string {.noSideEffect, raises: [].} =
  canonicalTextUtils.sanitizeAxiomToken(input)

func leadingWhitespace*(raw: string): string {.noSideEffect, raises: [].} =
  canonicalTextUtils.leadingWhitespace(raw)

func parseIntOpt*(raw: string): Option[int] {.noSideEffect, raises: [].} =
  canonicalTextUtils.parseIntOpt(raw)

func tokenizeLowered*(text: string): seq[string] {.noSideEffect, raises: [].} =
  canonicalTextUtils.tokenizeLowered(text)

func compactWhitespace*(raw: string): string {.raises: [].} =
  canonicalTextUtils.compactWhitespace(raw)

func clampInt*(value: int; lowerBound: int; upperBound: int): int {.inline, noSideEffect, raises: [].} =
  canonicalTextUtils.clampInt(value, lowerBound, upperBound)

func addUnique*(items: var seq[string]; item: string) {.raises: [].} =
  canonicalTextUtils.addUnique(items, item)

{.pop.}
