import SwiftUI

// MARK: - Overview
//
// Large-table mode renders a table with more rows than a threshold without `Grid`.
//
// `Grid` measures every cell to find its column widths, so it cannot be lazy, and its cost grows
// with the whole table. In large-table mode, column widths come from the cell text before layout:
// each column gets a weight from its typical text length, and the columns divide the available
// width by weight. Each row is an independent `TableRowLayout`, so a row lays out without the
// other rows. The section splitter can then divide a large table between rows, and a lazy
// container loads only the visible sections.
//
// Rows use measured cell minimums. A bounded section scrolls horizontally when its columns
// cannot fit the viewport. Sections share their horizontal position and column minimums.

extension StructuredText {
  /// The default row count, including the header row, above which a table uses large-table mode.
  public nonisolated static let defaultLargeTableRowThreshold = 50
}

/// Column weights shared by all rows of a large table.
struct LargeTableLayout: Hashable, Sendable {
  let columnWeights: [Double]
  var tableID: Int = 0
}

/// Marks content as part of a large table and carries the column weights of the whole table.
///
/// The section splitter sets it, so that every section of a divided table uses the same
/// columns. It does not change rendering of the text.
enum LargeTableAttribute: AttributedStringKey {
  typealias Value = LargeTableLayout
  static let name = "Textual.LargeTable"
}

extension AttributedStringProtocol {
  /// Computes column weights from the cell text of table rows.
  ///
  /// A column weight is the 90th percentile of its cell lengths, limited to 40 characters, and
  /// at least the longest header word, so headers contribute to the column proportions.
  func largeTableLayout(
    rows: AttributedString.BlockRuns,
    columnCount: Int,
    tableID: Int = 0
  ) -> LargeTableLayout {
    let columnCount = max(columnCount, 1)
    var lengths = Array(repeating: [Int](), count: columnCount)
    var minimums = Array(repeating: 3, count: columnCount)

    for row in rows {
      let rowContent = self[row.range]
      let isHeader = row.intent?.kind == .tableHeaderRow

      for (column, cell) in rowContent.blockRuns(parent: row.intent).enumerated()
      where column < columnCount {
        let text = String(rowContent[cell.range].characters)
        lengths[column].append(text.utf16.count)

        if isHeader {
          let longestWord = text.split(whereSeparator: \.isWhitespace)
            .map(\.utf16.count)
            .max() ?? 0
          minimums[column] = max(minimums[column], min(longestWord, 20))
        }
      }
    }

    // A last column that has no cell in any row has no width.
    let usedColumns = max((lengths.lastIndex { !$0.isEmpty } ?? 0) + 1, 1)
    let weights = zip(lengths, minimums).prefix(usedColumns).map { lengths, minimum -> Double in
      let sorted = lengths.sorted()
      let percentile = sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, sorted.count * 9 / 10)]
      return Double(max(minimum, min(percentile, 40)))
    }

    return LargeTableLayout(columnWeights: weights, tableID: tableID)
  }
}

/// Lays out one row with column minimums measured from the styled cells.
struct TableRowLayout: Layout {
  let columnWeights: [Double]
  let spacing: CGFloat
  let alignments: [HorizontalAlignment]
  var minimumWidths: [CGFloat] = []
  var measurementEpoch: Int = 0
  var didMeasureMinimums: (@MainActor @Sendable ([CGFloat], CGFloat) -> Void)?

  struct Cache {
    var minimums: [CGFloat] = []
    var widths: [CGFloat] = []
    var sizes: [CGSize] = []
    var reportedWidth: CGFloat?
    var reportedEpoch: Int?
  }

  func makeCache(subviews: Subviews) -> Cache {
    Cache(minimums: measuredMinimums(subviews))
  }

  private func measuredMinimums(_ subviews: Subviews) -> [CGFloat] {
    subviews.map { cell in
      // A zero-width proposal exposes the style's minimum horizontal size. The ideal cell
      // height supplies a conservative content allowance that tracks the font and padding.
      let insets = cell.sizeThatFits(.init(width: 0, height: nil)).width
      let line = cell.sizeThatFits(.unspecified).height
      return max(44, (insets.isFinite ? max(0, insets) : 0)
                 + (line.isFinite ? max(1, line) : 44))
    }
  }

