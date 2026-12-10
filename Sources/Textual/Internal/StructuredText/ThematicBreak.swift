import SwiftUI

extension StructuredText {
  struct ThematicBreak: View {
    @Environment(\.thematicBreakStyle) private var thematicBreakStyle
    @Environment(\.textualSourceOffset) private var sourceOffset

    private let content: AttributedSubstring

    init(_ content: AttributedSubstring) {
      self.content = content
    }

    var body: some View {
      let configuration = BlockStyleConfiguration(
        label: .init(label),
        indentationLevel: indentationLevel
      )
      let resolvedStyle = thematicBreakStyle.resolve(configuration: configuration)

      AnyView(resolvedStyle)
        .environment(\.textBreakKind, .separator)
        .modifier(TextBreakBounds(
          sourceRange: content.utf16RangeInBase.offset(by: sourceOffset), kind: .separator
        ))
    }

    private var label: some View {
      WithInlineStyle(AttributedString(content)) {
        TextFragment($0, source: .init(content))
      }
    }

    private var indentationLevel: Int {
      content.presentationIntent?.indentationLevel ?? 0
    }
  }
}
