// SPDX-License-Identifier: Apache-2.0
// Prints a palette and writes the DTCG catalogue. Exit status 0 means every step worked.
import ColorKit
import Foundation

let catalog = try ColorCatalog.bundled()
let palettes = try PaletteCatalog.bundled()

let editorial = try palettes.palette("categorical.editorial")
for (path, value) in zip(try editorial.memberPaths(count: 3), try editorial.values(count: 3, in: catalog)) {
    print(path, try value.hex(), value.color)
}
do {
    _ = try palettes.palette("sequential.blue").memberPaths(count: 3)
    fatalError("a sequential palette must not truncate")
} catch {
    print("overflow:", error)
}

// Existing ColorKit API on catalogue colours.
let accent = try catalog.color("color.ramp.blue.600")
print("contrast on white:", ColorDifference.contrastRatio(accent, .white))
print("tints:", try ColorGeneration.tints(accent, count: 3).map { try $0.hex() })

// The DTCG resource for a token resolver, byte-identical to the projection.
let bytes = try ColorCatalog.bundledDTCGData()
precondition(catalog.dtcgData() == bytes)
if let out = CommandLine.arguments.dropFirst().first {
    try bytes.write(to: URL(fileURLWithPath: out))
    print("wrote \(bytes.count) bytes to \(out)")
}
print("ok: \(catalog.count) colours, \(palettes.palettes.count) palettes")
