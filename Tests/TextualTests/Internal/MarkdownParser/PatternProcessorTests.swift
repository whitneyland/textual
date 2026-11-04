import Foundation
import Testing

@testable import Textual

extension AttributedStringMarkdownParser {
  struct PatternProcessorTests {
    private enum Fixtures {
      static let dogeEmoji = Emoji(
        shortcode: "doge",
        url: URL(string: "https://example.com/doge.png")!
      )
      static let sadDogEmoji = Emoji(
        shortcode: "sad_dog",
        url: URL(string: "https://example.com/sad_dog.png")!
      )
      static let emoji: Set<Emoji> = [dogeEmoji, sadDogEmoji]
    }

    @Test func expandsEmojiInText() throws {
      // given
      let processor = PatternProcessor(syntaxExtensions: [.emoji(Fixtures.emoji)])
      let input = try AttributedString(markdown: "Hello :doge: and :sad_dog:")

      var expected = try AttributedString(markdown: "Hello doge and sad_dog")

      let doge = try #require(expected.range(of: "doge"))
      let sadDog = try #require(expected.range(of: "sad_dog"))

      expected[doge].textual.emojiURL = Fixtures.dogeEmoji.url
      expected[sadDog].textual.emojiURL = Fixtures.sadDogEmoji.url

      // when
      let output = try processor.expand(input)

      // then
      #expect(output == expected)
    }

    @Test func ignoresEscapedCurrencyAsMath() throws {
      // given
      let processor = PatternProcessor(syntaxExtensions: [.math])
      let input = try AttributedString(
        markdown: #"Costs \$10 per million, dropping to \$6 at scale."#
      )

      // when
      let output = try processor.expand(input)

      // then
      #expect(output.attachments().isEmpty)
      #expect(String(output.characters) == "Costs $10 per million, dropping to $6 at scale.")
    }

    @Test func expandsMathNextToCurrency() throws {
      // given
      let processor = PatternProcessor(syntaxExtensions: [.math])
      let input = try AttributedString(markdown: "It costs $5 and $x^2$ is math.")

      // when
      let output = try processor.expand(input)

      // then
      let attachment = try #require(output.attachments().first?.base as? MathAttachment)
      #expect(output.attachments().count == 1)
      #expect(attachment.latex == "x^2")
      #expect(String(output.characters) == "It costs $5 and \u{FFFC} is math.")
    }

    @Test func ignoresEmojiInInlineCode() throws {
      // given
      let processor = PatternProcessor(syntaxExtensions: [.emoji(Fixtures.emoji)])
      let input = try AttributedString(markdown: "Hello `:doge:` and :doge:")

      var expected = try AttributedString(markdown: "Hello `:doge:` and doge")

      let doge = try #require(expected.range(of: "doge", options: .backwards))
      expected[doge].textual.emojiURL = Fixtures.dogeEmoji.url

      // when
      let output = try processor.expand(input)

      // then
      #expect(output == expected)
    }

    @Test func ignoresEmojiInCodeBlock() throws {
      // given
      let processor = PatternProcessor(syntaxExtensions: [.emoji(Fixtures.emoji)])
      let input = try AttributedString(
        markdown: """
          ```
          :doge:
          ```
          :doge:
          """
      )

      var expected = try AttributedString(
        markdown: """
          ```
          :doge:
          ```
          doge
          """
      )

      let doge = try #require(expected.range(of: "doge", options: .backwards))
      expected[doge].textual.emojiURL = Fixtures.dogeEmoji.url

      // when
      let output = try processor.expand(input)

      // then
      #expect(output == expected)
    }

    @Test func ignoresEmojiInNestedCodeBlock() throws {
      // given
      let processor = PatternProcessor(syntaxExtensions: [.emoji(Fixtures.emoji)])
      let input = try AttributedString(
        markdown: """
          > ```
          > :doge:
          > ```
          > :doge:
          """
      )

      var expected = try AttributedString(
        markdown: """
          > ```
          > :doge:
          > ```
          > doge
          """
      )

      let doge = try #require(expected.range(of: "doge", options: .backwards))
      expected[doge].textual.emojiURL = Fixtures.dogeEmoji.url

      // when
      let output = try processor.expand(input)

      // then
      #expect(output == expected)
    }
  }
}
