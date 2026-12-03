#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  // MARK: - Overview
  //
  // Converts between points or selection ranges and source ranges.
  //
  // Each layout carries the `TextSourceMap` of its text fragment. A layout character range
  // converts to a source range through that map. Layouts without a map, such as `InlineText`
  // fragments, have no source positions.

  extension TextLayoutCollection {
    /// The source range at a point, or `nil` when the point is outside the content.
    /// When requested, inline objects are excluded. Standalone attachments remain tappable.
    func sourceRange(at point: CGPoint, excludingObjects: Bool = false) -> Range<Int>? {
      guard let layout = layouts.first(where: { $0.frame.contains(point) }) else {
        return nil
      }

      let localPoint = CGPoint(
        x: point.x - layout.origin.x,
        y: point.y - layout.origin.y
      )

      return layout.sourceRange(at: localPoint, excludingObjects: excludingObjects)
    }

    /// The source range of a selection range.
    func sourceRange(for range: TextRange) -> Range<Int>? {
      guard
        contains(range),
        let startMap = layouts[range.start.indexPath.layout].sourceMap,
        let endMap = layouts[range.end.indexPath.layout].sourceMap
      else {
        return nil
      }

      let lowerBound = startMap.sourceOffset(
        forLayoutOffset: localLayoutCharacterIndex(at: range.start)
      )
      let upperBound = endMap.sourceOffset(
        forLayoutOffset: localLayoutCharacterIndex(at: range.end),
        upperBound: true
      )

      return lowerBound..<max(lowerBound, upperBound)
    }

    func sourceRange(visibleIn rectangle: CGRect) -> Range<Int>? {
      var lower: Int?
      var upper: Int?
      for layout in layouts where layout.frame.intersects(rectangle) {
        guard let map = layout.sourceMap, !(layout is StandaloneAttachmentLayout) else { continue }
        let local = rectangle.offsetBy(dx: -layout.origin.x, dy: -layout.origin.y)
        for line in layout.lines where line.typographicBounds.intersects(local) {
          for run in line.runs where run.typographicBounds.intersects(local) {
            for slice in run.slices where slice.typographicBounds.intersects(local) {
              let source = map.sourceRange(forLayoutRange: slice.characterRange)
              guard !source.isEmpty else { continue }
              lower = min(lower ?? source.lowerBound, source.lowerBound)
              upper = max(upper ?? source.upperBound, source.upperBound)
            }
          }
        }
      }
      guard let lower, let upper else { return nil }
      return lower..<upper
    }
  }

  extension TextLayout {
    /// The source range of the character at a layout-local point.
    func sourceRange(at localPoint: CGPoint, excludingObjects: Bool = false) -> Range<Int>? {
      guard let sourceMap else {
        return nil
      }

      for line in lines where line.typographicBounds.contains(localPoint) {
        for run in line.runs {
          for slice in run.slices where slice.typographicBounds.contains(localPoint) {
            if excludingObjects, !(self is StandaloneAttachmentLayout),
               slice.characterRange.lowerBound < attributedString.length,
               let attachment = attributedString.attribute(.textual.attachment, at: slice.characterRange.lowerBound, effectiveRange: nil) as? AnyAttachment,
               case .object = attachment.selectionStyle { return nil }
            let sourceRange = sourceMap.sourceRange(forLayoutRange: slice.characterRange)
            return sourceRange.isEmpty ? nil : sourceRange
          }
        }
      }

      return nil
    }
  }
#endif
