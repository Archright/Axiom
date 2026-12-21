## SMT-LIB2 DFA Tokenizer — Phase 2 of Proof-Carrying Code architecture.
## Deterministic finite automaton for tokenizing SMT-LIB2 proof objects.
## No regex, no parseutils — pure character-by-character state machine.
## Validates size limits, nesting depth, and token size.

import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}

import proof_artifact_types

const
  WhitespaceChars = {' ', '\t', '\n', '\r'}
  SymbolStartChars = {
    'a'..'z', 'A'..'Z',
    '~', '!', '@', '$', '%', '^', '&', '*',
    '_', '-', '+', '=', '<', '>', '.', '?', '/'
  }
  SymbolContinuationChars = SymbolStartChars + {'0'..'9'}
  DigitChars = {'0'..'9'}

type
  DfaState = enum
    ## DFA states for SMT-LIB2 tokenization.
    dfaIdle
    dfaInSymbol
    dfaInString
    dfaInComment
    dfaInKeyword
    dfaInQuotedSymbol

  TokenKind* = enum
    tkOpenParen, tkCloseParen, tkSymbol, tkString, tkKeyword, tkNumeral, tkComment

  Token* = object
    kind*: TokenKind
    value*: string
    line*, col*: int

  ParseResult* = object
    case success*: bool
    of true:
      tokens*: seq[Token]
      maxDepth*: int
    of false:
      errorMsg*: string
      errorLine*, errorCol*: int

func classifySymbol(value: string): TokenKind {.raises: [].} =
  ## Classify a symbol token as numeral or generic symbol.
  ## Binary: b + {0,1}+   Hex: x + hex+   Decimal: digits+
  if value.len == 0:
    return tkSymbol
  if value[0] == 'b' and value.len > 1:
    var allBinary = true
    for j in 1 ..< value.len:
      if value[j] notin {'0', '1'}:
        allBinary = false
        break
    if allBinary:
      return tkNumeral
  if value[0] == 'x' and value.len > 1:
    var allHex = true
    for j in 1 ..< value.len:
      if value[j] notin {'0'..'9', 'a'..'f', 'A'..'F'}:
        allHex = false
        break
    if allHex:
      return tkNumeral
  if value[0] in DigitChars:
    var allDigits = true
    for j in 1 ..< value.len:
      if value[j] notin DigitChars:
        allDigits = false
        break
    if allDigits:
      return tkNumeral
  tkSymbol

type
  DfaContext = object
    input: string
    tokens: seq[Token]
    state: DfaState
    line, col: int
    maxDepth, currentDepth: int
    tokenStartLine, tokenStartCol: int
    buf: string
    i: int
    errorMsg: string

  StateHandler = proc(c: var DfaContext; ch: char)
    {.nimcall, noSideEffect, raises: [].}
  FinalizeHandler = proc(c: var DfaContext)
    {.nimcall, noSideEffect, raises: [].}

func advanceChar(c: var DfaContext) {.raises: [].} =
  if c.input[c.i] == '\n':
    inc c.line
    c.col = 1
  else:
    inc c.col
  inc c.i

func stepIdle(c: var DfaContext; ch: char) {.raises: [].} =
  if ch == '(':
    inc c.currentDepth
    if c.currentDepth > c.maxDepth:
      c.maxDepth = c.currentDepth
    if c.currentDepth > MaxSmtNestingDepth:
      c.errorMsg = "Nesting depth exceeds MaxSmtNestingDepth (" &
        $MaxSmtNestingDepth & ")"
      return
    c.tokens.add(Token(kind: tkOpenParen, value: "(",
      line: c.line, col: c.col))
    advanceChar(c)
  elif ch == ')':
    if c.currentDepth <= 0:
      c.errorMsg = "Unmatched closing parenthesis"
      return
    dec c.currentDepth
    c.tokens.add(Token(kind: tkCloseParen, value: ")",
      line: c.line, col: c.col))
    advanceChar(c)
  elif ch == '"':
    c.state = dfaInString
    c.tokenStartLine = c.line
    c.tokenStartCol = c.col
    c.buf = ""
    advanceChar(c)
  elif ch == ';':
    c.state = dfaInComment
    c.tokenStartLine = c.line
    c.tokenStartCol = c.col
    c.buf = ""
    advanceChar(c)
  elif ch == ':':
    c.state = dfaInKeyword
    c.tokenStartLine = c.line
    c.tokenStartCol = c.col
    c.buf = ":"
    advanceChar(c)
  elif ch == '|':
    c.state = dfaInQuotedSymbol
    c.tokenStartLine = c.line
    c.tokenStartCol = c.col
    c.buf = ""
    advanceChar(c)
  elif ch in WhitespaceChars:
    advanceChar(c)
  elif ch in SymbolStartChars or ch in DigitChars:
    c.state = dfaInSymbol
    c.tokenStartLine = c.line
    c.tokenStartCol = c.col
    c.buf = ""
    c.buf.add(ch)
    advanceChar(c)
  else:
    c.errorMsg = "Unexpected character '" & ch & "'"

func stepInSymbol(c: var DfaContext; ch: char) {.raises: [].} =
  if ch in SymbolContinuationChars:
    c.buf.add(ch)
    if c.buf.len > MaxTokenSize:
      c.errorMsg = "Token exceeds MaxTokenSize (" & $MaxTokenSize & ")"
      return
    advanceChar(c)
  else:
    c.tokens.add(Token(kind: classifySymbol(c.buf), value: c.buf,
      line: c.tokenStartLine, col: c.tokenStartCol))
    c.state = dfaIdle

