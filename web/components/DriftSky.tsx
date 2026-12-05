"use client";
// Construct Design · drift (its landscape), as the background of Veya Health's hero: the same night the app's splash
// shows. Its motion is tuned by hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=drift
//
// Last night as a place, painted in code: a petrol sky with stars that twinkle and thin out towards morning, a
// shooting star every 11 s, a moon crossing on an arc, at the end the dawn colour coming up from the horizon and
// the sun rising behind the far range; three far ranges each paler than the one in front with mist at their feet,
// still water with glints under the moon, and the front ridge (the night's sleep: awake a peak, REM a shoulder,
// light sleep the hills with small pines, deep sleep the valleys where the water shows) with a lit crest.
//
// It drifts by itself towards morning at about 3 minutes of the night a second (the pace eases in), and at the end
// glides back to bedtime on a slow spring (stiffness 2.2, damping 3), as the app's splash does. The design's 393 ×
// 852 phone screen is kept as the HEIGHT: on a wide screen the landscape is simply wider (the ranges, the ridge and
// the stars run on, the moon and sun cross the whole width), so nothing is cropped or stretched. Background only:
// no orb, hours or glass bar. Reduced motion: still, at first light. Pauses off screen and in a hidden tab.

import { useEffect, useRef } from "react";

type Stage = "awake" | "rem" | "light" | "deep";
const NIGHT: [Stage, number][] = [
  ["awake", 9], ["light", 16], ["deep", 44], ["light", 12], ["rem", 11], ["light", 22], ["deep", 38], ["light", 14],
  ["rem", 19], ["awake", 4], ["light", 26], ["deep", 31], ["light", 18], ["rem", 27], ["light", 24], ["deep", 23],
  ["light", 15], ["rem", 31], ["awake", 5], ["light", 21], ["rem", 34], ["light", 17], ["awake", 3],
];
const LEVEL: Record<Stage, number> = { awake: 0.95, rem: 0.67, light: 0.43, deep: 0.05 };
const SEGS: { stage: Stage; t1: number }[] = [];
{
  let t = 0;
  for (const [stage, min] of NIGHT) {
    t += min;
    SEGS.push({ stage, t1: t });
  }
}
const TOTAL = SEGS[SEGS.length - 1].t1;
const segAt = (t: number) => SEGS.find((s) => t < s.t1) ?? SEGS[SEGS.length - 1];

const PAD = 400;
const STEP = 0.5;
const ALT = (() => {
  const n = Math.round((TOTAL + PAD * 2) / STEP) + 1;
  let a = new Float32Array(n);
  for (let i = 0; i < n; i++) {
    const t = -PAD + i * STEP;
    a[i] = t < 0 || t >= TOTAL ? 0.9 : LEVEL[segAt(t).stage];
  }
  for (let pass = 0; pass < 3; pass++) {
    const b = new Float32Array(n);
    const r = 5;
    for (let i = 0; i < n; i++) {
      let s = 0;
      for (let k = -r; k <= r; k++) s += a[Math.max(0, Math.min(n - 1, i + k))];
      b[i] = s / (r * 2 + 1);
    }
    a = b;
  }
  for (let i = 0; i < n; i++) {
    const t = -PAD + i * STEP;
    const rough = Math.sin(t * 0.83 + 1.1) * 0.5 + Math.sin(t * 0.31 + 4.2) * 0.35 + Math.sin(t * 1.9 + 0.3) * 0.15;
    a[i] += rough * (0.006 + 0.075 * Math.max(0, a[i] - 0.12));
  }
  return a;
})();
const altAt = (t: number) => {
  const f = Math.max(0, Math.min(ALT.length - 1.001, (t + PAD) / STEP));
  const i = Math.floor(f);
  return ALT[i] + (ALT[i + 1] - ALT[i]) * (f - i);
};
const PINES = (() => {
  let s = 7919;
  const r = () => ((s = (s * 48271) % 2147483647) / 2147483647);
  const out: { t: number; h: number }[] = [];
  for (let t = -PAD + 4; t < TOTAL + PAD - 4; t += 0.9 + r() * 2.6) {
    const a = altAt(t);
    const keep = r();
    if (a > 0.3 && a < 0.8 && keep < 0.62) out.push({ t, h: 5 + r() * r() * 11 });
  }
  return out;
})();

