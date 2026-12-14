//
//  StaticInAppContentBlockViewSpec.swift
//  ExponeaSDKTests
//
//  Created by Adam Mihalik on 02/02/2024.
//  Copyright © 2024 Exponea. All rights reserved.
//

import Foundation
import XCTest
import Quick
import Nimble
import WebKit

@testable import ExponeaSDK

class StaticInAppContentBlockViewSpec: QuickSpec {
    let configuration = try! Configuration(
        projectToken: "token",
        authorization: Authorization.none,
        baseUrl: "baseUrl"
    )
    override func spec() {
        it("should NOT invoke error event for about:blank action URL") {
            let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
            var errorCalled = false
            view.behaviourCallback = SimpleBehaviourCallback(
                onErrorAction: { _, _, _ in
                    errorCalled = true
                }
            )
            let action = SimpleNavigationAction(url: URL(string: "about:blank")!)
            var actionHasBeenHandled: Bool?
            view.webView(WKWebView(), decidePolicyFor: action) { decision in
                // canceled action means that action has been handled internaly, WebView is not allowed to continue
                actionHasBeenHandled = decision == .cancel
            }
            expect(actionHasBeenHandled).toNot(beNil())
            guard let actionHasBeenHandled = actionHasBeenHandled else {
                return
            }
            expect(actionHasBeenHandled).to(beFalse())
            expect(errorCalled).to(beFalse())
        }
    }
}

final class StaticInAppContentBlockViewTests: XCTestCase {
    private let configuration = try! Configuration(
        projectToken: "token",
        authorization: Authorization.none,
        baseUrl: "baseUrl"
    )

    override func setUp() {
        super.setUp()
        Exponea.shared = ExponeaInternal()
        IntegrationManager.shared.isStopped = false
        Exponea.shared.configure(with: configuration)
        // Let the startup prewarm finish so web view creation counts below are stable.
        settleContentBlockWebViewWork()
    }

    override func tearDown() {
        InAppContentBlocksManager.manager.inAppContentBlockMessages = []
        super.tearDown()
    }

    func testSubtractsCalculatorPaddingFromRenderedHeight() {
        let expectation = expectation(description: "height completion")
        var reportedHeight: Int?
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer {
            UIView.setAnimationsEnabled(animationsEnabled)
        }

        let view = StaticInAppContentBlockView(
            placeholder: "ph_1",
            deferredLoad: true,
            heightCompletion: { height in
                reportedHeight = height
                if height == 100 {
                    expectation.fulfill()
                }
            }
        )
        view.setContentForTest(html: "<html><body>Content</body></html>")

        view.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        wait(for: [expectation], timeout: 2)

        // 120 from the calculator includes its 20pt defaultPadding.
        XCTAssertEqual(reportedHeight, 100)
        let displayWebView = view.subviews.first as? WKWebView
        XCTAssertEqual(displayWebView?.scrollView.contentInsetAdjustmentBehavior, .never)
        XCTAssertEqual(displayWebView?.scrollView.contentInset, .zero)
    }

    func testDoesNotCreateWebViewsInInit() {
        let createdBefore = ContentBlockWebViewFactory.createdCount
        let deferred = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        XCTAssertFalse(deferred.hasCreatedWebViews)
        XCTAssertFalse(deferred.subviews.contains { $0 is WKWebView })
        XCTAssertEqual(ContentBlockWebViewFactory.createdCount, createdBefore)
    }

    func testDoesNotCreateWebViewsWhenThereIsNoContent() {
        let expectation = expectation(description: "no message found")
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer {
            UIView.setAnimationsEnabled(animationsEnabled)
        }

        let createdBefore = ContentBlockWebViewFactory.createdCount
        let view = StaticInAppContentBlockView(placeholder: "", deferredLoad: true)
        view.behaviourCallback = SimpleBehaviourCallback(
            onNoMessageFoundAction: { _ in
                expectation.fulfill()
            }
        )
        view.load()
        wait(for: [expectation], timeout: 2)

        XCTAssertFalse(view.hasCreatedWebViews)
        XCTAssertFalse(view.subviews.contains { $0 is WKWebView })
        XCTAssertEqual(ContentBlockWebViewFactory.createdCount, createdBefore)
    }

    // Known remaining cost: when content is already cached at init, the view measures it right
    // away, so the height calculator is created during init (and the first WKWebView cost with it).
    func testCreatesCalculatorDuringInitWhenContentIsAlreadyCached() {
        InAppContentBlocksManager.manager.clearPreparedContentBlockWebViewsForTest()
        var personalized = PersonalizedInAppContentBlockResponse.getSample(status: .ok, ttlSeen: Date())
        var payload = NormalizedResult()
        payload.html = "<html><body>cached</body></html>"
        personalized.htmlPayload = payload
        InAppContentBlocksManager.manager.inAppContentBlockMessages = [
            SampleInAppContentBlocks.getSampleIninAppContentBlocks(
                dateFilter: .init(enabled: false, fromDate: nil, toDate: nil),
                placeholders: ["ph_cached"],
                personalized: personalized
            )
        ]

        let createdBefore = ContentBlockWebViewFactory.createdCount
        let view = StaticInAppContentBlockView(placeholder: "ph_cached")

        XCTAssertTrue(view.hasCreatedWebViews)
        XCTAssertEqual(ContentBlockWebViewFactory.createdCount - createdBefore, 1)
    }

    func testLoadFromBackgroundThreadCreatesNoWebViewOffMain() {
        var personalized = PersonalizedInAppContentBlockResponse.getSample(status: .ok, ttlSeen: Date())
        var payload = NormalizedResult()
        payload.html = "<html><body>cached</body></html>"
        personalized.htmlPayload = payload
        InAppContentBlocksManager.manager.inAppContentBlockMessages = [
            SampleInAppContentBlocks.getSampleIninAppContentBlocks(
                dateFilter: .init(enabled: false, fromDate: nil, toDate: nil),
                placeholders: ["ph_background"],
                personalized: personalized
            )
        ]
        let view = StaticInAppContentBlockView(placeholder: "ph_background", deferredLoad: true)
        let offMainBefore = ContentBlockWebViewFactory.createdOffMainThreadCount

        let loaded = expectation(description: "load called off main")
        DispatchQueue.global().async {
            view.load()
            loaded.fulfill()
        }
        wait(for: [loaded], timeout: 2)
        settleContentBlockWebViewWork()

        XCTAssertTrue(view.hasCreatedWebViews)
        XCTAssertEqual(ContentBlockWebViewFactory.createdOffMainThreadCount, offMainBefore)
    }

    func testPoolRefillIsDeferredPastTheRender() {
        InAppContentBlocksManager.manager.clearPreparedContentBlockWebViewsForTest()
        let createdBefore = ContentBlockWebViewFactory.createdCount

        _ = InAppContentBlocksManager.manager.preparedStaticHeightCalculator()
        // Only the calculator the caller asked for is created in the same call.
        XCTAssertEqual(ContentBlockWebViewFactory.createdCount - createdBefore, 1)

        settleContentBlockWebViewWork()
        // The spare one for the pool follows on a later main-queue pass.
        XCTAssertEqual(ContentBlockWebViewFactory.createdCount - createdBefore, 2)
    }

    func testPoolIsNotRefilledWhenPrewarmIsDisabled() {
        let manager = InAppContentBlocksManager.manager
        let wasEnabled = manager.isPrewarmEnabled
        manager.isPrewarmEnabled = false
        defer { manager.isPrewarmEnabled = wasEnabled }
        settleContentBlockWebViewWork()
        manager.clearPreparedContentBlockWebViewsForTest()
        let createdBefore = ContentBlockWebViewFactory.createdCount

        _ = manager.preparedStaticHeightCalculator()
        settleContentBlockWebViewWork()

        XCTAssertEqual(ContentBlockWebViewFactory.createdCount - createdBefore, 1)
        XCTAssertFalse(manager.hasPreparedOrWarmingStaticHeightCalculator)
    }

    func testTableRenderKeepsNoSpareWebViewsWhenPrewarmIsDisabled() {
        let manager = InAppContentBlocksManager.manager
        let wasEnabled = manager.isPrewarmEnabled
        manager.isPrewarmEnabled = false
        defer { manager.isPrewarmEnabled = wasEnabled }
        settleContentBlockWebViewWork()
        manager.clearPreparedContentBlockWebViewsForTest()
        settleContentBlockWebViewWork()
        let createdBefore = ContentBlockWebViewFactory.createdCount

        _ = manager.dequeueContentBlockWebViewForTest(tag: 1)
        settleContentBlockWebViewWork()

        XCTAssertEqual(ContentBlockWebViewFactory.createdCount - createdBefore, 1)
        XCTAssertEqual(manager.preparedContentBlockWebViewCount, 0)
    }

