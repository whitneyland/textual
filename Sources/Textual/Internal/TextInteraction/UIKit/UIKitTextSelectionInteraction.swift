#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(UIKit)
  import SwiftUI

  // MARK: - Overview
  //
  // `UIKitTextSelectionInteraction` presents the platform-specific text selection overlay for iOS.
  //
  // The modifier receives a `TextSelectionModel` from `TextSelectionInteraction` and overlays
  // `UIKitTextInteractionOverlay`, which wraps a `UIView` that handles selection gestures and
  // integrates with system edit actions (copy/share). SwiftUI continues to render the text while
  // UIKit manages the selection interaction.

  typealias PlatformTextSelectionInteraction = UIKitTextSelectionInteraction

  struct UIKitTextSelectionInteraction: ViewModifier {
    @Environment(\.textSelection) private var textSelection
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    private let model: TextSelectionModel

    init(model: TextSelectionModel) {
      self.model = model
    }

    func body(content: Content) -> some View {
      content.overlayPreferenceValue(OverflowFrameKey.self) { frames in
        // VoiceOver gestures do not reach the selection gestures, and the overlay still adds an
        // empty stop. VoiceOver users copy and ask through the actions of each text fragment.
        if !voiceOverEnabled {
          UIKitTextInteractionOverlay(
            model: model, overflowFrames: frames, allowsSelection: textSelection.allowsSelection
          )
            .id(textSelection.allowsSelection)
            // The rendered fragments expose text, links, and accessible actions. This overlay
            // handles touch selection and must not appear as a duplicate editable text field.
            .accessibilityHidden(true)
        }
      }
    }
  }
#endif
