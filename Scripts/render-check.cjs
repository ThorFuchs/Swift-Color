// SPDX-License-Identifier: Apache-2.0
// Compares the SVG and CSS output of Paint, drawn by Chromium, with the portable sampler.
//   swift run --package-path Clients/2-Paint paint-consumer /tmp/paint
//   node Scripts/render-check.cjs /tmp/paint/render-check
// A case passes when at least `minMatch` of all pixels and `minInterior` (default 99.9 %) of the
// pixels away from colour edges differ by at most `tolerance` (of 255) in every channel. Writes report.json next to the inputs; exit 1 if a case fails.
const { chromium } = require('playwright');
const { readFileSync, writeFileSync } = require('node:fs');
const { join, resolve } = require('node:path');

(async () => {

const dir = resolve(process.argv[2] ?? '.');
const cases = JSON.parse(readFileSync(join(dir, 'cases.json'), 'utf8'));
function pam(file) {
  const buf = readFileSync(file);
  const end = buf.indexOf('ENDHDR\n') + 7;
  const head = buf.subarray(0, end).toString();
  return { width: +/WIDTH (\d+)/.exec(head)[1], height: +/HEIGHT (\d+)/.exec(head)[1], data: buf.subarray(end) };
}
const browser = await chromium.launch();
const page = await browser.newPage({ deviceScaleFactor: 1 });
await page.goto('file://' + join(dir, 'index.html'));
const results = [];
for (const c of cases) {
  const ref = pam(join(dir, c.id + '.pam'));
  const pixels = await page.evaluate(async ({ id, w, h }) => {
    const el = document.getElementById(id);
    const svg = el.querySelector('svg');
    const canvas = document.createElement('canvas');
    canvas.width = w; canvas.height = h;
    const ctx = canvas.getContext('2d');
    if (svg) {
      const img = new Image();
      img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(new XMLSerializer().serializeToString(svg));
      await img.decode();
      ctx.drawImage(img, 0, 0);
    } else {
      return null;
    }
    return Array.from(ctx.getImageData(0, 0, w, h).data);
  }, { id: c.id, w: ref.width, h: ref.height });
  let data = pixels;
  if (!data) {
    const shot = await page.locator('#' + c.id).screenshot({ type: 'png' });
    data = await page.evaluate(async (b64) => {
      const img = new Image(); img.src = 'data:image/png;base64,' + b64; await img.decode();
      const canvas = document.createElement('canvas'); canvas.width = img.width; canvas.height = img.height;
      const ctx = canvas.getContext('2d'); ctx.drawImage(img, 0, 0);
      return Array.from(ctx.getImageData(0, 0, img.width, img.height).data);
    }, shot.toString('base64'));
  }
  // Pixels next to a colour edge of the reference (3×3 neighbourhood) are anti-aliased
  // differently by every renderer; they are counted apart. Geometry errors (wrong offset,
  // rotation or seam) move whole shapes and show up in the interior.
  const W = ref.width, H = ref.height, n = W * H;
  const at = (img, x, y, k) => img[(y * W + x) * 4 + k];
  let ok = 0, interior = 0, interiorOk = 0, worst = 0;
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    const i = y * W + x;
    let d = 0;
    for (let k = 0; k < 4; k++) d = Math.max(d, Math.abs(data[i * 4 + k] - ref.data[i * 4 + k]));
    worst = Math.max(worst, d);
    if (d <= c.tolerance) ok++;
    let edge = false;
    for (let dy = -1; dy <= 1 && !edge; dy++) for (let dx = -1; dx <= 1 && !edge; dx++) {
      const xx = x + dx, yy = y + dy;
      if (xx < 0 || yy < 0 || xx >= W || yy >= H) continue;
      for (let k = 0; k < 4; k++) if (Math.abs(at(ref.data, xx, yy, k) - at(ref.data, x, y, k)) > 8) { edge = true; break; }
    }
    if (!edge) { interior++; if (d <= c.tolerance) interiorOk++; }
  }
  const interiorMatch = interior ? interiorOk / interior : 1;
  results.push({ id: c.id, match: ok / n, interiorMatch, worst,
                 pass: ok / n >= c.minMatch && interiorMatch >= (c.minInterior ?? 0.999) });
  if (process.env.RENDER_CHECK_DUMP && !results[results.length - 1].pass) {
    const head = `P7\nWIDTH ${ref.width}\nHEIGHT ${ref.height}\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n`;
    writeFileSync(join(dir, c.id + '.chromium.pam'), Buffer.concat([Buffer.from(head), Buffer.from(data)]));
  }
}
await browser.close();
writeFileSync(join(dir, 'report.json'), JSON.stringify(results, null, 2) + '\n');
const failed = results.filter((r) => !r.pass);
const groups = {};
for (const r of results) {
  const g = r.id.startsWith('tile-') ? 'tile-' + r.id.split('-').pop() : r.id.split('-')[0];
  groups[g] ??= { n: 0, min: 1, interior: 1 };
  groups[g].n++; groups[g].min = Math.min(groups[g].min, r.match);
  groups[g].interior = Math.min(groups[g].interior, r.interiorMatch);
}
for (const [g, v] of Object.entries(groups)) {
  console.log(`${g}: ${v.n} cases, lowest match ${(v.min * 100).toFixed(2)}% (away from edges ${(v.interior * 100).toFixed(2)}%)`);
}
for (const r of failed) {
  console.log(`FAIL ${r.id}: ${(r.match * 100).toFixed(2)}% within tolerance, ${(r.interiorMatch * 100).toFixed(2)}% away from edges, worst ${r.worst}`);
}
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length ? 1 : 0);
})();