    func testTableContentLoadPreparesNoSpareWebViewsWhenPrewarmIsDisabled() {
        let manager = InAppContentBlocksManager.manager
        let wasEnabled = manager.isPrewarmEnabled
        manager.isPrewarmEnabled = false
        defer { manager.isPrewarmEnabled = wasEnabled }
        settleContentBlockWebViewWork()
        manager.clearPreparedContentBlockWebViewsForTest()
        settleContentBlockWebViewWork()
        let createdBefore = ContentBlockWebViewFactory.createdCount

        manager.prewarmContentBlockWebViewsForTest()
        settleContentBlockWebViewWork()

        XCTAssertEqual(ContentBlockWebViewFactory.createdCount, createdBefore)
        XCTAssertEqual(manager.preparedContentBlockWebViewCount, 0)
    }

    func testTableRenderKeepsSpareWebViewsWhenPrewarmIsEnabled() {
        let manager = InAppContentBlocksManager.manager
        manager.isPrewarmEnabled = true
        settleContentBlockWebViewWork()
        manager.clearPreparedContentBlockWebViewsForTest()
        settleContentBlockWebViewWork()

        _ = manager.dequeueContentBlockWebViewForTest(tag: 1)
        settleContentBlockWebViewWork()

        XCTAssertEqual(manager.preparedContentBlockWebViewCount, 2)
    }

    func testCreatesDisplayWebViewOnceContentArrives() {
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        XCTAssertFalse(view.hasCreatedWebViews)

        // First access creates the calculator lazily, with the height callback wired.
        XCTAssertNotNil(view.calculator.heightUpdate)
        XCTAssertTrue(view.hasCreatedWebViews)
    }

    func testSettingPublicHeightUpdateCreatesNoWebViews() {
        InAppContentBlockRenderHistory.shared.clear()
        defer { InAppContentBlockRenderHistory.shared.resetToSteadyStateForTest() }
        InAppContentBlocksManager.manager.clearPreparedContentBlockWebViewsForTest()
        InAppContentBlocksManager.manager.clearPreparedStaticHeightCalculatorsForTest()
        let createdBefore = ContentBlockWebViewFactory.createdCount

        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.publicHeightUpdate = { _ in }
        settleContentBlockWebViewWork()

        XCTAssertFalse(view.hasCreatedWebViews)
        XCTAssertEqual(ContentBlockWebViewFactory.createdCount, createdBefore)
    }

    func testPublicHeightUpdateSetBeforeCalculatorExistsIsCalled() {
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.setContentForTest(html: "<html><body>Content</body></html>")
        let called = expectation(description: "public height update")
        var reported: CalculatorData?
        view.publicHeightUpdate = { data in
            reported = data
            called.fulfill()
        }
        XCTAssertFalse(view.hasCreatedWebViews)

        view.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        wait(for: [called], timeout: 2)

        XCTAssertEqual(reported?.height, 100)
        XCTAssertEqual(reported?.placeholderId, "ph_1")
    }

    func testPublicHeightUpdateSetAfterCalculatorExistsIsCalled() {
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.setContentForTest(html: "<html><body>Content</body></html>")
        let calculator = view.calculator
        let called = expectation(description: "public height update")
        view.publicHeightUpdate = { _ in called.fulfill() }

        calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        wait(for: [called], timeout: 2)
    }

    func testHeightUpdateOffMainCreatesNoWebViewOffMainAndReportsOnMain() {
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.setContentForTest(html: "<html><body>Content</body></html>")
        let called = expectation(description: "public height update")
        var calledOnMain: Bool?
        view.publicHeightUpdate = { _ in
            calledOnMain = Thread.isMainThread
            called.fulfill()
        }
        let calculator = view.calculator
        let offMainBefore = ContentBlockWebViewFactory.createdOffMainThreadCount

        DispatchQueue.global().async {
            calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        }
        wait(for: [called], timeout: 2)

        XCTAssertEqual(calledOnMain, true)
        XCTAssertEqual(ContentBlockWebViewFactory.createdOffMainThreadCount, offMainBefore)
    }

    func testPublicHeightUpdateReportsZeroWhenShownContentBecomesEmpty() {
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.setContentForTest(html: "<html><body>Content</body></html>")
        var reported: [CGFloat] = []
        let shown = expectation(description: "content height")
        let collapsed = expectation(description: "collapsed height")
        view.publicHeightUpdate = { data in
            reported.append(data.height)
            if data.height > 0 {
                shown.fulfill()
            } else {
                collapsed.fulfill()
            }
        }
        view.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        wait(for: [shown], timeout: 2)

        view.loadContentForTest(html: "")
        wait(for: [collapsed], timeout: 2)

        XCTAssertEqual(reported, [100, 0])
    }

    func testPublicHeightUpdateReportsZeroWhenShownContentMeasuresZero() {
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.setContentForTest(html: "<html><body>Content</body></html>")
        var reported: [CGFloat] = []
        let shown = expectation(description: "content height")
        let collapsed = expectation(description: "collapsed height")
        view.publicHeightUpdate = { data in
            reported.append(data.height)
            if data.height > 0 {
                shown.fulfill()
            } else {
                collapsed.fulfill()
            }
        }
        view.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        wait(for: [shown], timeout: 2)

        view.calculator.heightUpdate?(.init(height: 0, placeholderId: "ph_1"))
        wait(for: [collapsed], timeout: 2)

        XCTAssertEqual(reported, [100, 0])
    }

    private func showContent(_ view: StaticInAppContentBlockView, height: CGFloat) {
        view.loadContentForTest(html: "<html><body>Content</body></html>")
        view.calculator.heightUpdate?(.init(height: height, placeholderId: "ph_1"))
        settleContentBlockWebViewWork()
    }

    func testContentGoingAwayRemovesDisplayWebView() {
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        showContent(view, height: 120)
        XCTAssertTrue(view.subviews.contains { $0 is WKWebView })

        var heights: [Int] = []
        var ready: Bool?
        var noMessageCount = 0
        view.heightCompletion = { heights.append($0) }
        view.contentReadyCompletion = { ready = $0 }
        view.behaviourCallback = SimpleBehaviourCallback(onNoMessageFoundAction: { _ in noMessageCount += 1 })
        view.loadContentForTest(html: "")
        settleContentBlockWebViewWork()

        XCTAssertFalse(view.subviews.contains { $0 is WKWebView })
        XCTAssertEqual(view.constraints.first { $0.firstAttribute == .height && $0.isActive }?.constant, 0)
        XCTAssertEqual(heights, [0])
        XCTAssertEqual(ready, true)
        XCTAssertEqual(noMessageCount, 1)
    }

