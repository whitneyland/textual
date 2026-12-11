#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(UIKit)
  import SwiftUI
  import os
  import UniformTypeIdentifiers

  // MARK: - Overview
  //
  // `UITextInteractionView` implements selection and link interaction on iOS-family platforms.
  //
  // The view sits in an overlay above one or more rendered `Text` fragments. It uses
  // `TextSelectionModel` to translate touch locations into URLs and selection ranges, and it
  // respects `exclusionRects` so embedded scrollable regions can continue to handle gestures.
  // Selection UI is provided by `UITextInteraction` configured for non-editable content.

  final class UITextInteractionView: UIView {
    override var canBecomeFirstResponder: Bool {
      true
    }

    var model: TextSelectionModel
    var exclusionRects: [CGRect]
    var openURL: OpenURLAction
    var textTapAction: TextTapAction?
    var attachmentTapAction: TextTapAction?
    var selectionActions: [TextSelectionAction] = []
    var attachmentContextMenuActions: [TextSelectionAction] = [] {
      didSet {
        attachmentMenuPress.isEnabled = !attachmentContextMenuActions.isEmpty
      }
    }
    var attachmentMenuPresentation: AttachmentMenuPresentation?
    var attachmentPressOrigin: CGPoint?
    lazy var attachmentMenu = UIEditMenuInteraction(delegate: self)
    private lazy var attachmentMenuPress: UILongPressGestureRecognizer = {
      let gesture = UILongPressGestureRecognizer(target: self, action: #selector(handleAttachmentMenuPress(_:)))
      gesture.delegate = self
      gesture.isEnabled = false
      return gesture
    }()
    weak var sourceViewport: TextSourceViewport? {
      didSet {
        guard sourceViewport !== oldValue else { return }
        oldValue?.unregister(self)
        sourceViewport?.register(self)
      }
    }
    private(set) var selectionAnchorEmoji: (range: TextRange, source: Range<Int>, text: String)?

    weak var inputDelegate: (any UITextInputDelegate)?

    let logger = Logger(category: .textInteraction)

    private(set) lazy var _tokenizer = UITextInputStringTokenizer(textInput: self)
    private let selectionInteraction: UITextInteraction
    private let allowsSelection: Bool

    init(
      model: TextSelectionModel,
      exclusionRects: [CGRect],
      openURL: OpenURLAction,
      allowsSelection: Bool = true
    ) {
      self.model = model
      self.exclusionRects = exclusionRects
      self.openURL = openURL
      self.allowsSelection = allowsSelection
      self.selectionInteraction = UITextInteraction(for: .nonEditable)

      super.init(frame: .zero)
      self.backgroundColor = .clear

      setUp()
    }

    required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }

    // UIKit exposes a `UITextInput` view to VoiceOver as a text area, even when SwiftUI hides
    // the overlay. The view covers the text and the controls on top of it, so it took every
    // VoiceOver touch and spoke a few characters. The rendered fragments expose the text.
    override var isAccessibilityElement: Bool {
      get { false }
      set {}
    }

    override var accessibilityElementsHidden: Bool {
      get { true }
      set {}
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
      for exclusionRect in exclusionRects {
        if exclusionRect.contains(point) {
          return false
        }
      }
      guard super.point(inside: point, with: event) else { return false }
      return allowsSelection || attachmentMenuPresentation != nil || availableAttachmentMenuTarget(at: point) != nil
    }

    var selectedSourceRange: Range<Int>? {
      guard let selection = model.selectedRange, !selection.isCollapsed else { return nil }
      return model.sourceRange(for: selection)
    }

    func visibleSourceRange(in rectangle: CGRect) -> Range<Int>? {
      guard let window else { return nil }
      var visible = rectangle.intersection(convert(bounds, to: window))
      var ancestor: UIView? = self
      while let view = ancestor, !visible.isEmpty {
        guard !view.isHidden, view.alpha > 0 else { return nil }
        if view.clipsToBounds { visible = visible.intersection(view.convert(view.bounds, to: window)) }
        ancestor = view.superview
      }
      guard !visible.isEmpty else { return nil }
      return model.sourceRange(visibleIn: convert(visible, from: window))
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
      switch action {
      case #selector(selectAll(_:)):
        return model.pageLimits != nil
      case #selector(copy(_:)), #selector(share(_:)):
        return !(model.selectedRange?.isCollapsed ?? true)
      default:
        return false
      }
    }

    override func selectAll(_ sender: Any?) {
      if let page = model.pageLimits { model.selectedRange = page }
    }

    override func copy(_ sender: Any?) {
      guard let selectedRange = model.selectedRange else {
        return
      }

      let attributedText = model.attributedSourceText(in: selectedRange)
      let formatter = Formatter(attributedText)

      UIPasteboard.general.setItems(
        [
          [
            UTType.plainText.identifier: formatter.plainText(),
            UTType.html.identifier: formatter.html(),
          ]
        ]
      )
    }

    private func setUp() {
      model.selectionWillChange = { [weak self] in
        guard let self else { return }
        self.inputDelegate?.selectionWillChange(self)
      }
      model.selectionDidChange = { [weak self] in
        guard let self else { return }
        self.inputDelegate?.selectionDidChange(self)
      }

      let tapGesture = SourceTapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
      tapGesture.shouldSuppressTap = { [weak self] in self?.attachmentMenuPresentation != nil }
      addGestureRecognizer(tapGesture)
      addGestureRecognizer(attachmentMenuPress)
      tapGesture.require(toFail: attachmentMenuPress)
      addInteraction(attachmentMenu)

      guard allowsSelection else { return }
      selectionInteraction.textInput = self
      selectionInteraction.delegate = self

      for gesture in selectionInteraction.gesturesForFailureRequirements {
        tapGesture.require(toFail: gesture)
        gesture.require(toFail: attachmentMenuPress)
      }

      addInteraction(selectionInteraction)
    }

    @objc private func handleTap(_ gesture: SourceTapGestureRecognizer) {
      if gesture.suppressesTap || attachmentMenuPresentation != nil {
        attachmentMenu.dismissMenu()
        return
      }

      let location = gesture.location(in: self)
      guard model.permitsInteraction(at: location) else { return }

      if let url = model.url(for: location) {
        openURL(url)
        return
      }

      // A tap while text is selected only clears the selection.
      guard !model.clearSelectionInGroup() else {
        return
      }

      let inputUptime = gesture.inputUptime
      if let attachmentTapAction, let sourceRange = model.objectAttachmentSourceRange(at: location) {
        attachmentTapAction(TextTap(sourceRange: sourceRange, inputUptime: inputUptime))
        return
      }

      guard
        let textTapAction,
        let sourceRange = model.textTapSourceRange(at: location)
      else {
        return
      }

      textTapAction(TextTap(sourceRange: sourceRange, inputUptime: inputUptime))
    }

    @objc private func share(_ sender: Any?) {
      guard let selectedRange = model.selectedRange else {
        return
      }

      let attributedText = model.attributedSourceText(in: selectedRange)
      let itemSource = TextActivityItemSource(attributedString: attributedText)

      let activityViewController = UIActivityViewController(
        activityItems: [itemSource],
        applicationActivities: nil
      )

      if let popover = activityViewController.popoverPresentationController {
        let rect =
          model.selectionRects(for: selectedRange)
          .last?.rect.integral ?? .zero
        popover.sourceView = self
        popover.sourceRect = rect
      }

      if let windowScene = window?.windowScene,
        let viewController = windowScene.windows.first?.rootViewController
      {
        viewController.present(activityViewController, animated: true)
      }
    }
  }

  private final class SourceTapGestureRecognizer: UITapGestureRecognizer {
    var shouldSuppressTap: (() -> Bool)?
    private(set) var suppressesTap = false
    private(set) var inputUptime: TimeInterval?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
      suppressesTap = shouldSuppressTap?() == true
      inputUptime = nil
      super.touchesBegan(touches, with: event)
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
      inputUptime = touches.first?.timestamp
      super.touchesEnded(touches, with: event)
    }
  }

  extension UITextInteractionView: UITextInteractionDelegate {
    func interactionShouldBegin(_ interaction: UITextInteraction, at point: CGPoint) -> Bool {
      logger.debug("interactionShouldBegin(at: \(point.logDescription)) -> true")
      selectionAnchorEmoji = nil
      guard attachmentMenuPresentation == nil, availableAttachmentMenuTarget(at: point) == nil else {
        return false
      }
      guard model.selectedRange != nil || model.permitsInteraction(at: point) else { return false }
      if model.sourceRange(at: point) != nil, let range = model.characterRange(at: point) {
        let text = model.text(in: range)
        if text.count == 1, text.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }),
          let source = model.sourceRange(for: range)
        {
          selectionAnchorEmoji = (range, source, text)
        }
      }
      return true
    }

    func interactionWillBegin(_ interaction: UITextInteraction) {
      logger.debug("interactionWillBegin")
      _ = self.becomeFirstResponder()
    }

    func interactionDidEnd(_ interaction: UITextInteraction) {
      logger.debug("interactionDidEnd")
      selectionAnchorEmoji = nil
    }
  }

  extension Logger.Textual.Category {
    fileprivate static let textInteraction = Self(rawValue: "textInteraction")
  }
#endif
