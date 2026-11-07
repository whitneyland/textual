import SwiftUI

extension StructuredText {
  /// The line count above which the reader divides a code block for lazy display.
  public nonisolated static let defaultLargeCodeBlockLineThreshold = 80
}

struct LargeCodeBlockLayout: Hashable, Sendable {
  let source: String
  let identity: Int
  let scope: UUID
  let range: Range<Int>
  var isFirst: Bool { range.lowerBound == 0 }
  var isLast: Bool { range.upperBound == source.utf16.count }
}

enum LargeCodeBlockAttribute: AttributedStringKey {
  typealias Value = LargeCodeBlockLayout
  static let name = "Textual.LargeCodeBlock"
}

@MainActor
final class CodeBlockScrollCoordinator {
  private let scrolling = LargeTableScrollCoordinator()
  private var scopes: Set<UUID> = []

  func state(for layout: LargeCodeBlockLayout) -> LargeTableScrollState {
    scopes.insert(layout.scope)
    return scrolling.state(for: layout.identity)
  }

  func takeTokenScopes() -> Set<UUID> {
    let result = scopes
    scopes.removeAll(keepingCapacity: false)
    return result
  }
}

extension EnvironmentValues {
  @Entry var codeBlockScrollCoordinator: CodeBlockScrollCoordinator? = nil
  @Entry var codeBlockScrollState: LargeTableScrollState? = nil
}

private struct SharedCodeBlockScrolling: ViewModifier {
  @State private var coordinator = CodeBlockScrollCoordinator()
  func body(content: Content) -> some View {
    content.environment(\.codeBlockScrollCoordinator, coordinator)
      .onDisappear {
        let scopes = coordinator.takeTokenScopes()
        guard !scopes.isEmpty else { return }
        Task { await CodeTokenizer.shared?.clearCache(scopes: scopes) }
      }
  }
}

extension TextualNamespace where Base: View {
  /// Shares horizontal scrolling between display sections of the same code block.
  @MainActor public func sharedCodeBlockScrolling() -> some View {
    base.modifier(SharedCodeBlockScrolling())
  }
}
