#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Regenerates the Swift-Color catalogue resources from the pinned Swift-Graphics-Design input.

The bundled resources are the single source for ColorKit, Paint and the DTCG projection. This
script only copies or reduces the donor files; it never recomputes a colour.

    # write the resources from a donor checkout (any branch; the pinned revision is read with git)
    python3 Scripts/import-foundation-colors.py --donor ../Swift-Graphics-Design

    # drift check (CI): regenerate in memory, compare with the committed bytes, exit 1 on a difference
    python3 Scripts/import-foundation-colors.py --donor-dir /tmp/donor --check

`--donor-dir` reads plain files (for example fetched from raw.githubusercontent.com at the pinned
revision) instead of a git checkout. Their SHA-256 must match SOURCE.json.
"""
import argparse
import hashlib
import json
import math
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DONOR_REPO = "https://github.com/ThorFuchs/Swift-Graphics-Design"
DONOR_REVISION = "f37d13760d7980f4716add0dc89656b4e5244676"
DONOR_DIR = "Sources/GraphicsDesign/Resources"
CATALOG = ROOT / "Sources/ColorKit/Resources/Catalog"
PRESETS = ROOT / "Sources/Paint/Resources/Presets"
DONOR_SHA256 = {
    "foundation.tokens.json": "99e74b4ab692b0eec9507e01972fd7c878f9db9f17743753f597572471aa1970",
    "palettes.json": "11916a47f35b503350fe7190f0c829bcae2c8e7d418afffd65d73ffa3c42ccef",
    "gradients.tokens.json": "feb22e2d524b0c634a84d9b5fe9355a53b466625362330887ff7d4afdf594889",
    "paint-presets.json": "853ebd048d98afaf736ab354445d9d1e96fc840d4260e0f897adf91cf526a9e5",
}


class Diagnostic(Exception):
    pass


def no_duplicates(pairs):
    seen = {}
    for key, value in pairs:
        if key in seen:
            raise Diagnostic(f"duplicate key {key!r}")
        seen[key] = value
    return seen


def dumps(value):
    # The donor files are `json.dumps(indent=2)` plus a final newline; keep that form.
    return json.dumps(value, indent=2, ensure_ascii=False) + "\n"


def read_donor(args, name):
    if args.donor_dir:
        data = (Path(args.donor_dir) / name).read_bytes()
    else:
        data = subprocess.run(["git", "-C", args.donor, "show", f"{DONOR_REVISION}:{DONOR_DIR}/{name}"],
                              check=True, capture_output=True).stdout
    digest = hashlib.sha256(data).hexdigest()
    if digest != DONOR_SHA256[name]:
        raise Diagnostic(f"{name}: sha256 {digest} is not the pinned input {DONOR_SHA256[name]}")
    return data


def check_color(path, token):
    if set(token) != {"$type", "$value"} or token["$type"] != "color":
        raise Diagnostic(f"{path}: a colour token has exactly $type \"color\" and $value")
    value = token["$value"]
    if isinstance(value, str):
        if not (value.startswith("{color.") and value.endswith("}")):
            raise Diagnostic(f"{path}: alias {value!r} must reference a colour path")
        return value[1:-1]
    if set(value) != {"colorSpace", "components", "alpha"} or value["colorSpace"] != "srgb":
        raise Diagnostic(f"{path}: expected colorSpace srgb, three components and alpha")
    numbers = value["components"] + [value["alpha"]]
    if len(value["components"]) != 3 or not all(
            isinstance(n, (int, float)) and not isinstance(n, bool) and math.isfinite(n) and 0 <= n <= 1
            for n in numbers):
        raise Diagnostic(f"{path}: components and alpha must be finite numbers in 0…1")
    return None


def colors(foundation):
    color = foundation.get("color", {})
    out = {"color": {"named": color.get("named"), "ramp": color.get("ramp")}}
    if out["color"]["named"] is None or out["color"]["ramp"] is None:
        raise Diagnostic("color.named and color.ramp are required")
    paths, aliases = {}, {}
    for name, token in out["color"]["named"].items():
        paths[f"color.named.{name}"] = token
    for hue, steps in out["color"]["ramp"].items():
        for step, token in steps.items():
            paths[f"color.ramp.{hue}.{step}"] = token
    for path, token in paths.items():
        target = check_color(path, token)
        if target:
            aliases[path] = target
    for path, target in aliases.items():
        if target not in paths or target in aliases:
            raise Diagnostic(f"{path}: alias target {target} is missing or not a literal")
    named = sum(1 for p in paths if p.startswith("color.named."))
    if (named, len(paths) - named) != (149, 180):
        raise Diagnostic(f"expected 149 named and 180 ramp paths, found {named} and {len(paths) - named}")
    return out


def presets(manifest):
    if set(manifest) != {"version", "status", "gradientTokenDocument", "gradientPresets", "meshPresets", "drawingStyles"}:
        raise Diagnostic("paint-presets.json: unexpected top-level members")
    # Drawing style recipes are a style-layer concern and stay with the donor and Swift-Styles.
    return {k: v for k, v in manifest.items() if k != "drawingStyles"}


def outputs(args):
    load = lambda name: json.loads(read_donor(args, name), object_pairs_hook=no_duplicates)
    palettes = read_donor(args, "palettes.json")
    gradients = read_donor(args, "gradients.tokens.json")
    result = {
        CATALOG / "foundation-colors.tokens.json": dumps(colors(load("foundation.tokens.json"))).encode(),
        CATALOG / "palettes.json": palettes,
        PRESETS / "gradients.tokens.json": gradients,
        PRESETS / "paint-presets.json": dumps(presets(load("paint-presets.json"))).encode(),
    }
    source = {
        "repository": DONOR_REPO,
        "revision": DONOR_REVISION,
        "directory": DONOR_DIR,
        "inputs": DONOR_SHA256,
        "outputs": {str(p.relative_to(ROOT)): hashlib.sha256(b).hexdigest() for p, b in sorted(result.items())},
        "transform": {
            "foundation-colors.tokens.json": "color.named and color.ramp of foundation.tokens.json, order kept",
            "palettes.json": "verbatim",
            "gradients.tokens.json": "verbatim",
            "paint-presets.json": "paint-presets.json without drawingStyles (style layer)",
        },
        "license": "Apache-2.0, same owner as the donor",
    }
    result[CATALOG / "SOURCE.json"] = dumps(source).encode()
    return result


def main():
    parser = argparse.ArgumentParser()
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--donor", help="Swift-Graphics-Design git checkout")
    group.add_argument("--donor-dir", help="directory with the four donor files at the pinned revision")
    parser.add_argument("--check", action="store_true", help="compare instead of writing")
    args = parser.parse_args()
    try:
        files = outputs(args)
    except (Diagnostic, json.JSONDecodeError, subprocess.CalledProcessError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    drift = []
    for path, data in files.items():
        if args.check:
            if not path.exists() or path.read_bytes() != data:
                drift.append(str(path.relative_to(ROOT)))
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
    if drift:
        print("drift: " + ", ".join(drift) + " — run the script without --check and review the diff", file=sys.stderr)
        return 1
    print(("unchanged: " if args.check else "wrote: ") + ", ".join(str(p.relative_to(ROOT)) for p in files))
    return 0


if __name__ == "__main__":
    sys.exit(main())
