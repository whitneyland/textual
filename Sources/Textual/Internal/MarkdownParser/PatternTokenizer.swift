import Foundation

// MARK: - Overview
//
// `PatternTokenizer` scans source text and splits it into tokens based on a small set of
// regex patterns.
//
// It’s designed for postprocessing steps that need to rewrite specific constructs (like emoji
// shortcodes) while leaving everything else untouched. Each pattern is applied as a prefix match
// at the current cursor position, which keeps the tokenizer simple and predictable.
//
// This tokenizer is intentionally conservative: patterns are opt-in and processing is linear. If
// no patterns are provided, the input is returned as a single `.text` token.

struct PatternTokenizer {
  private let patterns: [Pattern]

  init(patterns: [Pattern]) {
    self.patterns = patterns
  }

  func tokenize(_ input: String) throws -> [Token] {
    guard !patterns.isEmpty else {
      return [.init(type: .text, content: input)]
    }

    guard !input.isEmpty else { return [] }
    let prefixes = Set(patterns.compactMap(\.firstCharacter))
    if prefixes.count > 0, patterns.allSatisfy({ $0.firstCharacter != nil }),
       !input.contains(where: { prefixes.contains($0) }) {
      return [.init(type: .text, content: input)]
    }

    var tokens: [Token] = []
    var currentIndex = input.startIndex
    var textStart = currentIndex

    while currentIndex < input.endIndex {
      var matchFound = false
      let character = input[currentIndex]
      for pattern in patterns {
        if let prefix = pattern.firstCharacter, prefix != character { continue }
        guard let match = try pattern.regex.prefixMatch(in: input[currentIndex...]) else { continue }
        if textStart < currentIndex {
          tokens.append(.init(type: .text, content: String(input[textStart..<currentIndex])))
        }
        tokens.append(.init(type: pattern.tokenType, content: String(match.0),
                            capturedContent: String(match.1)))
        currentIndex = match.range.upperBound
        textStart = currentIndex
        matchFound = true
        break
      }
      if !matchFound { currentIndex = input.index(after: currentIndex) }
    }
    if textStart < input.endIndex {
      tokens.append(.init(type: .text, content: String(input[textStart...])))
    }

    return tokens
  }
}

extension PatternTokenizer {
  struct Pattern {
    let regex: Regex<(Substring, Substring)>
    let tokenType: TokenType
    let firstCharacter: Character?

    init(regex: Regex<(Substring, Substring)>, tokenType: TokenType,
         firstCharacter: Character? = nil) {
      self.regex = regex
      self.tokenType = tokenType
      self.firstCharacter = firstCharacter
    }
  }
}

extension PatternTokenizer.Pattern {
  static var emoji: Self {
    .init(regex: /:([a-zA-Z0-9_+-]+):/, tokenType: .emoji, firstCharacter: ":")
  }

  static var mathBlock: Self {
    .init(regex: /(?s)\$\$(.+?)\$\$/, tokenType: .mathBlock, firstCharacter: "$")
  }

  // Follows the Pandoc rule for inline math: the opening `$` must have a non-space character
  // immediately to its right, the closing `$` must have a non-space character immediately to its
  // left, and the closing `$` must not be followed by a digit. This keeps prose such as
  // "$10 to $6" or "$5-$10" from being read as math. Markdown escapes such as `\$` are removed
  // before this pattern runs, so currency in the source can't be protected by escaping it.
  static var mathInline: Self {
    .init(
      regex: /\$(?!\$)((?:[^\s$\\]|[^\s$](?:\\\$|[^$\n])*[^\s$\\]))\$(?!\d)/,
      tokenType: .mathInline, firstCharacter: "$"
    )
  }
}

extension PatternTokenizer {
  struct Token: Hashable, Sendable {
    let type: TokenType
    var content: String
    var capturedContent: String?
  }
}

extension PatternTokenizer {
  struct TokenType: Hashable, RawRepresentable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
      self.rawValue = rawValue
    }

    public init(stringLiteral value: StringLiteralType) {
      self.rawValue = value
    }
  }
}

extension PatternTokenizer.TokenType {
  static let text: Self = "text"
  static let emoji: Self = "emoji"
  static let mathBlock: Self = "mathBlock"
  static let mathInline: Self = "mathInline"
}
