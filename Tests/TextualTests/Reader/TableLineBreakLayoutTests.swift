#if TEXTUAL_ENABLE_TEXT_SELECTION && os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI
import Testing
import UIKit
@testable import Textual

@Suite(.closesRenderedWindows, .serialized)
@MainActor
struct TableLineBreakLayoutTests {
  @Test func rejectsUnresolvedGridPlacement() {
    let huge = CGFloat.greatestFiniteMagnitude
    #expect(!TableMeasurement.canPlace(in: CGRect(x: CGFloat.nan, y: 1, width: huge, height: 1_141)))
    #expect(!TableMeasurement.canPlace(in: CGRect(x: CGFloat.nan, y: 1, width: 350, height: 1_141)))
    #expect(!TableMeasurement.canPlace(in: CGRect(x: 0, y: 1, width: huge, height: 1_141)))
    #expect(!TableMeasurement.canPlace(in: CGRect(x: 0, y: CGFloat.infinity, width: 350, height: 1_141)))
    #expect(TableMeasurement.canPlace(in: CGRect(x: -13, y: 1, width: 350, height: 1_141)))
  }

  @Test(arguments: [CGFloat.infinity, .greatestFiniteMagnitude, .nan])
  func unboundedGridMeasurementsRetryAtAConcreteWidth(_ reported: CGFloat) {
    var calls = 0
    let size = TableMeasurement.size(.init(width: nil, height: .infinity)) { proposal in
      calls += 1
      if calls == 1 { return CGSize(width: reported, height: 1_141) }
      #expect(proposal.width == 100_000)
      #expect(proposal.height == nil)
      return CGSize(width: 245, height: 1_141)
    }
    #expect(calls == 2)
    #expect(size == CGSize(width: 245, height: 1_141))
  }

  @Test func normalWidthsStayIntactAndRepeatedlyUnboundedSizesCannotReachPlacement() {
    let expected = CGSize(width: 412.5, height: 187)
    var calls = 0
    let ordinary = TableMeasurement.size(.unspecified) { _ in
      calls += 1
      return expected
    }
    #expect(ordinary == expected)
    #expect(calls == 1)
    let invalid = TableMeasurement.size(.unspecified) { _ in
      CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.nan)
    }
    #expect(invalid == .zero)
  }

  /// A table style with a background that reads the table geometry, as a host app can supply.
  struct MeasuredTable: StructuredText.TableStyle {
    var usesWidthLimit = false

    @ViewBuilder
    private func table(_ configuration: Configuration, limit: CGFloat?) -> some View {
      let label = configuration.label.fixedSize(horizontal: false, vertical: true)
      if usesWidthLimit {
        label.textual.tableWidth(max: limit)
      } else {
        label.frame(maxWidth: limit, alignment: .leading)
      }
    }

    func makeBody(configuration: Configuration) -> some View {
      Overflow { state in
        table(configuration, limit: state.containerWidth.map { $0 * 1.5 })
          .textual.tableBackground { layout in
            Canvas { context, _ in
              for divider in layout.horizontalDividers() { context.fill(Path(divider), with: .color(.gray)) }
            }
          }
      }
    }
  }

  static func document(alignment: String) throws -> AttributedString {
    let letter = "Dear Sir, BR I have tested many of the well-known brands in the market, but find none which gives such"
      + " perfect satisfaction. BR BR Yours very truly, BR A cook."
    let markdown = "| A | B | C |\n| --- | \(alignment) | --- |\n| \(letter) | Made and bottled in BR NICE BR BR"
      + " The highest type | \(letter) |"
    var document = try AttributedStringMarkdownParser.markdown().attributedString(for: markdown)
    // Markdown has no forced line break in a table cell. A document importer can supply one.
    while let range = document.range(of: " BR ") ?? document.range(of: "BR ") {
      var line = AttributedString("\n")
      if let attributes = document[range].runs.first?.attributes { line.setAttributes(attributes) }
      document.replaceSubrange(range, with: line)
    }
    return document
  }

  @Test(arguments: ["---", ":---:", "---:"], [0, StructuredText.defaultLargeTableRowThreshold])
  func cellsWithForcedLineBreaksHaveFiniteLayout(alignment: String, threshold: Int) async throws {
    let document = try Self.document(alignment: alignment)
    #expect(String(document.characters).contains("\n"))
    for usesWidthLimit in [false, true] {
      let host = try await RenderedLayouts.host(StructuredText(parsed: document)
        .textual.largeTableRowThreshold(threshold).textual.physicalTableColumnAlignment()
        .textual.textSelection(.enabled).textual.tableStyle(MeasuredTable(usesWidthLimit: usesWidthLimit))
        .frame(width: 350))
      defer { _ = host }
      let size = host.view.systemLayoutSizeFitting(CGSize(width: 350, height: UIView.layoutFittingCompressedSize.height))
      #expect(size.width.isFinite && size.height.isFinite)
      #expect(size.height > 40)
    }
  }
}
#endif
