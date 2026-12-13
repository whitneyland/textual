#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI

  // MARK: - Overview
  //
  // Converts between points or selection ranges and source ranges.
  //
  // Each layout carries the `TextSourceMap` of its text fragment. A layout character range
  // converts to a source range through that map. Layouts without a map, such as `InlineText`
  // fragments, have no source positions.

  struct AttachmentContextMenuTarget {
    let sourceRange: Range<Int>
    let frame: CGRect
  }

  extension TextLayoutCollection {
    /// The source range at a point, or `nil` when the point is outside the content.
    /// When requested, inline objects are excluded. Standalone attachments remain tappable.
    func sourceRange(
      at point: CGPoint, excludingObjects: Bool = false, includingLineGaps: Bool = false
    ) -> Range<Int>? {
      guard let layout = layouts.first(where: { $0.frame.contains(point) }) else {
        return nil
      }

      let localPoint = CGPoint(
        x: point.x - layout.origin.x,
        y: point.y - layout.origin.y
      )

      return layout.sourceRange(
        at: localPoint, excludingObjects: excludingObjects, includingLineGaps: includingLineGaps
      )
    }

    /// The source range of the inline object attachment at a point, or `nil` for text, links,
    /// and standalone attachments.
    func objectAttachmentSourceRange(at point: CGPoint) -> Range<Int>? {
      guard let layout = layouts.first(where: { $0.frame.contains(point) }) else {
        return nil
      }
      return layout.objectAttachmentSourceRange(
        at: CGPoint(x: point.x - layout.origin.x, y: point.y - layout.origin.y)
      )
    }

    /// The object at this point, including linked and standalone attachments.
    func attachmentContextMenuTarget(at point: CGPoint) -> AttachmentContextMenuTarget? {
      for layout in layouts where layout.frame.contains(point) {
        let localPoint = CGPoint(x: point.x - layout.origin.x, y: point.y - layout.origin.y)
        if let target = layout.attachmentContextMenuTarget(at: localPoint) { return target }
      }
      return nil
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

    /// The first and last selectable slices whose complete source lies on the page.
    func selectableRange(in page: Range<Int>, intersecting target: Range<Int>? = nil) -> TextRange? {
      guard !page.isEmpty else { return nil }
      var start: TextPosition?
      var end: TextPosition?
      for (layoutIndex, layout) in layouts.enumerated() {
        guard let map = layout.sourceMap, let local = map.layoutRange(forSourceRange: target?.clamped(to: page) ?? page),
          !local.isEmpty else { continue }
        for (lineIndex, line) in layout.lines.enumerated() where line.characterRange.overlaps(local) {
          for (runIndex, run) in line.runs.enumerated() {
            for (sliceIndex, slice) in run.slices.enumerated() where slice.characterRange.overlaps(local) {
              let source = map.sourceRange(forLayoutRange: slice.characterRange)
              guard !source.isEmpty, source.clamped(to: page) == source else { continue }
              let path = IndexPath(runSlice: sliceIndex, run: runIndex, line: lineIndex, layout: layoutIndex)
              if start == nil { start = TextPosition(indexPath: path, affinity: .downstream) }
              end = TextPosition(indexPath: path, affinity: .upstream)
            }
          }
        }
      }
      guard let start, let end else { return nil }
      return TextRange(start: start, end: end)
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
    func sourceRange(
      at localPoint: CGPoint, excludingObjects: Bool = false, includingLineGaps: Bool = false
    ) -> Range<Int>? {
      guard let sourceMap else {
        return nil
      }

      for line in lines where line.typographicBounds.contains(localPoint) {
        for run in line.runs {
          for slice in run.slices where slice.typographicBounds.contains(localPoint) {
            return sourceRange(for: slice, using: sourceMap, excludingObjects: excludingObjects)
          }
        }
      }

      guard includingLineGaps else { return nil }
      // Only bridge adjacent lines within this text fragment. Paragraph spacing belongs to the page.
      for (upper, lower) in zip(lines, lines.dropFirst()) {
        let top = upper.typographicBounds.maxY
        let bottom = lower.typographicBounds.minY
        guard localPoint.y >= top, localPoint.y < bottom else { continue }
        guard let upperSlice = nearestTextSlice(on: upper, atX: localPoint.x),
              let lowerSlice = nearestTextSlice(on: lower, atX: localPoint.x) else { return nil }
        let slice = localPoint.y <= (top + bottom) / 2 ? upperSlice : lowerSlice
        return sourceRange(for: slice, using: sourceMap, excludingObjects: excludingObjects)
      }
      return nil
    }

    /// The source range of the inline object attachment at a layout-local point.
    func objectAttachmentSourceRange(at localPoint: CGPoint) -> Range<Int>? {
      guard let sourceMap, !(self is StandaloneAttachmentLayout) else { return nil }
      for line in lines where line.typographicBounds.contains(localPoint) {
        for run in line.runs where run.url == nil {
          for slice in run.slices where slice.typographicBounds.contains(localPoint) {
            guard isObjectAttachment(slice) else { return nil }
            let range = sourceMap.sourceRange(forLayoutRange: slice.characterRange)
            return range.isEmpty ? nil : range
          }
        }
      }
      return nil
    }

    func attachmentContextMenuTarget(at localPoint: CGPoint) -> AttachmentContextMenuTarget? {
      guard let sourceMap else { return nil }
      for line in lines where line.typographicBounds.contains(localPoint) {
        for run in line.runs where run.typographicBounds.contains(localPoint) {
          // The renderer draws a one-slice attachment into the full run bounds.
          // For a run with several slices, use only the slice under the touch.
          let slices = run.slices
          let slice = slices.count == 1 ? slices.first : slices.first {
            $0.typographicBounds.contains(localPoint)
          }
          guard let slice, slice.characterRange.count == 1, isObjectAttachment(slice) else { continue }
          let range = sourceMap.sourceRange(forLayoutRange: slice.characterRange)
          guard !range.isEmpty, sourceMap.layoutRange(forSourceRange: range) == slice.characterRange else {
            continue
          }
          let frame = slices.count == 1 ? run.typographicBounds : slice.typographicBounds
          return AttachmentContextMenuTarget(
            sourceRange: range, frame: frame.offsetBy(dx: origin.x, dy: origin.y)
          )
        }
      }
      return nil
    }

    private func isObjectAttachment(_ slice: any TextRunSlice) -> Bool {
      guard slice.characterRange.lowerBound < attributedString.length,
        let attachment = attributedString.attribute(
          .textual.attachment, at: slice.characterRange.lowerBound, effectiveRange: nil) as? AnyAttachment
      else { return false }
      if case .object = attachment.selectionStyle { return true }
      return false
    }

    /// Find the closest character inside the line's horizontal span, ignoring spaces at either end.
    private func nearestTextSlice(on line: any TextLine, atX x: CGFloat) -> (any TextRunSlice)? {
      let text = attributedString.string as NSString
      let nonWhitespace = CharacterSet.whitespacesAndNewlines.inverted
      var left = CGFloat.infinity
      var right = -CGFloat.infinity
      var nearest: (any TextRunSlice)?
      var shortestDistance = CGFloat.infinity
      for run in line.runs {
        for slice in run.slices {
          let rect = slice.typographicBounds
          let range = NSRange(slice.characterRange)
          guard rect.width > 0, NSMaxRange(range) <= text.length,
                text.rangeOfCharacter(from: nonWhitespace, options: [], range: range).location != NSNotFound
          else { continue }
          left = min(left, rect.minX)
          right = max(right, rect.maxX)
          let distance = max(rect.minX - x, x - rect.maxX, 0)
          if distance < shortestDistance {
            shortestDistance = distance
            nearest = slice
          }
        }
      }
      return x >= left && x < right ? nearest : nil
    }

    private func sourceRange(
      for slice: any TextRunSlice, using sourceMap: TextSourceMap, excludingObjects: Bool
    ) -> Range<Int>? {
      if excludingObjects, !(self is StandaloneAttachmentLayout), isObjectAttachment(slice) { return nil }
      let range = sourceMap.sourceRange(forLayoutRange: slice.characterRange)
      return range.isEmpty ? nil : range
    }
  }
#endif
