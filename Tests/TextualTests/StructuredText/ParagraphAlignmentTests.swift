import SwiftUI
import Testing

@testable import Textual

struct ParagraphAlignmentTests {
  typealias ParagraphAlignment = AttributeScopes.TextualAttributes.ParagraphAlignment

  @Test func logicalEdgesFollowFirstStrongCharacter() {
    let latin = AttributedString("123 Latin")
    let arabic = AttributedString("456 مرحبا")
    let hebrew = AttributedString("789 שלום")
    let neutral = AttributedString("123")

    #expect(ParagraphAlignment.start.resolve(latin, layoutDirection: .rightToLeft) == .trailing)
    #expect(ParagraphAlignment.start.resolve(arabic, layoutDirection: .leftToRight) == .trailing)
    #expect(ParagraphAlignment.end.resolve(hebrew, layoutDirection: .rightToLeft) == .trailing)
    #expect(ParagraphAlignment.end.resolve(arabic, layoutDirection: .leftToRight) == .leading)
    #expect(ParagraphAlignment.start.resolve(neutral, layoutDirection: .rightToLeft) == .leading)
  }

  @Test func physicalEdgesFollowTheColumnCoordinates() {
    let arabic = AttributedString("مرحبا")
    #expect(ParagraphAlignment.left.resolve(arabic, layoutDirection: .rightToLeft) == .trailing)
    #expect(ParagraphAlignment.right.resolve(arabic, layoutDirection: .leftToRight) == .trailing)
    #expect(ParagraphAlignment.center.resolve(arabic, layoutDirection: .rightToLeft) == .center)
  }
}
