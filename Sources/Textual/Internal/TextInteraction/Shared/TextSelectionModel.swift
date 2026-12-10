#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  // MARK: - Overview
  //
  // `TextSelectionModel` is the shared state object that backs selection and interaction.
  //
  // Platform views (AppKit/UIKit) mutate `selectedRange` in response to gestures and editing
  // commands. The model delegates layout-specific work to a `TextLayoutCollection`, which can be
  // rebuilt at any time as SwiftUI resolves new `Text.Layout` values. When the layout collection
  // changes, the model attempts to reconcile the current selection into the new layout so the
  // selection stays stable across updates.

  @Observable
  final class TextSelectionModel {
    var selectedRange: TextRange? {
      get { selection }
      set { selection = newValue.flatMap(clampToPage) }
    }

    private var selection: TextRange? {
      willSet {
        selectionWillChange?()
      }
      didSet {
        if selection != nil {
          coordinator?.modelDidSelectText(self)
        }
        selectionDidChange?()
      }
    }

    @ObservationIgnored
    var selectionWillChange: (() -> Void)?

    @ObservationIgnored
    var selectionDidChange: (() -> Void)?

    @ObservationIgnored
    private var layoutCollection: any TextLayoutCollection

    @ObservationIgnored private var pageRange: Range<Int>?
    @ObservationIgnored private var cachedPageLimits: TextRange??

    var pageLimits: TextRange? {
      guard let pageRange else { return nil }
      if let cachedPageLimits { return cachedPageLimits }
      let limits = layoutCollection.selectableRange(in: pageRange)
      cachedPageLimits = .some(limits)
      return limits
    }

    func setPageInteractionRange(_ range: Range<Int>?) {
      guard pageRange != range else { return }
      pageRange = range
      cachedPageLimits = nil
      if selection != nil { selectedRange = nil }
    }

    func permitsInteraction(at point: CGPoint) -> Bool {
      guard let pageRange else { return true }
      guard let source = sourceRange(at: point) ?? textTapSourceRange(at: point) else { return false }
      return !source.isEmpty && source.clamped(to: pageRange) == source
    }

    func clampToPage(_ range: TextRange) -> TextRange? {
      guard pageRange != nil else { return range }
      guard let pageLimits else { return nil }
      let start = max(range.start, pageLimits.start)
      let end = min(range.end, pageLimits.end)
      guard start <= end else { return nil }
      return TextRange(start: start, end: end)
    }

    func clampToPage(_ position: TextPosition) -> TextPosition? {
      guard pageRange != nil else { return position }
      guard let pageLimits else { return nil }
      return min(max(position, pageLimits.start), pageLimits.end)
    }

    @ObservationIgnored
    private weak var coordinator: TextSelectionCoordinator?

    init(
      layoutCollection: any TextLayoutCollection = EmptyTextLayoutCollection(),
      coordinator: TextSelectionCoordinator? = nil
    ) {
      self.layoutCollection = layoutCollection
      setCoordinator(coordinator)
    }

    func setLayoutCollection(_ layoutCollection: any TextLayoutCollection) {
      guard !layoutCollection.isEqual(to: self.layoutCollection) else {
        return
      }

      let oldLayoutCollection = self.layoutCollection
      self.layoutCollection = layoutCollection
      cachedPageLimits = nil

      guard let selectedRange else { return }
      if layoutCollection.needsPositionReconciliation(with: oldLayoutCollection) {
        self.selectedRange = layoutCollection.reconcileRange(selectedRange, from: oldLayoutCollection)
      } else if pageRange != nil, clampToPage(selectedRange) != selectedRange {
        self.selectedRange = selectedRange
      }
    }

    func setCoordinator(_ coordinator: TextSelectionCoordinator?) {
      if self.coordinator === coordinator {
        return
      }

      self.coordinator = coordinator
      coordinator?.register(self)
    }

    func url(for point: CGPoint) -> URL? {
      layoutCollection.url(for: point)
    }

    func layoutIndex(of layout: Text.Layout) -> Int? {
      layoutCollection.index(of: layout)
    }

    /// Clears the selection in this model and in the other models of its coordinator.
    /// Returns `true` when a selection existed.
    func clearSelectionInGroup() -> Bool {
      if let coordinator {
        return coordinator.clearSelection()
      }
      guard selectedRange != nil else {
        return false
      }
      selectedRange = nil
      return true
    }

    /// The source range of the text at a point, or `nil` when the point is not on text.
    func sourceRange(at point: CGPoint) -> Range<Int>? {
      layoutCollection.sourceRange(at: point)
    }

    func objectAttachmentSourceRange(at point: CGPoint) -> Range<Int>? {
      layoutCollection.objectAttachmentSourceRange(at: point)
    }

    func attachmentContextMenuTarget(at point: CGPoint) -> AttachmentContextMenuTarget? {
      guard let target = layoutCollection.attachmentContextMenuTarget(at: point) else { return nil }
      if let pageRange, target.sourceRange.clamped(to: pageRange) != target.sourceRange { return nil }
      return target
    }

    func textTapSourceRange(at point: CGPoint) -> Range<Int>? {
      layoutCollection.sourceRange(at: point, excludingObjects: true, includingLineGaps: true)
    }

    /// The source range of a selection range.
    func sourceRange(for range: TextRange) -> Range<Int>? {
      layoutCollection.sourceRange(for: range)
    }

    func sourceRange(visibleIn rectangle: CGRect) -> Range<Int>? {
      guard let visible = layoutCollection.sourceRange(visibleIn: rectangle) else { return nil }
      guard let pageRange else { return visible }
      let clamped = visible.clamped(to: pageRange)
      return clamped.isEmpty ? nil : clamped
    }
  }

  extension TextSelectionModel {
    var hasText: Bool {
      pageRange == nil ? layoutCollection.stringLength > 0 : pageLimits != nil
    }

    var startPosition: TextPosition {
      pageLimits?.start ?? layoutCollection.startPosition
    }

    var endPosition: TextPosition {
      pageLimits?.end ?? layoutCollection.endPosition
    }

    func attributedText(in range: TextRange) -> NSAttributedString {
      layoutCollection.attributedText(in: range)
    }

    func attributedSourceText(in range: TextRange) -> NSAttributedString {
      layoutCollection.attributedText(in: range, restoringSource: true)
    }

    func text(in range: TextRange) -> String {
      attributedText(in: range).string
    }

    func position(from position: TextPosition, offset: Int) -> TextPosition? {
      layoutCollection.position(from: position, offset: offset)
    }

    func offset(from: TextPosition, to: TextPosition) -> Int {
      guard
        let fromIndex = layoutCollection.characterIndex(at: from),
        let toIndex = layoutCollection.characterIndex(at: to)
      else {
        return 0
      }
      return toIndex - fromIndex
    }

    func firstRect(for range: TextRange) -> CGRect {
      layoutCollection.firstRect(for: range)
    }

    func caretRect(for position: TextPosition) -> CGRect {
      layoutCollection.caretRect(for: position)
    }

    func selectionRects(for range: TextRange) -> [TextSelectionRect] {
      layoutCollection.selectionRects(for: range)
    }

    func selectionRects(for range: TextRange, layout: Text.Layout) -> [TextSelectionRect] {
      layoutCollection.selectionRects(for: range, layout: layout)
    }

    func closestPosition(to point: CGPoint) -> TextPosition? {
      layoutCollection.closestPosition(to: point).flatMap(clampToPage)
    }

    func closestPosition(to point: CGPoint, within range: TextRange) -> TextPosition? {
      guard layoutCollection.contains(range),
        let position = closestPosition(to: point)
      else { return nil }
      if position <= range.start { return range.start }
      if position >= range.end { return range.end }
      return position
    }

    func isPositionAtBlockBoundary(_ position: TextPosition) -> Bool {
      layoutCollection.isPositionAtBlockBoundary(position)
    }

    func positionAbove(_ position: TextPosition, anchor: TextPosition) -> TextPosition? {
      layoutCollection.positionAbove(position, anchor: anchor)
    }

    func positionBelow(_ position: TextPosition, anchor: TextPosition) -> TextPosition? {
      layoutCollection.positionBelow(position, anchor: anchor)
    }

    func characterRange(at point: CGPoint) -> TextRange? {
      layoutCollection.characterRange(at: point).flatMap(clampToPage)
    }

    func blockStart(for position: TextPosition) -> TextPosition? {
      layoutCollection.blockStart(for: position)
    }

    func blockEnd(for position: TextPosition) -> TextPosition? {
      layoutCollection.blockEnd(for: position)
    }

    func blockRange(for position: TextPosition) -> TextRange? {
      layoutCollection.blockRange(for: position)
    }

    @available(macOS 10.0, *)
    @available(iOS, unavailable)
    @available(visionOS, unavailable)
    func wordRange(for position: TextPosition) -> TextRange? {
      layoutCollection.wordRange(for: position)
    }

    @available(macOS 10.0, *)
    @available(iOS, unavailable)
    @available(visionOS, unavailable)
    func nextWord(from position: TextPosition) -> TextPosition? {
      layoutCollection.nextWord(from: position)
    }

    @available(macOS 10.0, *)
    @available(iOS, unavailable)
    @available(visionOS, unavailable)
    func previousWord(from position: TextPosition) -> TextPosition? {
      layoutCollection.previousWord(from: position)
    }
  }
#endif
