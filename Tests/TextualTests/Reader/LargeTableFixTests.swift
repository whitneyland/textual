import SwiftUI
import Testing
@testable import Textual

@MainActor
struct LargeTableFixTests {
  @Test func minimumWidthsDoNotShrinkToFit() {
    let row = TableRowLayout(columnWeights: [3, 40, 6], spacing: 8, alignments: [])
    let minimums: [CGFloat] = [130, 180, 130]
    let widths = row.columnWidths(for: 375, count: 3, minimumWidths: minimums)
    #expect(widths == minimums)
    #expect(widths.reduce(0, +) + 16 > 375)
  }

  @Test func continuationStripingUsesOriginalRows() {
    var cells: [StructuredText.TableCell.Identifier: CGRect] = [:]
    for row in 0..<3 {
      cells[.init(row: row, column: 0, sourceRow: row + 6)] =
        CGRect(x: 0, y: row * 21, width: 100, height: 20)
    }
    let layout = StructuredText.TableLayout(cells)
    #expect(layout.rowIndices == 0..<3)
    #expect(layout.sourceRowIndex(for: 0) == 6)
    #expect(layout.evenRowBounds == [layout.rowBounds(0), layout.rowBounds(2)])
  }

  @Test func firstRowIsAHeaderOnlyWhenTheTableHasAHeaderRow() {
    typealias Identifier = StructuredText.TableCell.Identifier
    let frame = CGRect(x: 0, y: 0, width: 100, height: 20)
    let plain = StructuredText.TableLayout([
      Identifier(row: 0, column: 0, sourceRow: 0, isHeader: false): frame,
      Identifier(row: 1, column: 0, sourceRow: 1, isHeader: false): frame.offsetBy(dx: 0, dy: 21),
    ])
    #expect(!plain.isHeaderRow(0) && !plain.isHeaderRow(1))
    let headed = StructuredText.TableLayout([
      Identifier(row: 0, column: 0, sourceRow: 0, isHeader: true): frame,
      Identifier(row: 1, column: 0, sourceRow: 1, isHeader: false): frame.offsetBy(dx: 0, dy: 21),
    ])
    #expect(headed.isHeaderRow(0) && !headed.isHeaderRow(1))
  }

  @Test func lastColumnWithNoCellsHasNoWidth() throws {
    let markdown = "| Name | Detail |  |\n| --- | --- | --- |\n| one | two |  |"
    let document = try AttributedStringMarkdownParser.markdown().attributedString(for: markdown)
    let table = try #require(document.blockRuns().first { run in
      if case .table = run.intent?.kind { return true }
      return false
    })
    let content = document[table.range]
    let layout = content.largeTableLayout(rows: content.blockRuns(parent: table.intent), columnCount: 3)
    #expect(layout.columnWeights.count == 2)
  }

  @Test func staleMeasurementsCannotRestoreOldFontMinimums() {
    let state = LargeTableScrollState()
    let normal = LargeTableSizingContext(text: TextEnvironmentValues(), weights: [3, 40, 6], spacing: 1)
    state.configure(normal)
    let oldEpoch = state.epoch
    state.report([60, 70, 60], outerInsets: 2, epoch: oldEpoch)
    var text = TextEnvironmentValues()
    text.dynamicTypeSize = .accessibility3
    state.configure(.init(text: text, weights: [3, 40, 6], spacing: 1))
    state.report([60, 70, 60], outerInsets: 2, epoch: oldEpoch)
    #expect(state.minimumWidths.isEmpty)
    state.report([140, 150, 140], outerInsets: 2, epoch: state.epoch)
    state.report([130, 160, 130], outerInsets: 2, epoch: state.epoch)
    #expect(state.minimumWidths == [140, 160, 140])
  }
}

@Suite struct TableWordWidthTests {
  @Test func wordsOnLinesBreaksWhereALineCanBreak() {
    func words(_ text: String, limit: Int = 20) -> [String] {
      String(AttributedString(text).wordsOnLines(limit: limit).characters).split(separator: "\n").map(String.init)
    }
    #expect(words("House of  Representatives (%)") == ["House", "of", "Representatives", "(%)"])
    #expect(words("State/Territory/national") == ["State/", "Territory/", "national"])
    #expect(words("self-government 1914–18") == ["self-", "government", "1914–", "18"])
    // A no-break space keeps its words together.
    #expect(words("Dr.\u{a0}Livesey said") == ["Dr.\u{a0}Livesey", "said"])
    // A line can break between ideographs.
    #expect(words("東京都 abc") == ["東", "京", "都", "abc"])
    // A very long word has no protection.
    #expect(words("abcdefghij", limit: 4) == ["abcd"])
  }

