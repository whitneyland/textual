import SwiftUI

/// Shares only viewport state. Parsed table content stays immutable.
@MainActor @Observable
final class LargeTableScrollState {
  var offset: CGFloat = 0
  private(set) var minimumWidths: [CGFloat] = []
  private(set) var outerInsets: CGFloat = 0
  private(set) var epoch = 0
  @ObservationIgnored private var context: LargeTableSizingContext?

  func configure(_ context: LargeTableSizingContext) {
    guard self.context != context else { return }
    self.context = context
    minimumWidths = []
    outerInsets = 0
    epoch += 1
  }

  func report(_ widths: [CGFloat], outerInsets: CGFloat, epoch: Int) {
    guard self.epoch == epoch else { return }
    let merged = (0..<max(widths.count, minimumWidths.count)).map {
      max($0 < widths.count ? widths[$0] : 0,
          $0 < minimumWidths.count ? minimumWidths[$0] : 0)
    }
    if merged != minimumWidths { minimumWidths = merged }
    if outerInsets > self.outerInsets + 0.5 { self.outerInsets = outerInsets }
  }
}

struct LargeTableSizingContext: Hashable {
  let text: TextEnvironmentValues
  let weights: [Double]
  let spacing: CGFloat
}

@MainActor
final class LargeTableScrollCoordinator {
  private var states: [Int: LargeTableScrollState] = [:]

  func state(for tableID: Int) -> LargeTableScrollState {
    if let state = states[tableID] { return state }
    let state = LargeTableScrollState()
    states[tableID] = state
    return state
  }
}

struct TextScrollInteraction: Sendable {
  let action: @MainActor @Sendable () -> Void

  @MainActor func callAsFunction() {
    action()
  }
}

extension EnvironmentValues {
  @Entry var largeTableScrollCoordinator: LargeTableScrollCoordinator? = nil
  @Entry var textScrollInteraction: TextScrollInteraction? = nil
}

private struct SharedTableScrolling: ViewModifier {
  @State private var coordinator = LargeTableScrollCoordinator()
  func body(content: Content) -> some View {
    content.environment(\.largeTableScrollCoordinator, coordinator)
  }
}

extension TextualNamespace where Base: View {
  /// Shares column minimums and horizontal scrolling between sections of the same table.
  /// Apply this modifier to the lazy container that holds the document sections.
  @MainActor public func sharedTableScrolling() -> some View {
    base.modifier(SharedTableScrolling())
  }

  /// Calls an action when a user starts scrolling a text overflow region.
  /// A host can use it to suspend automatic following.
  @MainActor public func onScrollInteraction(
    perform action: @escaping @MainActor @Sendable () -> Void
  ) -> some View {
    base.environment(\.textScrollInteraction, TextScrollInteraction(action: action))
  }
}

/// Horizontal overflow belongs to one bounded section, so the outer stack can remain lazy.
struct LargeTableViewport<Content: View>: View {
  @Environment(\.largeTableScrollCoordinator) private var coordinator
  @Environment(\.textEnvironment) private var textEnvironment
  @State private var localState = LargeTableScrollState()
  @State private var viewportWidth: CGFloat?

  let layout: LargeTableLayout
  let spacing: CGFloat
  @ViewBuilder let content: (CGFloat?, [CGFloat], Int,
    @escaping @MainActor @Sendable ([CGFloat], CGFloat) -> Void) -> Content

  var body: some View {
    let state = coordinator?.state(for: layout.tableID) ?? localState
    let context = LargeTableSizingContext(text: textEnvironment, weights: layout.columnWeights,
                                         spacing: spacing)
    let minimum = state.minimumWidths.reduce(0, +) + state.outerInsets
      + spacing * CGFloat(max(layout.columnWeights.count - 1, 0))
    let epoch = state.epoch
    Group {
      if let viewportWidth, minimum > viewportWidth + 0.5 {
        Overflow(scrollState: state) { metrics in
          let width = max(metrics.containerWidth ?? viewportWidth, minimum)
          section(width: width, state: state, epoch: epoch)
        }
        .environment(\.overflowMode, .scroll)
      } else {
        section(width: viewportWidth, state: state, epoch: epoch)
      }
    }
    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { viewportWidth = $0 }
    .onChange(of: context, initial: true) { _, context in state.configure(context) }
  }

  private func section(width: CGFloat?, state: LargeTableScrollState, epoch: Int) -> some View {
    content(width, state.minimumWidths, epoch) { [weak state] minimums, rowWidth in
      state?.report(minimums, outerInsets: max(0, (width ?? rowWidth) - rowWidth), epoch: epoch)
    }
    .environment(\.overflowMode, .wrap)
    .frame(width: width, alignment: .leading)
  }
}
