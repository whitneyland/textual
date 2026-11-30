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

  #if compiler(>=6.2)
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
