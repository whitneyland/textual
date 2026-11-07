import Foundation
import os

#if canImport(JavaScriptCore)
  import JavaScriptCore
#endif

// MARK: - Overview
//
// CodeTokenizer wraps Prism.js via JavaScriptCore for syntax highlighting. The actor
// ensures thread-safe access to the JavaScript context.
//
// The tokenizer gracefully degrades when JavaScriptCore is unavailable, when the
// Prism bundle is missing, or when tokenization fails. In all cases, it returns
// a single plain token containing the entire code string.

struct CodeToken: Hashable, Sendable {
  let content: String
  let type: StructuredText.HighlighterTheme.TokenType
}

#if canImport(JavaScriptCore)
  actor CodeTokenizer {
    private let context: JSContext
    // One complete block serves its loaded sections. A new document has a new scope, so
    // uncached opens still tokenize. Old documents do not accumulate in this cache.
    private var cached: (scope: UUID, language: String, tokens: [CodeToken])?
    private let logger = Logger(category: .codeTokenizer)

    static let shared = CodeTokenizer()

    init?() {
      guard let context = JSContext() else {
        logger.error("JavascriptCore is not available.")
        return nil
      }

      guard
        let bundleURL = Bundle.textual?.url(
          forResource: "prism-bundle",
          withExtension: "js"
        ),
        let script = try? String(contentsOf: bundleURL, encoding: .utf8)
      else {
        logger.error("Prism JavaScript bundle is missing.")
        return nil
      }

      context.evaluateScript(script)
      self.context = context
    }

    func tokenize(code: String, language: String, range: Range<Int>? = nil,
                  scope: UUID? = nil) -> [CodeToken] {
      guard !Task.isCancelled else { return [] }
      if let scope, let cached, cached.scope == scope, cached.language == language {
        return cached.tokens.inUTF16Range(range)
      }
      let tokens = uncachedTokens(code: code, language: language)
      if let scope { cached = (scope, language, tokens) }
      return tokens.inUTF16Range(range)
    }

    func clearCache(scopes: Set<UUID>) {
      if let cached, scopes.contains(cached.scope) { self.cached = nil }
      JSGarbageCollect(context.jsGlobalContextRef)
    }

    private func uncachedTokens(code: String, language: String) -> [CodeToken] {
      autoreleasepool {
        guard
          let tokenizeCode = context.objectForKeyedSubscript("tokenizeCode"),
          let result = tokenizeCode.call(withArguments: [code, language]),
          let array = result.toArray() as? [[String: String]]
        else {
          logger.error("Tokenization failed.")
          return [CodeToken(content: code, type: .plain)]
        }

        return array.compactMap { token in
          guard
            let content = token["content"],
            let type = token["type"]
          else {
            return nil
          }
          return CodeToken(content: content, type: .init(rawValue: type))
        }
      }
    }
  }
#else
  actor CodeTokenizer {
    private let logger = Logger(category: .codeTokenizer)

    static let shared = CodeTokenizer()

    init?() {
      logger.error("JavascriptCore is not available in this platform.")
      return nil
    }

    func tokenize(code: String, language: String, range: Range<Int>? = nil,
                  scope: UUID? = nil) -> [CodeToken] {
      [CodeToken(content: code, type: .plain)].inUTF16Range(range)
    }

    func clearCache(scopes: Set<UUID>) {}
  }
#endif

extension Logger.Textual.Category {
  fileprivate static let codeTokenizer = Self(rawValue: "codeTokenizer")
}

extension Array where Element == CodeToken {
  func inUTF16Range(_ range: Range<Int>?) -> [CodeToken] {
    guard let range else { return self }
    var offset = 0
    var result: [CodeToken] = []
    for token in self {
      let end = offset + token.content.utf16.count
      if end > range.lowerBound, offset < range.upperBound {
        let lower = Swift.max(offset, range.lowerBound) - offset
        let upper = Swift.min(end, range.upperBound) - offset
        if let span = Range(NSRange(location: lower, length: upper - lower), in: token.content) {
          result.append(.init(content: String(token.content[span]), type: token.type))
        }
      }
      offset = end
      if offset >= range.upperBound { break }
    }
    return result
  }
}