    func testContentReadyCompletionReadsCollapsedFrameWhenContentGoesAway() {
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        let container = UIView(frame: .init(x: 0, y: 0, width: 320, height: 400))
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        ])
        showContent(view, height: 120)
        container.layoutIfNeeded()
        XCTAssertEqual(view.frame.height, 100)

        var frameHeights: [CGFloat] = []
        view.contentReadyCompletion = { _ in frameHeights.append(view.frame.height) }
        view.loadContentForTest(html: "")
        settleContentBlockWebViewWork()

        XCTAssertEqual(frameHeights, [0])
    }

    func testLateHeightUpdateAfterContentWentAwayIsIgnored() {
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        var heights: [Int] = []
        var publicHeights: [CGFloat] = []
        view.heightCompletion = { heights.append($0) }
        view.publicHeightUpdate = { publicHeights.append($0.height) }
        showContent(view, height: 120)
        view.loadContentForTest(html: "")
        settleContentBlockWebViewWork()

        // The calculator can still report a height for the removed content, for example after a
        // DOM change or when it reloads after its web content process was terminated.
        view.calculator.heightUpdate?(.init(height: 130, placeholderId: "ph_1"))
        settleContentBlockWebViewWork()

        // 130 from the calculator includes its 20pt defaultPadding.
        XCTAssertFalse(heights.contains(110))
        XCTAssertEqual(heights.last, 0)
        XCTAssertFalse(publicHeights.contains(110))
        XCTAssertEqual(publicHeights.last, 0)
        XCTAssertFalse(view.subviews.contains { $0 is WKWebView })
    }

    func testContentRemovedDuringRevealIsNotAttached() {
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        var heights: [Int] = []
        view.heightCompletion = { heights.append($0) }
        view.loadContentForTest(html: "<html><body>Content</body></html>")
        view.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        view.loadContentForTest(html: "")
        let animationsFinished = expectation(description: "reveal animation finished")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { animationsFinished.fulfill() }
        wait(for: [animationsFinished], timeout: 3)

        // 120 from the calculator includes its 20pt defaultPadding.
        XCTAssertFalse(heights.contains(100))
        XCTAssertFalse(view.subviews.contains { $0 is WKWebView })
    }

    func testContentShownAgainAfterItWentAway() {
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        showContent(view, height: 120)
        view.loadContentForTest(html: "")
        settleContentBlockWebViewWork()

        var heights: [Int] = []
        view.heightCompletion = { heights.append($0) }
        showContent(view, height: 90)

        XCTAssertTrue(view.subviews.contains { $0 is WKWebView })
        // 90 from the calculator includes its 20pt defaultPadding.
        XCTAssertEqual(heights.first, 70)
        XCTAssertFalse(heights.contains(0))
        let activeHeight = view.constraints.first { $0.firstAttribute == .height && $0.isActive }?.constant
        XCTAssertEqual(activeHeight.map { Int($0) }, heights.last)
    }

    func testNoContentNotifiesCallbacksWithoutCreatingWebViews() {
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        var heights: [Int] = []
        var ready: Bool?
        var noMessageCount = 0
        view.heightCompletion = { heights.append($0) }
        view.contentReadyCompletion = { ready = $0 }
        view.behaviourCallback = SimpleBehaviourCallback(onNoMessageFoundAction: { _ in noMessageCount += 1 })

        view.loadContentForTest(html: "")
        settleContentBlockWebViewWork()

        XCTAssertFalse(view.hasCreatedWebViews)
        XCTAssertTrue(view.subviews.isEmpty)
        XCTAssertTrue(heights.isEmpty)
        XCTAssertEqual(ready, true)
        XCTAssertEqual(noMessageCount, 1)
    }

    func testEmptyPlaceholderIdReportsNotReady() {
        var ready: Bool?
        let view = StaticInAppContentBlockView(placeholder: "", deferredLoad: true)
        view.contentReadyCompletion = { ready = $0 }
        view.load()
        settleContentBlockWebViewWork()

        XCTAssertFalse(view.hasCreatedWebViews)
        XCTAssertEqual(ready, false)
    }

    func testEmptyPlaceholderIdNotifiesAfterInitReturns() {
        var ready: Bool?
        var noMessageCount = 0
        let view = StaticInAppContentBlockView(placeholder: "")
        view.contentReadyCompletion = { ready = $0 }
        view.behaviourCallback = SimpleBehaviourCallback(onNoMessageFoundAction: { _ in noMessageCount += 1 })
        settleContentBlockWebViewWork()

        XCTAssertEqual(ready, false)
        XCTAssertEqual(noMessageCount, 1)
    }

    func testActionClickAfterSkipNativeContentWentAwayReportsError() {
        let actionUrl = "https://example.com/action"
        var personalized = PersonalizedInAppContentBlockResponse.getSample(status: .ok, ttlSeen: Date())
        var payload = NormalizedResult()
        payload.actions = [ActionInfo(buttonText: "Open", actionUrl: actionUrl, actionType: .browser)]
        personalized.htmlPayload = payload
        let message = SampleInAppContentBlocks.getSampleIninAppContentBlocks(
            placeholders: ["ph_1"],
            personalized: personalized
        )
        var errors: [String] = []
        var actionClickCount = 0
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.skipNativeRendering = true
        view.behaviourCallback = SimpleBehaviourCallback(
            onErrorAction: { _, _, errorMessage in errors.append(errorMessage) },
            onActionClickedAction: { _, _, _ in actionClickCount += 1 }
        )
        view.loadContentForTest(html: "<html><body>Content</body></html>", message: message)
        view.loadContentForTest(html: "")
        settleContentBlockWebViewWork()

        view.invokeActionClick(actionUrl: actionUrl)

        XCTAssertEqual(errors, ["Invalid action definition"])
        XCTAssertEqual(actionClickCount, 0)
    }

    func testPublicHeightUpdateReportsZeroWhenIntegrationStops() {
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.setContentForTest(html: "<html><body>Content</body></html>")
        let stopCallback = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        var reported: [CGFloat] = []
        let shown = expectation(description: "content height")
        let collapsed = expectation(description: "collapsed height")
        view.publicHeightUpdate = { data in
            reported.append(data.height)
            if data.height > 0 {
                shown.fulfill()
            } else {
                collapsed.fulfill()
            }
        }
        view.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        wait(for: [shown], timeout: 2)

        stopCallback?()
        wait(for: [collapsed], timeout: 2)

        XCTAssertEqual(reported, [100, 0])
    }

    func testPublicHeightUpdateIsNotCalledWhenContentMeasuresZero() {
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        let laidOut = expectation(description: "height completion")
        let view = StaticInAppContentBlockView(
            placeholder: "ph_1",
            deferredLoad: true,
            heightCompletion: { _ in laidOut.fulfill() }
        )
        var called = false
        view.publicHeightUpdate = { _ in called = true }
        view.setContentForTest(html: "<html><body></body></html>")

        // Empty content: the calculator reports only its padding.
        view.calculator.heightUpdate?(.init(height: view.calculator.defaultPadding, placeholderId: "ph_1"))
        wait(for: [laidOut], timeout: 2)

        XCTAssertFalse(called)
    }

    func testHeightChangeAfterShownReportsContentHeight() {
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        var completed: [Int] = []
        var reported: [CGFloat] = []
        let shown = expectation(description: "first height")
        let changed = expectation(description: "changed height")
        let view = StaticInAppContentBlockView(
            placeholder: "ph_1",
            deferredLoad: true,
            heightCompletion: { height in
                completed.append(height)
                if height == 100 {
                    shown.fulfill()
                } else {
                    changed.fulfill()
                }
            }
        )
        view.publicHeightUpdate = { reported.append($0.height) }
        view.setContentForTest(html: "<html><body>Content</body></html>")

        view.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        wait(for: [shown], timeout: 2)
        // The block is on screen now, so this goes through the update path.
        view.calculator.heightUpdate?(.init(height: 150, placeholderId: "ph_1"))
        wait(for: [changed], timeout: 2)

        XCTAssertEqual(completed, [100, 130])
        XCTAssertEqual(reported, [100, 130])
    }

    // Real calculator and view together: the padding the calculator adds is the padding the view removes.
    func testRenderedHeightMatchesMeasuredHtmlHeight() {
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        let laidOut = expectation(description: "height completion")
        var reportedHeight: Int?
        let view = StaticInAppContentBlockView(
            placeholder: "ph_1",
            deferredLoad: true,
            heightCompletion: { height in
                reportedHeight = height
                laidOut.fulfill()
            }
        )

        view.loadContentForTest(html: "<html><body style=\"margin:0\"><div style=\"height:100px\"></div></body></html>")
        wait(for: [laidOut], timeout: 10)

        XCTAssertEqual(reportedHeight, 100)
    }

    // stopIntegration may run its callbacks off-main; the height constraint must only change on main.
    func testIntegrationStopFromBackgroundChangesLayoutOnlyOnMain() throws {
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.setContentForTest(html: "<html><body>Content</body></html>")
        let stopCallback = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        let shown = expectation(description: "content height")
        let collapsed = expectation(description: "collapsed height")
        var shownHeight: CGFloat = 0
        view.publicHeightUpdate = { data in
            if data.height > 0 {
                shownHeight = data.height
                shown.fulfill()
            } else {
                collapsed.fulfill()
            }
        }
        view.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        wait(for: [shown], timeout: 2)
        // Match the height the view reported; it adjusts the calculator height for padding.
        let height = try XCTUnwrap(
            ([view] + view.subviews).flatMap(\.constraints).first {
                $0.firstAttribute == .height && $0.constant == shownHeight
            }
        )

        // Main is blocked, so a hop to main cannot run before the background read.
        var constantRightAfterStop: CGFloat = -1
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            stopCallback?()
            constantRightAfterStop = height.constant
            done.signal()
        }
        XCTAssertEqual(done.wait(timeout: .now() + 2), .success)

        XCTAssertEqual(constantRightAfterStop, shownHeight)
        wait(for: [collapsed], timeout: 2)
        XCTAssertEqual(height.constant, 0)
    }

    // A first render still animating in when stop runs must not expand the block again afterwards.
    func testStopDuringFirstRenderDoesNotExpandBlockAgain() {
        defer { IntegrationManager.shared.isStopped = false }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.setContentForTest(html: "<html><body>Content</body></html>")
        let stopCallback = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        var reported: [CGFloat] = []
        view.publicHeightUpdate = { reported.append($0.height) }

        // Starts the placeholder animation; its completion applies the height later.
        view.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        IntegrationManager.shared.isStopped = true
        stopCallback?()
        settleMainQueue(for: 1)

        XCTAssertEqual(reported, [])
        XCTAssertEqual(expandedHeightConstraints(in: view), [])
    }

    // A height measured after stop (a render that finishes late) must be ignored.
    func testHeightUpdateAfterStopIsIgnored() {
        defer { IntegrationManager.shared.isStopped = false }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.setContentForTest(html: "<html><body>Content</body></html>")
        let stopCallback = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        var reported: [CGFloat] = []
        view.publicHeightUpdate = { reported.append($0.height) }

        IntegrationManager.shared.isStopped = true
        stopCallback?()
        view.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        settleMainQueue(for: 1)

        XCTAssertEqual(reported, [])
        XCTAssertEqual(expandedHeightConstraints(in: view), [])
    }

    // A carousel height measured after stop must not expand it again.
    func testCarouselHeightUpdateAfterStopIsIgnored() throws {
        defer { IntegrationManager.shared.isStopped = false }
        let carousel = CarouselInAppContentBlockView(placeholder: "ph_carousel_probe")
        let stopCallback = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        let height = try XCTUnwrap(carousel.subviews.flatMap(\.constraints).first { $0.firstAttribute == .height })

        IntegrationManager.shared.isStopped = true
        stopCallback?()
        settleMainQueue(for: 0.2)
        XCTAssertEqual(height.constant, 0)

        carousel.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_carousel_probe"))
        settleMainQueue(for: 0.5)
        XCTAssertEqual(height.constant, 0)
    }

    // configure after stop sets isStopped back to false; a late height from the old render must still be ignored,
    // and content loaded after that must show again.
    func testStaticBlockStaysCollapsedAfterStopThenConfigureUntilNewContentLoads() {
        defer { IntegrationManager.shared.isStopped = false }
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.setContentForTest(html: "<html><body>Content</body></html>")
        let stopCallback = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        var reported: [CGFloat] = []
        let shown = expectation(description: "content height")
        view.publicHeightUpdate = { data in
            reported.append(data.height)
            if data.height == 100 { shown.fulfill() }
        }
        view.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        wait(for: [shown], timeout: 2)

        IntegrationManager.shared.isStopped = true
        stopCallback?()
        IntegrationManager.shared.isStopped = false
        view.calculator.heightUpdate?(.init(height: 150, placeholderId: "ph_1"))
        settleMainQueue(for: 0.5)

        XCTAssertEqual(reported, [100, 0])
        XCTAssertEqual(expandedHeightConstraints(in: view), [])

        // load() and reload() reach the view through loadContent.
        let reshown = expectation(description: "new content height")
        view.publicHeightUpdate = { data in
            reported.append(data.height)
            if data.height == 50 { reshown.fulfill() }
        }
        view.loadContentForTest(html: "<html><body style=\"margin:0\"><div style=\"height:50px\"></div></body></html>")
        wait(for: [reshown], timeout: 10)
        XCTAssertEqual(reported, [100, 0, 50])
    }

    // Stop removes all stop callbacks, so content shown after configure must register again for the next stop.
    func testStaticBlockCollapsesOnASecondStopAfterConfigure() throws {
        defer { IntegrationManager.shared.isStopped = false }
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        let firstStop = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        IntegrationManager.shared.isStopped = true
        firstStop?()
        IntegrationManager.shared.onIntegrationStoppedCallbacks.removeAll()
        IntegrationManager.shared.isStopped = false

        var reported: [CGFloat] = []
        let shown = expectation(description: "new content height")
        let collapsed = expectation(description: "collapsed by the second stop")
        view.publicHeightUpdate = { data in
            reported.append(data.height)
            if data.height > 0 {
                shown.fulfill()
            } else {
                collapsed.fulfill()
            }
        }
        view.loadContentForTest(html: "<html><body style=\"margin:0\"><div style=\"height:50px\"></div></body></html>")
        wait(for: [shown], timeout: 10)

        let secondStop = try XCTUnwrap(IntegrationManager.shared.onIntegrationStoppedCallbacks.last)
        IntegrationManager.shared.isStopped = true
        secondStop()
        wait(for: [collapsed], timeout: 2)
        XCTAssertEqual(reported, [50, 0])
        XCTAssertEqual(expandedHeightConstraints(in: view), [])
    }

    // Content from a request that was still running when stop ran must not be shown, now or after configure.
    func testStaticContentArrivingWhileStoppedIsNotShown() {
        defer { IntegrationManager.shared.isStopped = false }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        var reported: [CGFloat] = []
        view.publicHeightUpdate = { reported.append($0.height) }

        IntegrationManager.shared.isStopped = true
        view.loadContentForTest(html: "<html><body style=\"margin:0\"><div style=\"height:50px\"></div></body></html>")
        IntegrationManager.shared.isStopped = false
        settleMainQueue(for: 3)

        XCTAssertEqual(reported, [])
        XCTAssertFalse(view.hasCreatedWebViews)
    }

    func testCarouselCollapsesOnASecondStopAfterConfigure() throws {
        defer { IntegrationManager.shared.isStopped = false }
        let response = carouselResponse(placeholder: "ph_carousel_second_stop")
        InAppContentBlocksManager.manager.inAppContentBlockMessages = [response]
        let carousel = BackgroundFilterCarouselView(placeholder: "ph_carousel_second_stop")
        carousel.responses = [response]
        let height = try XCTUnwrap(carousel.subviews.flatMap(\.constraints).first { $0.firstAttribute == .height })
        let firstStop = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        IntegrationManager.shared.isStopped = true
        firstStop?()
        IntegrationManager.shared.onIntegrationStoppedCallbacks.removeAll()
        IntegrationManager.shared.isStopped = false

        carousel._testOnly_applyCarouselData()
        waitUntilExpanded(height)

        let secondStop = try XCTUnwrap(IntegrationManager.shared.onIntegrationStoppedCallbacks.last)
        IntegrationManager.shared.isStopped = true
        secondStop()
        settleMainQueue(for: 0.2)
        XCTAssertEqual(height.constant, 0)
    }

    // clearLocalCustomerData also runs and removes the stop callbacks; content shown after it must register again.
    func testStaticBlockCollapsesOnStopAfterClearLocalCustomerData() throws {
        let appGroup = "group.test.exponea.content-block.clear-then-stop"
        defer { UserDefaults(suiteName: appGroup)?.removePersistentDomain(forName: appGroup) }
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        Exponea.shared = ExponeaInternal()
        try Configuration(
            projectToken: "token",
            authorization: .none,
            baseUrl: Constants.Repository.baseUrl,
            appGroup: appGroup
        ).saveToUserDefaults()
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        Exponea.shared.clearLocalCustomerData(appGroup: appGroup)
        Exponea.shared.configure(with: configuration)
        settleContentBlockWebViewWork()

        var reported: [CGFloat] = []
        let shown = expectation(description: "content height")
        let collapsed = expectation(description: "collapsed by stop")
        view.publicHeightUpdate = { data in
            reported.append(data.height)
            if data.height > 0 {
                shown.fulfill()
            } else {
                collapsed.fulfill()
            }
        }
        view.loadContentForTest(html: "<html><body style=\"margin:0\"><div style=\"height:50px\"></div></body></html>")
        wait(for: [shown], timeout: 10)

        let stopped = expectation(description: "stop completion")
        Exponea.shared.stopIntegration { stopped.fulfill() }
        wait(for: [collapsed, stopped], timeout: 10, enforceOrder: true)
        XCTAssertEqual(reported, [50, 0])
    }

    // The placeholder animation can complete after stop and a configure that follows right away.
    func testPlaceholderAnimationAfterStopThenConfigureDoesNotExpandBlock() {
        defer { IntegrationManager.shared.isStopped = false }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.setContentForTest(html: "<html><body>Content</body></html>")
        let stopCallback = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        var reported: [CGFloat] = []
        view.publicHeightUpdate = { reported.append($0.height) }

        view.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        IntegrationManager.shared.isStopped = true
        stopCallback?()
        IntegrationManager.shared.isStopped = false
        settleMainQueue(for: 1)

        XCTAssertEqual(reported, [])
        XCTAssertEqual(expandedHeightConstraints(in: view), [])
    }

    // Collapsing to no content does not expand anything, so its completion still runs after stop.
    func testEmptyContentStillReportsNoMessageWhenStopRunsDuringTheAnimation() {
        defer { IntegrationManager.shared.isStopped = false }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        let noMessage = expectation(description: "no message found")
        view.behaviourCallback = SimpleBehaviourCallback(onNoMessageFoundAction: { _ in noMessage.fulfill() })

        view.loadContentForTest(html: "")
        IntegrationManager.shared.isStopped = true
        wait(for: [noMessage], timeout: 2)
    }

    func testCarouselStaysCollapsedAfterStopThenConfigureUntilNewContentLoads() throws {
        defer { IntegrationManager.shared.isStopped = false }
        let response = carouselResponse(placeholder: "ph_carousel_reconfigure")
        InAppContentBlocksManager.manager.inAppContentBlockMessages = [response]
        let carousel = BackgroundFilterCarouselView(placeholder: "ph_carousel_reconfigure")
        carousel.responses = [response]
        let stopCallback = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        let height = try XCTUnwrap(carousel.subviews.flatMap(\.constraints).first { $0.firstAttribute == .height })

        IntegrationManager.shared.isStopped = true
        stopCallback?()
        IntegrationManager.shared.isStopped = false
        carousel.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_carousel_reconfigure"))
        settleMainQueue(for: 0.5)
        XCTAssertEqual(height.constant, 0)

        carousel._testOnly_applyCarouselData()
        waitUntilExpanded(height)
    }

    // A carousel load started before stop must not render after a configure that follows the stop.
    func testCarouselLoadStartedBeforeStopDoesNotRenderAfterConfigure() throws {
        defer { IntegrationManager.shared.isStopped = false }
        let response = carouselResponse(placeholder: "ph_carousel_inflight")
        InAppContentBlocksManager.manager.inAppContentBlockMessages = [response]
        let carousel = BackgroundFilterCarouselView(placeholder: "ph_carousel_inflight")
        carousel.responses = [response]
        let stopCallback = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        let height = try XCTUnwrap(carousel.subviews.flatMap(\.constraints).first { $0.firstAttribute == .height })

        // Main stays busy until the settle below, so the filter result is applied after configure.
        carousel._testOnly_applyCarouselData()
        IntegrationManager.shared.isStopped = true
        stopCallback?()
        IntegrationManager.shared.isStopped = false
        settleMainQueue(for: 3)

        XCTAssertFalse(carousel.isCalculatorCreated)
        XCTAssertEqual(height.constant, 0)
    }

    // Carousel data that arrives after stop must not start a render or the carousel.
    func testCarouselDataArrivingAfterStopDoesNotRender() throws {
        defer { IntegrationManager.shared.isStopped = false }
        let response = carouselResponse(placeholder: "ph_carousel_late")
        InAppContentBlocksManager.manager.inAppContentBlockMessages = [response]
        let carousel = BackgroundFilterCarouselView(placeholder: "ph_carousel_late")
        carousel.responses = [response]
        let stopCallback = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        let height = try XCTUnwrap(carousel.subviews.flatMap(\.constraints).first { $0.firstAttribute == .height })

        IntegrationManager.shared.isStopped = true
        stopCallback?()
        // Stands in for a load that was already in flight when stop ran.
        carousel._testOnly_applyCarouselData()
        settleMainQueue(for: 3)

        XCTAssertFalse(carousel.isCalculatorCreated)
        XCTAssertEqual(height.constant, 0)
    }

    // An off-main stop sets isStopped before its callback renews the reload token on main, so a filter result
    // already queued on main still carries the current token.
    func testCarouselDataQueuedBeforeTheStopCallbackDoesNotRenderAfterConfigure() throws {
        defer { IntegrationManager.shared.isStopped = false }
        let response = carouselResponse(placeholder: "ph_carousel_queued")
        InAppContentBlocksManager.manager.inAppContentBlockMessages = [response]
        let carousel = BackgroundFilterCarouselView(placeholder: "ph_carousel_queued")
        carousel.responses = [response]
        let stopCallback = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        let height = try XCTUnwrap(carousel.subviews.flatMap(\.constraints).first { $0.firstAttribute == .height })

        carousel._testOnly_applyCarouselData()
        IntegrationManager.shared.isStopped = true
        settleMainQueue(for: 1)
        stopCallback?()
        IntegrationManager.shared.isStopped = false
        settleMainQueue(for: 3)

        XCTAssertFalse(carousel.isCalculatorCreated)
        XCTAssertEqual(height.constant, 0)
    }

    // The real stop from a background queue, as integrators call it: the block collapses on main before the
    // stop completion runs.
    func testStopIntegrationFromBackgroundCollapsesBlockBeforeCompletion() {
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        view.setContentForTest(html: "<html><body>Content</body></html>")
        var events: [String] = []
        let shown = expectation(description: "content height")
        let stopped = expectation(description: "stop completion")
        view.publicHeightUpdate = { data in
            events.append("height \(Int(data.height)) main=\(Thread.isMainThread)")
            if data.height > 0 { shown.fulfill() }
        }
        view.calculator.heightUpdate?(.init(height: 120, placeholderId: "ph_1"))
        wait(for: [shown], timeout: 2)

        DispatchQueue.global().async {
            Exponea.shared.stopIntegration {
                events.append("completion")
                stopped.fulfill()
            }
        }
        wait(for: [stopped], timeout: 10)

        XCTAssertEqual(events, ["height 100 main=true", "height 0 main=true", "completion"])
        XCTAssertEqual(expandedHeightConstraints(in: view), [])
    }

    private func carouselResponse(placeholder: String) -> InAppContentBlockResponse {
        var personalized = PersonalizedInAppContentBlockResponse.getSample(status: .ok, ttlSeen: Date())
        var payload = NormalizedResult()
        payload.html = "<html><body style='margin:0'><div style='height:120px'>carousel</div></body></html>"
        personalized.htmlPayload = payload
        return SampleInAppContentBlocks.getSampleIninAppContentBlocks(
            dateFilter: .init(enabled: false, fromDate: nil, toDate: nil),
            placeholders: [placeholder],
            personalized: personalized
        )
    }

    // Waits for the carousel's real render to measure its content (above the 1pt it starts with).
    private func waitUntilExpanded(_ height: NSLayoutConstraint) {
        let expanded = expectation(description: "carousel expanded")
        func poll() {
            if height.constant > 1 {
                expanded.fulfill()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: poll)
            }
        }
        poll()
        wait(for: [expanded], timeout: 10)
    }

    private func settleMainQueue(for seconds: TimeInterval) {
        let settled = expectation(description: "main queue settled")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { settled.fulfill() }
        wait(for: [settled], timeout: seconds + 2)
    }

    // Explicit height constraints above 0 on the view or its content (autoresizing ones excluded).
    private func expandedHeightConstraints(in view: UIView) -> [CGFloat] {
        let views: [UIView] = [view] + view.subviews
        let constraints: [NSLayoutConstraint] = views.flatMap { $0.constraints }
        let explicit = constraints.filter { type(of: $0) == NSLayoutConstraint.self }
        return explicit.filter { $0.firstAttribute == .height && $0.constant > 0 }.map { $0.constant }
    }

    // Same contract for the carousel: height and timer change only on main after an off-main stop.
    func testCarouselIntegrationStopFromBackgroundChangesLayoutOnlyOnMain() throws {
        let carousel = StopRecordingCarouselView(placeholder: "ph_carousel_stop")
        let stopCallback = IntegrationManager.shared.onIntegrationStoppedCallbacks.last
        let height = try XCTUnwrap(
            carousel.subviews.flatMap(\.constraints).first { $0.firstAttribute == .height }
        )
        let shownHeight = height.constant
        XCTAssertGreaterThan(shownHeight, 0)
        let callsBefore = carousel.stopTimerThreads.count
        let timerStopped = expectation(description: "timer stopped")
        timerStopped.assertForOverFulfill = false
        carousel.onStopTimer = { timerStopped.fulfill() }

        // Main is blocked, so a hop to main cannot run before the background read.
        var constantRightAfterStop: CGFloat = -1
        var callsRightAfterStop = -1
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            stopCallback?()
            constantRightAfterStop = height.constant
            callsRightAfterStop = carousel.stopTimerThreads.count
            done.signal()
        }
        XCTAssertEqual(done.wait(timeout: .now() + 2), .success)

        XCTAssertEqual(constantRightAfterStop, shownHeight)
        XCTAssertEqual(callsRightAfterStop, callsBefore)
        wait(for: [timerStopped], timeout: 2)
        XCTAssertEqual(height.constant, 0)
        XCTAssertTrue(carousel.stopTimerThreads.dropFirst(callsBefore).allSatisfy { $0 })
    }

    func testPublicHeightUpdateIsNotCalledWhenPlaceholderStaysEmpty() {
        let animationsEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animationsEnabled) }
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        var called = false
        view.publicHeightUpdate = { _ in called = true }

        view.loadContentForTest(html: "")
        settleContentBlockWebViewWork()

        XCTAssertFalse(called)
    }

    // Height is reported only once there is content with a height.
    func testPublicHeightUpdateIsNotCalledWithoutContentHeight() {
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        var called = false
        view.publicHeightUpdate = { _ in called = true }

        view.calculator.loadHtml(placedholderId: "ph_1", html: "")
        settleContentBlockWebViewWork()

        XCTAssertFalse(called)
    }

    func testPublicHeightUpdateLeavesCalculatorPublicHeightUpdateUntouched() {
        let view = StaticInAppContentBlockView(placeholder: "ph_1", deferredLoad: true)
        let calculatorCallback = expectation(description: "calculator public height update")
        view.calculator.publicHeightUpdate = { _ in calculatorCallback.fulfill() }
        view.publicHeightUpdate = { _ in }

        view.calculator.loadHtml(placedholderId: "ph_1", html: "")
        wait(for: [calculatorCallback], timeout: 2)
    }

    func testCarouselDoesNotCreateCalculatorInInit() {
        let createdBefore = ContentBlockWebViewFactory.createdCount
        let carousel = CarouselInAppContentBlockView(placeholder: "ph_carousel")
        XCTAssertFalse(carousel.isCalculatorCreated)
        XCTAssertEqual(ContentBlockWebViewFactory.createdCount, createdBefore)

        // First access creates the calculator lazily, with the height callback wired.
        XCTAssertNotNil(carousel.calculator.heightUpdate)
        XCTAssertTrue(carousel.isCalculatorCreated)
    }

    // The filter callback runs on a background queue when the catalog has to be reloaded first.
    // The carousel must still create its height calculator (a WKWebView) on the main thread.
    func testCarouselCreatesCalculatorOnMainWhenFilterCallsBackOffMain() {
        var personalized = PersonalizedInAppContentBlockResponse.getSample(status: .ok, ttlSeen: Date())
        var payload = NormalizedResult()
        payload.html = "<html><body>carousel</body></html>"
        personalized.htmlPayload = payload
        let response = SampleInAppContentBlocks.getSampleIninAppContentBlocks(
            dateFilter: .init(enabled: false, fromDate: nil, toDate: nil),
            placeholders: ["ph_carousel_bg"],
            personalized: personalized
        )
        InAppContentBlocksManager.manager.inAppContentBlockMessages = [response]

        let offMainBefore = ContentBlockWebViewFactory.createdOffMainThreadCount
        let carousel = BackgroundFilterCarouselView(placeholder: "ph_carousel_bg")
        carousel.responses = [response]
        carousel._testOnly_applyCarouselData()

        let created = expectation(description: "calculator created")
        func poll() {
            if carousel.isCalculatorCreated {
                created.fulfill()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: poll)
            }
        }
        poll()
        wait(for: [created], timeout: 3)

        XCTAssertEqual(ContentBlockWebViewFactory.createdOffMainThreadCount, offMainBefore)
    }
}

