// Union of visible pixels across frames for each Lottie file -> JSON {name:[x,y,w,h]} in comp units.
const puppeteer = require('puppeteer-core');
const fs = require('fs'), path = require('path');
(async () => {
  const files = process.argv.slice(2);
  const browser = await puppeteer.launch({ executablePath: '/usr/bin/google-chrome', args: ['--no-sandbox', '--disable-gpu'] });
  const page = await browser.newPage();
  const lib = fs.readFileSync(path.join(__dirname, 'node_modules/lottie-web/build/player/lottie.min.js'), 'utf8');
  const res = {};
  for (const f of files) {
    const d = JSON.parse(fs.readFileSync(f, 'utf8'));
    await page.setViewport({ width: d.w, height: d.h, deviceScaleFactor: 1 });
    await page.setContent(`<html><body style="margin:0"><div id="c" style="width:${d.w}px;height:${d.h}px"></div></body></html>`);
    await page.addScriptTag({ content: lib });
    await page.evaluate((s) => { window.anim = lottie.loadAnimation({ container: document.getElementById('c'), renderer: 'canvas', loop: false, autoplay: false, animationData: JSON.parse(s), rendererSettings: { clearCanvas: true } }); }, JSON.stringify(d));
    await new Promise(r => setTimeout(r, 500));
    const box = await page.evaluate(async (n) => {
      let x0 = 1e9, y0 = 1e9, x1 = -1, y1 = -1;
      const cv = document.querySelector('canvas');
      for (let k = 0; k < n; k++) {
        window.anim.goToAndStop(Math.floor(k * window.anim.totalFrames / n), true);
        await new Promise(r => setTimeout(r, 30));
        const ctx = cv.getContext('2d');
        const { width: W, height: H } = cv;
        const px = ctx.getImageData(0, 0, W, H).data;
        for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
          if (px[(y * W + x) * 4 + 3] > 10) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
        }
      }
      const s = cv.width / window.anim.animationData.w;
      return [x0 / s, y0 / s, (x1 - x0 + 1) / s, (y1 - y0 + 1) / s];
    }, 24);
    res[path.basename(f, '.json')] = box.map(v => Math.round(v * 10) / 10);
  }
  console.log(JSON.stringify(res));
  await browser.close();
})();
