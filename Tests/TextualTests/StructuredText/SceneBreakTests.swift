#if TEXTUAL_ENABLE_TEXT_SELECTION && os(iOS) && !targetEnvironment(macCatalyst)
  import SwiftUI
  import Testing

  @testable import Textual

  @Suite(.closesRenderedWindows)
  @MainActor
  struct SceneBreakTests {
    @Test func decorativeBreaksStayInsideTheQuoteAndOutOfSourceRanges() async throws {
      let labels = ["Before.", "First quote.", "Next quote.", "After."]
      let quote = PresentationIntent(.blockQuote, identity: 1)
      var content = AttributedString()
      for (index, label) in labels.enumerated() {
        var paragraph = AttributedString(label)
        paragraph.presentationIntent = PresentationIntent(
          .paragraph, identity: index + 2, parent: (1...2).contains(index) ? quote : nil)
        paragraph.textual.paragraphLayout = .init(marginTop: 0, marginBottom: 0)
        content.append(paragraph)
      }
      let source = String(content.characters) as NSString
      let start = try #require(Range(NSRange(location: source.range(of: labels[2]).location, length: 1), in: content))
      var decorated = content
      decorated[start][StructuredText.SceneBreaksAttribute.self] = .init(before: [
        .init(id: 1, parentIdentity: 1, layout: .init(marginTop: 24, marginBottom: 30),
              width: 80, height: 0, topBorder: 1, bottomBorder: 0),
        .init(id: 2, parentIdentity: 1, layout: .init(marginTop: 12, marginBottom: 20),
              width: 80, height: 0, topBorder: 0, bottomBorder: 0),
      ], after: [])
      #expect(Formatter(decorated).plainText() == Formatter(content).plainText())

      func frames(_ value: AttributedString) async throws -> [CGRect] {
        let layouts = try await RenderedLayouts.capture(
          StructuredText(parsed: value).textual.blockQuoteStyle(.gitHub))
        #expect(layouts.count == labels.count)
        return try labels.map { label in
          let layout = try #require(layouts.first { $0.attributedString.string == label })
          let range = source.range(of: label)
          #expect(layout.sourceMap?.sourceRange == range.location..<range.upperBound)
          return layout.frame
        }
      }

      func gap(_ frames: [CGRect], after index: Int) -> CGFloat {
        frames[index + 1].minY - frames[index].maxY
      }

      let baseline = try await frames(content)
      let withBreaks = try await frames(decorated)
      #expect(abs(gap(withBreaks, after: 0) - gap(baseline, after: 0)) <= 1)
      #expect(abs(gap(withBreaks, after: 1) - gap(baseline, after: 1) - 75) <= 1)
      #expect(abs(gap(withBreaks, after: 2) - gap(baseline, after: 2)) <= 1)
    }
  }
#endif
