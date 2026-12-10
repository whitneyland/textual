import SwiftUI

enum TextViewportGeometry: Equatable {
  case attachment(sourceRange: Range<Int>, frame: CGRect, isInTable: Bool = false)
  #if TEXTUAL_ENABLE_TEXT_SELECTION
    case text(
      layout: Text.Layout, sourceMap: TextSourceMap, origin: CGPoint, fragmentFrame: CGRect,
      kind: TextViewportBreakUnit.Kind = .line
    )
  #endif

  var sourceRange: Range<Int> {
    switch self {
    case .attachment(let sourceRange, _, _): sourceRange
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      case .text(_, let sourceMap, _, _, _): sourceMap.sourceRange
    #endif
    }
  }

  func firstVisibleLine(in viewport: CGRect) -> TextViewportLine? {
    line(intersecting: viewport) { !$0.isEmpty }
  }

  func line(at sourceOffset: Int) -> TextViewportLine? {
    line { $0.contains(sourceOffset) }
  }

  var affectsBreaks: Bool {
    switch self {
    case .attachment(_, _, let isInTable): !isInTable
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      case .text(_, _, _, _, let kind): kind != .tableRow && kind != .separator
    #endif
    }
  }

  func intersects(_ verticalRange: Range<CGFloat>?) -> Bool {
    guard let verticalRange else { return true }
    let frame: CGRect
    switch self {
    case .attachment(_, let bounds, _): frame = bounds
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      case .text(_, _, _, let bounds, _): frame = bounds
    #endif
    }
    return frame.minY < verticalRange.upperBound && verticalRange.lowerBound < frame.maxY
  }

  func breakUnits() -> [TextViewportBreakUnit] {
    guard affectsBreaks else { return [] }
    switch self {
    case .attachment(let sourceRange, let frame, _):
      guard !frame.isEmpty else { return [] }
      return [.init(sourceRange: sourceRange, frame: frame, kind: .attachment)]
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      case .text(let layout, let sourceMap, let origin, let fragmentFrame, let kind):
        // The table publishes complete rows after layout. Its cell fragments still supply
        // normal line geometry for the decoration and scroll-mode APIs.
        guard fragmentFrame.height > 0 else { return [] }
        if sourceMap.segments.count == 1, sourceMap.segments.first?.isIdentity == false {
          return [.init(sourceRange: sourceMap.sourceRange, frame: fragmentFrame, kind: .attachment)]
        }

        let layoutOrigin = CGPoint(x: origin.x + fragmentFrame.minX, y: origin.y + fragmentFrame.minY)
        let textLayout = LiveTextLayout(base: layout, origin: layoutOrigin)
        let lines = textLayout.lines.compactMap { $0 as? LiveTextLine }
        var units: [TextViewportBreakUnit] = []
        var sourceCursor = sourceMap.sourceRange.lowerBound
        for line in lines {
          var frame = line.typographicBounds.offsetBy(dx: layoutOrigin.x, dy: layoutOrigin.y)
          guard frame.height > 0, frame.minY.isFinite, frame.maxY.isFinite else { continue }
          // SwiftUI's empty line can have height but no width or slices.
          if frame.width <= 0 {
            frame = CGRect(x: fragmentFrame.minX, y: frame.minY,
                           width: max(1, fragmentFrame.width), height: frame.height)
          }
          // The line fragment includes represented newlines, even when no glyphs are drawn.
          let fragmentRange = line.base.lineFragment.flatMap { Range($0.characterRange) }
          let layoutRange = (fragmentRange?.offset(by: line.offset) ?? line.characterRange)
            .clamped(to: 0..<sourceMap.layoutLength)
          let mapped = sourceMap.sourceRange(forLayoutRange: layoutRange)
          let range: Range<Int>
          if mapped.isEmpty {
            let end = min(sourceCursor + 1, sourceMap.sourceRange.upperBound)
            range = sourceCursor..<end
          } else {
            let start = max(sourceCursor, mapped.lowerBound)
            range = start..<max(start, mapped.upperBound)
          }
          sourceCursor = range.upperBound
          units.append(.init(sourceRange: range, frame: frame, kind: kind))
        }
        return units
    #endif
    }
  }

  private func line(
    intersecting viewport: CGRect? = nil,
    matching matchesSourceRange: (Range<Int>) -> Bool
  ) -> TextViewportLine? {
    switch self {
    case .attachment(let sourceRange, let frame, _):
      guard !frame.isEmpty, viewport?.intersection(frame).isEmpty != true,
        matchesSourceRange(sourceRange)
      else { return nil }
      return TextViewportLine(sourceOffset: sourceRange.lowerBound, frame: frame)
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      case .text(let layout, let sourceMap, let origin, let fragmentFrame, _):
        guard viewport?.intersection(fragmentFrame).isEmpty != true else { return nil }

        // Materialize the layout only on demand. Resolve source ranges only for candidate lines.
        let layoutOrigin = CGPoint(x: origin.x + fragmentFrame.minX, y: origin.y + fragmentFrame.minY)
        let textLayout = LiveTextLayout(base: layout, origin: layoutOrigin)
        for case let line as LiveTextLine in textLayout.lines where !line.base.isEmpty {
          let frame = line.typographicBounds.offsetBy(dx: layoutOrigin.x, dy: layoutOrigin.y)
          guard !frame.isEmpty, viewport?.intersection(frame).isEmpty != true else { continue }
          let layoutRange = line.characterRange.clamped(to: 0..<sourceMap.layoutLength)
          guard !layoutRange.isEmpty else { continue }
          let sourceRange = sourceMap.sourceRange(forLayoutRange: layoutRange)
          guard matchesSourceRange(sourceRange) else { continue }
          return TextViewportLine(sourceOffset: sourceRange.lowerBound, frame: frame)
        }
        return nil
    #endif
    }
  }
}
