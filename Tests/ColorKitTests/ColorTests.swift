// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import ColorKit

func close(_ a: [Double], _ b: [Double], _ tolerance: Double) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) <= tolerance }
}

@Suite struct ReferenceTests {
    @Test func whitePointsAreExactFractions() {
        #expect(close(ColorReference.d50.array, [3457.0 / 3585, 1, 2958.0 / 3585], 1e-15))
        #expect(close(ColorReference.d65.array, [3127.0 / 3290, 1, 3583.0 / 3290], 1e-15))
    }

    @Test func bradfordMapsD65WhiteToD50White() {
        #expect(close((ColorReference.d65ToD50 * ColorReference.d65).array, ColorReference.d50.array, 1e-14))
    }

    @Test func srgbMatrixMatchesCSSColor4() {
        // CSS Color 4 sample code, linear sRGB → XYZ-D65, first row and Y row.
        let m = ColorReference.srgbToXYZD65
        #expect(abs(m.m.0 - 506752.0 / 1228815) < 1e-12)
        #expect(abs(m.m.3 - 87098.0 / 409605) < 1e-12)
        #expect(abs(m.m.4 - 175762.0 / 245763) < 1e-12)
    }

    @Test func srgbWhiteIsReferenceWhite() {
        #expect(close(Color.srgb(1, 1, 1).components(in: .xyzD50), ColorReference.d50.array, 1e-12))
    }
}

@Suite struct ConversionTests {
    let red = Color.srgb(1, 0, 0)

    @Test func redInOKLab() {
        #expect(close(red.components(in: .oklab), [0.6279553606145516, 0.22486306106597398, 0.1258462985307351], 1e-5))
    }

    @Test func redInLab() {
        #expect(close(red.components(in: .lab), [54.29, 80.81, 69.89], 0.05))
    }

    @Test func redInDisplayP3() {
        #expect(close(red.components(in: .displayP3), [0.9175, 0.2003, 0.1386], 5e-4))
    }

    @Test func whiteIsNeutral() {
        #expect(close(Color.white.components(in: .lab), [100, 0, 0], 1e-9))
        #expect(close(Color.white.components(in: .oklab), [1, 0, 0], 1e-6))
        #expect(Color.white.isAchromatic)
        #expect(!red.isAchromatic)
    }

    @Test(arguments: ColorSpace.allCases)
    func roundTrip(space: ColorSpace) {
        let c = Color.srgb(0.2, 0.4, 0.8)
        let back = Color(space, components: c.components(in: space))
        #expect(close(back.components(in: .srgb), [0.2, 0.4, 0.8], 1e-9))
    }

    @Test func hexRoundTrip() throws {
        let c = try #require(Color(hex: "#336699"))
        #expect(try c.hex() == "#336699")
        #expect(Color(hex: "#33669980") == nil)
        #expect(Color(RGBColor(red: 1, green: 0, blue: 0, alpha: 0.5)) == Color.srgb(1, 0, 0))
    }

    @Test func codableKeepsReferenceCoordinates() throws {
        let c = Color.oklch(0.7, 0.1, 200)
        let data = try JSONEncoder().encode(c)
        #expect(try JSONDecoder().decode(Color.self, from: data) == c)
    }
}

@Suite struct GamutTests {
    let p3Red = Color(.displayP3, 1, 0, 0)

    @Test func wideGamutColourIsNotSilentlyClamped() {
        #expect(!p3Red.isInGamut(of: .srgb))
        #expect(p3Red.isInGamut(of: .displayP3))
        #expect(throws: GamutError.self) { try p3Red.encoded(in: .srgb) }
        #expect(throws: GamutError.self) { try RGBColor(p3Red) }
    }

    @Test(arguments: GamutMapping.allCases)
    func mappingBringsColourIntoGamut(policy: GamutMapping) throws {
        let mapped = p3Red.mapped(into: .srgb, using: policy)
        #expect(mapped.isInGamut(of: .srgb))
        _ = try mapped.encoded(in: .srgb)
    }

    @Test func reduceChromaKeepsHueCloserThanClip() {
        let hue = p3Red.components(in: .oklch)[2]
        let reduced = p3Red.mapped(into: .srgb, using: .reduceChroma).components(in: .oklch)
        #expect(abs(reduced[2] - hue) < 2)
    }

    @Test func colourInGamutIsUnchanged() {
        let c = Color.srgb(0.5, 0.5, 0.5)
        #expect(c.mapped(into: .srgb, using: .reduceChroma) == c)
    }
}

@Suite struct DifferenceTests {
    @Test func wcagContrast() {
        #expect(abs(ColorDifference.contrastRatio(.white, .black) - 21) < 1e-6)
        #expect(ColorDifference.contrastRatio(.white, .white) == 1)
        // #767676 on white is the classic 4.54:1 grey.
        let grey = Color(hex: "#767676")!
        #expect(abs(ColorDifference.contrastRatio(grey, .white) - 4.54) < 0.01)
    }

    @Test func ciede2000SharmaPairs() {
        // Sharma, Wu, Dalal (2005), test data pairs 1 and 7.
        let pairs: [([Double], [Double], Double)] = [
            ([50, 2.6772, -79.7751], [50, 0, -82.7485], 2.0425),
            ([50, 0, 0], [50, -1, 2], 2.3669),
        ]
        for (a, b, expected) in pairs {
            let d = ColorDifference.deltaE2000(Color(.lab, components: a), Color(.lab, components: b))
            #expect(abs(d - expected) < 1e-4)
        }
    }

    @Test func deltaEOKIsZeroForEqualColours() {
        #expect(ColorDifference.deltaEOK(.white, .white) == 0)
    }
}