  @Test func wordsOnLinesKeepsTheAttributesOfEachRun() {
    var text = AttributedString("plain ")
    var bold = AttributedString("bold words")
    bold.inlinePresentationIntent = .stronglyEmphasized
    text.append(bold)
    let lines = text.wordsOnLines()
    #expect(String(lines.characters) == "plain\nbold\nwords")
    #expect(lines.runs.map { $0.inlinePresentationIntent == .stronglyEmphasized } == [false, true])
    // Text that the page shows in uppercase has the width of its uppercase letters.
    var heading = AttributedString("Seats won")
    heading.textual.inlineTypography = .init(uppercase: true)
    #expect(String(heading.wordsOnLines().characters) == "SEATS\nWON")
  }
}

#if TEXTUAL_ENABLE_TEXT_SELECTION && os(iOS) && !targetEnvironment(macCatalyst)
import UIKit

@Suite(.closesRenderedWindows)
@MainActor
struct RenderedLargeTableFixTests {
  final class Rows { var values = Set<Int>() }
  struct RecordingCells: StructuredText.TableCellStyle {
    let rows: Rows
    func makeBody(configuration: Configuration) -> some View {
      rows.values.insert(configuration.row)
      return StructuredText.DefaultTableCellStyle().makeBody(configuration: configuration)
    }
  }
  struct CapturingTable: StructuredText.TableStyle {
    let box: RenderedLayouts.Box
    func makeBody(configuration: Configuration) -> some View {
      StructuredText.DefaultTableStyle().makeBody(configuration: configuration)
        .overlayTextLayoutCollection { collection in
          box.collection = collection
          return Color.clear
        }
    }
  }
  @Observable final class TextSize { var value = DynamicTypeSize.large }
  struct ReflowingTable: View {
    let document: AttributedString
    let size: TextSize
    let box: RenderedLayouts.Box
    var gitHub = false
    var body: some View {
      let base = StructuredText(parsed: document)
        .textual.largeTableRowThreshold(0)
        .textual.textSelection(.enabled)
        .textual.tableStyle(CapturingTable(box: box))
        .dynamicTypeSize(size.value).frame(width: 375)
      if gitHub { base.textual.tableCellStyle(.gitHub) } else { base }
    }
  }

  static let narrow = "| ID | Description | Status |\n| --- | --- | --- |\n| 1 | A long description with several words to allocate more width | ok |"

  @Test(arguments: [0, 50], [LayoutDirection.leftToRight, .rightToLeft])
  func physicalRightAlignmentKeepsDigitsOnTheSameEdge(threshold: Int, direction: LayoutDirection) async throws {
    let markdown = "| Quantity | Units |\n| ---: | --- |\n| 12345 | crates |\n| 8 | crates |"
    let document = try AttributedStringMarkdownParser.markdown().attributedString(for: markdown)
    let box = RenderedLayouts.Box()
    let host = try await RenderedLayouts.host(StructuredText(parsed: document)
      .textual.largeTableRowThreshold(threshold).textual.physicalTableColumnAlignment()
      .textual.textSelection(.enabled).textual.tableStyle(CapturingTable(box: box))
      .environment(\.layoutDirection, direction).frame(width: 275))
    defer { _ = host }
    let collection = try #require(box.collection)
    func rightEdge(of digits: String) throws -> CGFloat {
      let layout = try #require(collection.layouts.first { $0.attributedString.string == digits })
      let rect = try #require(layout.decorationRects(for: 0..<digits.utf16.count).first)
      return layout.origin.x + rect.maxX
    }
    #expect(try abs(rightEdge(of: "12345") - rightEdge(of: "8")) < 2)
  }

  @Test func continuationKeepsItsDataRowStyle() async throws {
    let document = try LargeTableTests.document(rows: 60)
    let sections = document.structuredTextSections(targetLength: 300, largeTableRowThreshold: 50)
    let section = try #require(sections.first { $0.continuesTable })
    let table = try #require(section.content.blockRuns().first)
    let originalRows = section.content[table.range].blockRuns(parent: table.intent).compactMap { row -> Int? in
      if case .tableRow(let index) = row.intent?.kind { return index }
      return nil
    }
    let rows = Rows()
    let host = try await RenderedLayouts.host(StructuredText(section: section)
      .textual.textSelection(.enabled).textual.tableCellStyle(RecordingCells(rows: rows))
      .frame(width: 375))
    defer { _ = host }
    #expect(!originalRows.isEmpty)
    #expect(!rows.values.contains(0))
    #expect(rows.values == Set(originalRows))
  }

