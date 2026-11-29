#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  // MARK: - Overview
  //
  // `overlayTextLayoutCollection` adapts SwiftUI’s `Text.Layout` preference values into a
  // `TextLayoutCollection` that the selection system can query.
  //
  // Text and attachment anchors resolve against the same geometry so selection can traverse them
  // together. Platform interactions use the collection for hit testing and selection geometry.

  extension View {
    func overlayTextLayoutCollection(
      @ViewBuilder content: @escaping (any TextLayoutCollection) -> some View
    ) -> some View {
      // Any nested collection already consumed its copy of the text layouts.
      transformPreference(StandaloneAttachmentBoundsKey.self) { $0.text = [] }
      .backgroundPreferenceValue(Text.LayoutKey.self) { text in
        Color.clear
          .allowsHitTesting(false)
          .accessibilityHidden(true)
          .preference(key: StandaloneAttachmentBoundsKey.self, value: .init(text: text))
      }
      .overlayPreferenceValue(StandaloneAttachmentBoundsKey.self) { value in
        GeometryReader { geometry in
          content(
            LiveTextLayoutCollection(base: value.text, attachments: value.attachments, geometry: geometry)
          )
        }
      }
    }
  }
#endif
