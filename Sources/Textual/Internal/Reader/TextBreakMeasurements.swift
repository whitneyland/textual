import SwiftUI

extension EnvironmentValues {
  /// The content space of a horizontal scroll view that measures page breaks.
  @Entry var tableScrollContentSpace: Namespace.ID? = nil
  /// The top of that scroll view in the reader coordinate space, before pixel alignment.
  @Entry var scrollContentTop: CGFloat? = nil
  @Entry var textBreakKind: TextViewportBreakUnit.Kind = .line
}

extension GeometryProxy {
  /// The origin is in the reader coordinate space. The size is the layout size, because the
  /// size of a converted rectangle can differ from the layout size in its last bits.
  @MainActor func breakFrame(in model: TextDecorationModel) -> CGRect {
    let converted = model.coordinateSpace.map { frame(in: $0) } ?? frame(in: .global)
    return CGRect(origin: converted.origin, size: size)
  }
}

/// Reports an indivisible block whose visible style need not render its text label.
struct TextBreakBounds: ViewModifier {
  @Environment(\.textDecorationModel) private var model

  let sourceRange: Range<Int>
  let kind: TextViewportBreakUnit.Kind
  var followsSource = false

  func body(content: Content) -> some View {
    content.background {
      if let model, model.measuresPageBreaks {
        GeometryReader { geometry in
          let frame = geometry.breakFrame(in: model)
          TextBreakMeasurements(model: model, units: frame.height > 0
            ? [.init(sourceRange: sourceRange, frame: frame, kind: kind, followsSource: followsSource)] : [])
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
    }
  }
}

struct TextBreakMeasurements: View {
  private final class Owner {}

  let model: TextDecorationModel
  let units: [TextViewportBreakUnit]
  @State private var owner = Owner()
  @State private var registeredModel: TextDecorationModel?

  private struct Update: Equatable {
    let model: ObjectIdentifier
    let units: [TextViewportBreakUnit]
  }

  var body: some View {
    Color.clear
      .onChange(of: Update(model: ObjectIdentifier(model), units: units), initial: true) {
        let id = ObjectIdentifier(owner)
        if registeredModel !== model {
          registeredModel?.setBreakUnits([], for: id)
          registeredModel = model
        }
        model.setBreakUnits(units, for: id)
      }
      .onDisappear {
        registeredModel?.setBreakUnits([], for: ObjectIdentifier(owner))
        registeredModel = nil
      }
  }
}

/// The native horizontal scroll view can snap its content to a different vertical pixel as
/// the passage moves. Keep row Y local to its content until the viewport adds its layout Y.
/// X stays in reader coordinates so horizontal scrolling still moves the measured bounds.
struct TableRowBreakMeasurements: View {
  @Environment(\.tableScrollContentSpace) private var scrollSpace
  let model: TextDecorationModel
  let rows: [TextViewportBreakUnit]

  var body: some View {
    GeometryReader { geometry in
      let top = scrollSpace.map { geometry.frame(in: .named($0)).minY }
        ?? geometry.breakFrame(in: model).minY
      let units = rows.map { row in
        TextViewportBreakUnit(sourceRange: row.sourceRange, frame: row.frame.offsetBy(dx: 0, dy: top),
                              kind: .tableRow)
      }
      if let scrollSpace {
        Color.clear.preference(key: ScrollTableRowBreaks.self, value: [scrollSpace: units])
      } else {
        TextBreakMeasurements(model: model, units: units)
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

struct ScrollTableRowBreaks: PreferenceKey {
  static var defaultValue: [Namespace.ID: [TextViewportBreakUnit]] { [:] }

  static func reduce(value: inout [Namespace.ID: [TextViewportBreakUnit]],
                     nextValue: () -> [Namespace.ID: [TextViewportBreakUnit]]) {
    value.merge(nextValue(), uniquingKeysWith: +)
  }
}
