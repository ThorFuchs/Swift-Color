// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import ColorKit

@Test func parsesHex() {
    #expect(RGBColor(hex: "#ff0000") == RGBColor(red: 1, green: 0, blue: 0))
    #expect(RGBColor(hex: "0f0") == RGBColor(red: 0, green: 1, blue: 0))
    #expect(RGBColor(hex: "#0000ff80")?.alpha == 128.0 / 255)
    #expect(RGBColor(hex: "#12345") == nil)
}