func stepInString(c: var DfaContext; ch: char) {.raises: [].} =
  if ch == '\\':
    advanceChar(c)
    if c.i < c.input.len:
      c.buf.add(c.input[c.i])
      advanceChar(c)
    else:
      c.errorMsg = "Unexpected end of input in string escape"
      return
  elif ch == '"':
    c.tokens.add(Token(kind: tkString, value: c.buf,
      line: c.tokenStartLine, col: c.tokenStartCol))
    c.state = dfaIdle
    advanceChar(c)
  else:
    c.buf.add(ch)
    if c.buf.len > MaxTokenSize:
      c.errorMsg = "String exceeds MaxTokenSize (" & $MaxTokenSize & ")"
      return
    advanceChar(c)

func stepInComment(c: var DfaContext; ch: char) {.raises: [].} =
  if ch == '\n':
    c.tokens.add(Token(kind: tkComment, value: c.buf,
      line: c.tokenStartLine, col: c.tokenStartCol))
    c.state = dfaIdle
    advanceChar(c)
  else:
    c.buf.add(ch)
    advanceChar(c)

func stepInKeyword(c: var DfaContext; ch: char) {.raises: [].} =
  if ch in SymbolContinuationChars:
    c.buf.add(ch)
    if c.buf.len > MaxTokenSize:
      c.errorMsg = "Keyword exceeds MaxTokenSize (" & $MaxTokenSize & ")"
      return
    advanceChar(c)
  else:
    c.tokens.add(Token(kind: tkKeyword, value: c.buf,
      line: c.tokenStartLine, col: c.tokenStartCol))
    c.state = dfaIdle

func stepInQuotedSymbol(c: var DfaContext; ch: char) {.raises: [].} =
  if ch == '|':
    c.tokens.add(Token(kind: tkSymbol, value: c.buf,
      line: c.tokenStartLine, col: c.tokenStartCol))
    c.state = dfaIdle
    advanceChar(c)
  else:
    c.buf.add(ch)
    if c.buf.len > MaxTokenSize:
      c.errorMsg = "Quoted symbol exceeds MaxTokenSize (" & $MaxTokenSize & ")"
      return
    advanceChar(c)

func finalizeIdle(c: var DfaContext) {.raises: [].} = discard
func finalizeSymbol(c: var DfaContext) {.raises: [].} =
  c.tokens.add(Token(kind: classifySymbol(c.buf), value: c.buf,
    line: c.tokenStartLine, col: c.tokenStartCol))
func finalizeString(c: var DfaContext) {.raises: [].} =
  c.errorMsg = "Unterminated string starting at line " & $c.tokenStartLine
func finalizeComment(c: var DfaContext) {.raises: [].} =
  c.tokens.add(Token(kind: tkComment, value: c.buf,
    line: c.tokenStartLine, col: c.tokenStartCol))
func finalizeKeyword(c: var DfaContext) {.raises: [].} =
  c.tokens.add(Token(kind: tkKeyword, value: c.buf,
    line: c.tokenStartLine, col: c.tokenStartCol))
func finalizeQuoted(c: var DfaContext) {.raises: [].} =
  c.errorMsg = "Unterminated quoted symbol starting at line " & $c.tokenStartLine

const
  StateHandlers: array[DfaState, StateHandler] = [
    StateHandler(stepIdle), StateHandler(stepInSymbol),
    StateHandler(stepInString), StateHandler(stepInComment),
    StateHandler(stepInKeyword), StateHandler(stepInQuotedSymbol)]
  FinalizeHandlers: array[DfaState, FinalizeHandler] = [
    FinalizeHandler(finalizeIdle), FinalizeHandler(finalizeSymbol),
    FinalizeHandler(finalizeString), FinalizeHandler(finalizeComment),
    FinalizeHandler(finalizeKeyword), FinalizeHandler(finalizeQuoted)]

func parseSmtLib2*(input: string): ParseResult {.raises: [].} =
  ## Tokenize SMT-LIB2 input using a DFA state machine.
  ## Rejects input exceeding MaxZ3ProofSize, tokens exceeding MaxTokenSize,
  ## and nesting depth exceeding MaxSmtNestingDepth.
  ## Returns ParseResult with tokens on success or error details on failure.
  if input.len > MaxZ3ProofSize:
    return ParseResult(
      success: false,
      errorMsg: "Input exceeds MaxZ3ProofSize (" & $MaxZ3ProofSize & " bytes)",
      errorLine: 1, errorCol: 1
    )

  var c = DfaContext(input: input, state: dfaIdle, line: 1, col: 1,
    maxDepth: 0, currentDepth: 0, tokenStartLine: 1, tokenStartCol: 1,
    buf: "", i: 0, errorMsg: "", tokens: @[])

  while c.i < input.len:
    let ch = input[c.i]
    StateHandlers[c.state](c, ch)
    if c.errorMsg.len > 0:
      return ParseResult(success: false, errorMsg: c.errorMsg,
        errorLine: c.line, errorCol: c.col)

  FinalizeHandlers[c.state](c)
  if c.errorMsg.len > 0:
    return ParseResult(success: false, errorMsg: c.errorMsg,
      errorLine: c.line, errorCol: c.col)

  if c.currentDepth > 0:
    return ParseResult(success: false,
      errorMsg: "Unclosed parenthesis (depth=" & $c.currentDepth & ")",
      errorLine: c.line, errorCol: c.col)

  ParseResult(success: true, tokens: c.tokens, maxDepth: c.maxDepth)
