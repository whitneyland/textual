import SwiftUI

extension StructuredText {
  struct CodeBlock: View {
    @Environment(\.highlighterTheme) private var highlighterTheme
    @Environment(\.codeBlockStyle) private var codeBlockStyle
    @Environment(\.inlineStyle) private var inlineStyle
    @Environment(\.textEnvironment) private var textEnvironment
    @Environment(\.codeBlockScrollCoordinator) private var coordinator
    @State private var localState = LargeTableScrollState()

    private let content: AttributedSubstring
    private let languageHint: String?

    init(_ content: AttributedSubstring, languageHint: String?) {
      if let last = content.characters.indices.last, content.characters[last] == "\n" {
        self.content = content[..<last]
      } else {
        self.content = content
      }
      self.languageHint = languageHint
    }

    var body: some View {
      let layout = content[LargeCodeBlockAttribute.self]
      let state = layout.flatMap { coordinator?.state(for: $0) } ?? localState
      let context = LargeTableSizingContext(text: textEnvironment, weights: [], spacing: 0)
      let configuration = CodeBlockStyleConfiguration(
        label: .init(label.environment(\.textBreakKind, .codeLine)),
        indentationLevel: indentationLevel,
        languageHint: languageHint,
        codeBlock: .init(content, fullSource: layout?.source),
        highlighterTheme: highlighterTheme,
        isFirstSection: layout?.isFirst ?? true,
        isLastSection: layout?.isLast ?? true
      )
      let resolvedStyle = codeBlockStyle.resolve(configuration: configuration)

      AnyView(resolvedStyle)
        .environment(\.codeBlockScrollState, layout == nil ? nil : state)
        .onChange(of: context, initial: true) { _, context in state.configure(context) }
    }

    @ViewBuilder private var label: some View {
      if content.runs.contains(where: { run in
        run.textual.inlineTypography != nil
          || run.inlinePresentationIntent?.intersection([.stronglyEmphasized, .emphasized, .strikethrough]).isEmpty == false
      }) {
        let styled = inlineStyle.resolve(AttributedString(content), in: textEnvironment, isCodeBlock: true)
        TextFragment(styled, source: .init(content))
          .foregroundStyle(highlighterTheme.foregroundColor)
      } else {
        HighlightedTextFragment(content, languageHint: languageHint, theme: highlighterTheme)
      }
    }

    private var indentationLevel: Int {
      content.presentationIntent?.indentationLevel ?? 0
    }
  }
}
