# Releases

Merging a change of `VERSION` to `main` tags the release (see
`.github/workflows/release.yml`).

## 0.2.1

- Paint: `TileFill(_:color:page:ground:cellWidth:)` gives a pattern the shades of
  one colour on a page, and `TilePattern.shapes(width:height:)` lists the shapes
  of one cell for renderers that draw patterns as vectors. `cellAspect` is the
  height of a cell of width 1.
- Additive only. Existing types, colours and tiles are unchanged.

## 0.2.0

- ColorKit: `ColorValue`, `ColorCatalog` (329 foundation colours, DTCG
  2025.10 read and write, diagnostics, `differences(from:)`), `PaletteCatalog`
  (10 palettes), DTCG colour-space names.
- Paint: `PaintPresets` (12 gradients, 4 meshes, seeded generation),
  `GradientPreset`, `MeshPreset`, `ResolvedMesh`, `PaintFrame`, `PaintPoint`,
  `PaintRaster`, `PaintTarget`, `PaintSupport`, `PaintRenderError`,
  SVG/CSS/SwiftUI adapters, `TileFill.fromCellPhase`, tile sampling and raster.
- Resources: see [Catalogue.md](Catalogue.md). Everything works offline.
- Clients, render check, reference fixtures, drift check, CI for Linux, macOS,
  iOS and visionOS builds.

### Compatibility

Additive only. Existing types and cases are unchanged; the 0.1.x tests pass
unchanged apart from one test that now names the Paint resource bundle
explicitly (the test target got its own fixtures). Swift-Styles `be20200`
builds and passes its suite against this version.

### Pinned versions

| What | Pin |
|---|---|
| Donor | Swift-Graphics-Design `f37d13760d7980f4716add0dc89656b4e5244676` |
| Integration | Swift-Styles `be202009989a5ca4c8ae974e9b7f58a606ff800d` |
| Toolchains | Swift 6.4.2 (Linux), Xcode 27.2 |
| Render check | Playwright 1.66.1, Chromium from it |

### Remaining dependencies

- Swift-Styles: adopt `ColorCatalog.bundledDTCGData()` as the colour source of
  `foundation(colors:)`, decide dark-mode ramp steps, optionally delegate
  `TilePlacement.fromRhoe` to `TileFill.fromCellPhase`.
- Swift-Graphics-Design consumers: move to the APIs in
  [Migration.md](Migration.md); the donor files stay until they have.
- Platform: a mesh interpolation profile and the palette colour-vision review.
