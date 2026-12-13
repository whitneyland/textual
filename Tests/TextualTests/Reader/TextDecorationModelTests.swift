import SwiftUI
import Testing

@testable import Textual

@MainActor
struct TextDecorationModelTests {
  @Test func staleGeometryControlRetainsFramesUntilItIsDisabled() {
    let model = TextDecorationModel()
    let bucket = TextDecorationBucket()
    model.register(bucket, sourceRange: 0..<20)
    model.decorations = [.init(id: "word", range: 1..<2, style: .fill(.yellow), reportsFrames: true)]
    let first = CGRect(x: 10, y: 100, width: 20, height: 20)
    let next = CGRect(x: 30, y: 40, width: 40, height: 40)
    model.setFrames(["word": [first]], for: bucket)
    model.debugFreezeReportedFrames = true
    model.setFrames(["word": [next]], for: bucket)
    #expect(model.frames["word"] == [first])
    model.debugFreezeReportedFrames = false
    #expect(model.frames["word"] == [next])
    model.unregister(bucket)
    #expect(model.frames.isEmpty)
  }

  @Test func aLoadedFragmentCanWaitForNewGeometryWithoutAnotherLoadRequest() {
    let model = TextDecorationModel()
    let bucket = TextDecorationBucket()
    model.register(bucket, sourceRange: 10..<20)
    #expect(model.hasLoadedFragment(at: 10))
    #expect(model.hasLoadedFragment(at: 19))
    #expect(!model.hasLoadedFragment(at: 9))
    #expect(!model.hasLoadedFragment(at: 20))
    model.decorations = [.init(id: "word", range: 12..<14, style: .fill(.yellow), reportsFrames: true)]
    #expect(model.frames.isEmpty)
    #expect(model.hasLoadedFragment(at: 12))
    model.unregister(bucket)
    #expect(!model.hasLoadedFragment(at: 12))
  }

  @Test func nativeSnapshotsKeepOtherLayersUntilTheyAreCleared() {
    final class Token {}
    let model = TextDecorationModel()
    let first = Token(), second = Token()
    let firstBucket = TextDecorationBucket(), secondBucket = TextDecorationBucket()
    model.register(firstBucket, sourceRange: 0..<5)
    model.register(secondBucket, sourceRange: 10..<15)
    let a = TextDecoration(id: "a", range: 0..<4, style: .fill(.yellow))
    let b = TextDecoration(id: "b", range: 10..<14, style: .fill(.yellow))
    var receipts: [[TextDecoration]] = []
    model.didUpdateLayer = { decorations, _ in receipts.append(decorations) }
    model.reportNativeLayer(ObjectIdentifier(first), bucket: firstBucket, decorations: [a], at: 1)
    model.reportNativeLayer(ObjectIdentifier(second), bucket: secondBucket, decorations: [b], at: 2)
    #expect(Set(model.appliedNativeDecorations.map(\.id)) == ["a", "b"])
    model.reportNativeLayer(ObjectIdentifier(first), bucket: firstBucket, decorations: [], at: 3)
    #expect(model.appliedNativeDecorations == [b])
    model.removeNativeLayer(ObjectIdentifier(second), at: 4)
    #expect(model.appliedNativeDecorations.isEmpty)
    #expect(receipts.count == 4)
  }

  @Test func pendingDecorationsDoNotChangeTheAppliedNativeSnapshot() {
    final class Token {}
    let model = TextDecorationModel(), token = Token()
    let bucket = TextDecorationBucket()
    model.register(bucket, sourceRange: 0..<20)
    let old = TextDecoration(id: "word", range: 0..<4, style: .fill(.yellow))
    model.reportNativeLayer(ObjectIdentifier(token), bucket: bucket, decorations: [old], at: 1)
    model.decorations = [.init(id: "word", range: 10..<14, style: .fill(.yellow))]
    #expect(model.appliedNativeDecorations == [old])
  }

  @Test func retiredFragmentsCannotLeaveNativeFillsInTheSnapshot() {
    final class Token {}
    let model = TextDecorationModel(), token = Token()
    let bucket = TextDecorationBucket()
    model.register(bucket, sourceRange: 0..<10)
    let word = TextDecoration(id: "word", range: 0..<4, style: .fill(.yellow))
    model.reportNativeLayer(ObjectIdentifier(token), bucket: bucket, decorations: [word], at: 1)
    model.unregister(bucket)
    #expect(model.appliedNativeDecorations.isEmpty)
    model.reportNativeLayer(ObjectIdentifier(token), bucket: bucket, decorations: [word], at: 2)
    #expect(model.appliedNativeDecorations.isEmpty)
  }

  @Test func decorationsGoOnlyToOverlappingFragments() {
    let model = TextDecorationModel()
    let first = TextDecorationBucket()
    let second = TextDecorationBucket()
    model.register(first, sourceRange: 0..<10)
    model.register(second, sourceRange: 10..<20)

    model.decorations = [.init(id: "word", range: 2..<5, style: .fill(.yellow))]

    #expect(first.decorations.map(\.id) == ["word"])
    #expect(second.decorations.isEmpty)
    #expect(model.lastUpdatedFragmentCount == 1)
  }

