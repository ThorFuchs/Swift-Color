// SPDX-License-Identifier: Apache-2.0
import Foundation

extension PaintCatalog {
    /// Bounded single-object GD-R1 selector format, not a general JSON/DTCG
    /// importer. Unknown fields and incompatible alternatives are rejected.
    /// For hostile input use a separately qualified parser/duplicate-key policy.
    public func resolve(selectorJSON data: Data) throws -> ResolvedPaintRequest {
        guard data.count <= 16_384 else { throw PaintError.invalidSelector("size") }
        let decoded: SelectorDocument
        do { decoded = try JSONDecoder().decode(SelectorDocument.self, from: data) }
        catch let e as PaintError { throw e }
        catch { throw PaintError.invalidSelector("malformed selector") }
        if case .tile(let binding) = decoded.request.paint {
            guard tilePresets.contains(where: { $0.id == binding.preset }) else {
                throw PaintError.unknownPreset("tile", binding.preset)
            }
        }
        return try resolve(decoded.request)
    }
}

private struct SelectorKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init?(intValue: Int) { return nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init(_ value: String) { stringValue = value }
}
private typealias Fields = KeyedDecodingContainer<SelectorKey>
private extension Fields {
    func exact(_ keys: Set<String>) throws {
        guard Set(allKeys.map(\.stringValue)) == keys else { throw PaintError.invalidSelector("fields") }
    }
    func read<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        try decode(type, forKey: SelectorKey(name))
    }
    func pair(_ name: String) throws -> [Double] {
        let v = try read([Double].self, name)
        guard v.count == 2, v.allSatisfy(\.isFinite) else { throw PaintError.invalidSelector(name) }
        return v
    }
    func colorPath(_ name: String) throws -> String {
        let s = try read(String.self, name)
        guard Self.validColorPath(s) else { throw PaintError.invalidSelector(name) }
        return s
    }
    static func validColorPath(_ s: String) -> Bool {
        let p = s.split(separator: ".", omittingEmptySubsequences: false)
        return p.count >= 3 && p[0] == "color" && ["named","ramp","semantic"].contains(String(p[1]))
            && p.dropFirst(2).allSatisfy { !$0.isEmpty && $0.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
            }}
    }
}

private struct SelectorDocument: Decodable {
    let request: PaintRequest
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: SelectorKey.self)
        try c.exact(["paint","drawingStyle","fallback","opacity"])
        guard let style = DrawingStyleID(rawValue: try c.read(String.self, "drawingStyle")),
              let fallback = PaintFallback(rawValue: try c.read(String.self, "fallback"))
        else { throw PaintError.invalidSelector("style/fallback") }
        let p = try c.nestedContainer(keyedBy: SelectorKey.self, forKey: SelectorKey("paint"))
        let kind = try p.read(String.self, "kind")
        let paint: PaintSelector
        switch kind {
        case "solid":
            try p.exact(["kind","color"])
            paint = .solid(color: try p.colorPath("color"))
        case "gradient", "mesh":
            try p.exact(["kind","preset"])
            let id = try p.read(String.self, "preset")
            paint = kind == "gradient" ? .gradient(preset: id) : .mesh(preset: id)
        case "tile":
            try p.exact(["kind","preset","channels","cellPx","anchorPx","phaseCycles","rotationDegrees"])
            let colors = try p.read([String].self, "channels")
            guard colors.count == 4, colors.allSatisfy(Fields.validColorPath)
            else { throw PaintError.invalidSelector("channels") }
            let size = try p.pair("cellPx"), anchor = try p.pair("anchorPx"), phase = try p.pair("phaseCycles")
            paint = .tile(TileBinding(preset: try p.read(String.self, "preset"), channels: colors,
                                      cellPx: .init(width: size[0], height: size[1]),
                                      anchorPx: .init(x: anchor[0], y: anchor[1]),
                                      phaseCycles: .init(x: phase[0], y: phase[1]),
                                      rotationDegrees: try p.read(Double.self, "rotationDegrees")))
        default: throw PaintError.invalidSelector("paint kind")
        }
        request = PaintRequest(paint: paint, drawingStyle: style, fallback: fallback,
                               opacity: try c.read(Double.self, "opacity"))
    }
}