// The design's screen: its height is kept, its width follows the window.
const H = 852;
const PPM = 3.1;
const Y0 = 706;
const AMP = 196;
const WATER = Y0 - 0.2 * AMP;

type RGB = [number, number, number];
const GLOW: RGB = [255, 178, 122];
const mix = (a: RGB, b: RGB, k: number): RGB => [a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k];
const col = (c: RGB, a = 1) => `rgba(${c[0] | 0},${c[1] | 0},${c[2] | 0},${a})`;
const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));
const smooth = (a: number, b: number, v: number) => {
  const k = clamp((v - a) / (b - a), 0, 1);
  return k * k * (3 - 2 * k);
};

function skyAt(u: number, glow: RGB) {
  const keys: { u: number; top: RGB; mid: RGB; low: RGB }[] = [
    { u: 0, top: [3, 22, 32], mid: [8, 50, 64], low: [40, 112, 118] },
    { u: 0.4, top: [1, 11, 18], mid: [4, 32, 44], low: [22, 86, 98] },
    { u: 0.62, top: [4, 26, 38], mid: [16, 62, 78], low: [78, 128, 126] },
    { u: 0.8, top: [12, 46, 66], mid: mix([112, 100, 122], glow, 0.26), low: mix(glow, [236, 150, 112], 0.4) },
    { u: 1, top: [30, 76, 104], mid: mix([176, 126, 132], glow, 0.5), low: mix(glow, [255, 238, 196], 0.62) },
  ];
  let i = 0;
  while (i < keys.length - 2 && u > keys[i + 1].u) i++;
  const a = keys[i];
  const b = keys[i + 1];
  const k = clamp((u - a.u) / (b.u - a.u), 0, 1);
  return { top: mix(a.top, b.top, k), mid: mix(a.mid, b.mid, k), low: mix(a.low, b.low, k), night: 1 - smooth(0.62, 0.92, u), dawn: smooth(0.62, 1, u) };
}

const STARS = (() => {
  let s = 20261118;
  const r = () => ((s = (s * 48271) % 2147483647) / 2147483647);
  return Array.from({ length: 150 }, () => ({ x: r() * 470, y: r() * r() * 520, r: 0.35 + r() * r() * 1.25, ph: r() * 6.28, sp: 0.6 + r() * 1.8 }));
})();

const ridged = (x: number, f: number, p: number) => 1 - Math.abs(Math.sin(x * f + p));
const RANGES = [
  { base: 546, amp: 118, par: 0.1, k: 0.3, h: (x: number) => 0.56 * ridged(x, 0.0061, 0.9) + 0.3 * ridged(x, 0.0149, 2.2) + 0.14 * ridged(x, 0.041, 4) },
  { base: 572, amp: 88, par: 0.22, k: 0.52, h: (x: number) => 0.5 * ridged(x, 0.0083, 2.6) + 0.34 * ridged(x, 0.021, 0.4) + 0.16 * ridged(x, 0.057, 1.3) },
  { base: 604, amp: 62, par: 0.42, k: 0.74, h: (x: number) => 0.5 + 0.3 * Math.sin(x * 0.012 + 1.4) + 0.14 * Math.sin(x * 0.031 + 3) + 0.06 * Math.sin(x * 0.083) },
];

