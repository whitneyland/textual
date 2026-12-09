import CoreText
import SwiftUI
import Testing

@testable import Textual

struct InlineStyleTests {
  @Test func equality() {
    #expect(InlineStyle() == InlineStyle())
    #expect(
      InlineStyle().code(.monospaced, .fontScale(0.8))
        == InlineStyle().code(.monospaced, .fontScale(0.8))
    )
    #expect(
      InlineStyle().code(.monospaced, .fontScale(0.8))
        != InlineStyle().code(.monospaced, .fontScale(1.2))
    )
  }

  @Test func hashability() {
    #expect(InlineStyle().hashValue == InlineStyle().hashValue)
    #expect(
      InlineStyle().emphasis(.italic, .underlineStyle(.single)).hashValue
        == InlineStyle().emphasis(.italic, .underlineStyle(.single)).hashValue
    )
    #expect(InlineStyle().hashValue != InlineStyle().code(.monospaced, .fontScale(0.8)).hashValue)
  }

  @Test func hiddenTextKeepsItsCharactersAndHasNoColor() {
    var source = AttributedString("Squire")
    let letter = source.range(of: "S")!
    source[letter].textual.inlineTypography = .init(hidden: true)
    let styled = InlineStyle.default.resolve(source, in: TextEnvironmentValues(font: .system(size: 20)))
    #expect(String(styled.characters) == "Squire")
    #expect(styled.runs.map(\.foregroundColor) == [.clear, nil])
  }

  @Test func authoredBaselineAndDecorationsComposeAtTheReaderSize() {
    var source = AttributedString("Line")
    source.inlinePresentationIntent = [.emphasized, .strikethrough]
    source.textual.inlineTypography = .init(sizeScale: 0.8, baselineOffset: 0.35, underline: true)
    for size in [CGFloat(20), 40] {
      let environment = TextEnvironmentValues(font: .system(size: size))
      let styled = InlineStyle.default.resolve(source, in: environment)
      #expect(styled.baselineOffset == size * 0.35)
      #expect(styled.underlineStyle == .single)
      #expect(styled.strikethroughStyle == .single)
      #expect(String(styled.characters) == "Line")
    }
  }

  #if compiler(>=6.2)
    @Test func authoredTabularDigitsKeepTheReaderFont() throws {
      guard #available(iOS 26, macOS 26, tvOS 26, watchOS 26, visionOS 26, *) else { return }
      var source = AttributedString("18")
      source.textual.inlineTypography = .init(tabularDigits: true)
      source.inlinePresentationIntent = [.emphasized, .stronglyEmphasized]
      let readerFont = Font.system(size: 24, design: .serif)
      let style = InlineStyle.gitHub.strong(.bold)
      let styled = style.resolve(source, in: TextEnvironmentValues(font: readerFont))
      #expect(styled.font == readerFont.monospacedDigit().italic().bold())
      #expect(String(styled.characters) == "18")

      let context = EnvironmentValues().fontResolutionContext
      let font = try #require(styled.font).resolve(in: context).ctFont
      func advance(_ label: String) -> Double {
        let string = NSAttributedString(string: label, attributes: [
          NSAttributedString.Key(kCTFontAttributeName as String): font
        ])
        return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(string), nil, nil, nil)
      }
      #expect(abs(advance("1") - advance("8")) < 0.01)
    }

    @Test func authoredTypographyUsesReaderSizeAndComposesWithInlineIntent() throws {
      guard #available(iOS 26, macOS 26, tvOS 26, watchOS 26, visionOS 26, *) else { return }
      var source = AttributedString("code")
      source.inlinePresentationIntent = [.code, .emphasized, .stronglyEmphasized]
      source.textual.inlineTypography = .init(sizeScale: 1.25, monospaced: false)
      let environment = TextEnvironmentValues(font: .system(size: 20, design: .serif))
      let style = InlineStyle.gitHub.strong(.bold)
      let styled = style.resolve(source, in: environment)
      let context = EnvironmentValues().fontResolutionContext
      let font = try #require(styled.font).resolve(in: context)

      #expect(String(styled.characters) == String(source.characters))
      #expect(styled.inlinePresentationIntent == source.inlinePresentationIntent)
      #expect(font.pointSize == 25)
      #expect(font.isItalic)
      #expect(font.weight != .regular)
      #expect(!font.isMonospaced)

      source.textual.inlineTypography = .init(sizeScale: 1.25)
      let monospaced = style.resolve(source, in: environment)
      let monospacedFont = try #require(monospaced.font).resolve(in: context)
      #expect(monospacedFont.pointSize == 25)
      #expect(monospacedFont.isMonospaced)
    }
  #endif
}
