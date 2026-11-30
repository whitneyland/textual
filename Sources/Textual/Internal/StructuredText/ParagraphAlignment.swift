import SwiftUI

extension AttributeScopes.TextualAttributes.ParagraphAlignment {
  // The first character with a strong Unicode bidi class determines the start side.
  private static let firstStrong = try! NSRegularExpression(pattern: #"\p{bc=L}|([\p{bc=R}\p{bc=AL}])"#)

  func resolve(_ content: some AttributedStringProtocol, layoutDirection: LayoutDirection) -> TextAlignment {
    switch self {
    case .center: return .center
    case .left: return layoutDirection == .leftToRight ? .leading : .trailing
    case .right: return layoutDirection == .rightToLeft ? .leading : .trailing
    case .start, .end:
      let text = String(content.characters)
      let match = Self.firstStrong.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
      let startsOnRight = match.map { $0.range(at: 1).location != NSNotFound } ?? (layoutDirection == .rightToLeft)
      let alignsRight = self == .start ? startsOnRight : !startsOnRight
      return alignsRight == (layoutDirection == .rightToLeft) ? .leading : .trailing
    }
  }
}

extension TextAlignment {
  var frameAlignment: Alignment {
    switch self {
    case .leading: .leading
    case .center: .center
    case .trailing: .trailing
    }
  }
}