  func updateCache(_ cache: inout Cache, subviews: Subviews) {
    cache = makeCache(subviews: subviews)
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
    guard let width = proposal.width, width.isFinite else {
      let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
      return CGSize(width: sizes.reduce(0) { $0 + $1.width }
                    + spacing * CGFloat(max(subviews.count - 1, 0)),
                    height: sizes.map(\.height).max() ?? 0)
    }
    let sizes = measure(width: width, subviews: subviews, cache: &cache)
    return CGSize(width: cache.widths.reduce(0, +) + spacing * CGFloat(max(cache.widths.count - 1, 0)),
                  height: sizes.map(\.height).max() ?? 0)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                     subviews: Subviews, cache: inout Cache) {
    let sizes = measure(width: bounds.width, subviews: subviews, cache: &cache)
    var x = bounds.minX
    for (index, subview) in subviews.enumerated() {
      let width = cache.widths[index]
      let alignment = index < alignments.count ? alignments[index] : .leading
      let offset = alignment == .center ? (width - sizes[index].width) / 2
        : alignment == .trailing ? width - sizes[index].width : 0
      subview.place(at: CGPoint(x: x + max(offset, 0), y: bounds.minY), anchor: .topLeading,
                    proposal: .init(width: width, height: nil))
      x += width + spacing
    }
  }

  func columnWidths(for totalWidth: CGFloat, count: Int,
                    minimumWidths: [CGFloat] = []) -> [CGFloat] {
    guard count > 0 else { return [] }
    let available = max(totalWidth - spacing * CGFloat(count - 1), 0)
    let average = columnWeights.isEmpty ? 1
      : columnWeights.reduce(0, +) / Double(columnWeights.count)
    let weights = (0..<count).map {
      $0 < columnWeights.count ? max(columnWeights[$0], 1) : max(average, 1)
    }
    let minimums = (0..<count).map { $0 < minimumWidths.count ? max(44, minimumWidths[$0]) : 44 }
    let extra = max(0, available - minimums.reduce(0, +))
    let totalWeight = weights.reduce(0, +)
    // Minimums never shrink. The enclosing bounded section supplies overflow if necessary.
    return zip(minimums, weights).map { $0 + extra * CGFloat($1 / totalWeight) }
  }

  private func measure(width: CGFloat, subviews: Subviews, cache: inout Cache) -> [CGSize] {
    let intrinsicMinimums = measuredMinimums(subviews)
    if cache.minimums != intrinsicMinimums {
      cache.minimums = intrinsicMinimums
      cache.reportedWidth = nil
    }
    if cache.reportedWidth != width || cache.reportedEpoch != measurementEpoch {
      cache.reportedWidth = width
      cache.reportedEpoch = measurementEpoch
      if let didMeasureMinimums {
        let minimums = cache.minimums
        Task { @MainActor in didMeasureMinimums(minimums, width) }
      }
    }
    // A row can have no cells for its last columns. Its cells keep the columns of the table.
    let minimums = (0..<max(subviews.count, columnWeights.count)).map { column in
      max(column < cache.minimums.count ? cache.minimums[column] : 0,
          column < minimumWidths.count ? minimumWidths[column] : 0)
    }
    let widths = columnWidths(for: width, count: minimums.count, minimumWidths: minimums)
    cache.widths = widths
    // A subview can change its font or text without changing identity or column width.
    // Let SwiftUI invalidate its own proposal cache instead of retaining an old cell height.
    cache.sizes = zip(subviews, widths).map { cell, width in
      cell.sizeThatFits(.init(width: width, height: nil))
    }
    return cache.sizes
  }
}

extension EnvironmentValues {
  @Entry var largeTableRowThreshold: Int = StructuredText.defaultLargeTableRowThreshold
}

extension TextualNamespace where Base: View {
  /// Sets the row count, including the header row, above which a table uses large-table mode.
  ///
  /// A large table wraps cell text and lays out each row independently. A section scrolls
  /// horizontally when its minimum column widths exceed the viewport. Pass `Int.max` to turn off large-table mode for tables that are not divided
  /// into sections.
  @MainActor public func largeTableRowThreshold(_ threshold: Int) -> some View {
    base.environment(\.largeTableRowThreshold, threshold)
  }
}
