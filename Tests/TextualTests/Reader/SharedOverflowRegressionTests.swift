#if TEXTUAL_ENABLE_TEXT_SELECTION && os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI
import Testing
import UIKit
@testable import Textual

@Suite(.closesRenderedWindows)
@MainActor
struct SharedOverflowRegressionTests {
  @Test func delayedFollowerGeometryCannotReplaceTheSharedTarget() async throws {
    let state = LargeTableScrollState()
    let host = try await RenderedLayouts.host(VStack(spacing: 0) {
      Overflow(scrollState: state) { _ in Color.clear.frame(width: 900, height: 50) }
      Overflow(scrollState: state) { _ in Color.clear.frame(width: 900, height: 50) }
    }.frame(width: 375))
    defer { _ = host }
    let scrolls = Self.horizontalScrollers(in: host.view)
    #expect(scrolls.count == 2)
    let leader = try #require(scrolls.first)
    let follower = try #require(scrolls.last)
    leader.setContentOffset(CGPoint(x: 100, y: 0), animated: false)
    try await RenderedLayouts.settle(host)
    #expect(abs(state.offset - 100) < 1)
    #expect(abs(follower.contentOffset.x - 100) < 1)
    // A layout correction can arrive after the follower has completed an earlier request.
    follower.setContentOffset(CGPoint(x: 40, y: 0), animated: false)
    try await RenderedLayouts.settle(host)
    #expect(abs(state.offset - 100) < 1)
    #expect(abs(leader.contentOffset.x - 100) < 1)
    #expect(abs(follower.contentOffset.x - 100) < 1)
  }

  @Test func nativeRevealInAFollowerMovesAllSections() async throws {
    let state = LargeTableScrollState()
    let model = TextDecorationModel()
    let text = String(repeating: "M", count: 90) + " target"
    let source = AttributedString(text)
    let target = (text as NSString).range(of: "target")
    let host = try await RenderedLayouts.host(VStack(spacing: 0) {
      Overflow(scrollState: state) { _ in
        StructuredText(parsed: source).frame(width: 3000, alignment: .leading)
      }
      Overflow(scrollState: state) { _ in
        StructuredText(parsed: source, sourceOffset: 1000).frame(width: 3000, alignment: .leading)
      }
    }.textual.textSelection(.enabled).textual.textDecorations(model).frame(width: 375))
    defer { _ = host }
    let scrolls = Self.horizontalScrollers(in: host.view)
    #expect(scrolls.count == 2)
    let leader = try #require(scrolls.first)
    leader.setContentOffset(CGPoint(x: 100, y: 0), animated: false)
    try await RenderedLayouts.settle(host)
    model.decorations = [TextDecoration(id: "target",
      range: (1000 + target.location)..<(1000 + target.upperBound),
      style: .fill(.clear), reportsFrames: true)]
    try await RenderedLayouts.settle(host)
    #expect(model.revealHorizontally("target"))
    try await RenderedLayouts.settle(host)
    #expect(state.offset > 100)
    for scroll in scrolls {
      #expect(abs(scroll.contentOffset.x - state.offset) < 1,
        "Native offset \(scroll.contentOffset.x), shared target \(state.offset)")
    }
  }

  private static func horizontalScrollers(in view: UIView) -> [UIScrollView] {
    let own = (view as? UIScrollView).map { [$0] } ?? []
    return own.filter { $0.contentSize.width > $0.bounds.width + 1 }
      + view.subviews.flatMap { horizontalScrollers(in: $0) }
  }
}
#endif
