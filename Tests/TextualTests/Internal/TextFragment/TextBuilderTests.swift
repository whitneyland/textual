#if os(macOS)
  import SwiftUI
  import Testing

  @testable import Textual

  @MainActor
  struct TextBuilderTests {
    @Test func renderingManyAttributedRunsDoesNotOverflowStack() {
      let renderer = ImageRenderer(
        content: TextFragment(Self.attributedStringWithManyRuns(count: 20_000))
          .frame(width: 320)
          .fixedSize(horizontal: false, vertical: true)
          .coordinateSpace(.textContainer)
      )
      renderer.proposedSize = .init(width: 320, height: 40_000)

      #expect(renderer.nsImage != nil)
    }

    @Test func firstLineIndentKeepsFollowingLinesAndSourceGeometry() throws {
      var content = AttributedString("Alpha beta gamma delta epsilon zeta eta theta")
      content.textual.paragraphLayout = .init(firstLineIndent: 24)
      let source = TextFragmentSource(content[content.startIndex..<content.endIndex])
      let probe = LayoutProbe()
      let renderer = ImageRenderer(
        content: TextFragment(content, source: source)
          .font(.system(size: 18))
          .textRenderer(ProbeRenderer(probe: probe))
          .frame(width: 150, alignment: .leading)
          .coordinateSpace(.textContainer)
          .environment(\.textualSourceOffset, 100)
      )
      _ = renderer.nsImage

      let rawLayout = try #require(probe.layout)
      let layout = LiveTextLayout(base: rawLayout, origin: .zero)
      let first = try #require(layout.lines.first?.runs.first?.slices.first?.typographicBounds)
      let next = try #require(
        layout.lines.dropFirst().first?.runs.first?.slices.first?.typographicBounds
      )
      #expect(abs(first.minX - 24) < 1)
      #expect(abs(next.minX) < 1)
      #expect(layout.sourceRange(at: CGPoint(x: first.midX, y: first.midY)) == 100..<101)
      #expect(layout.sourceRange(at: CGPoint(x: 12, y: first.midY)) == nil)
      #expect(layout.selectableAttributedString.string == String(content.characters))
      #expect(layout.wordRange(containing: 0) == NSRange(location: 0, length: 5))
    }

    private final class LayoutProbe {
      var layout: Text.Layout?
    }

    private struct ProbeRenderer: TextRenderer {
      let probe: LayoutProbe

      func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        probe.layout = layout
        for line in layout {
          context.draw(line)
        }
      }
    }

    private static func attributedStringWithManyRuns(count: Int) -> AttributedString {
      (0..<count).reduce(into: AttributedString()) { result, index in
        var fragment = AttributedString(index.isMultiple(of: 40) ? "\n" : "x")
        fragment.font = index.isMultiple(of: 2) ? .body.bold() : .body
        result += fragment
      }
    }
  }
#endif
