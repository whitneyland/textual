import SwiftUI

extension EnvironmentValues {
  @Entry var textBreakKind: TextViewportBreakUnit.Kind = .line
}

extension GeometryProxy {
  @MainActor func breakFrame(in model: TextDecorationModel) -> CGRect {
    model.coordinateSpace.map { frame(in: $0) } ?? frame(in: .global)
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
