import SwiftUI

extension StructuredText {
  /// The default code block style used by ``StructuredText/DefaultStyle``.
  public struct DefaultCodeBlockStyle: CodeBlockStyle {
    /// Creates the default code block style.
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
      Overflow {
        configuration.label
          .textual.lineSpacing(.fontScaled(0.39))
          .textual.fontScale(0.882)
          .fixedSize(horizontal: false, vertical: true)
          .monospaced()
          .padding(.top, configuration.isFirstSection ? 8 : 0)
          .padding(.bottom, configuration.isLastSection ? 8 : 0)
          .padding(.leading, 14)
      }
      .background(configuration.highlighterTheme.backgroundColor)
      .clipShape(UnevenRoundedRectangle(
        topLeadingRadius: configuration.isFirstSection ? 4 : 0,
        bottomLeadingRadius: configuration.isLastSection ? 4 : 0,
        bottomTrailingRadius: configuration.isLastSection ? 4 : 0,
        topTrailingRadius: configuration.isFirstSection ? 4 : 0))
      .overlay(
        UnevenRoundedRectangle(
          topLeadingRadius: configuration.isFirstSection ? 4 : 0,
          bottomLeadingRadius: configuration.isLastSection ? 4 : 0,
          bottomTrailingRadius: configuration.isLastSection ? 4 : 0,
          topTrailingRadius: configuration.isFirstSection ? 4 : 0)
          .stroke(DynamicColor.grid, lineWidth: 1)
          .padding(.top, configuration.isFirstSection ? 0 : -1)
          .padding(.bottom, configuration.isLastSection ? 0 : -1)
          .clipped()
      )
      .textual.blockSpacing(.fontScaled(top: configuration.isFirstSection ? 0.88 : 0, bottom: 0))
    }
  }
}

extension StructuredText.CodeBlockStyle where Self == StructuredText.DefaultCodeBlockStyle {
  /// The default code block style.
  public static var `default`: Self {
    .init()
  }
}

@available(tvOS, unavailable)
@available(watchOS, unavailable)
#Preview {
  StructuredText(
    markdown: """
      The sky above the port was the color of television, tuned to a dead channel.

      ```swift
      struct Sightseeing: Activity {
          func perform(with sloth: inout Sloth) -> Speed {
              sloth.energyLevel -= 10
              return .slow
          }
      }
      ```

      It was a bright cold day in April, and the clocks were striking thirteen.
      """
  )
  .padding()
  .textual.textSelection(.enabled)
}
