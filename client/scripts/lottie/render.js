// Renders an animated SVG (via its CSS animations) or a Lottie JSON (via lottie-web)
// at given times, for side-by-side checks.
// usage: node render.js svg <file> <outPrefix> <w> <h> t1,t2,...
//        node render.js lottie <file> <outPrefix> <w> <h> t1,t2,...
const puppeteer = require('puppeteer-core');
const path = require('path');
const fs = require('fs');

(async () => {
  const [mode, file, out, w, h, times] = process.argv.slice(2);
  const W = +w, H = +h, T = times.split(',').map(Number);
  const browser = await puppeteer.launch({
    executablePath: '/usr/bin/google-chrome',
    args: ['--no-sandbox', '--disable-gpu', '--allow-file-access-from-files'],
  });
  const page = await browser.newPage();
  await page.setViewport({ width: W, height: H, deviceScaleFactor: 2 });
  if (mode === 'svg') {
    await page.goto('file://' + path.resolve(file));
    await page.waitForFunction(() => document.getAnimations().length >= 0);
    for (const [ti, t] of T.entries()) {
      await page.evaluate((ms) => {
        for (const a of document.getAnimations()) { a.pause(); a.currentTime = ms; }
      }, t * 1000);
      await new Promise(r => setTimeout(r, 60));
      await page.screenshot({ path: `${out}_${ti}.png`, clip: { x: 0, y: 0, width: W, height: H }, omitBackground: true });
    }
  } else {
    const lib = fs.readFileSync(path.join(__dirname, 'node_modules/lottie-web/build/player/lottie.min.js'), 'utf8');
    const data = fs.readFileSync(file, 'utf8');
    await page.setContent(`<html><body style="margin:0;background:transparent"><div id="c" style="width:${W}px;height:${H}px"></div></body></html>`);
    await page.addScriptTag({ content: lib });
    await page.evaluate((d) => {
      window.anim = lottie.loadAnimation({ container: document.getElementById('c'), renderer: 'svg', loop: false, autoplay: false, animationData: JSON.parse(d) });
    }, data);
    await new Promise(r => setTimeout(r, 400));
    for (const [ti, t] of T.entries()) {
      await page.evaluate((ms) => window.anim.goToAndStop(ms, false), t * 1000);
      await new Promise(r => setTimeout(r, 80));
      await page.screenshot({ path: `${out}_${ti}.png`, clip: { x: 0, y: 0, width: W, height: H }, omitBackground: true });
    }
  }
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