/// Records on which thread `stopTimer()` runs.
private final class StopRecordingCarouselView: CarouselInAppContentBlockView {
    var stopTimerThreads: [Bool] = []
    var onStopTimer: (() -> Void)?

    override func stopTimer() {
        stopTimerThreads.append(Thread.isMainThread)
        super.stopTimer()
        onStopTimer?()
    }
}

/// Delivers the filter result on a background queue, like `filterCarouselData` does when it has
/// to reload the content block catalog before filtering.
private final class BackgroundFilterCarouselView: CarouselInAppContentBlockView {
    var responses: [InAppContentBlockResponse] = []

    override func filterContentBlocks(
        placeholder: String,
        continueCallback: TypeBlock<[InAppContentBlockResponse]>?,
        expiredCompletion: EmptyBlock?
    ) {
        let responses = self.responses
        DispatchQueue.global(qos: .userInitiated).async {
            continueCallback?(responses)
        }
    }
}

final class ContentBlockStartupPrewarmTests: XCTestCase {
    private var historyDefaults: UserDefaults!
    private var historySuiteName: String!

    override func setUp() {
        super.setUp()
        IntegrationManager.shared.isStopped = false
        settleContentBlockWebViewWork()
        historySuiteName = "test.prewarm.render-history.\(UUID().uuidString)"
        historyDefaults = UserDefaults(suiteName: historySuiteName)
        InAppContentBlockRenderHistory.shared.clear()
    }

