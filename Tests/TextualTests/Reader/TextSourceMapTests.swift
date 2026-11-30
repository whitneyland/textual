import Testing

@testable import Textual

struct TextSourceMapTests {
  @Test func mapsAnIndentToAnEmptySourceRange() {
    let map = TextSourceMap(sourceStart: 10, runs: [(0, 1), (5, 5)])

    #expect(map.sourceRange == 10..<15)
    #expect(map.leadingUnmappedLayoutLength == 1)
    #expect(map.sourceRange(forLayoutRange: 0..<1) == 10..<10)
    #expect(map.sourceRange(forLayoutRange: 1..<2) == 10..<11)
    #expect(map.layoutRange(forSourceRange: 10..<15) == 1..<6)
  }

  @Test func identityRunsMerge() {
    let map = TextSourceMap(sourceStart: 10, runs: [(3, 3), (4, 4)])

    #expect(map.segments.count == 1)
    #expect(map.sourceRange == 10..<17)
    #expect(map.layoutLength == 7)
    #expect(map.layoutRange(forSourceRange: 12..<15) == 2..<5)
    #expect(map.sourceRange(forLayoutRange: 2..<5) == 12..<15)
  }

  @Test func attachmentRunMapsToOnePlaceholder() {
    // "ab" + attachment with 5 source units + "cd"
    let map = TextSourceMap(sourceStart: 0, runs: [(2, 2), (5, 1), (2, 2)])

    #expect(map.layoutLength == 5)
    #expect(map.sourceRange == 0..<9)

    // Text after the attachment shifts by 4.
    #expect(map.layoutRange(forSourceRange: 7..<9) == 3..<5)
    #expect(map.sourceRange(forLayoutRange: 3..<5) == 7..<9)

    // Any part of the attachment source covers the placeholder.
    #expect(map.layoutRange(forSourceRange: 3..<4) == 2..<3)
    #expect(map.sourceRange(forLayoutRange: 2..<3) == 2..<7)

    // A range across the attachment.
    #expect(map.layoutRange(forSourceRange: 1..<8) == 1..<4)
    #expect(map.sourceRange(forLayoutRange: 1..<4) == 1..<8)
  }

  @Test func opaqueFragment() {
    let map = TextSourceMap(opaqueSource: 20..<40, layoutLength: 1)

    #expect(map.layoutRange(forSourceRange: 25..<26) == 0..<1)
    #expect(map.sourceRange(forLayoutRange: 0..<1) == 20..<40)
    #expect(map.sourceOffset(forLayoutOffset: 0) == 20)
    #expect(map.sourceOffset(forLayoutOffset: 1) == 40)
  }

  @Test func rangesOutsideTheFragment() {
    let map = TextSourceMap(sourceStart: 10, runs: [(5, 5)])

    #expect(map.layoutRange(forSourceRange: 0..<10) == nil)
    #expect(map.layoutRange(forSourceRange: 15..<20) == nil)
    #expect(map.layoutRange(forSourceRange: 5..<12) == 0..<2)
    #expect(map.layoutRange(forSourceRange: 13..<13) == 3..<3)
    #expect(map.layoutRange(forSourceRange: 15..<15) == nil)
  }
  @Test func equalLengthOpaqueContentIsNotAnIdentityMap() {
    let map = TextSourceMap(opaqueSource: 20..<25, layoutLength: 5)
    #expect(!map.segments[0].isIdentity)
    #expect(map.sourceRange(forLayoutRange: 1..<2) == 20..<25)
    #expect(map.layoutRange(forSourceRange: 21..<22) == 0..<5)
  }

}
