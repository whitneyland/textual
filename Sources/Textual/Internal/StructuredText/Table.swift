import SwiftUI

// MARK: - Overview
//
// Table uses a two-pass layout system. The first pass renders cells which emit their bounds via
// preferences. The second pass collects all cell bounds, transforms them from anchor coordinates
// to geometry coordinates, and builds a `TableLayout` that the style uses to render overlays
// (such as grid lines) and backgrounds with precise cell positions.

extension StructuredText {
  struct Table: View {
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.physicalTableColumnAlignment) private var physicalAlignment
    @Environment(\.multilineTextAlignment) private var inheritedAlignment
    @Environment(\.tableStyle) private var tableStyle
    @Environment(\.textDecorationModel) private var decorationModel
    @Environment(\.textualSourceOffset) private var sourceOffset
    @Environment(\.largeTableRowThreshold) private var largeTableRowThreshold

    @State private var spacing = TableCell.Spacing()

    private let intent: PresentationIntent.IntentType?
    private let content: AttributedSubstring
    private let columns: [PresentationIntent.TableColumn]

    init(
      intent: PresentationIntent.IntentType?,
      content: AttributedSubstring,
      columns: [PresentationIntent.TableColumn]
    ) {
      self.intent = intent
      self.content = content
      self.columns = columns
    }

    var body: some View {
      let rowRuns = content.blockRuns(parent: intent)
      let largeTable = largeTableLayout(rowRuns: rowRuns)
      if let largeTable {
        LargeTableViewport(layout: largeTable, spacing: spacing.horizontal ?? 8) {
          width, minimums, epoch, report in
          styledLabel(rowRuns: rowRuns, largeTable: largeTable, minimums: minimums,
                      epoch: epoch, report: report)
        }
      } else {
        styledLabel(rowRuns: rowRuns, largeTable: nil)
      }
    }

    private func styledLabel(rowRuns: AttributedString.BlockRuns,
                             largeTable: LargeTableLayout?, minimums: [CGFloat] = [],
                             epoch: Int = 0,
                             report: (@MainActor @Sendable ([CGFloat], CGFloat) -> Void)? = nil) -> some View {
      let configuration = TableStyleConfiguration(
        label: .init(label(rowRuns: rowRuns, largeTable: largeTable, minimums: minimums,
                           epoch: epoch, report: report)),
        indentationLevel: indentationLevel,
        isLargeTable: largeTable != nil
      )
      let resolved = tableStyle.resolve(configuration: configuration)
      return AnyView(resolved)
        .onPreferenceChange(TableCell.SpacingKey.self) { @MainActor in spacing = $0 }
    }

    /// The large-table layout from the section splitter, or one computed for a table with more
    /// rows than the threshold. `nil` for a table that uses `Grid`.
    private func largeTableLayout(rowRuns: AttributedString.BlockRuns) -> LargeTableLayout? {
      if let layout = content.runs.first?[LargeTableAttribute.self] {
        return layout
      }

      guard rowRuns.count > largeTableRowThreshold else {
        return nil
      }

      return content.largeTableLayout(rows: rowRuns, columnCount: columns.count,
                                      tableID: intent?.identity ?? 0)
    }

    @ViewBuilder
    private func label(
      rowRuns: AttributedString.BlockRuns,
      largeTable: LargeTableLayout?, minimums: [CGFloat], epoch: Int,
      report: (@MainActor @Sendable ([CGFloat], CGFloat) -> Void)?
    ) -> some View {
      Group {
        if let largeTable {
          largeTableLabel(rowRuns: rowRuns, layout: largeTable, minimums: minimums,
                          epoch: epoch, report: report)
        } else {
          gridLabel(rowRuns: rowRuns)
        }
      }
      .environment(\.textBreakKind, .tableRow)
      .overlayPreferenceValue(TableCell.BoundsKey.self) { cellBounds in
        if let decorationModel, decorationModel.measuresPageBreaks {
          GeometryReader { geometry in
            let tableFrame = geometry.breakFrame(in: decorationModel)
            let rowFrames = cellBounds.reduce(into: [Int: CGRect]()) { frames, cell in
              let frame = geometry[cell.value]
              frames[cell.key.row] = (frames[cell.key.row] ?? .null).union(frame)
            }
            let units = rowRuns.indices.compactMap { index -> TextViewportBreakUnit? in
              guard let frame = rowFrames[index], frame.height > 0 else { return nil }
              return TextViewportBreakUnit(
                sourceRange: content[rowRuns[index].range].utf16RangeInBase.offset(by: sourceOffset),
                frame: frame.offsetBy(dx: tableFrame.minX, dy: tableFrame.minY),
                kind: .tableRow
              )
            }
            TextBreakMeasurements(model: decorationModel, units: units)
          }
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        }
      }
    }

