#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI
  #if canImport(UIKit)
    import UIKit
  #endif

  /// The visible portion of a measured text fragment. Offsets are absolute UTF-16
  /// document positions. Rectangles use the decoration model's coordinate space.
  public struct TextPassageGeometry {
    public struct Selection {
      public let rect: CGRect
      public let isRightToLeft: Bool
      public let containsStart: Bool
      public let containsEnd: Bool
    }

    public let sourceRange: Range<Int>
    public let lines: [TextViewportBreakUnit]

    // Reuse Textual's selection geometry, including run direction, shaping and
    // caret affinity. This snapshot has no dependency on the user's selection.
    private final class Fragment: TextLayoutCollection {
      let layouts: [any TextLayout]
      init(_ layout: any TextLayout) { layouts = [layout] }

      func isEqual(to other: any TextLayoutCollection) -> Bool { self === (other as? Fragment) }
      func needsPositionReconciliation(with other: any TextLayoutCollection) -> Bool { !isEqual(to: other) }
      func index(of layout: Text.Layout) -> Int? {
        (layouts.first as? LiveTextLayout)?.base == layout ? 0 : nil
      }
    }

    private let fragment: Fragment
    private let map: TextSourceMap

    #if canImport(UIKit)
      /// Scrolling can change without replacing the passage. Keep the measured
      /// coordinate system and follow the current renderer for this fragment.
      @MainActor public final class HorizontalOverflow {
        private weak var model: TextDecorationModel?
        private weak var bucket: TextDecorationBucket?
        private let sourceOffset: Int
        private let fragmentX: CGFloat

        init(model: TextDecorationModel, bucket: TextDecorationBucket, fragmentX: CGFloat) {
          self.model = model
          self.bucket = bucket
          self.sourceOffset = bucket.sourceRange.lowerBound
          self.fragmentX = fragmentX
        }

        private var view: DecorationView? {
          // SwiftUI can remount a fragment without changing the page range.
          if bucket?.registeredModel !== model || bucket?.sourceRange.lowerBound != sourceOffset {
            bucket = model?.passageBucket(at: sourceOffset)
          }
          return bucket?.passageView
        }

        public func viewport(in container: UIView) -> (bounds: CGRect, originX: CGFloat)? {
          guard let view, view.window === container.window, let scroll = view.horizontalScroller else { return nil }
          return (scroll.convert(scroll.bounds, to: container),
                  view.convert(view.bounds, to: container).minX - fragmentX)
        }

        /// Reveal a rectangle in the same coordinates as the measured lines.
        public func reveal(_ rect: CGRect) {
          view?.revealHorizontally(rect.offsetBy(dx: -fragmentX, dy: 0), alignWideContent: true)
        }
      }

      public internal(set) var overflow: HorizontalOverflow?
    #endif

    init?(
      layout: any TextLayout, sourceMap: TextSourceMap, lines: [TextViewportBreakUnit],
      visibleRange: Range<Int>
    ) {
      let clipped = sourceMap.sourceRange.clamped(to: visibleRange)
      guard !clipped.isEmpty else { return nil }
      let visible = lines.compactMap { line -> TextViewportBreakUnit? in
        let range = line.sourceRange.clamped(to: clipped)
        guard !range.isEmpty, line.kind != .attachment else { return nil }
        return .init(sourceRange: range, frame: line.frame, kind: line.kind)
      }
      guard let first = visible.first, let last = visible.last else { return nil }
      self.lines = visible
      sourceRange = first.sourceRange.lowerBound..<last.sourceRange.upperBound
      fragment = Fragment(layout)
      map = sourceMap
    }

    /// Keep the existing shaping and positions when a destination begins mid-line.
    public func clipped(to range: Range<Int>) -> Self? {
      guard let layout = fragment.layouts.first else { return nil }
      let clipped = sourceRange.clamped(to: range)
      guard !clipped.isEmpty else { return nil }
      let units = lines.compactMap { line -> TextViewportBreakUnit? in
        let part = line.sourceRange.clamped(to: clipped)
        guard !part.isEmpty else { return nil }
        if part == line.sourceRange { return line }
        let bounds = selectionRects(in: part).reduce(CGRect.null) { $0.union($1.rect) }
        return .init(sourceRange: part, frame: bounds.isNull ? line.frame : bounds, kind: line.kind)
      }
      var result = Self(layout: layout, sourceMap: map, lines: units, visibleRange: clipped)
      #if canImport(UIKit)
        result?.overflow = overflow
      #endif
      return result
    }

    // A SwiftUI run slice can span multiple UTF-16 units. Keep the entire
    // rendered cluster when an input range ends inside that slice.
    private func positions(in range: Range<Int>) -> TextRange? {
      fragment.selectableRange(in: sourceRange, intersecting: range)
    }

    public func caretRect(at offset: Int) -> CGRect? {
      guard sourceRange.lowerBound...sourceRange.upperBound ~= offset else { return nil }
      // At a shared line boundary the caret belongs to the next visible line.
      if offset < sourceRange.upperBound, let next = positions(in: offset..<(offset + 1)) {
        return fragment.caretRect(for: next.start)
      }
      guard let previous = positions(in: sourceRange.lowerBound..<offset) else { return nil }
      return fragment.caretRect(for: previous.end)
    }

    public func selectionRects(in range: Range<Int>) -> [Selection] {
      guard let span = positions(in: range) else { return [] }
      return fragment.selectionRects(for: span).map {
        Selection(rect: $0.rect, isRightToLeft: $0.layoutDirection == .rightToLeft,
                  containsStart: $0.containsStart, containsEnd: $0.containsEnd)
      }
    }

    public func closestOffset(to point: CGPoint, within range: Range<Int>) -> Int? {
      let clipped = range.clamped(to: sourceRange)
      guard !clipped.isEmpty else {
        return range.isEmpty && (sourceRange.lowerBound...sourceRange.upperBound).contains(range.lowerBound)
          ? range.lowerBound : nil
      }
      guard let position = fragment.closestPosition(to: point) else { return nil }
      let local = fragment.localLayoutCharacterIndex(at: position)
      let offset = map.sourceOffset(forLayoutOffset: local, upperBound: position.affinity == .upstream)
      return min(max(offset, clipped.lowerBound), clipped.upperBound)
    }

    public func characterRange(at point: CGPoint) -> Range<Int>? {
      guard lines.contains(where: { $0.frame.contains(point) }),
        let text = fragment.characterRange(at: point)
      else { return nil }
      let range = map.sourceRange(forLayoutRange: fragment.localCharacterRange(at: text.start.indexPath))
      guard !range.isEmpty, range.clamped(to: sourceRange) == range else { return nil }
      return range
    }

    public func isRightToLeft(at offset: Int) -> Bool {
      guard offset >= sourceRange.lowerBound, offset <= sourceRange.upperBound else { return false }
      let index = min(offset, sourceRange.upperBound - 1)
      guard let span = positions(in: index..<(index + 1)) else { return false }
      return fragment.layoutDirection(at: span.start.indexPath) == .rightToLeft
    }
  }
#endif
