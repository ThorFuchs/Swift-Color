// SPDX-License-Identifier: Apache-2.0
import ColorKit
import DesignTokensCore
import Foundation
import Paint
import StylesFoundation
import Testing

/// The original Graphics-Design foundation file at f37d137, byte for byte.
func original() throws -> Data {
    let url = try #require(Bundle.module.url(forResource: "foundation.tokens.f37d137", withExtension: "json",
                                             subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

@Test func theCatalogueEqualsTheColourGroupsOfThePinnedInput() throws {
    // sha256 99e74b4a… (see Sources/ColorKit/Resources/Catalog/SOURCE.json).
    let data = try original()
    #expect(data.count == 93125)
    let colors = try #require((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["color"] as? [String: Any])
    #expect(Set(colors.keys) == ["named", "ramp", "semantic"])
    // Paths, values and order of the original groups, read by ColorKit itself.
    let reference = try ColorCatalog(dtcg: data, groups: ["color.named", "color.ramp"])
    #expect(reference.count == 329)
    #expect(try ColorCatalog.bundled().differences(from: reference).isEmpty)
}

@Test func all414OriginalPathsResolveToTheOriginalValues() throws {
    let expected = try StylesFoundation.resolveSingleSource(original())
    let resolved = try StylesFoundation.resolve()
    #expect(expected.values.count == 414)
    #expect(resolved.values.count == 414)
    #expect(Set(resolved.values.keys) == Set(expected.values.keys))
    var differences: [String] = []
    for (path, value) in expected.values where resolved[path] != value {
        differences.append("\(path): expected \(value), found \(String(describing: resolved[path]))")
    }
    #expect(differences.isEmpty, "\(differences.sorted().prefix(10))")
    let groups = Dictionary(grouping: resolved.values.keys.map(\.description)) { path in
        path.hasPrefix("color.") ? path.split(separator: ".").prefix(2).joined(separator: ".")
                                 : String(path.split(separator: ".")[0])
    }.mapValues(\.count)
    #expect(groups == ["color.named": 149, "color.ramp": 180, "color.semantic": 10, "dimension": 37, "font": 32,
                       "typography": 6])
}

@Test func semanticAliasesAndTypographyKeepTheirTargets() throws {
    let theme = try StylesFoundation.resolve()
    #expect(theme.color("color.semantic.ink") == theme.color("color.ramp.slate.950"))
    #expect(theme.color("color.semantic.ink") == RGBColor(red: 0.050197707, green: 0.061357878, blue: 0.075845388))
    let aliases: [String: String] = [
        "paper": "color.named.white", "ink": "color.ramp.slate.950", "muted": "color.ramp.slate.700",
        "rule": "color.ramp.slate.200", "accent": "color.ramp.blue.600", "secondary": "color.ramp.teal.600",
        "positive": "color.ramp.green.700", "negative": "color.ramp.red.700", "warning": "color.ramp.amber.700",
        "missing": "color.ramp.gray.300",
    ]
    for (role, target) in aliases {
        #expect(theme.color(TokenPath("color.semantic.\(role)")) == theme.color(TokenPath(target)), "\(role)")
    }
    let code = try #require(theme.typography("typography.code"))
    #expect(code.fontSize == 14 && code.fontFamily == "Cascadia Mono")
}

@Test func everyResolvedColourIsTheCatalogueValue() throws {
    let theme = try StylesFoundation.resolve()
    let catalog = try ColorCatalog.bundled()
    for path in catalog.paths {
        #expect(theme.color(TokenPath(path)) == (try catalog.value(path).srgb), "\(path)")
    }
}

@Test func removingAReferencedColourFailsStrictResolution() throws {
    let catalog = try ColorCatalog.bundled()
    let reduced = try ColorCatalog(entries: catalog.entries.filter { $0.path != "color.ramp.slate.950" })
    #expect(throws: DesignTokenError.missingAlias("color.ramp.slate.950")) {
        try StylesFoundation.resolve(colors: reduced.dtcgData())
    }
}

@Test func theScaleWithoutColoursStillResolves75Tokens() throws {
    #expect(try DTCGResolver.foundation().resolveStrict().values.count == 75)
}

@Test func meshBackgroundComesFromTheStyleTheme() throws {
    let theme = try StylesFoundation.resolve()
    let mesh = try StylesFoundation.mesh("aurora", theme: theme)
    #expect(mesh.background.srgb == theme.color("color.semantic.paper"))
    #expect(mesh.previewColor(at: PaintPoint(x: 2, y: 2)) == RGBColor(red: 1, green: 1, blue: 1))
}
