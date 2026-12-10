import SwiftUI

// MARK: - Overview
//
// `TextLinkInteraction` adds lightweight link tapping to a `Text` fragment.
//
// SwiftUI resolves a `Text.Layout` for each fragment and publishes it through the `Text.LayoutKey`
// preference. This modifier reads the anchored layout, converts tap locations to layout-local
// coordinates, and looks for the first run whose typographic bounds contains the tap. When a run
// has a `url`, the modifier invokes the environment’s `openURL` action.

struct TextLinkInteraction: ViewModifier {
  @Environment(\.openURL) private var openURL
  @Environment(\.textTapAction) private var textTapAction
  @Environment(\.attachmentTapAction) private var attachmentTapAction
  @Environment(\.pageInteractionRange) private var pageRange
  #if TEXTUAL_ENABLE_TEXT_SELECTION
    @Environment(\.textSelection) private var textSelection
  #endif

  func body(content: Content) -> some View {
    #if TEXTUAL_ENABLE_LINKS
      content
        .overlayPreferenceValue(Text.LayoutKey.self) { value in
          if let anchoredLayout = value.first {
            GeometryReader { geometry in
              Color.clear
                .contentShape(.rect)
                .gesture(
                  tap(
                    origin: geometry[anchoredLayout.origin],
                    layout: anchoredLayout.layout
                  )
                )
            }
          }
        }
    #else
      content
    #endif
  }

  #if TEXTUAL_ENABLE_LINKS
    private func tap(origin: CGPoint, layout: Text.Layout) -> some Gesture {
      SpatialTapGesture()
        .onEnded { value in
          let localPoint = CGPoint(
            x: value.location.x - origin.x,
            y: value.location.y - origin.y
          )
          #if TEXTUAL_ENABLE_TEXT_SELECTION
            if let pageRange {
              let live = LiveTextLayout(base: layout, origin: .zero)
              guard let source = live.sourceRange(at: localPoint, includingLineGaps: true),
                source.clamped(to: pageRange) == source else { return }
            }
          #endif
          let runs = layout.flatMap(\.self)
          let run = runs.first { run in
            run.typographicBounds.rect.contains(localPoint)
          }
          guard let url = run?.url else {
            handleTextTap(at: localPoint, layout: layout)
            return
          }
          openURL(url)
        }
    }

    private func handleTextTap(at localPoint: CGPoint, layout: Text.Layout) {
      #if TEXTUAL_ENABLE_TEXT_SELECTION
        // With selection enabled, the platform selection interaction handles text taps.
        guard !textSelection.allowsSelection else { return }
        let live = LiveTextLayout(base: layout, origin: .zero)
        if let attachmentTapAction, let sourceRange = live.objectAttachmentSourceRange(at: localPoint) {
          attachmentTapAction(TextTap(sourceRange: sourceRange))
          return
        }
        guard
          let textTapAction,
          let sourceRange = live.sourceRange(at: localPoint, excludingObjects: true, includingLineGaps: true)
        else {
          return
        }
        textTapAction(TextTap(sourceRange: sourceRange))
      #endif
    }
  #endif
}
