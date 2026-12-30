import ApplicationServices
import Foundation
import Testing

@testable import Placy

private let browser = CGRect(x: -1830, y: -320, width: 1400, height: 900)
private let page = CGPoint(x: -1000, y: 170)

/// WindowServer can supply the owner and bounds without a readable window title.
private func visibleWindow(_ number: CGWindowID = 47, owner: pid_t = 501, frame: CGRect = browser)
    -> VisibleWindow?
{
    VisibleWindow(info: [
        kCGWindowNumber as String: NSNumber(value: number),
        kCGWindowOwnerPID as String: NSNumber(value: owner),
        kCGWindowBounds as String: frame.dictionaryRepresentation,
    ])
}

@Test func webContentWithoutAnAXWindowResolvesToTheHostWindow() {
    var pageQueries = 0
    var owners: [pid_t] = []
    let lookup = WindowLookup<String>(
        visibleWindow: { _ in visibleWindow() },
        appWindows: { owner in
            owners.append(owner)
            return [
                ("focused window behind the browser", browser.insetBy(dx: -200, dy: -100)),
                ("browser", browser.offsetBy(dx: 0.25, dy: -0.5)),
            ]
        },
        hitTest: { _ in
            pageQueries += 1
            return nil
        })
    #expect(lookup.window(at: page) == "browser")
    #expect(owners == [501])
    #expect(pageQueries == 0)
}

@Test func webViewWithNoWindowListCanUseItsOwnTitleBar() {
    let lookup = WindowLookup<String>(
        visibleWindow: { _ in visibleWindow() },
        appWindows: { _ in [] },
        hitTest: { point in point.y < browser.minY + 25 ? "Home Assistant" : nil })
    #expect(lookup.window(at: page) == "Home Assistant")
}

@Test func identicalFramesUseTheExposedWindowInsteadOfWindowListOrder() {
    let lookup = WindowLookup<String>(
        visibleWindow: { _ in visibleWindow() },
        appWindows: { _ in [("back", browser), ("front", browser)] },
        hitTest: { point in point == page ? nil : "front" })
    #expect(lookup.window(at: page) == "front")
}

@Test func coveredTitleBarCannotRedirectPlacementToAnotherWindow() {
    var probes: [CGPoint] = []
    let lookup = WindowLookup<String>(
        visibleWindow: { point in point == page ? visibleWindow() : visibleWindow(48) },
        appWindows: { _ in [("back", browser), ("front", browser)] },
        hitTest: { point in
            probes.append(point)
            return point == page ? nil : "other window"
        })
    #expect(lookup.window(at: page) == nil)
    #expect(probes == [page])
}

@Test func directAccessibilityHitStillWorksWithoutWindowServerMetadata() {
    let lookup = WindowLookup<String>(
        visibleWindow: { _ in nil },
        appWindows: { _ in [] },
        hitTest: { point in point == page ? "native" : nil })
    #expect(lookup.window(at: page) == "native")
    #expect(lookup.window(at: .zero) == nil)
}

@Test func accessibilityGeometryFiltersMinimizedAndInvalidWindows() throws {
    var origin = browser.origin
    var size = browser.size
    let positionValue = try #require(AXValueCreate(.cgPoint, &origin))
    let sizeValue = try #require(AXValueCreate(.cgSize, &size))
    let attributes: CFArray = [positionValue, sizeValue, NSNumber(value: false)] as CFArray
    #expect(AXUIElement.visibleFrame(from: attributes as [AnyObject]) == browser)
    #expect(AXUIElement.visibleFrame(from: [positionValue, sizeValue, NSNumber(value: true)]) == nil)
    #expect(AXUIElement.visibleFrame(from: [positionValue, NSNull(), NSNull()]) == nil)
    #expect(AXUIElement.visibleFrame(from: [positionValue, sizeValue]) == nil)
}
