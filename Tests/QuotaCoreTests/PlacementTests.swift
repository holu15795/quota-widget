import CoreGraphics
import Testing
@testable import QuotaCore

// AppKit coordinates: the origin is at the bottom left.
private let main = CGRect(x: 0, y: 0, width: 1440, height: 875)
private let side = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
private let size = CGSize(width: 300, height: 120)
private let corner = CGPoint(x: 1440 - 300 - 16, y: 875 - 120 - 16)

@Test func firstLaunchGoesToTopRight() {
    #expect(placement(savedTopLeft: nil, size: size, screens: [main, side], primary: main) == corner)
}

@Test func savedSpotIsKept() {
    #expect(placement(savedTopLeft: CGPoint(x: 1500, y: 500), size: size, screens: [main, side], primary: main) == CGPoint(x: 1500, y: 380))
}

@Test func unpluggedScreenSendsWidgetHome() {
    #expect(placement(savedTopLeft: CGPoint(x: 1500, y: 500), size: size, screens: [main], primary: main) == corner)
}

@Test func partlyHiddenWidgetIsPulledIn() {
    #expect(placement(savedTopLeft: CGPoint(x: 1300, y: 50), size: size, screens: [main], primary: main) == CGPoint(x: 1140, y: 0))
}

@Test func growingKeepsTopEdge() {
    let taller = CGSize(width: 300, height: 200)
    #expect(placement(savedTopLeft: CGPoint(x: 100, y: 500), size: taller, screens: [main], primary: main) == CGPoint(x: 100, y: 300))
}
