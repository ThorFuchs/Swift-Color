# Discovery audit (December 2026)

Inputs read: Swift-Color `9d391b4` (0.1.1), Swift-Graphics-Design `f37d137`,
Swift-Styles `be20200`, issue #5.

## Inventory

| Capability | Swift-Color 0.1.1 | Swift-Graphics-Design f37d137 | Swift-Styles be20200 | 0.2.0 |
|---|---|---|---|---|
| Colour model, spaces, conversion | `Color` (XYZ-D50), 10 spaces | `SRGBColor` (sRGB only) | uses ColorKit | unchanged; `ColorValue` for authored values |
| Gamut mapping | clip, CSS Color 4 chroma reduction | none (rejects) | – | used by `ColorValue.rgbColor(mapping:)` |
| Generation, metrics | `ColorGeneration`, ΔE OK, CIEDE2000, WCAG | `derivations.fixture.json` (OKLab neutral mix, not compared) | – | unchanged |
| Named colours (149) | – | `foundation.tokens.json` | test fixture only | `ColorCatalog` |
| Ramps (180) | – | `foundation.tokens.json` | test fixture only | `ColorCatalog` |
| Semantic aliases (10) | – | `foundation.tokens.json` | `foundation-semantic-colors.json` | stay in Swift-Styles |
| DTCG colour I/O | – | read only (`DesignCatalog`) | strict resolver, sRGB only | `ColorCatalog(dtcg:)`, `dtcgData()` |
| Palettes (10) | – | `palettes.json`, `DesignCatalog.palette` | – | `PaletteCatalog` |
| 1-D gradient ramp | `ColorGradient` (4 spaces, 3 spreads) | `GradientPreset.sample` | – | both, bridged by `colorGradient` |
| Gradient presets (12) | – | `gradients.tokens.json`, `paint-presets.json` | – | `PaintPresets` |
| Radial, angular geometry | – (`Paint.linearGradient` by angle) | `GradientGeometry` + spatial sampler | – | `GradientPreset.Geometry` + sampler |
| Mesh presets (4), seeded | – | `MeshGrid`, `xorshift32-v1`, triangulated preview | – | `MeshPreset`, `MeshGeneration`, `ResolvedMesh` |
| Tile catalogue (58 / 14) | `TileCatalog` | byte-identical copy | uses Swift-Color | unchanged |
| Tile sampling | – (SVG only) | `ResolvedTilePaint.channel(at:)` | – | `TilePattern.channel(atX:y:fill:)` |
| Legacy cell phase | – | `TileBinding.phaseCycles` | `TilePlacement.fromRhoe` | `TileFill.fromCellPhase` |
| SVG output | tile `<pattern>` | `GraphicsDesignSVG` | Petrol SVG/CSS/Typst | + `<linearGradient>`, `<radialGradient>` |
| CSS output | – | – | own projector | `cssGradient()` |
| SwiftUI | – | `GraphicsDesignApple` | `DocumentStylesUI` | `swiftUIStyle`, `swiftUIMeshGradient` |
| Raster fallback | – | – | – | `PaintRaster` (PAM), supersampling |
| Drawing styles (3), sketch geometry | – | `paint-presets.json`, `SketchGeometry` | – | stay with the style layer |
| Paint request, fallback policy | – | `PaintRequest`, `PaintFallback` | `paintFallback` profile | stay with the style layer |

## Duplicates found

- Tile catalogue: Graphics-Design holds a byte-identical copy of the 58
  patterns (sha256 `ac2f0f4f…`, `78b18117…`) and its own `TilePreset` and
  `TileChannel` types. Swift-Color stays the single owner.
- `SRGBColor` (Graphics-Design) and `RGBColor` (Swift-Color) are the same sRGB
  value with alpha. `ColorValue` covers both and other colour spaces.
- Premultiplied sRGB ramp sampling exists in Graphics-Design
  (`GradientPreset.sample`) and in ColorKit (`ColorGradient` with `.srgb`).
  0.2.0 keeps the donor's sampler for exact equivalence and bridges to
  `ColorGradient`.
- The cell-phase conversion exists in Swift-Styles (`TilePlacement.fromRhoe`)
  and now in Swift-Color (`TileFill.fromCellPhase`); both give the same
  anchor.

## Gaps closed in 0.2.0

Concrete colour values and palettes, a DTCG projection from the same source,
gradient and mesh presets with radial, angular and mesh geometry, seeded mesh
generation, a portable sampler for all paints, legacy phase conversion, SVG,
CSS, SwiftUI and raster adapters with an explicit support table, a render
check in Chromium, reference fixtures from the donor code, the Swift-Styles
integration client and Linux, macOS and drift CI.

## Remaining gaps and decisions for others

- Mesh patch interpolation profile (`renderer-profile-pending`): needs a
  platform decision before meshes can be exact outside SwiftUI.
- Palette colour-vision qualification: status stays `candidate`.
- `derivations.fixture.json` (OKLab neutral mix r0) was not compared with
  `ColorGeneration.tints`; do it before declaring them the same algorithm.
- Swift-Styles' DTCG resolver rejects the `gradient` type; gradients reach it
  only as `Paint` values.
- Dark-mode ramp choices and the semantic layer are Swift-Styles decisions.