/** One frame of the night at minute c, on a screen W design units wide (and 852 tall). */
function paint(ctx: CanvasRenderingContext2D, W: number, c: number, time: number, still: boolean) {
  const glow = GLOW;
  const u = clamp(c / TOTAL, 0, 1);
  const sky = skyAt(u, glow);
  const dark: RGB = mix([2, 15, 21], [24, 26, 38], sky.dawn * 0.8);
  const px = W / 2;
  const pan = c * PPM;
  const sw = W / 393; // how much wider than the phone

  let g = ctx.createLinearGradient(0, 0, 0, 650);
  g.addColorStop(0, col(sky.top));
  g.addColorStop(0.5, col(sky.mid));
  g.addColorStop(1, col(sky.low));
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, W, H);

  if (sky.night > 0.02) {
    ctx.fillStyle = "#fff";
    const tiles = Math.ceil(W / 470) + 1;
    for (let tile = 0; tile < tiles; tile++) {
      for (const st of STARS) {
        const x = ((((st.x - pan * 0.035) % 470) + 470) % 470) - 30 + tile * 470;
        if (x > W + 4) continue;
        const tw = still ? 0.8 : 0.62 + 0.38 * Math.sin(time * st.sp + st.ph + tile);
        ctx.globalAlpha = sky.night * tw * (0.35 + 0.65 * (1 - st.y / 560));
        ctx.beginPath();
        ctx.arc(x, st.y + 8, st.r, 0, 6.2832);
        ctx.fill();
      }
    }
    const beat = time % 11;
    if (!still && beat < 0.8 && sky.night > 0.6) {
      const k = beat / 0.8;
      const seed = Math.floor(time / 11);
      const x0 = 60 + ((seed * 97) % Math.max(220, W - 200));
      const y0 = 90 + ((seed * 53) % 120);
      const sg = ctx.createLinearGradient(x0 + k * 130, y0 + k * 46, x0 + k * 130 - 70, y0 + k * 46 - 25);
      sg.addColorStop(0, "rgba(255,255,255,.9)");
      sg.addColorStop(1, "rgba(255,255,255,0)");
      ctx.globalAlpha = Math.sin(k * 3.1416) * sky.night;
      ctx.strokeStyle = sg;
      ctx.lineWidth = 1.3;
      ctx.beginPath();
      ctx.moveTo(x0 + k * 130, y0 + k * 46);
      ctx.lineTo(x0 + k * 130 - 70, y0 + k * 46 - 25);
      ctx.stroke();
    }
    ctx.globalAlpha = 1;
  }

  if (sky.dawn > 0.01) {
    const sxn = W * 0.743 - (u - 0.9) * 260 * sw;
    const far = RANGES[0];
    const crest = far.base - far.amp * far.h(sxn + pan * far.par + 900);
    const sun = ctx.createRadialGradient(sxn, crest, 0, sxn, crest, 330 * Math.min(2, sw));
    sun.addColorStop(0, col(mix(glow, [255, 244, 214], 0.6), 0.85 * sky.dawn));
    sun.addColorStop(0.35, col(glow, 0.36 * sky.dawn));
    sun.addColorStop(1, col(glow, 0));
    ctx.fillStyle = sun;
    ctx.fillRect(0, 200, W, 500);
    const rise = smooth(0.9, 1, u);
    if (rise > 0) {
      ctx.fillStyle = col([255, 247, 224], 0.95);
      ctx.beginPath();
      ctx.arc(sxn, crest + 26 - rise * 38, 21, 0, 6.2832);
      ctx.fill();
    }
  }

  const mx = (70 + u * 330) * sw;
  const my = 470 - Math.sin(Math.PI * clamp(u * 1.04, 0, 1)) * 112;
  const ma = 1 - sky.dawn * 0.75;
  ctx.save();
  ctx.globalCompositeOperation = "lighter";
  const halo = ctx.createRadialGradient(mx, my, 10, mx, my, 150);
  halo.addColorStop(0, col([150, 215, 215], 0.3 * ma));
  halo.addColorStop(0.3, col([90, 170, 180], 0.1 * ma));
  halo.addColorStop(1, col([60, 140, 160], 0));
  ctx.fillStyle = halo;
  ctx.fillRect(mx - 150, my - 150, 300, 300);
  ctx.restore();
  ctx.globalAlpha = ma;
  const disc = ctx.createRadialGradient(mx - 6, my - 7, 2, mx, my, 23);
  disc.addColorStop(0, "#fffdf4");
  disc.addColorStop(0.7, "#fbeed2");
  disc.addColorStop(1, "#ecd9b4");
  ctx.fillStyle = disc;
  ctx.beginPath();
  ctx.arc(mx, my, 22, 0, 6.2832);
  ctx.fill();
  ctx.fillStyle = "rgba(176,150,112,.2)";
  for (const [dx, dy, rr] of [[-7, -4, 5.5], [6, 7, 4], [6, -9, 2.6], [-3, 9, 2.2], [11, -1, 1.8]]) {
    ctx.beginPath();
    ctx.arc(mx + dx, my + dy, rr, 0, 6.2832);
    ctx.fill();
  }
  ctx.globalAlpha = 1;

  for (const r of RANGES) {
    const body = mix(sky.low, dark, r.k);
    g = ctx.createLinearGradient(0, r.base - r.amp, 0, r.base + 70);
    g.addColorStop(0, col(body));
    g.addColorStop(1, col(mix(body, sky.low, 0.42)));
    ctx.fillStyle = g;
    ctx.beginPath();
    ctx.moveTo(-4, H);
    for (let x = -4; x <= W + 4; x += 4) ctx.lineTo(x, r.base - r.amp * r.h(x + pan * r.par + 900));
    ctx.lineTo(W + 4, H);
    ctx.fill();
  }
  for (let i = 0; i < 3 * Math.ceil(sw); i++) {
    const span = 620 * Math.ceil(sw);
    const wx = ((((i * 190 + time * (5 + (i % 3) * 3) - pan * 0.3) % span) + span) % span) - 110;
    ctx.save();
    ctx.translate(wx, 618 + (i % 3) * 14);
    ctx.scale(5.5, 1);
    const m = ctx.createRadialGradient(0, 0, 0, 0, 0, 26);
    m.addColorStop(0, col(mix(sky.low, [255, 255, 255], 0.25), 0.13));
    m.addColorStop(1, col(sky.low, 0));
    ctx.fillStyle = m;
    ctx.fillRect(-26, -26, 52, 52);
    ctx.restore();
  }

  g = ctx.createLinearGradient(0, WATER, 0, WATER + 64);
  g.addColorStop(0, col(mix(sky.low, sky.mid, 0.15)));
  g.addColorStop(0.5, col(mix(sky.mid, dark, 0.3)));
  g.addColorStop(1, col(dark));
  ctx.fillStyle = g;
  ctx.fillRect(0, WATER, W, H - WATER);
  const lightX = sky.dawn > 0.5 ? W * 0.743 - (u - 0.9) * 260 * sw : mx;
  const lightC: RGB = sky.dawn > 0.5 ? mix(glow, [255, 244, 214], 0.5) : [255, 240, 208];
  for (let i = 0; i < 7; i++) {
    const y = WATER + 3 + i * 3.6;
    const w = 5 + i * 1.5 + (still ? 0 : Math.sin(time * 1.7 + i * 1.3) * 3);
    const x = lightX + (still ? 0 : Math.sin(time * 1.1 + i * 2.1) * (1.5 + i * 0.5));
    ctx.fillStyle = col(lightC, 0.34 * (1 - i / 8));
    ctx.beginPath();
    ctx.ellipse(x, y, w, 0.7, 0, 0, 6.2832);
    ctx.fill();
  }
  ctx.fillStyle = col(mix(sky.low, [255, 255, 255], 0.35), 0.5);
  ctx.fillRect(0, WATER, W, 0.8);

  const ridge = new Path2D();
  const line = new Path2D();
  ridge.moveTo(-6, H);
  for (let x = -6; x <= W + 6; x += 2) {
    const y = Y0 - altAt(c + (x - px) / PPM) * AMP;
    ridge.lineTo(x, y);
    if (x === -6) line.moveTo(x, y);
    else line.lineTo(x, y);
  }
  ridge.lineTo(W + 6, H);
  g = ctx.createLinearGradient(0, Y0 - AMP, 0, H);
  g.addColorStop(0, col(mix(dark, sky.low, 0.2)));
  g.addColorStop(0.5, col(mix(dark, sky.low, 0.05)));
  g.addColorStop(1, col(mix(dark, [0, 0, 0], 0.35)));
  ctx.fillStyle = col(mix(dark, sky.low, 0.2));
  ctx.beginPath();
  for (const p of PINES) {
    const x = px + (p.t - c) * PPM;
    if (x < -8 || x > W + 8) continue;
    const y = Y0 - altAt(p.t) * AMP + 1.5;
    ctx.moveTo(x - p.h * 0.3, y);
    ctx.lineTo(x, y - p.h);
    ctx.lineTo(x + p.h * 0.3, y);
  }
  ctx.fill();
  ctx.fillStyle = g;
  ctx.fill(ridge);
  ctx.strokeStyle = col(mix(sky.low, [255, 255, 255], 0.3), 0.36);
  ctx.lineWidth = 1;
  ctx.stroke(line);
}

