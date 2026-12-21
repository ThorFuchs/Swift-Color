// SPDX-License-Identifier: Apache-2.0
import ColorKit
import DesignTokensCore
import Foundation
import Paint

/// The handoff between the colour provider and the style layer.
public enum StylesFoundation {
    /// The Swift-Color catalogue as the DTCG token source that Swift-Styles expects.
    public static func colorSource(_ data: Data? = nil) throws -> JSONValue {
        try JSONValue(data: data ?? ColorCatalog.bundledDTCGData())
    }

    /// The foundation resolver of Swift-Styles with the Swift-Color catalogue: 75 scale tokens,
    /// 10 semantic aliases and 329 concrete colours, resolved strictly.
    public static func resolve(colors data: Data? = nil) throws -> PortableTheme {
        try DTCGResolver.foundation(colors: colorSource(data)).resolveStrict()
    }

    /// A token document as one set of a DTCG 2025.10 resolver document, resolved strictly. Used
    /// to resolve the original Graphics-Design file the same way.
    public static func resolveSingleSource(_ data: Data) throws -> PortableTheme {
        let resolver = JSONValue.object([
            "version": .string("2025.10"),
            "sets": .object(["original": .object(["sources": .array([try JSONValue(data: data)])])]),
            "resolutionOrder": .array([.object(["$ref": .string("#/sets/original")])]),
        ])
        return try DTCGResolver(document: resolver).resolveStrict()
    }

    /// A mesh preset whose semantic background is taken from the resolved style theme.
    public static func mesh(_ id: String, theme: PortableTheme) throws -> ResolvedMesh {
        let preset = try PaintPresets.bundled().mesh(id)
        guard let paper = theme.color(TokenPath(preset.backgroundPath)) else {
            throw PaintPresetError.unresolvedReference(preset.backgroundPath)
        }
        return try preset.resolved(in: ColorCatalog.bundled(), background: ColorValue(paper))
    }
}