    override func tearDown() {
        IntegrationManager.shared.isStopped = false
        InAppContentBlockRenderHistory.shared.resetToSteadyStateForTest()
        InAppContentBlocksManager.manager.inAppContentBlockMessages = []
        historyDefaults.removePersistentDomain(forName: historySuiteName)
        super.tearDown()
    }

    private func makeRenderHistory(
        renderedAt date: Date? = nil,
        firstStartupRecorded: Bool = true
    ) -> InAppContentBlockRenderHistory {
        let history = InAppContentBlockRenderHistory(userDefaults: historyDefaults)
        if firstStartupRecorded {
            history.recordFirstStartup()
        }
        if let date {
            history.recordRender(at: date)
        }
        return history
    }

    // MARK: - Render history

    func testRenderHistoryIsEmptyWithoutRenderedContent() {
        XCTAssertFalse(makeRenderHistory().hasRendered(since: Date(timeIntervalSinceNow: -3600)))
    }

    func testRenderHistoryReportsContentRenderedAfterTheCutOff() {
        let history = makeRenderHistory(renderedAt: Date(timeIntervalSinceNow: -60))
        XCTAssertTrue(history.hasRendered(since: Date(timeIntervalSinceNow: -3600)))
    }

    func testRenderHistoryIgnoresContentRenderedBeforeTheCutOff() {
        let history = makeRenderHistory(renderedAt: Date(timeIntervalSinceNow: -7200))
        XCTAssertFalse(history.hasRendered(since: Date(timeIntervalSinceNow: -3600)))
    }

