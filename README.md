# Swift-Color

The colour logic of the Swift diagram family.

- **`ColorKit`**: colour spaces and conversion, palettes, semantic colour
  logic and the colour tables.
- **`Paint`**: gradients and fill patterns (SVG), everything a shape can be
  filled with beyond one colour. It builds on `ColorKit`.

Colour specimens (colour wheels, swatches, palette sheets) are an engine of
their own and live in
[Swift-Color-Graphics](https://github.com/ThorFuchs/Swift-Color-Graphics),
which depends on this package. The semantic colour roles
(`color.accent`, `color.surface`, …) live in
[Swift-DesignTokens](https://github.com/ThorFuchs/Swift-DesignTokens), which
refers to colours and patterns here.

## Place in the dependency graph

```
Swift-Fonts ─→ Swift-Typography ─┐
               Swift-Color ──────┴→ Swift-DesignTokens → Swift-DiagramKit → engines → Swift-Diagrams
```

Swift-Color depends on nothing.

## ColorKit

```swift
let accent = Color(hex: "#3366cc")!
accent.components(in: .oklch)            // [l, c, h]
let p3 = Color(.displayP3, 1, 0, 0)
try p3.encoded(in: .srgb)                // throws GamutError, never clamps silently
p3.mapped(into: .srgb, using: .reduceChroma)

try ColorGeneration.tints(accent, count: 5)
try ColorGeneration.triadic(accent)
try ColorGeneration.diverging(.srgb(0.8, 0.2, 0.1), center: .white, accent, count: 7)
ColorDifference.contrastRatio(accent, .white)

let ramp = try ColorGradient(stops: [.init(accent, at: 0), .init(.white, at: 1, opacity: 0)],
                             interpolation: .oklch(.shorter))
ramp.samples(count: 5)
```

- `Color` is one colorimetric value without alpha, stored as XYZ relative to
  D50 (Bradford adaptation). Opacity belongs to the paint.
- Spaces: sRGB, linear sRGB, Display P3 (+ linear), XYZ-D50, XYZ-D65, CIELAB,
  CIELCh, OKLab, OKLCh. Matrices are derived from the exact white points and
  primaries of CSS Color 4.
- Out-of-gamut colours are kept; encoding for a device fails until the colour
  is mapped explicitly (`clip` or CSS Color 4 chroma reduction).
- Generation profile `perceptual.v1`: tint, shade and neutral mixes in OKLab;
  hue rotation and harmonies in OKLCh; achromatic colours have no hue to rotate.
- Metrics: ΔE OK, CIEDE2000, WCAG 2 contrast. None changes `==`.
- `RGBColor` stays the sRGB codec with alpha for interchange.

The rules come from the colour specification in RHOE-Graphics (COL1 with
appendix C, Paint V1), re-implemented here; nothing of the Rhoe language is
carried over.

## Paint

`Paint` fills a shape with a colour, a gradient, a vendored pattern or a tile
pattern. `TileCatalog.bundled()` holds 58 opaque tile patterns in 14 families
(dots, stripes, grids, checks, weaves, masonry, curves, geometry, tessellation,
mosaic, rosette, interlace, truchet, frieze); `TilePattern.svgPattern(id:fill:)`
writes one as an SVG `<pattern>` with seamless edges.
