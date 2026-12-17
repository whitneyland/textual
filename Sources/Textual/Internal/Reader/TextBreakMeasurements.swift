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
    breakFrame(in: model.coordinateSpace)
  }

  /// The break frame in `space`, or in the global coordinate space when `space` is `nil`.
  func breakFrame(in space: TextCoordinateSpace?) -> CGRect {
    let converted = space.map { frame(in: $0.namedCoordinateSpace) } ?? frame(in: .global)
    return CGRect(origin: converted.origin, size: size)
  }
}

/// Reports an indivisible block whose visible style need not render its text label.
struct TextBreakBounds: ViewModifier {
  @Environment(\.textDecorationModel) private var model

  let sourceRange: Range<Int>
  let kind: TextViewportBreakUnit.Kind
  var followsSource = false

  @State private var frame: CGRect?

  func body(content: Content) -> some View {
    content.background {
      if let model, model.measuresPageBreaks {
        let space = model.coordinateSpace
        let units = frame.map { frame in
          frame.height > 0
            ? [TextViewportBreakUnit(sourceRange: sourceRange, frame: frame, kind: kind,
                                     followsSource: followsSource)] : []
        } ?? []
        TextBreakMeasurements(model: model, units: units)
          // Track the frame as layout moves the view, so the model does not keep an old position.
          .onGeometryChange(for: CGRect.self, of: { $0.breakFrame(in: space) }) { frame = $0 }
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
    }
  }
}

/// The break units that one view gives to a model.
///
/// SwiftUI can skip an `onChange` action when the value changes again in the same update. The model
/// then keeps an old frame, for example the frame of a table row from before its image had a size.
/// The view body records its newest units here, and a deferred pass sends them to the model when
/// the action did not.
@MainActor final class TextBreakRegistration {
  private var model: TextDecorationModel?
  private var units: [TextViewportBreakUnit] = []
  private weak var registered: TextDecorationModel?
  private var applied: [TextViewportBreakUnit]?
  private var isMounted = false
  private var isScheduled = false

  /// Records the units of the newest view body.
  func record(_ units: [TextViewportBreakUnit], for model: TextDecorationModel) {
    self.model = model
    self.units = units
    guard isMounted, !isScheduled, registered !== model || applied != units else { return }
    isScheduled = true
    Task { @MainActor [weak self] in
      self?.isScheduled = false
      self?.apply()
    }
  }

  func mount() {
    isMounted = true
    apply()
  }

  /// Sends the recorded units to the model. A view that is not on screen gives no units.
  func apply() {
    guard isMounted, let model else { return }
    let id = ObjectIdentifier(self)
    if registered !== model {
      registered?.setBreakUnits([], for: id)
      registered = model
    }
    applied = units
    model.setBreakUnits(units, for: id)
  }

  func unmount() {
    isMounted = false
    registered?.setBreakUnits([], for: ObjectIdentifier(self))
    registered = nil
    applied = nil
  }
}

struct TextBreakMeasurements: View {
  let model: TextDecorationModel
  let units: [TextViewportBreakUnit]
  @State private var registration = TextBreakRegistration()

  private struct Update: Equatable {
    let model: ObjectIdentifier
    let units: [TextViewportBreakUnit]
  }

  var body: some View {
    let _ = registration.record(units, for: model)
    Color.clear
      .onChange(of: Update(model: ObjectIdentifier(model), units: units), initial: true) {
        registration.mount()
      }
      .onAppear { registration.mount() }
      .onDisappear { registration.unmount() }
  }
}

/// The native horizontal scroll view can snap its content to a different vertical pixel as
/// the passage moves. Keep row Y local to its content until the viewport adds its layout Y.
/// X stays in reader coordinates so horizontal scrolling still moves the measured bounds.
struct TableRowBreakMeasurements: View {
  @Environment(\.tableScrollContentSpace) private var scrollSpace
  let model: TextDecorationModel
  let rows: [TextViewportBreakUnit]

  @State private var top: CGFloat?

  var body: some View {
    let space = model.coordinateSpace
    let scrollSpace = self.scrollSpace
    let units = top.map { top in
      rows.map { row in
        TextViewportBreakUnit(sourceRange: row.sourceRange, frame: row.frame.offsetBy(dx: 0, dy: top),
                              kind: .tableRow)
      }
    } ?? []
    Group {
      if let scrollSpace {
        Color.clear.preference(key: ScrollTableRowBreaks.self, value: [scrollSpace: units])
      } else {
        TextBreakMeasurements(model: model, units: units)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    // Track the top as layout moves the table, so the model does not keep an old position.
    .onGeometryChange(for: CGFloat.self, of: { geometry in
      scrollSpace.map { geometry.frame(in: .named($0)).minY } ?? geometry.breakFrame(in: space).minY
    }) { top = $0 }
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