  @Test func rowWithNoLastCellKeepsTheColumnsOfTheTable() async throws {
    let markdown = "| Name | Detail | Note |\n| --- | --- | --- |\n| one | two |  |\n| three | four | five |"
    let document = try AttributedStringMarkdownParser.markdown().attributedString(for: markdown)
    let box = RenderedLayouts.Box()
    let host = try await RenderedLayouts.host(StructuredText(parsed: document).textual.largeTableRowThreshold(0)
      .textual.textSelection(.enabled).textual.tableStyle(CapturingTable(box: box)).frame(width: 375))
    defer { _ = host }
    try await RenderedLayouts.settle(host)
    let layouts = try #require(box.collection).layouts
    func origin(_ text: String) throws -> CGFloat {
      try #require(layouts.first { $0.attributedString.string == text }).origin.x
    }
    #expect(layouts.count == 8)
    #expect(try origin("two") == origin("four"))
    #expect(try origin("two") == origin("Detail"))
  }

  struct LimitedTable: StructuredText.TableStyle {
    let box: RenderedLayouts.Box
    func makeBody(configuration: Configuration) -> some View {
      // A horizontal scroll view gives the table its ideal width, as `Overflow` does.
      ScrollView(.horizontal) {
        StructuredText.DefaultTableStyle().makeBody(configuration: configuration)
          .fixedSize(horizontal: false, vertical: true)
          .textual.tableWidth(max: 300)
          .overlayTextLayoutCollection { collection in
            box.collection = collection
            return Color.clear
          }
      }
    }
  }

  @Test func narrowColumnsKeepWordsWhole() async throws {
    let markdown = """
      | Year | State/Territory/national | House of Representatives | Seats won | Senate | Comment |
      | --- | --- | --- | --- | --- | --- |
      | 2022 | Federal | 12.2 | 4 | 10.5 | A long comment with several words that gives this table more than its maximum width |
      """
    let document = try AttributedStringMarkdownParser.markdown().attributedString(for: markdown)
    let box = RenderedLayouts.Box()
    let host = try await RenderedLayouts.host(StructuredText(parsed: document)
      .textual.textSelection(.enabled).textual.tableStyle(LimitedTable(box: box)).frame(width: 375))
    defer { _ = host }
    try await RenderedLayouts.settle(host)
    let layouts = try #require(box.collection).layouts
    func frame(_ text: String) throws -> CGRect {
      let layout = try #require(layouts.first { $0.attributedString.string == text })
      return layout.frame.offsetBy(dx: layout.origin.x, dy: layout.origin.y)
    }
    let line = try frame("2022").height
    // Each word is on one line. A heading has one line for each of its words, or fewer.
    // Four lines with their line spacing are more than five times the height of one line.
    for word in ["Year", "Federal", "Senate"] {
      #expect(try frame(word).height == line, "\(word)")
    }
    #expect(try frame("House of Representatives").height < line * 4.5)
    #expect(try frame("State/Territory/national").height < line * 4.5)
    // The table has the width that its words need, which is more than the limit.
    #expect(try frame("Comment").maxX > 300)
  }

  @Test func firstTableHeaderIsStillRowZero() async throws {
    let document = try LargeTableTests.document(rows: 1)
    let rows = Rows()
    let host = try await RenderedLayouts.host(StructuredText(parsed: document)
      .textual.largeTableRowThreshold(0).textual.textSelection(.enabled)
      .textual.tableCellStyle(RecordingCells(rows: rows)).frame(width: 375))
    defer { _ = host }
    #expect(rows.values == [0, 1])
  }

