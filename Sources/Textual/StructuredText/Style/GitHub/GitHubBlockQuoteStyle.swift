import SwiftUI

extension StructuredText {
  /// A block quote style inspired by GitHub’s rendering.
  public struct GitHubBlockQuoteStyle: BlockQuoteStyle {
    private static let ruleWidth: CGFloat = 0.2
    private static let sideInset: CGFloat = 1

    /// Width occupied by the rule and both insets, in units of the surrounding font size.
    public static let horizontalInsetInEm = ruleWidth + 2 * sideInset

    /// Creates the GitHub block quote style.
    public init() {
    }

    public func makeBody(configuration: Configuration) -> some View {
      HStack(spacing: 0) {
        RoundedRectangle(cornerRadius: 6)
          .fill(DynamicColor.gitHubBorder)
          .textual.frame(width: .fontScaled(Self.ruleWidth))
        configuration.label
          .foregroundStyle(DynamicColor.gitHubSecondary)
          .textual.padding(.horizontal, .fontScaled(Self.sideInset))
      }
    }
  }
}

extension StructuredText.BlockQuoteStyle where Self == StructuredText.GitHubBlockQuoteStyle {
  /// A GitHub-like block quote style.
  public static var gitHub: Self {
    .init()
  }
}

#Preview {
  StructuredText(
    markdown: """
      The sky above the port was the color of television, tuned to a dead channel.

      > Outside of a dog, a book is man's best friend. Inside of a dog it's too dark to read.

      It was a bright cold day in April, and the clocks were striking thirteen.
      """
  )
  .padding()
  .textual.blockQuoteStyle(.gitHub)
  .textual.paragraphStyle(.gitHub)
}
