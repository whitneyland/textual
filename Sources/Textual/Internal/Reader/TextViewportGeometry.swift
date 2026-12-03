import SwiftUI

enum TextViewportGeometry: Equatable {
  case attachment(sourceRange: Range<Int>, frame: CGRect)
  #if TEXTUAL_ENABLE_TEXT_SELECTION
    case text(layout: Text.Layout, sourceMap: TextSourceMap, origin: CGPoint, fragmentFrame: CGRect)
  #endif

  var sourceRange: Range<Int> {
    switch self {
    case .attachment(let sourceRange, _): sourceRange
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      case .text(_, let sourceMap, _, _): sourceMap.sourceRange
    #endif
    }
  }

  func firstVisibleLine(in viewport: CGRect) -> TextViewportLine? {
    line(intersecting: viewport) { !$0.isEmpty }
  }

  func line(at sourceOffset: Int) -> TextViewportLine? {
    line { $0.contains(sourceOffset) }
  }

  private func line(
    intersecting viewport: CGRect? = nil,
    matching matchesSourceRange: (Range<Int>) -> Bool
  ) -> TextViewportLine? {
    switch self {
    case .attachment(let sourceRange, let frame):
      guard !frame.isEmpty, viewport?.intersection(frame).isEmpty != true,
        matchesSourceRange(sourceRange)
      else { return nil }
      return TextViewportLine(sourceOffset: sourceRange.lowerBound, frame: frame)
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      case .text(let layout, let sourceMap, let origin, let fragmentFrame):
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
