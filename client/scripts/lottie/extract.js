// Samples an animated SVG in Chrome: per element CTM, opacity and stroke-dashoffset
// at every frame, so the converter never has to re-implement CSS animation timing.
// usage: node extract.js <svg> <out.json> <fps> [maxSeconds]
const puppeteer = require('puppeteer-core');
const path = require('path');
const fs = require('fs');

(async () => {
  const [file, out, fpsArg, maxArg] = process.argv.slice(2);
  const fps = +fpsArg || 60;
  const maxSeconds = +maxArg || 12;
  const browser = await puppeteer.launch({
    executablePath: '/usr/bin/google-chrome',
    args: ['--no-sandbox', '--disable-gpu', '--allow-file-access-from-files'],
  });
  const page = await browser.newPage();
  await page.goto('file://' + path.resolve(file));
  const info = await page.evaluate(() => {
    const anims = document.getAnimations().map(a => {
      const t = a.effect.getTiming();
      return { name: a.animationName, duration: t.duration, delay: t.delay, iterations: t.iterations };
    });
    return { anims };
  });
  // Loop length: least common multiple of the infinite animation durations (10 ms grid).
  const gcd = (a, b) => (b ? gcd(b, a % b) : a);
  let L = 0, maxDur = 0, finiteEnd = 0;
  for (const a of info.anims) {
    const d = Math.round(a.duration / 10);
    if (!d) continue;
    maxDur = Math.max(maxDur, d);
    if (a.iterations === Infinity || a.iterations === null) L = L ? (L * d) / gcd(L, d) : d;
    else finiteEnd = Math.max(finiteEnd, Math.round((a.delay + a.duration * a.iterations) / 10));
  }
  if (!L) L = Math.max(maxDur, finiteEnd);
  let seconds = L / 100;
  if (seconds > maxSeconds) seconds = maxDur / 100; // fall back to the longest cycle
  const frames = Math.round(seconds * fps);
  const data = await page.evaluate((frames, fps) => {
    const root = document.documentElement;
    const all = [root, ...root.querySelectorAll('*')];
    const kinds = new Set(['svg', 'g', 'image', 'use', 'rect', 'circle', 'ellipse', 'path', 'line', 'polygon', 'polyline']);
    const idx = [];
    all.forEach((el, i) => { if (kinds.has(el.tagName)) idx.push(i); });
    const anims = document.getAnimations();
    anims.forEach(a => a.pause());
    const per = {};
    for (const i of idx) per[i] = { m: [], o: [], d: [] };
    for (let f = 0; f <= frames; f++) {
      const ms = (f / fps) * 1000;
      for (const a of anims) a.currentTime = ms;
      for (const i of idx) {
        const el = all[i];
        let m = null;
        try { const c = el.getCTM(); if (c) m = [c.a, c.b, c.c, c.d, c.e, c.f].map(v => +v.toFixed(5)); } catch (e) {}
        const cs = getComputedStyle(el);
        per[i].m.push(m);
        per[i].o.push(+(+cs.opacity).toFixed(4));
        per[i].d.push(parseFloat(cs.strokeDashoffset) || 0);
      }
    }
    const styles = {};
    for (const a of anims) a.currentTime = 0;
    for (const i of idx) {
      const cs = getComputedStyle(all[i]);
      styles[i] = { fill: cs.fill, stroke: cs.stroke, sw: parseFloat(cs.strokeWidth) || 0, lc: cs.strokeLinecap, lj: cs.strokeLinejoin,
        fo: +cs.fillOpacity, so: +cs.strokeOpacity, fr: cs.fillRule, da: cs.strokeDasharray, bm: cs.mixBlendMode,
        disp: cs.display, vis: cs.visibility, filter: cs.filter, mask: cs.mask || cs.webkitMask || '' };
    }
    return { count: all.length, per, styles };
  }, frames, fps);
  fs.writeFileSync(out, JSON.stringify({ fps, frames, seconds, anims: info.anims, ...data }));
  console.log(path.basename(file), 'seconds', seconds, 'frames', frames, 'anims', info.anims.length);
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