  @Test(arguments: [false, true])
  func accessibilityCellsHaveTextAndTapGeometry(gitHub: Bool) async throws {
    let document = try AttributedStringMarkdownParser.markdown().attributedString(for: Self.narrow)
    let box = RenderedLayouts.Box()
    let base = StructuredText(parsed: document).textual.largeTableRowThreshold(0)
      .textual.textSelection(.enabled).textual.tableStyle(CapturingTable(box: box))
      .dynamicTypeSize(.accessibility3).frame(width: 375)
    let view = gitHub ? AnyView(base.textual.tableCellStyle(.gitHub)) : AnyView(base)
    let host = try await RenderedLayouts.host(view)
    defer { _ = host }
    let collection = try #require(box.collection)
    #expect(collection.layouts.count == 6)
    for cell in collection.layouts {
      #expect(cell.frame.width > 1, "Nonempty cell text needs visible width")
    }
    let source = String(document.characters) as NSString
    let range = source.range(of: "Status")
    let status = try #require(collection.layouts.first { $0.attributedString.string == "Status" })
    let layoutRange = try #require(status.sourceMap?.layoutRange(forSourceRange: range.location..<range.upperBound))
    let rect = try #require(status.decorationRects(for: layoutRange).first)
    let tap = try #require(collection.sourceRange(at: CGPoint(x: rect.midX + status.origin.x,
                                                              y: rect.midY + status.origin.y)))
    #expect(tap.overlaps(range.location..<range.upperBound))
  }

  @Test(arguments: [false, true])
  func fontChangesRecomputeMinimumsAndOverflow(gitHub: Bool) async throws {
    let markdown = "| ID | Description | Status | Owner | Count | Note |\n| --- | --- | --- | --- | --- | --- |\n| 1 | A long description with several words | ok | owner | 1 | note |"
    let document = try AttributedStringMarkdownParser.markdown().attributedString(for: markdown)
    let box = RenderedLayouts.Box()
    let size = TextSize()
    let host = try await RenderedLayouts.host(ReflowingTable(document: document, size: size, box: box, gitHub: gitHub))
    defer { _ = host }
    #expect(Self.horizontalScrollers(in: host.view).isEmpty)
    size.value = .accessibility3
    try await RenderedLayouts.settle(host)
    #expect(!Self.horizontalScrollers(in: host.view).isEmpty)
    #expect(try #require(box.collection).layouts.allSatisfy { $0.frame.width > 1 })
    size.value = .large
    try await RenderedLayouts.settle(host)
    #expect(Self.horizontalScrollers(in: host.view).isEmpty)
  }

  @Test func horizontalPositionIsSharedBetweenChunks() async throws {
    let document = try LargeTableTests.document(rows: 60)
    let sections = document.structuredTextSections(targetLength: 300, largeTableRowThreshold: 50)
      .filter { $0.content.runs.first?[LargeTableAttribute.self] != nil }
    let coordinator = LargeTableScrollCoordinator()
    let host = try await RenderedLayouts.host(VStack(spacing: 0) {
      ForEach(Array(sections.prefix(2))) { StructuredText(section: $0).textual.textSelection(.enabled) }
    }.environment(\.largeTableScrollCoordinator, coordinator)
      .dynamicTypeSize(.accessibility3).frame(width: 375))
    defer { _ = host }
    let scrolls = Self.horizontalScrollers(in: host.view)
    #expect(scrolls.count == 2)
    let first = try #require(scrolls.first)
    let maximum = first.contentSize.width - first.bounds.width
    let target = min(30, maximum / 2)
    #expect(target > 0)
    first.setContentOffset(CGPoint(x: target, y: first.contentOffset.y), animated: false)
    try await RenderedLayouts.settle(host)
    for scroll in scrolls { #expect(abs(scroll.contentOffset.x - target) < 1) }
  }

  @Test func rightToLeftOverflowStartsAtTheLeadingColumn() async throws {
    let document = try AttributedStringMarkdownParser.markdown().attributedString(for: Self.narrow)
    let model = TextDecorationModel()
    model.decorations = [TextDecoration(id: "header", range: 0..<2,
                                       style: .fill(.clear), reportsFrames: true)]
    let host = try await RenderedLayouts.host(StructuredText(parsed: document)
      .textual.largeTableRowThreshold(0).textual.textSelection(.enabled)
      .textual.textDecorations(model).environment(\.layoutDirection, .rightToLeft)
      .dynamicTypeSize(.accessibility3).frame(width: 375))
    defer { _ = host }
    let header = try #require(model.frames["header"]?.first)
    #expect(header.width > 1)
    #expect(header.minX >= -0.5 && header.maxX <= 375.5)
  }

  @Test func horizontalOverflowKeepsTheOuterSectionsLazy() async throws {
    let document = try LargeTableTests.document(rows: 1000)
    let sections = document.structuredTextSections(targetLength: 600, largeTableRowThreshold: 50)
    let model = TextDecorationModel()
    let host = try await RenderedLayouts.host(ScrollView {
      LazyVStack(spacing: 0) {
        ForEach(sections) { StructuredText(section: $0) }
      }.textual.sharedTextSelection().textual.sharedTableScrolling()
    }.textual.textSelection(.enabled).textual.textDecorations(model)
      .dynamicTypeSize(.accessibility3).frame(width: 375, height: 600))
    defer { _ = host }
    #expect(model.registeredFragmentCount > 0)
    #expect(model.registeredFragmentCount < 200, "Unloaded table chunks must not create cells")
  }

  private static func horizontalScrollers(in view: UIView) -> [UIScrollView] {
    let own = (view as? UIScrollView).map { [$0] } ?? []
    return own.filter { $0.contentSize.width > $0.bounds.width + 1 }
      + view.subviews.flatMap { horizontalScrollers(in: $0) }
  }
}
#endif
