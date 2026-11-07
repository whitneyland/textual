import SwiftUI

// MARK: - Overview
//
// HighlightedTextFragment displays syntax-highlighted code using a two-phase approach.
// Tokenization runs asynchronously and is keyed by content, while highlighting runs
// synchronously on token or environment changes (theme, color scheme, dynamic type).
//
// The presentationIntent is preserved after highlighting so pasteboard formatters can
// reconstruct the block structure when copying code.

struct HighlightedTextFragment: View {
  @Environment(\.textEnvironment) private var textEnvironment

  @State private var model = Model()

  private let content: AttributedSubstring
  private let languageHint: String?
  private let theme: StructuredText.HighlighterTheme

  init(
    _ content: AttributedSubstring,
    languageHint: String?,
    theme: StructuredText.HighlighterTheme
  ) {
    self.content = content
    self.languageHint = languageHint
    self.theme = theme
  }

  var body: some View {
    TextFragment(
      model.highlightedCode ?? AttributedString(content),
      source: .init(content)
    )
      .foregroundStyle(theme.foregroundColor)
      .task(id: content) {
        await model.tokenize(
          content: content,
          languageHint: languageHint
        )
      }
      .onChange(of: Tuple(model.tokens, textEnvironment)) { _, newValue in
        model.highlight(
          tokens: newValue.values.0,
          presentationIntent: content.presentationIntent,
          using: theme,
          environment: newValue.values.1
        )
      }
  }
}

extension HighlightedTextFragment {
  @MainActor @Observable final class Model {
    var tokens: [CodeToken] = []
    var highlightedCode: AttributedString?
    private struct Request: Equatable {
      let code: String
      let language: String?
      let intent: [PresentationIntent.IntentType]?
      let scope: UUID?
      let range: Range<Int>?
    }
    @ObservationIgnored private var resolvedRequest: Request?

    func tokenize(content: AttributedSubstring, languageHint: String?) async {
      guard !Task.isCancelled else { return }
      let code = String(content.characters[...])
      let layout = content[LargeCodeBlockAttribute.self]
      let request = Request(code: code, language: languageHint, intent: content.presentationIntent?.components,
                            scope: layout?.scope, range: layout?.range)
      guard resolvedRequest != request else { return }
      resolvedRequest = nil
      tokens = [CodeToken(content: code, type: .plain)]

      if let tokenizer = CodeTokenizer.shared, let languageHint {
        let range = layout.map { $0.range.lowerBound..<($0.range.lowerBound + code.utf16.count) }
        let result = await tokenizer.tokenize(code: layout?.source ?? code, language: languageHint,
                                             range: range, scope: layout?.scope)
        guard !Task.isCancelled else { return }
        tokens = result
      }
      guard !Task.isCancelled else { return }
      resolvedRequest = request
    }

    func highlight(
      tokens: [CodeToken],
      presentationIntent: PresentationIntent?,
      using theme: StructuredText.HighlighterTheme,
      environment: TextEnvironmentValues
    ) {
      var attributes = AttributeContainer()
      // Re-apply the presentation intent for pasteboard formatters
      attributes.presentationIntent = presentationIntent
      ForegroundColorProperty(theme.foregroundColor)
        .apply(in: &attributes, environment: environment)
      var highlightedCode = AttributedString()

      for token in tokens {
        var content = AttributedString(token.content)
        var tokenAttributes = attributes

        if let tokenProperties = theme.tokenProperties[token.type] {
          tokenProperties.apply(in: &tokenAttributes, environment: environment)
        }

        content.mergeAttributes(tokenAttributes)
        highlightedCode.append(content)
      }

      self.highlightedCode = highlightedCode
    }
  }
}
