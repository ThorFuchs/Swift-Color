// SPDX-License-Identifier: Apache-2.0
import ColorKit
import Foundation
import Testing
@testable import Paint

@Test func paintRoundTripsThroughJSON() throws {
    let paint = Paint.linearGradient(angle: 90, stops: [
        GradientStop(offset: 0, color: RGBColor(red: 1, green: 1, blue: 1)),
        GradientStop(offset: 1, color: RGBColor(red: 0, green: 0, blue: 0)),
    ])
    let data = try JSONEncoder().encode(paint)
    #expect(try JSONDecoder().decode(Paint.self, from: data) == paint)
}
