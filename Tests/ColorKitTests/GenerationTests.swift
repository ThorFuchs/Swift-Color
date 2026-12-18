// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import ColorKit

@Suite struct GenerationTests {
    let base = Color.oklch(0.6, 0.15, 250)

    @Test func tintAndShadeEndpoints() throws {
        #expect(try ColorGeneration.tint(base, amount: 0) == base)
        #expect(try ColorGeneration.tint(base, amount: 1) == ColorGeneration.generationWhite)
        #expect(try ColorGeneration.shade(base, amount: 1) == ColorGeneration.generationBlack)
        #expect(throws: ColorGenerationError.invalidAmount(1.5)) { try ColorGeneration.tint(base, amount: 1.5) }
    }

    @Test func tintsAreLighterStepByStep() throws {
        let tints = try ColorGeneration.tints(base, count: 5)
        #expect(tints.count == 5)
        let lightness = tints.map { $0.components(in: .oklab)[0] }
        #expect(zip(lightness, lightness.dropFirst()).allSatisfy { $0 < $1 })
        #expect(throws: ColorGenerationError.invalidCount(1)) { try ColorGeneration.shades(base, count: 1) }
    }

    @Test func neutralizeKeepsLightness() throws {
        let n = try ColorGeneration.neutralize(base, amount: 1)
        #expect(n.isAchromatic)
        #expect(abs(n.components(in: .oklab)[0] - 0.6) < 1e-9)
    }

    @Test func complementTurnsHueBy180() throws {
        let pair = try ColorGeneration.complementary(base)
        let lch = pair[1].components(in: .oklch)
        #expect(abs(lch[2] - 70) < 1e-6)
        #expect(abs(lch[1] - 0.15) < 1e-9)
    }

    @Test func harmoniesHaveTheirSizes() throws {
        #expect(try ColorGeneration.triadic(base).count == 3)
        #expect(try ColorGeneration.square(base).count == 4)
        #expect(try ColorGeneration.analogous(base)[1] == base)
        #expect(try ColorGeneration.splitComplementary(base).count == 3)
        #expect(try ColorGeneration.hueRing(base, count: 6).count == 6)
    }

    @Test func greyHasNoHueToRotate() {
        #expect(throws: ColorGenerationError.powerlessHue) {
            try ColorGeneration.rotateHue(.srgb(0.5, 0.5, 0.5), by: 30)
        }
    }

    @Test func divergingHasExplicitCentre() throws {
        let left = Color.oklch(0.5, 0.15, 30), right = Color.oklch(0.5, 0.15, 250)
        let palette = try ColorGeneration.diverging(left, center: .white, right, count: 7)
        #expect(palette.count == 7)
        #expect(palette[3] == .white)
        #expect(palette.first == left && palette.last == right)
        #expect(throws: ColorGenerationError.invalidCount(6)) {
            try ColorGeneration.diverging(left, center: .white, right, count: 6)
        }
    }
}

@Suite struct GradientTests {
    let red = Color.srgb(1, 0, 0), blue = Color.srgb(0, 0, 1)

    @Test func rejectsInvalidStops() {
        #expect(throws: ColorGradient.ValidationError.noStops) { try ColorGradient(stops: []) }
        #expect(throws: ColorGradient.ValidationError.locationsDecreasing) {
            try ColorGradient(stops: [.init(red, at: 0.6), .init(blue, at: 0.4)])
        }
    }

    @Test func endpointsAndPadding() throws {
        let g = try ColorGradient(stops: [.init(red, at: 0.2), .init(blue, at: 0.8)])
        #expect(g.sample(at: 0).color == red)
        #expect(g.sample(at: 1).color == blue)
        #expect(g.sample(at: -3).color == red)
    }

    @Test func premultipliedOpacityDoesNotBleed() throws {
        let g = try ColorGradient(stops: [.init(red, at: 0), .init(blue, at: 1, opacity: 0)])
        let mid = g.sample(at: 0.5)
        #expect(abs(mid.opacity - 0.5) < 1e-12)
        #expect(close(mid.color.components(in: .srgb), [1, 0, 0], 1e-9))
    }

    @Test func hardEdgeAtRepeatedLocation() throws {
        let g = try ColorGradient(stops: [.init(red, at: 0), .init(red, at: 0.5), .init(blue, at: 0.5), .init(blue, at: 1)])
        #expect(g.sample(at: 0.49).color == red)
        #expect(g.sample(at: 0.5).color == blue)
    }

    @Test func shorterHuePathCrossesZero() {
        #expect(abs(ColorGradient.interpolateHue(350, 10, 0.5, .shorter)) < 1e-9)
        #expect(abs(ColorGradient.interpolateHue(350, 10, 0.5, .longer) - 180) < 1e-9)
        #expect(abs(ColorGradient.interpolateHue(10, 350, 0.5, .increasing) - 180) < 1e-9)
    }

    @Test func spreadModes() throws {
        let stops: [ColorGradient.Stop] = [.init(red, at: 0), .init(blue, at: 1)]
        let reflect = try ColorGradient(stops: stops, spread: .reflect)
        #expect(reflect.sample(at: 1.25) == reflect.sample(at: 0.75))
        let repeated = try ColorGradient(stops: stops, spread: .repeat)
        #expect(repeated.sample(at: 1.25) == repeated.sample(at: 0.25))
    }
}
