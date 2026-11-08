import Foundation
import Testing

@testable import Textual

struct MarkdownParserConcurrencyTests {
  @Test func parsesMarkdownAndMathInDetachedTasks() async throws {
    let source = "# Reader\n\nCosts $5 and $x^2$ is math. [Open](https://example.com). ` $literal$ `"
    let expected = try await MainActor.run {
      try AttributedStringMarkdownParser.markdown(syntaxExtensions: [.math])
        .attributedString(for: source)
    }
    try await withThrowingTaskGroup(of: AttributedString.self) { group in
      for _ in 0..<8 {
        group.addTask {
          try await Task.detached {
            try AttributedStringMarkdownParser.markdown(syntaxExtensions: [.math])
              .attributedString(for: source)
          }.value
        }
      }
      for try await content in group {
        #expect(content == expected)
        #expect(content.attachments().count == 1)
        #expect(String(content.characters).contains("Costs $5 and \u{FFFC} is math."))
        #expect(content.runs.contains { $0.link == URL(string: "https://example.com") })
      }
    }
    let inline = try await Task.detached {
      try AttributedStringMarkdownParser.inlineMarkdown().attributedString(for: "**Reader**")
    }.value
    #expect(String(inline.characters) == "Reader")
    #expect(inline.runs.first?.inlinePresentationIntent?.contains(.stronglyEmphasized) == true)
  }
}