    private func gridLabel(rowRuns: AttributedString.BlockRuns) -> some View {
      Grid(horizontalSpacing: spacing.horizontal, verticalSpacing: spacing.vertical) {
        ForEach(rowRuns.indices, id: \.self) { rowIndex in
          let rowRun = rowRuns[rowIndex]
          let rowContent = content[rowRun.range]
          let columnRuns = rowContent.blockRuns(parent: rowRun.intent)

          GridRow {
            ForEach(columnRuns.indices, id: \.self) { columnIndex in
              let cellRun = columnRuns[columnIndex]
              let cellContent = rowContent[cellRun.range]

              TableCell(cellContent, row: rowIndex, column: columnIndex,
                        sourceRow: sourceRow(for: rowRun, fallback: rowIndex),
                        isHeader: rowRun.intent?.kind == .tableHeaderRow, keepsWordsWhole: true)
                .multilineTextAlignment(cellTextAlignment(for: columnIndex))
                .gridColumnAlignment(alignment(for: columnIndex))
            }
          }
        }
      }
    }

    private func largeTableLabel(
      rowRuns: AttributedString.BlockRuns,
      layout: LargeTableLayout, minimums: [CGFloat], epoch: Int,
      report: (@MainActor @Sendable ([CGFloat], CGFloat) -> Void)?
    ) -> some View {
      let alignments = (0..<max(columns.count, layout.columnWeights.count)).map(alignment(for:))

      return VStack(alignment: .leading, spacing: spacing.vertical) {
        ForEach(rowRuns.indices, id: \.self) { rowIndex in
          let rowRun = rowRuns[rowIndex]
          let rowContent = content[rowRun.range]
          let columnRuns = rowContent.blockRuns(parent: rowRun.intent)

          TableRowLayout(
            columnWeights: layout.columnWeights,
            spacing: spacing.horizontal ?? 8,
            alignments: alignments,
            minimumWidths: minimums,
            measurementEpoch: epoch,
            didMeasureMinimums: report
          ) {
            ForEach(columnRuns.indices, id: \.self) { columnIndex in
              let cellRun = columnRuns[columnIndex]
              TableCell(rowContent[cellRun.range], row: rowIndex, column: columnIndex,
                        sourceRow: sourceRow(for: rowRun, fallback: rowIndex),
                        isHeader: rowRun.intent?.kind == .tableHeaderRow)
                .multilineTextAlignment(cellTextAlignment(for: columnIndex))
            }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sourceRow(for row: AttributedString.BlockRuns.BlockRun, fallback: Int) -> Int {
      switch row.intent?.kind {
      case .tableHeaderRow: 0
      case .tableRow(let index): index
      default: fallback
      }
    }

    private var indentationLevel: Int {
      content.runs.first?.presentationIntent?.indentationLevel ?? 0
    }

    private func cellTextAlignment(for index: Int) -> TextAlignment {
      guard physicalAlignment else { return inheritedAlignment }
      let alignment = alignment(for: index)
      if alignment == .center { return .center }
      return alignment == .trailing ? .trailing : .leading
    }

    private func alignment(for columnIndex: Int) -> HorizontalAlignment {
      guard columnIndex < columns.count else {
        return .leading
      }

      let reversed = physicalAlignment && layoutDirection == .rightToLeft
      switch columns[columnIndex].alignment {
      case .left:
        return reversed ? .trailing : .leading
      case .center:
        return .center
      case .right:
        return reversed ? .leading : .trailing
      @unknown default:
        return .leading
      }
    }
  }
}

private extension EnvironmentValues {
  @Entry var physicalTableColumnAlignment = false
}

extension TextualNamespace where Base: View {
  /// Treats a table column's left and right alignment as physical sides of the cell.
  @MainActor public func physicalTableColumnAlignment() -> some View {
    base.environment(\.physicalTableColumnAlignment, true)
  }
}
