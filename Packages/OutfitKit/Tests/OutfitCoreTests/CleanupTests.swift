import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import XCTest
@testable import OutfitCore

final class CleanupTests: XCTestCase {
    func testOpeningRemovesSliversButKeepsTheBody() {
        var m = AlphaMask(width: 60, height: 60)
        m.fillRect(PixelRect(minX: 10, minY: 10, maxX: 39, maxY: 49))   // garment
        m.fillRect(PixelRect(minX: 40, minY: 20, maxX: 58, maxY: 21))   // 2 px strap / stray edge
        let opened = m.opened(radius: 2)
        XCTAssertEqual(opened[25, 30], 255, "body kept")
        XCTAssertEqual(opened[10, 10], 255, "corners kept")
        XCTAssertEqual(opened[50, 20], 0, "sliver removed")
        XCTAssertEqual(m.opened(radius: 0), m)
    }

    func testErosionShrinks() {
        let m = AlphaMask.with(width: 20, height: 20, rects: [PixelRect(minX: 5, minY: 5, maxX: 14, maxY: 14)])
        let e = m.eroded(radius: 1)
        XCTAssertEqual(e.setCount(), 64)
        XCTAssertEqual(e[5, 5], 0)
        XCTAssertEqual(e[6, 6], 255)
    }

    func testAddedPixels() {
        let a = AlphaMask(width: 3, height: 1, values: [255, 255, 0])
        let b = AlphaMask(width: 3, height: 1, values: [255, 0, 0])
        XCTAssertEqual(a.added(comparedTo: b).values, [0, 255, 0])
    }

    func testGapIsFilledWithSurroundingFabricColour() {
        let w = 30, h = 30
        var px = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) { px[i * 4] = 200; px[i * 4 + 1] = 40; px[i * 4 + 2] = 60; px[i * 4 + 3] = 255 }
        // A "hand" covering the middle: skin-coloured pixels to replace.
        var region = AlphaMask(width: w, height: h)
        region.fillRect(PixelRect(minX: 10, minY: 10, maxX: 19, maxY: 19))
        for y in 10...19 { for x in 10...19 { let i = (y * w + x) * 4; px[i] = 230; px[i + 1] = 180; px[i + 2] = 150 } }
        let known = AlphaMask(width: w, height: h, fill: 255)
        let filled = GapFiller.fill(pixels: &px, width: w, height: h, region: region, known: known)
        XCTAssertEqual(filled, 100)
        let c = (15 * w + 15) * 4
        XCTAssertEqual(Int(px[c]), 200, accuracy: 1)
        XCTAssertEqual(Int(px[c + 1]), 40, accuracy: 1)
        XCTAssertEqual(Int(px[c + 2]), 60, accuracy: 1)
        XCTAssertEqual(px[c + 3], 255, "alpha untouched")
    }

    func testFillBlendsBetweenTwoColours() {
        // Left half red, right half blue, gap in the middle: fill is a blend.
        let w = 40, h = 10
        var px = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w { let i = (y * w + x) * 4; px[i] = x < 20 ? 255 : 0; px[i + 1] = 0; px[i + 2] = x < 20 ? 0 : 255 } }
        var region = AlphaMask(width: w, height: h)
        region.fillRect(PixelRect(minX: 15, minY: 0, maxX: 24, maxY: 9))
        GapFiller.fill(pixels: &px, width: w, height: h, region: region, known: AlphaMask(width: w, height: h, fill: 255))
        XCTAssertGreaterThan(px[(5 * w + 15) * 4], 200, "near red side stays red")
        XCTAssertGreaterThan(px[(5 * w + 24) * 4 + 2], 200, "near blue side stays blue")
    }

    func testUnreachableGapIsLeftAlone() {
        var px = [UInt8](repeating: 9, count: 4 * 4 * 4)
        let region = AlphaMask(width: 4, height: 4, fill: 255)
        XCTAssertEqual(GapFiller.fill(pixels: &px, width: 4, height: 4, region: region, known: AlphaMask(width: 4, height: 4)), 0)
        XCTAssertTrue(px.allSatisfy { $0 == 9 })
    }
}
