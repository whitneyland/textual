#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(UIKit)
  import UIKit

  extension UITextInteractionView: UIGestureRecognizerDelegate,
    @preconcurrency UIEditMenuInteractionDelegate
  {
    struct AttachmentMenuPresentation {
      let identifier = UUID().uuidString
      let target: AttachmentContextMenuTarget

      @MainActor func matches(_ configuration: UIEditMenuConfiguration) -> Bool {
        configuration.identifier as? String == identifier
      }
    }

    func availableAttachmentMenuTarget(at point: CGPoint) -> AttachmentContextMenuTarget? {
      guard !attachmentContextMenuActions.isEmpty,
        let target = model.attachmentContextMenuTarget(at: point),
        attachmentContextMenuActions.contains(where: { $0.isAvailable(for: target.sourceRange) })
      else { return nil }
      return target
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      let point = touch.location(in: self)
      guard attachmentMenuPresentation == nil, availableAttachmentMenuTarget(at: point) != nil else {
        return false
      }
      attachmentPressOrigin = point
      return true
    }

    @objc func handleAttachmentMenuPress(_ gesture: UILongPressGestureRecognizer) {
      guard gesture.state == .began, window != nil, let origin = attachmentPressOrigin,
        let target = availableAttachmentMenuTarget(at: origin),
        target.frame.contains(gesture.location(in: self))
      else { return }

      _ = model.clearSelectionInGroup()
      let presentation = AttachmentMenuPresentation(target: target)
      attachmentMenuPresentation = presentation
      attachmentMenu.presentEditMenu(
        with: UIEditMenuConfiguration(identifier: presentation.identifier as NSString, sourcePoint: origin)
      )
    }

    func editMenuInteraction(
      _ interaction: UIEditMenuInteraction,
      menuFor configuration: UIEditMenuConfiguration,
      suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
      guard let presentation = attachmentMenuPresentation, presentation.matches(configuration) else {
        return nil
      }
      let range = presentation.target.sourceRange
      let actions = attachmentContextMenuActions.filter { $0.isAvailable(for: range) }.map { action in
        UIAction(
          title: action.title,
          image: action.systemImage.flatMap { UIImage(systemName: $0) },
          identifier: UIAction.Identifier("Textual.\(action.id)")
        ) { [weak self] _ in
          guard let self, self.model.attachmentContextMenuTarget(at: configuration.sourcePoint)?.sourceRange == range,
            let current = self.attachmentContextMenuActions.first(where: { $0.id == action.id }),
            current.isAvailable(for: range)
          else { return }
          if current.clearsSelection { _ = self.model.clearSelectionInGroup() }
          current.handler(range)
        }
      }
      return UIMenu(children: actions)
    }

    func editMenuInteraction(
      _ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration
    ) -> CGRect {
      guard let presentation = attachmentMenuPresentation, presentation.matches(configuration) else {
        return .null
      }
      return presentation.target.frame.intersection(bounds)
    }

    func editMenuInteraction(
      _ interaction: UIEditMenuInteraction,
      willDismissMenuFor configuration: UIEditMenuConfiguration,
      animator: any UIEditMenuInteractionAnimating
    ) {
      animator.addCompletion { [weak self] in
        guard let self, self.attachmentMenuPresentation?.matches(configuration) == true else { return }
        self.attachmentMenuPresentation = nil
      }
    }
  }
#endif
