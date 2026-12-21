# Foundation catalogue: source, regeneration and drift

## What is bundled

| Resource | Content | Origin |
|---|---|---|
| `Sources/ColorKit/Resources/Catalog/foundation-colors.tokens.json` | 329 DTCG `color` tokens: `color.named` (149) and `color.ramp` (180) | groups `color.named` and `color.ramp` of `foundation.tokens.json`, order and values kept |
| `Sources/ColorKit/Resources/Catalog/palettes.json` | 10 palettes | verbatim |
| `Sources/Paint/Resources/Presets/gradients.tokens.json` | 12 DTCG `gradient` tokens | verbatim |
| `Sources/Paint/Resources/Presets/paint-presets.json` | 12 gradient presets, 4 mesh presets | `paint-presets.json` without `drawingStyles` |
| `Sources/ColorKit/Resources/Catalog/SOURCE.json` | donor repository, revision, input and output SHA-256 | written by the import script |
| `Sources/Paint/Resources/Patterns/*` | 58 tile patterns | unchanged since 0.1.0 (RHOE-Graphics, byte-identical to the Graphics-Design copy) |

Donor: [Swift-Graphics-Design at `f37d137`](https://github.com/ThorFuchs/Swift-Graphics-Design/tree/f37d13760d7980f4716add0dc89656b4e5244676/Sources/GraphicsDesign/Resources),
same owner, Apache-2.0. The donor files stay where they are; consumers of
Graphics-Design can move at their own pace.

Not taken over, because they belong to the style layer: the ten
`color.semantic.*` aliases, the 75 scale, font and typography tokens, the
three drawing styles (`precise`, `sketch-light`, `sketch-notebook`) and any
editor UI. Swift-Styles owns them.

## One source

The DTCG file is the source. `ColorCatalog` reads it into ordered entries
(path, colour space, components, alpha, alias target). `ColorCatalog.dtcgData()`
writes the model back in the canonical form (two-space indent, one value per
line, numbers in shortest round-trip form, final newline). The test
`projectionIsByteIdenticalToTheBundledResource` requires both to be equal, so
ColorKit and every DTCG consumer see the same values. `PaintPresets` does the
same for the gradient tokens.

## Regeneration

```sh
# from a Graphics-Design checkout (the pinned revision is read with git show)
python3 Scripts/import-foundation-colors.py --donor ../Swift-Graphics-Design

# from plain files fetched at the pinned revision
python3 Scripts/import-foundation-colors.py --donor-dir /tmp/donor
```

The script checks the SHA-256 of every input against `SOURCE.json`, rejects
duplicate keys, wrong component counts, values outside 0…1, aliases to
missing or aliased paths, and any count other than 149 + 180. It copies or
reduces JSON and never computes a colour. To move to a newer donor revision,
change `DONOR_REVISION` and the four input hashes in the script, run it,
review the diff and the test results, then update this file.

## Drift check

`--check` regenerates in memory and exits 1 if a committed file differs. CI
(`drift` job) fetches the four donor files from raw.githubusercontent.com at
the revision named in `SOURCE.json` and runs the check. Builds and lookups
never need the donor.

Inside Swift, `ColorCatalog.differences(from:)` compares two catalogues
exactly (every component bit) and reports missing, unexpected, changed and
reordered paths. The Swift-Styles client uses it against the original file.

## Reference fixtures

`Tests/PaintTests/Fixtures/graphics-design-reference.json` holds values
computed by running the donor code itself (`Fixtures/GraphicsDesignReference`,
pinned to `f37d137`): gradient ramps at 101 positions, spatial colours on a
frame, mesh previews on a 21 × 21 grid, four seeded meshes, and the channel of
all 58 tiles under four bindings at 200 points. Regenerate with

```sh
swift run --package-path Fixtures/GraphicsDesignReference generate-reference \
    > Tests/PaintTests/Fixtures/graphics-design-reference.json
```

(on Linux this needs `libharfbuzz-dev` for the donor's Typography dependency).