/** How much faster than the app the site's night runs (15 minutes a second, the spring back too). */
const SPEED = 5;
/** The small motion (twinkle, water, shooting stars) runs faster too, but less, so it never jitters. */
const AMBIENT = 2;

/** The night as a full-bleed background. `start` is the minute of the night it opens on (350 = first colour). */
export default function DriftSky({ start = 60, className }: { start?: number; className?: string }) {
  const ref = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const canvas = ref.current;
    if (!canvas) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)");
    let c = reduced.matches ? 350 : start;
    let v = 0;
    let fly: number | null = null;
    let time = 0;
    let raf = 0;
    let last = 0;
    let onScreen = true;
    let size = { w: 0, h: 0, k: 1, dpr: 1 };

    const fit = () => {
      const r = canvas.getBoundingClientRect();
      const dpr = Math.min(2, window.devicePixelRatio || 1);
      // The design's height fills the box and the width follows it; on a very wide, short window it grows to keep
      // at most 1600 design units across (the top of the sky is then cropped).
      const k = Math.max(r.height / H, r.width / 1600, 0.0001);
      size = { w: r.width, h: r.height, k, dpr };
      canvas.width = Math.max(1, Math.round(r.width * dpr));
      canvas.height = Math.max(1, Math.round(r.height * dpr));
      draw();
    };
    const draw = () => {
      const { w, h, k, dpr } = size;
      if (!w || !h) return;
      ctx.setTransform(dpr * k, 0, 0, dpr * k, 0, dpr * (h - H * k));
      paint(ctx, w / k, c, time, reduced.matches);
    };
    const step = (now: number) => {
      raf = 0;
      const raw = Math.min(0.05, last ? (now - last) / 1000 : 0.016);
      const dt = raw * SPEED;
      last = now;
      time += raw * AMBIENT;
      if (fly !== null) {
        // Back to bedtime at the end of the night, on the design's slow glide (2.2, 3).
        v += ((fly - c) * 2.2 - v * 3) * dt;
        c += v * dt;
        if (Math.abs(fly - c) < 0.15 && Math.abs(v) < 0.6) {
          c = fly;
          v = 0;
          fly = null;
        }
      } else {
        v += (3 - v) * Math.min(1, dt * 1.4);
        if (c >= TOTAL - 1) fly = 0;
        c += v * dt;
      }
      draw();
      if (onScreen && !document.hidden && !reduced.matches) raf = requestAnimationFrame(step);
      else last = 0;
    };
    const kick = () => {
      if (reduced.matches) {
        c = 350;
        draw();
        return;
      }
      if (!raf && onScreen && !document.hidden) raf = requestAnimationFrame(step);
    };
    fit();
    const ro = new ResizeObserver(fit);
    ro.observe(canvas);
    const io = new IntersectionObserver(([e]) => {
      onScreen = e.isIntersecting;
      kick();
    });
    io.observe(canvas);
    document.addEventListener("visibilitychange", kick);
    reduced.addEventListener?.("change", kick);
    kick();
    return () => {
      cancelAnimationFrame(raf);
      ro.disconnect();
      io.disconnect();
      document.removeEventListener("visibilitychange", kick);
      reduced.removeEventListener?.("change", kick);
    };
  }, [start]);

  return <canvas ref={ref} className={className} aria-hidden="true" style={{ display: "block", width: "100%", height: "100%" }} />;
}