    func testRenderHistoryKeepsTheLatestRender() {
        let history = makeRenderHistory(renderedAt: Date(timeIntervalSinceNow: -7200))
        history.recordRender(at: Date(timeIntervalSinceNow: -60))
        XCTAssertTrue(history.hasRendered(since: Date(timeIntervalSinceNow: -3600)))
    }

    func testRenderHistoryClearForgetsRenders() {
        let history = makeRenderHistory(renderedAt: Date())
        history.clear()
        XCTAssertFalse(history.hasRendered(since: .distantPast))
    }

    func testRenderHistoryKeepsSpareWebViewRendersSeparately() {
        let history = makeRenderHistory()
        history.recordRender(at: Date(timeIntervalSinceNow: -60))
        XCTAssertFalse(history.hasRenderedWithSpareWebView(since: Date(timeIntervalSinceNow: -3600)))

        history.recordRender(at: Date(timeIntervalSinceNow: -60), usedSpareWebView: true)

        XCTAssertTrue(history.hasRenderedWithSpareWebView(since: Date(timeIntervalSinceNow: -3600)))
        XCTAssertTrue(history.hasRendered(since: Date(timeIntervalSinceNow: -3600)))
    }

    func testRenderHistoryRecordsNoRenderWhileIntegrationIsStopped() {
        let history = makeRenderHistory()
        IntegrationManager.shared.isStopped = true

        history.recordRender(at: Date(), usedSpareWebView: true)

        XCTAssertFalse(history.hasRendered(since: .distantPast))
        XCTAssertFalse(history.hasRenderedWithSpareWebView(since: .distantPast))
    }

    func testRenderHistoryRemembersTheFirstStartup() {
        let history = makeRenderHistory(firstStartupRecorded: false)
        XCTAssertFalse(history.hasRecordedFirstStartup)

        history.recordFirstStartup()

        XCTAssertTrue(InAppContentBlockRenderHistory(userDefaults: historyDefaults).hasRecordedFirstStartup)
    }

    func testRenderHistoryClearForgetsTheFirstStartup() {
        let history = makeRenderHistory()
        history.clear()
        XCTAssertFalse(history.hasRecordedFirstStartup)
    }

    // MARK: - Startup decision

    func testFirstStartupPrewarmsCalculatorAndSpareWebViews() {
        let manager = InAppContentBlocksManager()
        let history = makeRenderHistory(firstStartupRecorded: false)

        manager.prewarmForStartupIfContentRecentlyRendered(renderHistory: history)
        settleContentBlockWebViewWork()

        XCTAssertTrue(manager.hasPreparedOrWarmingStaticHeightCalculator)
        XCTAssertEqual(manager.preparedContentBlockWebViewCount, 2)
        XCTAssertTrue(history.hasRecordedFirstStartup)
    }

