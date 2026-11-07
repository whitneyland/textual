import SwiftUI

// MARK: - Overview
//
// `TextSelectionCoordinator` ensures there’s at most one active selection across a view subtree.
//
// Selection can be driven by multiple independent overlays. For example, `Overflow`-backed
// scrollable regions install their own interaction views so selection works locally inside the
// scroll view, while the surrounding content can still be selectable.
//
// Each `TextSelectionModel` registers with a shared coordinator. When one model becomes selected,
// the coordinator clears selection in the others, preventing multiple active selections across
// local and non-scrollable regions.

#if TEXTUAL_ENABLE_TEXT_SELECTION
  @Observable
  final class TextSelectionCoordinator {
    private var models: [WeakBox<TextSelectionModel>] = []

    func register(_ model: TextSelectionModel) {
      models.append(WeakBox(model))
      compact()
    }

    func modelDidSelectText(_ model: TextSelectionModel) {
      // Clear selection in the other models
      for weakModel in models where weakModel.wrapped !== model {
        weakModel.wrapped?.selectedRange = nil
      }
      compact()
    }

    /// Clears every selection in the group. Returns `true` when a selection existed.
    func clearSelection() -> Bool {
      var cleared = false
      for weakModel in models {
        guard let model = weakModel.wrapped, model.selectedRange != nil else { continue }
        model.selectedRange = nil
        cleared = true
      }
      compact()
      return cleared
    }

    private func compact() {
      models.removeAll {
        $0.wrapped == nil
      }
    }
  }
#endif

struct TextSelectionCoordination: ViewModifier {
  #if TEXTUAL_ENABLE_TEXT_SELECTION
    @Environment(\.sharesTextSelection) private var sharesTextSelection
    @State private var coordinator = TextSelectionCoordinator()
  #endif

  func body(content: Content) -> some View {
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      if sharesTextSelection {
        // An ancestor `SharedTextSelection` provides the coordinator.
        content
      } else {
        content.environment(coordinator)
      }
    #else
      content
    #endif
  }
}

/// Provides one selection coordinator to all structured text in a subtree.
struct SharedTextSelection: ViewModifier {
  #if TEXTUAL_ENABLE_TEXT_SELECTION
    @State private var coordinator = TextSelectionCoordinator()
  #endif

  func body(content: Content) -> some View {
    #if TEXTUAL_ENABLE_TEXT_SELECTION
      content
        .environment(coordinator)
        .environment(\.sharesTextSelection, true)
    #else
      content
    #endif
  }
}

extension EnvironmentValues {
  @Entry var sharesTextSelection: Bool = false
}
