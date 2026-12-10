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
        return layout?.marginTop != nil || layout?.marginBottom != nil || $0[SceneBreaksAttribute.self] != nil
      }

      BlockVStack(edgeSpacingOnly: quoteUsesAuthoredMargins) {
        if content.runs.contains(where: { $0[SceneBreaksAttribute.self] != nil }) {
          let items = sceneBreakItems(in: runs)
          ForEach(items.indices, id: \.self) { index in
            switch items[index] {
            case .text(let intent, let range):
              Block(intent: intent, content: content[range], isTopLevel: parent == nil)
            case .scene(let scene, let index, let followsSource):
              SceneBreakView(
                scene: scene,
                sourceIndex: content[index..<index].utf16RangeInBase.lowerBound,
                followsSource: followsSource
              )
            }
          }
        } else {
          ForEach(runs.indices, id: \.self) { index in
            let run = runs[index]
            Block(intent: run.intent, content: content[run.range], isTopLevel: parent == nil)
          }
        }
      }
    }

    enum Item {
      case text(PresentationIntent.IntentType?, Range<AttributedString.Index>)
      case scene(SceneBreak, AttributedString.Index, followsSource: Bool)
    }

    func sceneBreakItems(in blocks: AttributedString.BlockRuns) -> [Item] {
      var result: [Item] = []
      for block in blocks {
        var start = block.range.lowerBound
        func add(_ breaks: [SceneBreak], at index: AttributedString.Index, followsSource: Bool) {
          for scene in breaks where scene.parentIdentity == parent?.identity {
            if start < index { result.append(.text(block.intent, start..<index)) }
            result.append(.scene(scene, index, followsSource: followsSource))
            start = index
          }
        }
        for run in content[block.range].runs {
          guard let breaks = run[SceneBreaksAttribute.self] else { continue }
          add(breaks.before, at: run.range.lowerBound, followsSource: false)
          add(breaks.after, at: run.range.upperBound, followsSource: true)
        }
        if start < block.range.upperBound {
          result.append(.text(block.intent, start..<block.range.upperBound))
        }
      }
      return result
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
