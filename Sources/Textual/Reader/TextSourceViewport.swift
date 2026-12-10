#if TEXTUAL_ENABLE_TEXT_SELECTION && canImport(UIKit)
  import SwiftUI
  import UIKit

  /// Reads source positions from the currently mounted text interaction views.
  @MainActor public final class TextSourceViewport {
    private let views = NSHashTable<UITextInteractionView>.weakObjects()

    public init() {}

    public var selection: Range<Int>? {
      views.allObjects.lazy.filter { $0.window != nil }.compactMap(\.selectedSourceRange).first
    }

    /// Dismisses any active native selection in the mounted views.
    public func clearSelection() {
      for view in views.allObjects where view.model.selectedRange != nil {
        _ = view.model.clearSelectionInGroup()
      }
    }

    /// Returns the bounds of the text visible inside a rectangle in window coordinates.
    public func visibleRange(in rectangle: CGRect) -> Range<Int>? {
      guard !rectangle.isEmpty else { return nil }
      var result: Range<Int>?
      for view in views.allObjects {
        guard let range = view.visibleSourceRange(in: rectangle) else { continue }
        result = result.map { min($0.lowerBound, range.lowerBound)..<max($0.upperBound, range.upperBound) }
          ?? range
      }
      return result
    }

    func register(_ view: UITextInteractionView) { views.add(view) }
    func unregister(_ view: UITextInteractionView) { views.remove(view) }
  }

  extension EnvironmentValues {
    @Entry var textSourceViewport: TextSourceViewport? = nil
  }

  extension TextualNamespace where Base: View {
    /// Connects a source-position reader to the selectable text in this subtree.
    @MainActor public func textSourceViewport(_ viewport: TextSourceViewport?) -> some View {
      base.environment(\.textSourceViewport, viewport)
    }
  }
#endif