    func testOnlyTheFirstStartupPrewarmsWithoutRenderedContent() {
        let history = makeRenderHistory(firstStartupRecorded: false)
        InAppContentBlocksManager().prewarmForStartupIfContentRecentlyRendered(renderHistory: history)
        settleContentBlockWebViewWork()
        let nextLaunch = InAppContentBlocksManager()

        nextLaunch.prewarmForStartupIfContentRecentlyRendered(renderHistory: history)
        settleContentBlockWebViewWork()

        XCTAssertFalse(nextLaunch.hasPreparedOrWarmingStaticHeightCalculator)
        XCTAssertEqual(nextLaunch.preparedContentBlockWebViewCount, 0)
    }

    func testFirstStartupWithPrewarmDisabledCreatesNoWebViewAndKeepsTheFirstStartup() {
        let manager = InAppContentBlocksManager()
        manager.isPrewarmEnabled = false
        let history = makeRenderHistory(firstStartupRecorded: false)

        manager.prewarmForStartupIfContentRecentlyRendered(renderHistory: history)
        settleContentBlockWebViewWork()

        XCTAssertFalse(manager.hasPreparedOrWarmingStaticHeightCalculator)
        XCTAssertEqual(manager.preparedContentBlockWebViewCount, 0)
        XCTAssertFalse(history.hasRecordedFirstStartup)
    }

    func testFirstStartupWhileIntegrationIsStoppedCreatesNoWebViewAndKeepsTheFirstStartup() {
        let manager = InAppContentBlocksManager()
        IntegrationManager.shared.isStopped = true
        let history = makeRenderHistory(firstStartupRecorded: false)

        manager.prewarmForStartupIfContentRecentlyRendered(renderHistory: history)
        settleContentBlockWebViewWork()

        XCTAssertFalse(manager.hasPreparedOrWarmingStaticHeightCalculator)
        XCTAssertEqual(manager.preparedContentBlockWebViewCount, 0)
        XCTAssertFalse(history.hasRecordedFirstStartup)
    }

    func testStartupCreatesNoWebViewWithoutRecentlyRenderedContent() {
        let manager = InAppContentBlocksManager()

        manager.prewarmForStartupIfContentRecentlyRendered(renderHistory: makeRenderHistory())
        settleContentBlockWebViewWork()

        XCTAssertFalse(manager.hasPreparedOrWarmingStaticHeightCalculator)
        XCTAssertEqual(manager.preparedContentBlockWebViewCount, 0)
    }

    func testStartupPrewarmsOnlyTheHeightCalculatorWhenContentWasRecentlyRendered() {
        let manager = InAppContentBlocksManager()

        manager.prewarmForStartupIfContentRecentlyRendered(
            renderHistory: makeRenderHistory(renderedAt: Date(timeIntervalSinceNow: -60))
        )
        settleContentBlockWebViewWork()

        XCTAssertTrue(manager.hasPreparedOrWarmingStaticHeightCalculator)
        // Spare display web views serve only the table and collection API; they are created on first use.
        XCTAssertEqual(manager.preparedContentBlockWebViewCount, 0)
    }

    func testStartupCreatesNoWebViewWhenPrewarmIsDisabled() {
        let manager = InAppContentBlocksManager()
        manager.isPrewarmEnabled = false

        manager.prewarmForStartupIfContentRecentlyRendered(
            renderHistory: makeRenderHistory(renderedAt: Date(timeIntervalSinceNow: -60))
        )
        settleContentBlockWebViewWork()

        XCTAssertFalse(manager.hasPreparedOrWarmingStaticHeightCalculator)
        XCTAssertEqual(manager.preparedContentBlockWebViewCount, 0)
    }

    func testStartupPrewarmsSpareWebViewsWhenTheTableApiRenderedRecently() {
        let manager = InAppContentBlocksManager()
        let history = makeRenderHistory()
        history.recordRender(at: Date(timeIntervalSinceNow: -60), usedSpareWebView: true)

        manager.prewarmForStartupIfContentRecentlyRendered(renderHistory: history)
        settleContentBlockWebViewWork()

        XCTAssertTrue(manager.hasPreparedOrWarmingStaticHeightCalculator)
        XCTAssertEqual(manager.preparedContentBlockWebViewCount, 2)
    }

    func testStartupIgnoresSpareWebViewRendersOlderThanTheLookback() {
        let manager = InAppContentBlocksManager()
        let now = Date()
        let history = makeRenderHistory(renderedAt: now.addingTimeInterval(-60))
        history.recordRender(
            at: now.addingTimeInterval(-InAppContentBlocksManager.startupPrewarmLookback - 60),
            usedSpareWebView: true
        )

        manager.prewarmForStartupIfContentRecentlyRendered(renderHistory: history, now: now)
        settleContentBlockWebViewWork()

        XCTAssertTrue(manager.hasPreparedOrWarmingStaticHeightCalculator)
        XCTAssertEqual(manager.preparedContentBlockWebViewCount, 0)
    }

    func testStartupIgnoresRenderHistoryOlderThanTheLookback() {
        let manager = InAppContentBlocksManager()
        let now = Date()
        let tooOld = now.addingTimeInterval(-InAppContentBlocksManager.startupPrewarmLookback - 60)

        manager.prewarmForStartupIfContentRecentlyRendered(
            renderHistory: makeRenderHistory(renderedAt: tooOld),
            now: now
        )
        settleContentBlockWebViewWork()

        XCTAssertFalse(manager.hasPreparedOrWarmingStaticHeightCalculator)
    }

    func testStartupCreatesNoWebViewWhileIntegrationIsStopped() {
        let manager = InAppContentBlocksManager()
        let history = makeRenderHistory(renderedAt: Date(timeIntervalSinceNow: -60))
        IntegrationManager.shared.isStopped = true

        manager.prewarmForStartupIfContentRecentlyRendered(renderHistory: history)
        settleContentBlockWebViewWork()

        XCTAssertFalse(manager.hasPreparedOrWarmingStaticHeightCalculator)
    }

    // MARK: - Recording renders

    private func cacheContent(placeholder: String) {
        var personalized = PersonalizedInAppContentBlockResponse.getSample(status: .ok, ttlSeen: Date())
        var payload = NormalizedResult()
        payload.html = "<html><body>cached</body></html>"
        personalized.htmlPayload = payload
        InAppContentBlocksManager.manager.inAppContentBlockMessages = [
            SampleInAppContentBlocks.getSampleIninAppContentBlocks(
                dateFilter: .init(enabled: false, fromDate: nil, toDate: nil),
                placeholders: [placeholder],
                personalized: personalized
            )
        ]
    }

    func testStaticViewRecordsARenderWhenItRendersContent() {
        cacheContent(placeholder: "ph_render")

        _ = StaticInAppContentBlockView(placeholder: "ph_render")

        XCTAssertTrue(InAppContentBlockRenderHistory.shared.hasRendered(since: Date(timeIntervalSinceNow: -60)))
    }

    func testStaticViewRendersContentWhenPrewarmIsDisabled() {
        let manager = InAppContentBlocksManager.manager
        let wasEnabled = manager.isPrewarmEnabled
        manager.isPrewarmEnabled = false
        defer { manager.isPrewarmEnabled = wasEnabled }
        cacheContent(placeholder: "ph_prewarm_off")

        let view = StaticInAppContentBlockView(placeholder: "ph_prewarm_off")

        XCTAssertTrue(view.hasCreatedWebViews)
        XCTAssertTrue(InAppContentBlockRenderHistory.shared.hasRendered(since: Date(timeIntervalSinceNow: -60)))
    }

    func testStaticViewRecordsNoSpareWebViewRender() {
        cacheContent(placeholder: "ph_static_only")

        _ = StaticInAppContentBlockView(placeholder: "ph_static_only")

        XCTAssertTrue(InAppContentBlockRenderHistory.shared.hasRendered(since: .distantPast))
        XCTAssertFalse(InAppContentBlockRenderHistory.shared.hasRenderedWithSpareWebView(since: .distantPast))
    }

    func testStaticViewWithNativeRenderingRecordsNoRender() {
        cacheContent(placeholder: "ph_native")

        let view = StaticInAppContentBlockView(placeholder: "ph_native", deferredLoad: true)
        view.skipNativeRendering = true
        view.load()
        settleContentBlockWebViewWork()

        XCTAssertFalse(InAppContentBlockRenderHistory.shared.hasRendered(since: .distantPast))
        XCTAssertFalse(view.hasCreatedWebViews)
    }

    // MARK: - Configure

    private func configureSDK(prewarmInAppContentBlocks: Bool? = nil) {
        Exponea.shared = ExponeaInternal()
        let configuration = try! Configuration(
            projectToken: "token",
            authorization: Authorization.none,
            baseUrl: "baseUrl",
            prewarmInAppContentBlocks: prewarmInAppContentBlocks
        )
        Exponea.shared.configure(with: configuration)
        settleContentBlockWebViewWork()
    }

