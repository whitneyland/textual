import Foundation
import Testing
@testable import Textual

@MainActor
struct TableSectionCellLimitTests {
  @Test(arguments: [2, 6, 40])
  func shortCellsKeepSectionWorkBounded(columns: Int) throws {
    let header = "|" + Array(repeating: " H |", count: columns).joined()
    let separator = "|" + Array(repeating: " --- |", count: columns).joined()
    let row = "|" + Array(repeating: " x |", count: columns).joined()
    let markdown = ([header, separator] + Array(repeating: row, count: 60)).joined(separator: "\n")
    let document = try AttributedStringMarkdownParser.markdown().attributedString(for: markdown)
    let sections = document.structuredTextSections(targetLength: 100_000, largeTableRowThreshold: 50)
    #expect(sections.count > 1)
    #expect(sections.map { String($0.content.characters) }.joined() == String(document.characters))
    #expect(sections.first?.sourceRange.lowerBound == 0)
    #expect(sections.last?.sourceRange.upperBound == String(document.characters).utf16.count)
    for (previous, next) in zip(sections, sections.dropFirst()) {
      #expect(previous.sourceRange.upperBound == next.sourceRange.lowerBound)
      #expect(next.continuesTable)
    }
    for section in sections {
      let table = try #require(section.content.blockRuns().first)
      let rows = section.content[table.range].blockRuns(parent: table.intent).count
      #expect(rows * columns <= max(64, columns * 2))
      if section.id != sections.last?.id { #expect(rows.isMultiple(of: 2)) }
    }
    // Without the cell bound, this same short text fits in one eager display section.
    let unbounded = document.structuredTextSections(targetLength: 100_000,
      largeTableRowThreshold: 50, tableSectionCellLimit: Int.max)
    #expect(unbounded.count == 1)
  }
}
