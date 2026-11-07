import SwiftUI
import Testing

@testable import Textual

@MainActor
struct LargeTableTests {
  static func tableMarkdown(rows: Int) -> String {
    var lines = ["Intro paragraph.", "", "| ID | Description | Status |", "| --- | --- | --- |"]
    for row in 1...rows {
      let description = Array(repeating: "word\(row)", count: 12).joined(separator: " ")
      lines.append("| \(row) | \(description) | ok |")
    }
    lines += ["", "Closing paragraph."]
    return lines.joined(separator: "\n")
  }

  static func document(rows: Int) throws -> AttributedString {
    try AttributedStringMarkdownParser.markdown().attributedString(for: tableMarkdown(rows: rows))
  }

  @Test func largeTableDividesBetweenRows() throws {
    let document = try Self.document(rows: 120)
    let length = NSString(string: String(document.characters[...])).length

    let sections = document.structuredTextSections(
      targetLength: 600,
      largeTableRowThreshold: StructuredText.defaultLargeTableRowThreshold
    )

    #expect(sections.first?.sourceRange.lowerBound == 0)
    #expect(sections.last?.sourceRange.upperBound == length)
    for (previous, next) in zip(sections, sections.dropFirst()) {
      #expect(previous.sourceRange.upperBound == next.sourceRange.lowerBound)
    }

    let tableSections = sections.filter { $0.content.runs.first?[LargeTableAttribute.self] != nil }
    #expect(tableSections.count > 5)
    #expect(tableSections.first?.continuesTable == false)
    #expect(tableSections.dropFirst().allSatisfy { $0.continuesTable })

    // Every table section has the column weights of the whole table.
    let layouts = Set(tableSections.compactMap { $0.content.runs.first?[LargeTableAttribute.self] })
    #expect(layouts.count == 1)

    // The paragraphs before and after the table are separate sections.
    #expect(String(sections.first!.content.characters[...]) == "Intro paragraph.")
    #expect(String(sections.last!.content.characters[...]) == "Closing paragraph.")
    #expect(sections.last?.continuesTable == false)

    // Sections divide after an even number of rows, so that row striping does not change.
    for section in tableSections.dropLast() {
      let rows = section.content.blockRuns().first.map { table in
        section.content[table.range].blockRuns(parent: table.intent).count
      }
      #expect(rows.map { $0.isMultiple(of: 2) } == true)
    }
  }

  @Test func smallTablesAndDefaultCallsDoNotDivide() throws {
    let small = try Self.document(rows: 10)
    let smallSections = small.structuredTextSections(
      targetLength: 100,
      largeTableRowThreshold: StructuredText.defaultLargeTableRowThreshold
    )
    #expect(smallSections.allSatisfy { $0.content.runs.first?[LargeTableAttribute.self] == nil })

    let large = try Self.document(rows: 120)
    let defaultSections = large.structuredTextSections(targetLength: 600)
    #expect(defaultSections.count == 3)
    #expect(defaultSections.allSatisfy { !$0.continuesTable })
  }

  @Test func columnWeightsFollowCellText() throws {
    let document = try Self.document(rows: 60)
    let table = try #require(document.blockRuns().first { $0.intent?.kind.isTable == true })
    let content = document[table.range]
    let layout = content.largeTableLayout(rows: content.blockRuns(parent: table.intent), columnCount: 3)

    #expect(layout.columnWeights.count == 3)
    // The description column is widest. "Description" and "Status" header words do not break.
    #expect(layout.columnWeights[1] > layout.columnWeights[0])
    #expect(layout.columnWeights[1] > layout.columnWeights[2])
    #expect(layout.columnWeights[1] >= Double("Description".count))
    #expect(layout.columnWeights[2] >= Double("Status".count))
  }

  @Test func columnWidthsFillTheWidthWithAMinimum() {
    let layout = TableRowLayout(columnWeights: [3, 40, 6], spacing: 8, alignments: [])
    let widths = layout.columnWidths(for: 375, count: 3)

    #expect(abs(widths.reduce(0, +) - (375 - 16)) < 0.001)
    #expect(widths.allSatisfy { $0 >= 44 - 0.001 })
    #expect(widths[1] > widths[0])

    // Missing weights use the average weight.
    #expect(layout.columnWidths(for: 375, count: 4).count == 4)
  }
}

extension PresentationIntent.Kind {
  fileprivate var isTable: Bool {
    if case .table = self { return true }
    return false
  }
}

#if TEXTUAL_ENABLE_TEXT_SELECTION && os(iOS) && !targetEnvironment(macCatalyst)
  @Suite(.closesRenderedWindows)
  @MainActor
  struct RenderedLargeTableTests {
    @Test func largeTableFitsTheWidthAndMapsTheLastWord() async throws {
      let document = try LargeTableTests.document(rows: 120)
      let source = NSString(string: String(document.characters[...]))
      let sections = document.structuredTextSections(
        targetLength: 600,
        largeTableRowThreshold: StructuredText.defaultLargeTableRowThreshold
      )
      let lastWord = source.range(of: "word120", options: .backwards)
      let lastWordRange = lastWord.location..<lastWord.upperBound
      let lastSection = try #require(sections.first { $0.sourceRange.contains(lastWord.location) })

      // Scroll mode is the DriveChat setting. Large tables must still fit the width.
      let collection = try await RenderedLayouts.captureCollection(
        StructuredText(section: lastSection)
          .textual.textSelection(.enabled)
          .textual.overflowMode(.scroll)
          .frame(width: 375, alignment: .topLeading)
      )

      #expect(!collection.layouts.isEmpty)
      for layout in collection.layouts {
        #expect(layout.frame.maxX <= 375.5, "A large table cell is outside the width")
        #expect(layout.sourceMap != nil)
      }

      let layout = try #require(
        collection.layouts.first { $0.sourceMap?.layoutRange(forSourceRange: lastWordRange) != nil }
      )
      let layoutRange = try #require(layout.sourceMap?.layoutRange(forSourceRange: lastWordRange))
      let rect = try #require(layout.decorationRects(for: layoutRange).first)
      let tapped = try #require(
        collection.sourceRange(
          at: CGPoint(x: rect.midX + layout.origin.x, y: rect.midY + layout.origin.y)
        )
      )
      #expect(tapped.overlaps(lastWordRange))
    }

    @Test func undividedLargeTableUsesLargeTableMode() async throws {
      let document = try LargeTableTests.document(rows: 60)
      let collection = try await RenderedLayouts.captureCollection(
        StructuredText(parsed: document)
          .textual.textSelection(.enabled)
          .textual.overflowMode(.scroll)
          .frame(width: 375, alignment: .topLeading)
      )

      // In scroll mode a Grid table is in its own collection. Large-table cells fit the width
      // and stay in the root collection.
      let cellLayouts = collection.layouts.filter {
        ($0.attributedString.string).hasPrefix("word")
      }
      #expect(cellLayouts.count == 60)
      #expect(cellLayouts.allSatisfy { $0.frame.maxX <= 375.5 })
    }
  }
#endif
