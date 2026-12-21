// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import ColorKit

@Suite struct ColorCatalogTests {
    @Test func bundledCatalogHas329PathsIn149NamedAnd15Ramps() throws {
        let catalog = try ColorCatalog.bundled()
        #expect(catalog.count == 329)
        #expect(catalog.namedColorNames.count == 149)
        #expect(catalog.ramps.count == 15)
        #expect(catalog.ramps.map(\.hue) == ["red", "orange", "amber", "yellow", "lime", "green", "teal", "cyan", "blue",
                                             "indigo", "violet", "magenta", "rose", "slate", "gray"])
        let steps = ["50", "100", "200", "300", "400", "500", "600", "700", "800", "900", "950", "base"]
        #expect(catalog.ramps.allSatisfy { $0.steps == steps })
        #expect(catalog.paths.filter { $0.hasPrefix("color.ramp.") }.count == 180)
        #expect(catalog.namedColorNames.first == "aliceblue" && catalog.namedColorNames.contains("transparent"))
    }

    @Test func valuesKeepAuthoredComponentsAlphaAndAliases() throws {
        let catalog = try ColorCatalog.bundled()
        let alice = try catalog.named("AliceBlue")
        #expect(alice.colorSpace == .srgb && alice.components == [0.941176471, 0.97254902, 1] && alice.alpha == 1)
        let transparent = try catalog.named("transparent")
        #expect(transparent.components == [0, 0, 0] && transparent.alpha == 0)
        #expect(catalog.entry("color.ramp.blue.base")?.value == .alias("color.ramp.blue.500"))
        #expect(try catalog.ramp("blue", step: "base") == catalog.ramp("blue", step: "500"))
        #expect(try catalog.value("color.ramp.slate.950").srgb == RGBColor(red: 0.050197707, green: 0.061357878,
                                                                            blue: 0.075845388, alpha: 1))
        // Distinct paths stay distinct even where the values coincide.
        #expect(try catalog.named("aqua") == catalog.named("cyan"))
        #expect(catalog.contains("color.named.aqua") && catalog.contains("color.named.cyan"))
    }

    @Test func everyLiteralIsAnInGamutSRGBValue() throws {
        let catalog = try ColorCatalog.bundled()
        for e in catalog.entries {
            guard case .literal(let v) = e.value else { continue }
            #expect(v.colorSpace == .srgb, "\(e.path)")
            #expect(v.color.isInGamut(of: .srgb), "\(e.path)")
        }
    }

    @Test func namedColoursMatchTheCSSColor4KeywordsAt8Bits() throws {
        let catalog = try ColorCatalog.bundled()
        let css: [String: String] = ["rebeccapurple": "#663399", "white": "#ffffff", "black": "#000000",
                                     "cornflowerblue": "#6495ed", "darkgoldenrod": "#b8860b", "aliceblue": "#f0f8ff"]
        for (name, hex) in css { #expect(try catalog.named(name).hex() == hex, "\(name)") }
        #expect(try catalog.named("transparent").hex() == "#00000000")
    }

    @Test func projectionIsByteIdenticalToTheBundledResource() throws {
        let bytes = try ColorCatalog.bundledDTCGData()
        let catalog = try ColorCatalog(dtcg: bytes)
        #expect(catalog.dtcgData() == bytes)
        #expect(try ColorCatalog(dtcg: catalog.dtcgData()).differences(from: catalog).isEmpty)
        let root = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(Array(root.keys) == ["color"])
        #expect(Set((root["color"] as? [String: Any] ?? [:]).keys) == ["named", "ramp"])
    }

    @Test func groupsSelectPartOfAMixedTokenFile() throws {
        let mixed = #"""
            {"color": {"named": {"red": {"$type": "color", "$value": {"colorSpace": "srgb", "components": [1, 0, 0], "alpha": 1}}},
                       "semantic": {"ink": {"$type": "color", "$value": "{color.named.red}"}}},
             "dimension": {"s": {"$type": "dimension", "$value": {"value": 4, "unit": "px"}}}}
            """#
        #expect(throws: ColorCatalogError.self) { try ColorCatalog(dtcg: Data(mixed.utf8)) }
        let named = try ColorCatalog(dtcg: Data(mixed.utf8), groups: ["color.named"])
        #expect(named.paths == ["color.named.red"])
    }

    @Test func diagnosticsNameThePath() throws {
        func read(_ json: String) -> ColorCatalogError? {
            do { _ = try ColorCatalog(dtcg: Data(json.utf8)); return nil } catch { return error }
        }
        let ok = #"{"$type": "color", "$value": {"colorSpace": "srgb", "components": [1, 0, 0], "alpha": 1}}"#
        #expect(read(#"{"color": {"named": {"red": \#(ok), "red": \#(ok)}}}"#) == .duplicateKey(path: "color.named.red"))
        #expect(read(#"{"color": {"a": {"$type": "color", "$value": {"colorSpace": "srgb", "components": [1, 0], "alpha": 1}}}}"#)
                == .invalidComponents(path: "color.a", reason: "expected 3 components, found 2"))
        #expect(read(#"{"color": {"a": {"$type": "color", "$value": {"colorSpace": "srgb", "components": [1.5, 0, 0]}}}}"#)
                == .invalidComponents(path: "color.a", reason: "component 0 = 1.5 is outside 0…1 for srgb"))
        #expect(read(#"{"color": {"a": {"$type": "color", "$value": {"colorSpace": "hsl", "components": [1, 0, 0]}}}}"#)
                == .invalidComponents(path: "color.a", reason: "colorSpace \"hsl\" is not supported"))
        #expect(read(#"{"color": {"a": {"$type": "color", "$value": "{color.b}"}}}"#)
                == .missingAliasTarget(path: "color.a", target: "color.b"))
        #expect(read(#"{"color": {"a": {"$type": "color", "$value": "{color.b}"}, "b": {"$type": "color", "$value": "{color.a}"}}}"#)
                == .aliasCycle(path: "color.a"))
        #expect(read(#"{"color": {"a": {"$type": "dimension", "$value": {"value": 1, "unit": "px"}}}}"#)
                == .invalidStructure(path: "color.a", reason: "$type must be \"color\""))
        #expect(ColorCatalogError.duplicateKey(path: "color.named.red").description.contains("color.named.red"))
    }

    @Test func differencesReportMissingChangedAndReordered() throws {
        let catalog = try ColorCatalog.bundled()
        var entries = catalog.entries
        let removed = entries.remove(at: 3)
        let changed = ColorCatalog.Entry(path: entries[0].path, value: .literal(try ColorValue(.srgb, components: [0, 0, 0])),
                                         description: nil)
        entries[0] = changed
        let other = try ColorCatalog(entries: entries)
        let diff = other.differences(from: catalog)
        #expect(diff.contains(.missing(removed.path)))
        #expect(diff.contains { if case .changed(let p, _, _) = $0 { p == changed.path } else { false } })
        let swapped = try ColorCatalog(entries: [catalog.entries[1], catalog.entries[0]] + catalog.entries.dropFirst(2))
        #expect(swapped.differences(from: catalog) == [.reordered(position: 0, expected: catalog.paths[0],
                                                                  found: catalog.paths[1])])
    }

    @Test func otherColorSpacesAreKeptAndMappedOnlyOnRequest() throws {
        let p3 = try ColorValue(.displayP3, components: [1, 0, 0], alpha: 0.5)
        #expect(throws: GamutError.self) { try p3.rgbColor() }
        let mapped = try p3.rgbColor(mapping: .reduceChroma)
        #expect(mapped.alpha == 0.5 && mapped.red <= 1 && mapped.green >= 0)
        let catalog = try ColorCatalog(entries: [.init(path: "color.wide", value: .literal(p3), description: "P3 red")])
        let again = try ColorCatalog(dtcg: catalog.dtcgData())
        #expect(again.differences(from: catalog).isEmpty && again.entry("color.wide")?.description == "P3 red")
        #expect(ColorSpace(dtcgName: "display-p3-linear") == nil && ColorSpace(dtcgName: "oklch") == .oklch)
    }
}

@Suite struct PaletteTests {
    @Test func tenPalettesKeepIdsKindsAndMemberOrder() throws {
        let palettes = try PaletteCatalog.bundled()
        #expect(palettes.ids == ["categorical.editorial", "categorical.muted", "sequential.blue", "sequential.teal",
                                 "diverging.blue-orange", "diverging.violet-green", "monochrome.gray", "cyclic.hue",
                                 "decorative.rainbow", "cartography.political"])
        #expect(palettes.status == "candidate-not-color-vision-qualified")
        let editorial = try palettes.palette("categorical.editorial")
        #expect(editorial.kind == .categorical && editorial.overflow == .error && editorial.members.count == 8)
        #expect(editorial.members.first == "color.ramp.blue.600" && editorial.members.last == "color.ramp.green.700")
        let diverging = try palettes.palette("diverging.blue-orange")
        #expect(diverging.centerIndex == 3 && diverging.members[3] == "color.named.white")
        #expect(try palettes.palette("cyclic.hue").wrap == true)
        #expect(try palettes.palette("decorative.rainbow").quantitativeDefault == false)
        #expect(try palettes.palette("cartography.political").kind == .qualitativeAdjacency)
        #expect(try palettes.palette("monochrome.gray").direction == "light-to-dark")
    }

    @Test func everyMemberResolvesAndOverflowFollowsTheSource() throws {
        let catalog = try ColorCatalog.bundled()
        for p in try PaletteCatalog.bundled().palettes {
            let values = try p.values(in: catalog)
            #expect(values.count == p.members.count)
            #expect(throws: PaletteError.overflow(palette: p.id, requested: p.members.count + 1, available: p.members.count)) {
                try p.memberPaths(count: p.members.count + 1)
            }
            #expect(throws: PaletteError.self) { try p.memberPaths(count: 0) }
            #expect(try p.memberPaths(count: p.members.count) == p.members)
            if p.kind == .categorical {
                #expect(try p.memberPaths(count: 2) == Array(p.members.prefix(2)))
            } else {
                #expect(throws: PaletteError.self) { try p.memberPaths(count: p.members.count - 1) }
            }
        }
        #expect(throws: PaletteError.unknownPalette("nope")) { try PaletteCatalog.bundled().palette("nope") }
    }

    @Test func paletteMembersMustExistInTheCatalogue() throws {
        let catalog = try ColorCatalog.bundled()
        let json = #"{"version": 1, "status": "x", "palettes": {"p": {"kind": "categorical", "members": ["color.ramp.blue.601"]}}}"#
        #expect(throws: PaletteError.invalidResource(path: "p", reason: "member color.ramp.blue.601 is not in the colour catalogue")) {
            try PaletteCatalog(data: Data(json.utf8), catalog: catalog)
        }
    }
}

@Suite struct JSONDocumentTests {
    @Test func canonicalTextMatchesTheResourceFormat() throws {
        let text = "{\n  \"a\": [\n    1,\n    0.5,\n    1e-05\n  ],\n  \"b\": {},\n  \"c\": \"\\u00e9\\n\"\n}\n"
        let doc = try JSONDocument(parsing: Data(text.utf8))
        #expect(doc.canonicalText() == "{\n  \"a\": [\n    1,\n    0.5,\n    1e-05\n  ],\n  \"b\": {},\n  \"c\": \"é\\n\"\n}\n")
        #expect(JSONDocument.formatted(1) == "1" && JSONDocument.formatted(0.14285714285714285) == "0.14285714285714285")
        #expect(throws: JSONDocument.ParseError.self) { try JSONDocument(parsing: Data("[01]".utf8)) }
        #expect(throws: JSONDocument.ParseError.duplicateKey(path: "a.b")) {
            try JSONDocument(parsing: Data(#"{"a": {"b": 1, "b": 2}}"#.utf8))
        }
    }
}
