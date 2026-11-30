import SwiftUI

extension StructuredText {
  struct BlockContent<Content: AttributedStringProtocol>: View {
    private let parent: PresentationIntent.IntentType?
    private let content: Content

    init(parent: PresentationIntent.IntentType? = nil, content: Content) {
      self.parent = parent
      self.content = content
    }

    var body: some View {
      let runs = content.blockRuns(parent: parent)
      let quoteUsesAuthoredMargins = parent?.kind == .blockQuote && content.runs.contains {
        let layout = $0.textual.paragraphLayout
        return layout?.marginTop != nil || layout?.marginBottom != nil
      }

      BlockVStack(edgeSpacingOnly: quoteUsesAuthoredMargins) {
        ForEach(runs.indices, id: \.self) { index in
          let run = runs[index]
          Block(intent: run.intent, content: content[run.range], isTopLevel: parent == nil)
        }
      }
    }
  }
}

extension StructuredText {
  struct Block: View {
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.multilineTextAlignment) private var defaultAlignment
    @Environment(\.descriptionListIndentation) private var inheritedIndentation
    @Environment(\.textEnvironment) private var textEnvironment

    private let intent: PresentationIntent.IntentType?
    private let content: AttributedSubstring

    private let isTopLevel: Bool

    init(intent: PresentationIntent.IntentType?, content: AttributedSubstring, isTopLevel: Bool) {
      self.intent = intent
      self.content = content
      self.isTopLevel = isTopLevel
    }

    var body: some View {
      if let indentation = content.descriptionListIndentation(for: intent),
        indentation > inheritedIndentation
      {
        let padding = FontScaled<CGFloat>(CGFloat(indentation - inheritedIndentation))
          .resolve(in: textEnvironment)
        positionedBlock
          .padding(.leading, padding)
          .environment(\.descriptionListIndentation, indentation)
      } else {
        positionedBlock
      }
    }

    @ViewBuilder private var positionedBlock: some View {
      if let layout = paragraphLayout {
        let left = layout.marginLeft ?? 0
        let right = layout.marginRight ?? 0
        alignedBlock
          .padding(.top, layout.paddingTop)
          .padding(.bottom, layout.paddingBottom)
          .padding(.leading, layoutDirection == .leftToRight ? left : right)
          .padding(.trailing, layoutDirection == .leftToRight ? right : left)
          .transformPreference(BlockSpacingKey.self) { spacing in
            spacing.top = layout.marginTop ?? spacing.top
            spacing.bottom = layout.marginBottom ?? spacing.bottom
          }
      } else {
        alignedBlock
      }
    }

    private var paragraphLayout: AttributeScopes.TextualAttributes.ParagraphLayout? {
      switch intent?.kind {
      case .paragraph, .header, nil: content.runs.first?.textual.paragraphLayout
      default: nil
      }
    }

    @ViewBuilder private var alignedBlock: some View {
      if let alignment, alignment != defaultAlignment {
        block
          .multilineTextAlignment(alignment)
          .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
      } else {
        block
      }
    }

    private var alignment: TextAlignment? {
      guard let alignment = content.runs.first?.textual.paragraphAlignment else { return nil }
      switch intent?.kind {
      case .paragraph where content.isMathBlock: return nil
      case .paragraph, .header, nil:
        return alignment.resolve(content, layoutDirection: layoutDirection)
      default: return nil
      }
    }

    @ViewBuilder private var block: some View {
      switch intent?.kind {
      case .paragraph where content.isMathBlock:
        MathBlock(content)
      case .paragraph:
        Paragraph(content, allowsStandaloneAttachment: isTopLevel)
      case .header(let level):
        Heading(content, level: level)
      case .orderedList:
        OrderedList(intent: intent, content: content)
      case .unorderedList:
        UnorderedList(intent: intent, content: content)
      case .codeBlock(let languageHint) where languageHint?.lowercased() == "math":
        MathCodeBlock(content)
      case .codeBlock(let languageHint):
        CodeBlock(content, languageHint: languageHint)
      case .blockQuote:
        BlockQuote(intent: intent, content: content)
      case .thematicBreak:
        ThematicBreak(content)
      case .table(let columns):
        Table(intent: intent, content: content, columns: columns)
      default:
        Paragraph(content)
      }
    }
  }
}

private extension EnvironmentValues {
  @Entry var descriptionListIndentation = 0
}
