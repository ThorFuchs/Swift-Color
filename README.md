# Swift-Color

The colour library of the Swift platform: colour spaces and operations, the
foundation colour catalogue, palettes, gradients, mesh gradients, fill patterns
and resolved paint for every renderer.

- **`ColorKit`**: colour spaces and conversion, gamut mapping, generation,
  metrics, the foundation catalogue (`ColorCatalog`, 329 DTCG paths) and the
  palettes (`PaletteCatalog`, 10 palettes).
- **`Paint`**: what a shape is filled with beyond one colour: gradient and
  mesh presets (`PaintPresets`, 12 + 4), 58 tile patterns (`TileCatalog`), a
  portable sampler and adapters for SVG, CSS, SwiftUI and raster output. It
  builds on `ColorKit`.

Swift-Color depends on nothing. Everything is bundled and works offline.

Colour specimens (colour wheels, swatches, palette sheets) are an engine of
their own in
[Swift-Color-Graphics](https://github.com/ThorFuchs/Swift-Color-Graphics).
Semantic roles (`color.semantic.*`, `color.accent`, …), light and dark modes,
token resolution and document styles belong to
[Swift-Styles](https://github.com/ThorFuchs/Swift-Styles), which reads the
catalogue below.

```
Swift-Color ─→ Swift-Styles (DTCGResolver.foundation(colors:)) ─→ documents, diagrams, apps
```

## Install

```swift
.package(url: "https://github.com/ThorFuchs/Swift-Color.git", from: "0.2.1"),
// products: "ColorKit", "Paint"
```

Swift 6.0 or later (tested with 6.4 on Linux and Xcode 27.2), macOS 15,
iOS 18, visionOS 2, Linux.

## Foundation colours and DTCG

```swift
import ColorKit

let catalog = try ColorCatalog.bundled()          // 149 named + 180 ramp paths, in source order
try catalog.value("color.ramp.slate.950")         // ColorValue: srgb, [0.050197707, …], alpha 1
try catalog.named("RebeccaPurple").hex()          // "#663399"
try catalog.color("color.ramp.blue.base")         // alias → color.ramp.blue.500, as a ColorKit Color

let bytes = try ColorCatalog.bundledDTCGData()    // DTCG 2025.10 resource, UTF-8, root "color"
catalog.dtcgData() == bytes                       // the projection is byte-identical
```

- One source: `Sources/ColorKit/Resources/Catalog/foundation-colors.tokens.json`.
  ColorKit reads it; `dtcgData()` writes the model back in the same canonical
  form, and a test checks that both are byte-identical. There is no second
  colour table.
- `ColorValue` keeps the authored colour space, every component bit and the
  alpha. `ColorValue.color` gives the ColorKit `Color`; `ColorValue.srgb` gives
  the exact `RGBColor`; other spaces convert only with an explicit
  `GamutMapping`.
- Paths are the original ones: `color.named.<css-name>` (148 CSS Color 4
  keywords plus `transparent`, alpha 0) and `color.ramp.<hue>.<step>` for 15
  hues × `50 … 950` plus `base`, an alias to `500`. Equal values keep distinct
  paths (`aqua`, `cyan`).
- `ColorCatalog(dtcg:groups:)` reads any DTCG colour document, or only some
  groups of a mixed token file. Duplicate keys, wrong component counts,
  out-of-range values, unsupported colour spaces, missing alias targets and
  cycles are reported with the token path.
  `differences(from:)` lists missing, unexpected, changed and reordered paths.
- With Swift-Styles:
  `DTCGResolver.foundation(colors: JSONValue(data: ColorCatalog.bundledDTCGData())).resolveStrict()`
  resolves all 414 original foundation paths (see `Clients/3-StylesFoundation`).

Source, licence and regeneration: [Docs/Catalogue.md](Docs/Catalogue.md).

## Palettes

```swift
let palettes = try PaletteCatalog.bundled()
let editorial = try palettes.palette("categorical.editorial")
try editorial.values(count: 3, in: catalog)        // the first three members
try palettes.palette("sequential.blue").memberPaths(count: 3)   // throws .overflow
```

Ten palettes keep their ids, kinds, member order and metadata
(`centerIndex`, `direction`, `wrap`, `quantitativeDefault`,
`adjacencyAlgorithm`). Only categorical palettes may be truncated; any other
count, and any count above the member count, is an overflow error. The set's
status stays `candidate-not-color-vision-qualified`.

## ColorKit

```swift
let accent = Color(hex: "#3366cc")!
accent.components(in: .oklch)            // [l, c, h]
let p3 = Color(.displayP3, 1, 0, 0)
try p3.encoded(in: .srgb)                // throws GamutError, never clamps silently
p3.mapped(into: .srgb, using: .reduceChroma)

try ColorGeneration.tints(accent, count: 5)
try ColorGeneration.triadic(accent)
ColorDifference.contrastRatio(accent, .white)

let ramp = try ColorGradient(stops: [.init(accent, at: 0), .init(.white, at: 1, opacity: 0)],
                             interpolation: .oklch(.shorter))
ramp.samples(count: 5)
```

- `Color` is one colorimetric value without alpha, stored as XYZ relative to
  D50 (Bradford adaptation). Opacity belongs to the paint.
- Spaces: sRGB, linear sRGB, Display P3 (+ linear), XYZ-D50, XYZ-D65, CIELAB,
  CIELCh, OKLab, OKLCh. Matrices are derived from the exact white points and
  primaries of CSS Color 4. All but linear Display P3 are DTCG colour spaces.
- Out-of-gamut colours are kept; encoding for a device fails until the colour
  is mapped explicitly (`clip` or CSS Color 4 chroma reduction).
- Generation profile `perceptual.v1`: tint, shade and neutral mixes in OKLab;
  hue rotation and harmonies in OKLCh.
- Metrics: ΔE OK, CIEDE2000, WCAG 2 contrast. None changes `==`.

## Paint

```swift
import Paint

let presets = try PaintPresets.bundled()
let ocean = try presets.gradient("ocean")
ocean.sample(at: 0.25)                                 // premultiplied encoded sRGB
ocean.color(atX: 40, y: 10, in: PaintFrame(width: 120, height: 80))
try ocean.svgGradient(id: "ocean")                     // <linearGradient …>
try ocean.cssGradient()                                // linear-gradient(to bottom right, …)

let paper = try catalog.named("white")                 // the style layer resolves color.semantic.paper
let mesh = try presets.mesh("aurora").resolved(in: catalog, background: paper)
mesh.previewColor(at: PaintPoint(x: 0.3, y: 0.6))
try mesh.raster(width: 240, height: 160, supersampling: 4)   // bounded fallback

let tiles = try TileCatalog.bundled()                  // 58 patterns, 14 families
let pattern = try tiles.pattern("interlace.hexWeave")
let fill = TileFill(pattern: pattern.id, colors: [.background: .white, .primary: .black], cellWidth: 16)
try pattern.svgPattern(id: "fill-1", fill: fill)
pattern.channel(atX: 10, y: 3, fill: fill)
// One colour per category: shades of it, in the proportions of the pattern.
let tinted = TileFill(pattern, color: RGBColor(hex: "#0088FF")!, page: RGBColor(hex: "#FFFFFF")!)
pattern.shapes(width: tinted.cellWidth, height: tinted.cellHeight)  // for renderers without SVG
```

- **Gradients**: 12 presets (10 linear, 1 radial, 1 angular), stops with
  position and alpha as authored, `pad` spread, interpolation in encoded sRGB
  with premultiplied alpha. Geometry lives in the shape's normalized box
  (y down; angular 0° points right, clockwise). `colorGradient` bridges to
  ColorKit's `ColorGradient`. `gradientTokenData()` reproduces the DTCG
  `gradient` tokens byte for byte.
- **Meshes**: 4 presets of 3×3 control points; `seeded-studio` is generated
  from seed 1729 with `xorshift32-v1` and checked on load. `seededMesh(seed:…)`
  makes more. Mesh backgrounds name `color.semantic.paper`; Swift-Color leaves
  that role to the style layer and asks for the value.
- **Tiles**: 58 opaque patterns with stable ids `TIL-0001…TIL-0058` and keys.
  Swift-Color's convention: the phase moves the pattern origin along the page
  axes, then the cell rotates around it. `TileFill.fromCellPhase(…)` converts
  the cell-phase convention of RHOE-Graphics and Swift-Graphics-Design at the
  import boundary.
- **Targets**: `support(on:)` states for every preset and target whether it is
  exact, approximate (with the reason) or unsupported (with the fallback).

| | SVG | CSS | SwiftUI | Raster |
|---|---|---|---|---|
| Linear gradient | exact | exact (full axis or diagonal) | exact | exact |
| Radial gradient | exact | exact | exact | exact |
| Angular gradient | raster fallback | exact on squares | exact on squares | exact |
| Mesh gradient | raster fallback | raster fallback | `MeshGradient` (renderer's patch profile) | triangulated preview |
| Tile pattern | `<pattern>`, seamless | via SVG | via SVG or raster | exact |

Exactness is checked in Chromium by `Scripts/render-check.cjs` (255 cases,
see [Docs/Rendering.md](Docs/Rendering.md)).

The legacy `Paint` enum (`color`, `linearGradient`, `pattern`, `tile`) is
unchanged.

## Clients

| Client | Shows |
|---|---|
| `Clients/1-ColorKit` | catalogue, palettes, existing ColorKit API, writing the DTCG resource |
| `Clients/2-Paint` | a specimen SVG and CSS of every preset and tile, inputs for the render check |
| `Clients/3-StylesFoundation` | the catalogue in Swift-Styles' `DTCGResolver.foundation(colors:)`: 414 paths |

```sh
swift test
swift run --package-path Clients/1-ColorKit colorkit-consumer
swift run -c release --package-path Clients/2-Paint paint-consumer /tmp/paint
node Scripts/render-check.cjs /tmp/paint/render-check     # needs playwright
swift test --package-path Clients/3-StylesFoundation
python3 Scripts/import-foundation-colors.py --donor ../Swift-Graphics-Design --check
```

## Documentation

- [Docs/Catalogue.md](Docs/Catalogue.md): source, regeneration, drift check, licence
- [Docs/Rendering.md](Docs/Rendering.md): sampling rules, tolerances, render check, open gaps
- [Docs/Migration.md](Docs/Migration.md): moving from Swift-Graphics-Design and inside Swift-Styles
- [Docs/Audit.md](Docs/Audit.md): what existed where before 0.2.0
- [Docs/Release.md](Docs/Release.md): release contents and remaining dependencies

The colour rules come from the colour specification in RHOE-Graphics (COL1
with appendix C, Paint V1), re-implemented here.
