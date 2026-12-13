#if TEXTUAL_ENABLE_TEXT_SELECTION
  import SwiftUI
  import Testing

  @testable import Textual

  @MainActor
  struct TextPassageGeometryTests {
    @Test func mapsTheRenderedWidthsAndUTF16Offsets() throws {
      let passage = try #require(Self.passage(visible: 40..<45))

      // The layout starts with a synthetic indent. The next three glyphs are
      // a narrow i, a wide W and an emoji that occupies two UTF-16 units.
      #expect(passage.sourceRange == 40..<45)
      #expect(passage.lines.map(\.sourceRange) == [40..<42, 42..<45])
      #expect(passage.caretRect(at: 40)?.minX == 110)
      #expect(passage.caretRect(at: 41)?.minX == 114)
      #expect(passage.characterRange(at: CGPoint(x: 112, y: 210)) == 40..<41)
      #expect(passage.characterRange(at: CGPoint(x: 118, y: 210)) == 41..<42)
      #expect(passage.characterRange(at: CGPoint(x: 113, y: 230)) == 42..<44)
      #expect(passage.closestOffset(to: CGPoint(x: 116, y: 210), within: 40..<42) == 41)
      #expect(passage.closestOffset(to: CGPoint(x: 129, y: 210), within: 40..<42) == 42)
      #expect(passage.closestOffset(to: CGPoint(x: 111, y: 210), within: 41..<42) == 41)
    }

    @Test func theSameSourceBoundaryHasDifferentCaretsOnFacingPages() throws {
      let full = try #require(Self.passage(visible: 40..<45))
      let first = try #require(Self.passage(visible: 40..<42))
      let second = try #require(Self.passage(visible: 42..<45))
      #expect(first.lines.map(\.sourceRange) == [40..<42])
      #expect(second.lines.map(\.sourceRange) == [42..<45])
      #expect(first.sourceRange == 40..<42)
      #expect(second.sourceRange == 42..<45)
      #expect(first.caretRect(at: 42)?.origin == CGPoint(x: 130, y: 200))
      #expect(second.caretRect(at: 42)?.origin == CGPoint(x: 100, y: 220))
      #expect(full.caretRect(at: 42) == second.caretRect(at: 42))
      #expect(first.characterRange(at: CGPoint(x: 112, y: 230)) == nil)
      #expect(second.characterRange(at: CGPoint(x: 112, y: 210)) == nil)
      #expect(first.selectionRects(in: 42..<45).isEmpty)
      #expect(second.selectionRects(in: 40..<42).isEmpty)
      #expect(Self.passage(visible: 45..<50) == nil)
    }

    @Test func aMidlineDestinationOwnsOnlyItsVisibleCharacters() throws {
      let full = try #require(Self.passage(visible: 40..<45))
      let before = try #require(full.clipped(to: 40..<41))
      let destination = try #require(full.clipped(to: 41..<45))
      #expect(before.lines.first?.frame == CGRect(x: 110, y: 200, width: 4, height: 20))
      #expect(destination.lines.first?.frame == CGRect(x: 114, y: 200, width: 16, height: 20))
      #expect(destination.lines.last?.frame == full.lines.last?.frame)
      #expect(destination.caretRect(at: 41) == full.caretRect(at: 41))
      #expect(destination.characterRange(at: CGPoint(x: 112, y: 210)) == nil)
      #expect(destination.characterRange(at: CGPoint(x: 118, y: 210)) == 41..<42)
      #expect(before.clipped(to: 41..<45) == nil)
    }

    @Test func selectionUsesTheMeasuredRunsAndMarksOnlyItsEndpoints() throws {
      let passage = try #require(Self.passage(visible: 40..<45))
      let rects = passage.selectionRects(in: 41..<44)
      #expect(rects.map(\.rect) == [
        CGRect(x: 114, y: 200, width: 16, height: 20),
        CGRect(x: 100, y: 220, width: 20, height: 20),
      ])
      #expect(rects.map(\.containsStart) == [true, false])
      #expect(rects.map(\.containsEnd) == [false, true])
      #expect(rects.map(\.isRightToLeft) == [false, false])
    }

    @Test func rightToLeftCaretsUseTheLeadingAndTrailingEdgesOfTheRun() throws {
      let map = TextSourceMap(sourceStart: 76, runs: [(2, 2)])
      let line = Self.makeLine(y: 0, slices: [(0..<1, 13, 9), (1..<2, 0, 13)], rtl: true)
      let layout = Layout(text: "אב", map: map, lines: [line])
      let geometry = try #require(TextPassageGeometry(
        layout: layout, sourceMap: map, lines: layout.units, visibleRange: 76..<78
      ))
      #expect(geometry.caretRect(at: 76)?.minX == 122)
      #expect(geometry.caretRect(at: 77)?.minX == 113)
      #expect(geometry.caretRect(at: 78)?.minX == 100)
      #expect(geometry.characterRange(at: CGPoint(x: 102, y: 210)) == 77..<78)
      let selection = geometry.selectionRects(in: 76..<77)
      #expect(selection.map(\.rect) == [CGRect(x: 113, y: 200, width: 9, height: 20)])
      #expect(selection.map(\.isRightToLeft) == [true])
    }

    private static func passage(visible: Range<Int>) -> TextPassageGeometry? {
      let map = TextSourceMap(sourceStart: 40, runs: [(0, 1), (5, 5)])
      let first = makeLine(y: 0, slices: [(1..<2, 10, 4), (2..<3, 14, 16)])
      let second = makeLine(y: 20, slices: [(3..<5, 0, 20), (5..<6, 20, 7)])
      let layout = Layout(text: " iW🌊a", map: map, lines: [first, second], indent: 1)
      return TextPassageGeometry(
        layout: layout, sourceMap: map, lines: layout.units, visibleRange: visible
      )
    }

    private static func makeLine(
      y: CGFloat, slices: [(Range<Int>, CGFloat, CGFloat)], rtl: Bool = false
    ) -> CodableTextLine {
      let measured = slices.map { range, x, width in
        CodableTextRunSlice(
          typographicBounds: CGRect(x: x, y: y, width: width, height: 20),
          characterRange: range
        )
      }
      let bounds = measured.map(\.typographicBounds).reduce(.null, CGRectUnion)
      let run = CodableTextRun(
        isRightToLeft: rtl, typographicBounds: bounds, url: nil, _slices: measured
      )
      return CodableTextLine(origin: bounds.origin, typographicBounds: bounds, _runs: [run])
    }

    private struct Layout: TextLayout {
      let attributedString: NSAttributedString
      let origin = CGPoint(x: 100, y: 200)
      let leadingLayoutOnlyLength: Int
      let lines: [any TextLine]
      let sourceMap: TextSourceMap?
      let units: [TextViewportBreakUnit]

      var bounds: CGRect { lines.map(\.typographicBounds).reduce(.null, CGRectUnion) }

      init(text: String, map: TextSourceMap, lines: [CodableTextLine], indent: Int = 0) {
        attributedString = NSAttributedString(string: text)
        leadingLayoutOnlyLength = indent
        sourceMap = map
        self.lines = lines
        let offset = origin
        units = lines.map { line in
          TextViewportBreakUnit(
            sourceRange: map.sourceRange(forLayoutRange: line.characterRange),
            frame: line.typographicBounds.offsetBy(dx: offset.x, dy: offset.y),
            kind: .line
          )
        }
      }
    }
  }
#endif
