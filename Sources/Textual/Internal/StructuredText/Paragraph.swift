import SwiftUI

extension StructuredText {
  struct Paragraph: View {
    @Environment(\.paragraphStyle) private var paragraphStyle

    private let content: AttributedSubstring

    private let allowsStandaloneAttachment: Bool

    init(_ content: AttributedSubstring, allowsStandaloneAttachment: Bool = false) {
      self.content = content
      self.allowsStandaloneAttachment = allowsStandaloneAttachment
    }

    var body: some View {
      let configuration = BlockStyleConfiguration(
        label: .init(label),
        indentationLevel: indentationLevel
      )
      let resolvedStyle = paragraphStyle.resolve(configuration: configuration)

      AnyView(resolvedStyle)
    }

    @ViewBuilder private var label: some View {
      if allowsStandaloneAttachment, let standalone = content.standaloneAttachment {
        standalone
      } else {
        WithInlineStyle(AttributedString(content)) {
          TextFragment($0, source: .init(content))
        }
      }
    }

    private var indentationLevel: Int {
      content.presentationIntent?.indentationLevel ?? 0
    }
  }
}