  @Test func movingInsideOneFragmentUpdatesOneFragment() {
    let model = TextDecorationModel()
    let buckets = (0..<10).map { _ in TextDecorationBucket() }
    for (index, bucket) in buckets.enumerated() {
      model.register(bucket, sourceRange: (index * 10)..<(index * 10 + 10))
    }

    model.decorations = [.init(id: "word", range: 31..<33, style: .fill(.yellow))]
    model.decorations = [.init(id: "word", range: 34..<37, style: .fill(.yellow))]
    #expect(model.lastUpdatedFragmentCount == 1)

    // Crossing into the next fragment updates the old and the new fragment.
    model.decorations = [.init(id: "word", range: 41..<44, style: .fill(.yellow))]
    #expect(model.lastUpdatedFragmentCount == 2)
    #expect(buckets[3].decorations.isEmpty)
    #expect(buckets[4].decorations.map(\.range) == [41..<44])
  }

  @Test func sameDecorationsUpdateNothing() {
    let model = TextDecorationModel()
    let bucket = TextDecorationBucket()
    model.register(bucket, sourceRange: 0..<10)
    let decorations = [TextDecoration(id: "word", range: 1..<2, style: .fill(.yellow))]

    model.decorations = decorations
    model.decorations = decorations
    #expect(model.lastUpdatedFragmentCount == 0)
  }

  @Test func emptyRangesAreIgnored() {
    let model = TextDecorationModel()
    let bucket = TextDecorationBucket()
    model.register(bucket, sourceRange: 0..<10)

    model.decorations = [.init(id: "caret", range: 4..<4, style: .fill(.yellow))]
    #expect(bucket.decorations.isEmpty)
  }

  @Test func framesClearWhenFragmentUnregisters() {
    let model = TextDecorationModel()
    let bucket = TextDecorationBucket()
    model.register(bucket, sourceRange: 0..<10)

    model.setFrames(["word": [CGRect(x: 0, y: 0, width: 10, height: 10)]], for: bucket)
    #expect(model.frames["word"]?.count == 1)

    model.unregister(bucket)
    #expect(model.frames.isEmpty)
    #expect(model.registeredFragmentCount == 0)
  }
  @Test func movingDecorationInvalidatesOldFramesImmediately() {
    let model = TextDecorationModel()
    let bucket = TextDecorationBucket()
    model.register(bucket, sourceRange: 0..<10)
    model.decorations = [.init(id: "word", range: 1..<2, style: .fill(.yellow), reportsFrames: true)]
    model.setFrames(["word": [CGRect(x: 0, y: 0, width: 10, height: 10)]], for: bucket)
    model.decorations = [.init(id: "word", range: 100..<104, style: .fill(.yellow), reportsFrames: true)]
    #expect(model.frames.isEmpty)
  }

  @Test func movingWordKeepsUnchangedSentenceFrames() {
    let model = TextDecorationModel()
    let bucket = TextDecorationBucket()
    model.register(bucket, sourceRange: 0..<20)
    let sentence = TextDecoration(id: "sentence", range: 0..<20, style: .fill(.clear), reportsFrames: true)
    model.decorations = [sentence, .init(id: "word", range: 1..<2, style: .fill(.yellow), reportsFrames: true)]
    let rect = CGRect(x: 0, y: 0, width: 10, height: 10)
    model.setFrames(["word": [rect], "sentence": [rect]], for: bucket)
    model.decorations = [sentence, .init(id: "word", range: 3..<4, style: .fill(.yellow), reportsFrames: true)]
    #expect(model.frames["word"] == nil)
    #expect(model.frames["sentence"] == [rect])
  }

  @Test func aLateFrameReportCannotRestoreAnOldWord() {
    let model = TextDecorationModel()
    let bucket = TextDecorationBucket()
    model.register(bucket, sourceRange: 0..<20)
    let old = [TextDecoration(id: "word", range: 1..<2, style: .fill(.yellow), reportsFrames: true)]
    model.decorations = old
    model.decorations = [.init(id: "word", range: 5..<6, style: .fill(.yellow), reportsFrames: true)]
    model.setFrames(["word": [CGRect(x: 0, y: 0, width: 10, height: 10)]], for: bucket, decorationSnapshot: old)
    #expect(model.frames.isEmpty)
  }

  @Test func breakRegistrationSendsUnitsThatAChangeActionMissed() async throws {
    let model = TextDecorationModel()
    let registration = TextBreakRegistration()
    func row(height: CGFloat) -> TextViewportBreakUnit {
      .init(sourceRange: 0..<10, frame: CGRect(x: 0, y: 100, width: 150, height: height), kind: .tableRow)
    }

    registration.record([row(height: 39)], for: model)
    #expect(model.breakUnits(in: 0..<10).isEmpty)
    registration.mount()
    #expect(model.breakUnits(in: 0..<10) == [row(height: 39)])

    // The view body has new units, and the change action does not run.
    registration.record([row(height: 95.5)], for: model)
    try await Task.sleep(for: .milliseconds(50))
    #expect(model.breakUnits(in: 0..<10) == [row(height: 95.5)])

    let next = TextDecorationModel()
    registration.record([row(height: 95.5)], for: next)
    try await Task.sleep(for: .milliseconds(50))
    #expect(model.breakUnits(in: 0..<10).isEmpty)
    #expect(next.breakUnits(in: 0..<10) == [row(height: 95.5)])

    registration.unmount()
    registration.record([row(height: 20)], for: next)
    try await Task.sleep(for: .milliseconds(50))
    #expect(next.breakUnits(in: 0..<10).isEmpty)
  }

}
