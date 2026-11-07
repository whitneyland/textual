import SwiftUI

extension StructuredText {
  /// The properties of a table passed to a `TableStyle`.
  public struct TableStyleConfiguration {
    /// A type-erased view that contains the table content.
    public struct Label: View {
      init(_ label: some View) {
        self.body = AnyView(label)
      }
      public let body: AnyView
    }

    /// The table content.
    public let label: Label

    /// The indentation level of the table within the document structure.
    public let indentationLevel: Int

    /// `true` when the table uses large-table mode.
    ///
    /// A large table wraps cell text and keeps measured minimum column widths. Textual sets the overflow
    /// mode to ``OverflowMode/wrap`` for the style body, so an ``Overflow`` container in the
    /// style does not add a second horizontal scroller. Textual supplies overflow around a
    /// bounded section when its columns cannot fit.
    public let isLargeTable: Bool

    init(label: Label, indentationLevel: Int, isLargeTable: Bool = false) {
      self.label = label
      self.indentationLevel = indentationLevel
      self.isLargeTable = isLargeTable
    }
  }

  /// A style that controls how `StructuredText` renders tables.
  ///
  /// You can apply a table style using the ``TextualNamespace/tableStyle(_:)`` modifier
  /// or through a bundled ``StructuredText/Style``.
  public protocol TableStyle: DynamicProperty {
    associatedtype Body: View

    /// Creates a view that represents a table.
    @MainActor @ViewBuilder
    func makeBody(configuration: Self.Configuration) -> Self.Body

    typealias Configuration = TableStyleConfiguration
  }
}

extension EnvironmentValues {
  @usableFromInline
  @Entry var tableStyle: any StructuredText.TableStyle = .default
}
