#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(UIKit)
  import SwiftUI

  // MARK: - Overview
  //
  // `UIKitTextInteractionOverlay` bridges the shared `TextSelectionModel` into a `UIView`.
  //
  // The overlay reads exclusion rectangles for hit-testing. This allows embedded scrollable regions (like
  // code blocks) to receive touch events while the parent handles text selection. The view hosts
  // a `UITextInteraction` configured for selection and implements the `UITextInput` surface that
  // UIKit uses for selection behavior.

  struct UIKitTextInteractionOverlay: UIViewRepresentable {
    private let model: TextSelectionModel
    private let overflowFrames: [CGRect]

    private let allowsSelection: Bool

    init(model: TextSelectionModel, overflowFrames: [CGRect], allowsSelection: Bool) {
      self.model = model
      self.overflowFrames = overflowFrames
      self.allowsSelection = allowsSelection
    }

    func makeUIView(context: Context) -> UITextInteractionView {
      let view = UITextInteractionView(
        model: model,
        exclusionRects: overflowFrames,
        openURL: context.environment.openURL,
        allowsSelection: allowsSelection
      )
      view.textTapAction = context.environment.textTapAction
      view.attachmentTapAction = context.environment.attachmentTapAction
      view.selectionActions = context.environment.textSelectionActions
      view.attachmentContextMenuActions = context.environment.attachmentContextMenuActions
      view.sourceViewport = context.environment.textSourceViewport
      model.setPageInteractionRange(context.environment.pageInteractionRange)
      return view
    }

    func updateUIView(_ uiView: UITextInteractionView, context: Context) {
      uiView.model = model
      uiView.exclusionRects = overflowFrames
      uiView.openURL = context.environment.openURL
      uiView.textTapAction = context.environment.textTapAction
      uiView.attachmentTapAction = context.environment.attachmentTapAction
      uiView.selectionActions = context.environment.textSelectionActions
      uiView.attachmentContextMenuActions = context.environment.attachmentContextMenuActions
      uiView.sourceViewport = context.environment.textSourceViewport
      model.setPageInteractionRange(context.environment.pageInteractionRange)
    }
  }
#endif
