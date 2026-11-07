import Foundation
import Testing

@testable import Textual

struct StructuredTextSectionTests {
  private let markdown = """
    # One

    First paragraph with some words.

    - item one
    - item two
    - item three

    Second paragraph.

    > A quote that has a few words.

    Third paragraph.
    """

  @Test func sectionsCoverTheDocumentContiguously() throws {
    let document = try AttributedString(markdown: markdown)
    let length = NSString(string: String(document.characters[...])).length

    let sections = document.structuredTextSections(targetLength: 20)

    #expect(sections.count > 1)
    #expect(sections.first?.sourceRange.lowerBound == 0)
    #expect(sections.last?.sourceRange.upperBound == length)

    for (previous, next) in zip(sections, sections.dropFirst()) {
      #expect(previous.sourceRange.upperBound == next.sourceRange.lowerBound)
    }

    for (index, section) in sections.enumerated() {
      #expect(section.id == index)
      let text = NSString(string: String(document.characters[...]))
        .substring(with: NSRange(section.sourceRange))
      #expect(String(section.content.characters[...]) == text)
    }
  }

  @Test func listIsNotDivided() throws {
    let document = try AttributedString(markdown: markdown)
    let sections = document.structuredTextSections(targetLength: 1)

    let listSections = sections.filter { section in
      String(section.content.characters[...]).contains("item")
    }

    #expect(listSections.count == 1)
    #expect(String(listSections[0].content.characters[...]).contains("item three"))
  }

  @Test func largeBlockIsOneSection() throws {
    let paragraph = Array(repeating: "word", count: 200).joined(separator: " ")
    let document = try AttributedString(markdown: "Short.\n\n\(paragraph)\n\nEnd.")
    let sections = document.structuredTextSections(targetLength: 50)

    #expect(sections.count == 3)
    #expect(String(sections[1].content.characters[...]) == paragraph)
  }

  @Test func emptyDocument() throws {
    let document = try AttributedString(markdown: "")
    #expect(document.structuredTextSections(targetLength: 10).isEmpty)
  }
}
