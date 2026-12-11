import SwiftUI

extension StructuredText {
  struct UnorderedList: View {
    @Environment(\.listItemSpacing) private var listItemSpacing
    @Environment(\.textEnvironment) private var textEnvironment

    private let intent: PresentationIntent.IntentType?
    private let content: AttributedSubstring

    init(intent: PresentationIntent.IntentType?, content: AttributedSubstring) {
      self.intent = intent
      self.content = content
    }

    var body: some View {
      let runs = content.blockRuns(parent: intent)

      BlockVStack {
        ForEach(runs.indices, id: \.self) { index in
          let run = runs[index]

          UnorderedListItem(
            intent: run.intent,
            content: content[run.range]
          )
        }
      }
      .environment(\.resolvedListItemSpacing, listItemSpacing.resolve(in: textEnvironment))
      .environment(\.listItemSpacingEnabled, true)
    }
  }
}

extension StructuredText {
  fileprivate struct UnorderedListItem: View {
    @Environment(\.listItemStyle) private var listItemStyle
    @Environment(\.unorderedListMarker) private var unorderedListMarker

    private let intent: PresentationIntent.IntentType?
    private let content: AttributedSubstring

    init(
      intent: PresentationIntent.IntentType?,
      content: AttributedSubstring
    ) {
      self.intent = intent
      self.content = content
    }

    var body: some View {
      let configuration = ListItemStyleConfiguration(
        marker: .init(
          marker
            .opacity(hidesMarker ? 0 : 1)
            // A bullet is decoration. VoiceOver must not stop on it and read the symbol name.
            // A counter, such as "a." or "ii.", gives the position, so VoiceOver reads it.
            .accessibilityHidden(hidesMarker || !markerIsCounter)
        ),
        block: .init(
          BlockContent(
            parent: intent,
            content: content
          )
        ),
        indentationLevel: indentationLevel
      )
      let resolvedStyle = listItemStyle.resolve(configuration: configuration)

      AnyView(resolvedStyle)
    }

    private var marker: some View {
      content.listMarkerType(for: intent)?.marker(
        ordinal: ordinal, indentationLevel: indentationLevel)
        ?? AnyView(
          unorderedListMarker.resolve(
            configuration: .init(
              indentationLevel: indentationLevel
            )
          )
        )
    }

    private var markerIsCounter: Bool {
      switch content.listMarkerType(for: intent) {
      case .decimal, .lowerAlpha, .upperAlpha, .lowerRoman, .upperRoman: true
      case .disc, .circle, .square, nil: false
      }
    }

    private var ordinal: Int {
      guard case .listItem(let ordinal) = intent?.kind else {
        return 0
      }
      return ordinal
    }

    private var indentationLevel: Int {
      content.runs.first?.presentationIntent?.indentationLevel ?? 0
    }

    private var hidesMarker: Bool {
      content.hidesListMarker(for: intent)
    }
  }
}
