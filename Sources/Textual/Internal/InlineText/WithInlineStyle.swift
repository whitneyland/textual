import SwiftUI

// MARK: - Overview
//
// `WithInlineStyle` applies an `InlineStyle` to an `AttributedString` before it reaches the
// rendering pipeline.
//
// The input `AttributedString` is expected to carry inline semantics using standard Foundation
// attributes:
// - `inlinePresentationIntent` identifies spans like code, emphasis, strong, and strikethrough.
// - `link` identifies URLs.
//
// The view reads `InlineStyle` and `TextEnvironmentValues` from the environment, then produces a
// styled copy of the attributed string by merging attributes into each matching span.
//
// Styling is recomputed whenever the input, style, or environment snapshot changes.

struct WithInlineStyle<Content: View>: View {
  @Environment(\.inlineStyle) private var style
  @Environment(\.textEnvironment) private var environment

  @State private var output: AttributedString?

  private let input: AttributedString
  private let content: (AttributedString) -> Content

  init(
    _ input: AttributedString,
    @ViewBuilder content: @escaping (AttributedString) -> Content
  ) {
    self.input = input
    self.content = content
  }

  var body: some View {
    content(output ?? style.resolve(input, in: environment))
      .onChange(of: Tuple(input, style, environment), initial: true) { _, newValue in
        output = newValue.values.1.resolve(newValue.values.0, in: newValue.values.2)
      }
  }
}

extension InlineStyle {
  func resolve(
    _ attributedString: AttributedString,
    in environment: TextEnvironmentValues,
    isCodeBlock: Bool = false
  ) -> AttributedString {
    var output = attributedString

    for run in attributedString.runs {
      var attributes = AttributeContainer()
      let typography = run.textual.inlineTypography
      let intent = run.inlinePresentationIntent ?? []
      let baseFont = run.font ?? environment.font ?? .body
      if isCodeBlock {
        attributes.font = baseFont.monospaced()
      } else if typography != nil {
        attributes.font = run.font
      }
      let isInlineCode = !isCodeBlock && intent.contains(.code)
      if isInlineCode {
        code.apply(in: &attributes, environment: environment)
      }
      typography?.apply(to: &attributes, baseFont: baseFont, isInlineCode: isInlineCode,
                        environment: environment)

      if intent.contains(.emphasized) {
        emphasis.apply(in: &attributes, environment: environment)
      }

      if intent.contains(.stronglyEmphasized) {
        strong.apply(in: &attributes, environment: environment)
      }

      if intent.contains(.strikethrough) {
        strikethrough.apply(in: &attributes, environment: environment)
      }

      if run.link != nil {
        link.apply(in: &attributes, environment: environment)
      }

      output[run.range].mergeAttributes(attributes, mergePolicy: .keepNew)
    }

    return output
  }
}

extension AttributeScopes.TextualAttributes.InlineTypography {
  fileprivate func apply(
    to attributes: inout AttributeContainer,
    baseFont: Font,
    isInlineCode: Bool,
    environment: TextEnvironmentValues
  ) {
    let hasRelativeSize = sizeScale.isFinite && sizeScale > 0 && sizeScale != 1
    if let monospaced {
      attributes.font = monospaced ? baseFont.monospaced() : baseFont
    } else if isInlineCode && hasRelativeSize {
      // The authored size is relative to the surrounding text, not the code style's default size.
      attributes.font = baseFont.monospaced()
    }
    if hasRelativeSize {
      FontScaleProperty(sizeScale).apply(in: &attributes, environment: environment)
    }
    if tabularDigits == true {
      MonospacedDigitProperty().apply(in: &attributes, environment: environment)
    }
    if let baselineOffset, baselineOffset.isFinite {
      var baseEnvironment = environment
      baseEnvironment.font = baseFont
      let points = FontScaled(CGFloat(baselineOffset)).resolve(in: baseEnvironment)
      BaselineOffsetProperty(points).apply(in: &attributes, environment: environment)
    }
    if underline == true {
      UnderlineStyleProperty(.single).apply(in: &attributes, environment: environment)
    }
    switch smallCaps {
    case .lowercase:
      LowercaseSmallCapsProperty().apply(in: &attributes, environment: environment)
    case .all:
      SmallCapsProperty().apply(in: &attributes, environment: environment)
    case nil:
      break
    }
    if hidden == true {
      // The text has a layout, so source positions stay the same. It has no visible size or color.
      FontScaleProperty(0.01).apply(in: &attributes, environment: environment)
      attributes.foregroundColor = .clear
    }
  }
}