    private func resetSharedManagerPools() {
        InAppContentBlocksManager.manager.clearPreparedContentBlockWebViewsForTest()
        InAppContentBlocksManager.manager.clearPreparedStaticHeightCalculatorsForTest()
    }

    // MARK: - Clearing local data

    /// Leaves a configured, running SDK for later specs, like the other specs in this file expect.
    private func restoreConfiguredSDK() {
        IntegrationManager.shared.isStopped = false
        configureSDK()
        InAppContentBlockRenderHistory.shared.resetToSteadyStateForTest()
    }

    private func recordRenderHistory() {
        let history = InAppContentBlockRenderHistory.shared
        history.recordFirstStartup()
        history.recordRender(at: Date(), usedSpareWebView: true)
        XCTAssertTrue(history.hasRenderedWithSpareWebView(since: .distantPast))
    }

    private func assertRenderHistoryCleared(file: StaticString = #filePath, line: UInt = #line) {
        let history = InAppContentBlockRenderHistory.shared
        XCTAssertFalse(history.hasRendered(since: .distantPast), file: file, line: line)
        XCTAssertFalse(history.hasRenderedWithSpareWebView(since: .distantPast), file: file, line: line)
        XCTAssertFalse(history.hasRecordedFirstStartup, file: file, line: line)
    }

    func testStopIntegrationClearsRenderHistoryWithAppGroup() {
        let appGroup = "group.test.exponea.render-history.stop"
        defer {
            restoreConfiguredSDK()
            // Teardown persists isStopped into the app group suite; leave nothing behind.
            UserDefaults(suiteName: appGroup)?.removePersistentDomain(forName: appGroup)
        }
        Exponea.shared = ExponeaInternal()
        Exponea.shared.configure(
            Exponea.ProjectSettings(projectToken: "token", authorization: .token("test")),
            pushNotificationTracking: .enabled(appGroup: appGroup),
            flushingSetup: Exponea.FlushingSetup(mode: .manual)
        )
        settleContentBlockWebViewWork()
        recordRenderHistory()

        let stopped = expectation(description: "integration stopped")
        Exponea.shared.stopIntegration { stopped.fulfill() }
        wait(for: [stopped], timeout: 5)

        assertRenderHistoryCleared()
    }

    func testClearLocalCustomerDataClearsRenderHistoryWithAppGroup() {
        let appGroup = "group.test.exponea.render-history.clear"
        defer {
            restoreConfiguredSDK()
            UserDefaults(suiteName: appGroup)?.removePersistentDomain(forName: appGroup)
        }
        Exponea.shared = ExponeaInternal()
        let configuration = try! Configuration(
            projectToken: "token",
            authorization: .none,
            baseUrl: Constants.Repository.baseUrl,
            appGroup: appGroup
        )
        configuration.saveToUserDefaults()
        recordRenderHistory()

        Exponea.shared.clearLocalCustomerData(appGroup: appGroup)

        assertRenderHistoryCleared()
    }

    func testConfigurePrewarmsCalculatorAndSpareWebViewsOnFirstStartup() {
        resetSharedManagerPools()

        configureSDK()

        XCTAssertTrue(InAppContentBlocksManager.manager.hasPreparedOrWarmingStaticHeightCalculator)
        XCTAssertEqual(InAppContentBlocksManager.manager.preparedContentBlockWebViewCount, 2)
    }

    func testConfigureCreatesNoWebViewWhenNoContentWasRendered() {
        resetSharedManagerPools()
        InAppContentBlockRenderHistory.shared.recordFirstStartup()

        configureSDK()

        XCTAssertFalse(InAppContentBlocksManager.manager.hasPreparedOrWarmingStaticHeightCalculator)
        XCTAssertEqual(InAppContentBlocksManager.manager.preparedContentBlockWebViewCount, 0)
    }

    func testConfigureCreatesNoWebViewWhenPrewarmIsDisabled() {
        resetSharedManagerPools()
        InAppContentBlockRenderHistory.shared.recordRender(at: Date())

        configureSDK(prewarmInAppContentBlocks: false)
        defer { InAppContentBlocksManager.manager.isPrewarmEnabled = true }

        XCTAssertFalse(InAppContentBlocksManager.manager.isPrewarmEnabled)
        XCTAssertFalse(InAppContentBlocksManager.manager.hasPreparedOrWarmingStaticHeightCalculator)
        XCTAssertEqual(InAppContentBlocksManager.manager.preparedContentBlockWebViewCount, 0)
    }

    func testConfigurePrewarmsWhenContentWasRecentlyRendered() {
        resetSharedManagerPools()
        InAppContentBlockRenderHistory.shared.recordFirstStartup()
        InAppContentBlockRenderHistory.shared.recordRender(at: Date())

        configureSDK()

        XCTAssertTrue(InAppContentBlocksManager.manager.hasPreparedOrWarmingStaticHeightCalculator)
        XCTAssertEqual(InAppContentBlocksManager.manager.preparedContentBlockWebViewCount, 0)
    }
}

extension InAppContentBlockRenderHistory {
    /// Leaves the shared history as after any earlier configure: first startup handled, no renders.
    /// Specs that clear it call this afterwards, so later specs don't run the first-startup prewarm.
    func resetToSteadyStateForTest() {
        clear()
        recordFirstStartup()
    }
}

extension XCTestCase {
    /// Waits until content block web view work that is already queued has run: the startup
    /// prewarm (after the content rule list compiles) and any deferred pool refills.
    func settleContentBlockWebViewWork() {
        let compiled = expectation(description: "content rule list compiled")
        InAppContentBlocksManager.manager.initBlocker { compiled.fulfill() }
        wait(for: [compiled], timeout: 10)
        for _ in 0..<3 {
            let drained = expectation(description: "main queue drained")
            DispatchQueue.main.async { drained.fulfill() }
            wait(for: [drained], timeout: 2)
        }
    }
}

class SimpleBehaviourCallback: InAppContentBlockCallbackType {

    func onActionClickedSafari(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse, action: ExponeaSDK.InAppContentBlockAction) {
        
    }

    private var onMessageShownAction: ((String, ExponeaSDK.InAppContentBlockResponse) -> Void)?
    private var onNoMessageFoundAction: ((String) -> Void)?
    private var onErrorAction: ((String, ExponeaSDK.InAppContentBlockResponse?, String) -> Void)?
    private var onCloseClickedAction: ((String, ExponeaSDK.InAppContentBlockResponse) -> Void)?
    private var onActionClickedAction: ((String, ExponeaSDK.InAppContentBlockResponse, ExponeaSDK.InAppContentBlockAction) -> Void)?
    init(
        onMessageShownAction: ((String, ExponeaSDK.InAppContentBlockResponse) -> Void)? = nil,
        onNoMessageFoundAction: ((String) -> Void)? = nil,
        onErrorAction: ((String, ExponeaSDK.InAppContentBlockResponse?, String) -> Void)? = nil,
        onCloseClickedAction: ((String, ExponeaSDK.InAppContentBlockResponse) -> Void)? = nil,
        onActionClickedAction: ((String, ExponeaSDK.InAppContentBlockResponse, ExponeaSDK.InAppContentBlockAction) -> Void)? = nil
    ) {
        self.onMessageShownAction = onMessageShownAction
        self.onNoMessageFoundAction = onNoMessageFoundAction
        self.onErrorAction = onErrorAction
        self.onCloseClickedAction = onCloseClickedAction
        self.onActionClickedAction = onActionClickedAction
    }
    func onMessageShown(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse) {
        onMessageShownAction?(placeholderId, contentBlock)
    }
    func onNoMessageFound(placeholderId: String) {
        onNoMessageFoundAction?(placeholderId)
    }
    func onError(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse?, errorMessage: String) {
        onErrorAction?(placeholderId, contentBlock, errorMessage)
    }
    func onCloseClicked(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse) {
        onCloseClickedAction?(placeholderId, contentBlock)
    }
    
    func onActionClicked(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse, action: ExponeaSDK.InAppContentBlockAction) {
        onActionClickedAction?(placeholderId, contentBlock, action)
    }
}

final class SimpleNavigationAction: WKNavigationAction {
    let urlRequest: URLRequest
    var receivedPolicy: WKNavigationActionPolicy?
    override var request: URLRequest { urlRequest }
    init(
        urlRequest: URLRequest
    ) {
        self.urlRequest = urlRequest
        super.init()
    }
    convenience init(url: URL) {
        self.init(urlRequest: URLRequest(url: url))
    }
    func decisionHandler(_ policy: WKNavigationActionPolicy) { self.receivedPolicy = policy }
}
