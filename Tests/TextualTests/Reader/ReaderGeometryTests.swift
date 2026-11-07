#if TEXTUAL_ENABLE_TEXT_SELECTION && os(iOS) && !targetEnvironment(macCatalyst)
  import SwiftUI
  import Testing
  import UIKit
  @testable import Textual

  @MainActor
  struct ReaderGeometryTests {
    static let longWord = "pneumonoultramicroscopicsilicovolcanoconiosis"

    @Test(arguments: [DynamicTypeSize.large, .accessibility3])
    func everyWrappedFragmentHitsInsideTheSameWord(size: DynamicTypeSize) async throws {
      let document = try AttributedStringMarkdownParser.markdown().attributedString(
        for: "pneumonoultra**microscopic**silicovolcanoconiosis"
      )
      #expect(String(document.characters) == Self.longWord)
      let expected = 0..<Self.longWord.utf16.count
      let collection = try await RenderedLayouts.captureCollection(
        StructuredText(parsed: document)
          .textual.textSelection(.enabled)
          .font(.body)
          .dynamicTypeSize(size)
          .frame(width: 160, alignment: .leading)
      )
      let layout = try #require(collection.layouts.first { $0.sourceMap?.layoutRange(forSourceRange: expected) != nil })
      let range = try #require(layout.sourceMap?.layoutRange(forSourceRange: expected))
      let rects = layout.decorationRects(for: range)
      #expect(Set(rects.map { Int($0.minY.rounded()) }).count >= 2)
      for rect in rects {
        #expect(rect.width > 0 && rect.height > 0)
        let point = CGPoint(x: rect.midX + layout.origin.x, y: rect.midY + layout.origin.y)
        let tapped = try #require(collection.sourceRange(at: point))
        #expect(tapped.lowerBound >= expected.lowerBound && tapped.upperBound <= expected.upperBound)
      }
    }

    @Test(arguments: ["🧑🏽‍🚀", "cafe\u{301}", "東京", "مرحبا"])
    func unicodeTargetsKeepTheirSourceRange(target: String) async throws {
      let text = "Before \(target) after."
      let document = AttributedString(text)
      let ns = (text as NSString).range(of: target)
      let expected = ns.location..<ns.upperBound
      let collection = try await RenderedLayouts.captureCollection(
        StructuredText(parsed: document).textual.textSelection(.enabled)
          .font(.body).frame(width: 300, alignment: .leading)
      )
      let layout = try #require(collection.layouts.first { $0.sourceMap?.layoutRange(forSourceRange: expected) != nil })
      let range = try #require(layout.sourceMap?.layoutRange(forSourceRange: expected))
      let rects = layout.decorationRects(for: range)
      #expect(!rects.isEmpty)
      for rect in rects {
        let point = CGPoint(x: rect.midX + layout.origin.x, y: rect.midY + layout.origin.y)
        let tapped = try #require(collection.sourceRange(at: point))
        #expect(tapped.overlaps(expected))
        let boundaries = Set(text.indices.map { $0.utf16Offset(in: text) } + [text.utf16.count])
        #expect(boundaries.contains(tapped.lowerBound) && boundaries.contains(tapped.upperBound))
        #expect(tapped.lowerBound >= expected.lowerBound && tapped.upperBound <= expected.upperBound)
      }
    }
  }
#endif
