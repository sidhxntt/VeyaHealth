"use client";
// Construct Design · tonic's tiles, as the Veya Health app draws them (Views/Mind/ToolTiles.swift: Mind's tools and the
// Personal Challenges chooser). Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=tonic
//
// One tile: a ground of living colour (a flat gradient and three soft lobes drifting on their own clocks of 9, 11 and
// 13 s, under film grain and a hairline), the name over its line top left, a big number, the words along the bottom,
// and one drawing that moves: two waves, bubbles, a waveform, a ring with a breathing bead, a row of dots, a slider.
// Drawn in Tonic's 182 × 218 tile and scaled to the card, as the app does. It moves only while on screen; reduced
// motion holds it still.

import { useEffect, useRef, type CSSProperties } from "react";

export type Lobe = { color: string; core: number; box: [number, number, number, number] };
export type TonicGround = { colors: string[]; from: [number, number]; to: [number, number]; lobes: Lobe[] };
export type Drawing = "wave" | "bubbles" | "bars" | "ring" | "dots" | "slider";

/** A lobe as the app writes it: colour, its opacity, the solid core, its box in the 182 × 218 tile. */
export const lobe = (hex: string, opacity: number, core: number, x: number, y: number, w: number, h: number): Lobe => ({
  color: rgba(hex, opacity),
  core,
  box: [x, y, w, h],
});

function rgba(hex: string, a = 1) {
  const n = parseInt(hex.replace("#", ""), 16);
  return `rgba(${(n >> 16) & 255},${(n >> 8) & 255},${n & 255},${a})`;
}

/* lobes drift between two places, easing in and out, back and forth on clocks of 9, 11 and 13 s */
const DRIFTS: { from: [number, number, number]; to: [number, number, number]; period: number }[] = [
  { from: [-10, 6, 1], to: [14, -10, 1.12], period: 9 },
  { from: [8, -8, 1.08], to: [-12, 12, 0.94], period: 11 },
  { from: [0, 10, 0.96], to: [6, -14, 1.1], period: 13 },
];
const ease = (t: number, period: number) => {
  const u = (t / period) % 2;
  return (1 - Math.cos(Math.PI * (u < 1 ? u : 2 - u))) / 2;
};

/* film grain: fixed specks, half light and half dark, in a 300 × 380 field (made once) */
function specks(seed: number) {
  let s = BigInt(seed);
  const out: [number, number][] = [];
  const next = () => {
    s = (s * 6364136223846793005n + 1442695040888963407n) & 0xffffffffffffffffn;
    return Number(s >> 33n) / 2147483648;
  };
  for (let i = 0; i < 2600; i++) out.push([next() * 300, next() * 380]);
  return out;
}
let GRAIN: { light: [number, number][]; dark: [number, number][] } | null = null;

const HOMES: [number, number, number, number][] = [
  [78, 104, 7.5, 0.3], [96, 118, 9, 1.9], [112, 100, 5, 3.1], [70, 126, 4.5, 4.4], [104, 138, 6.5, 5.2],
  [124, 124, 4, 0.9], [86, 146, 3.5, 2.6], [58, 108, 3, 3.8], [132, 144, 3, 1.2], [118, 84, 3.5, 5.7],
  [66, 150, 2.5, 2.2], [140, 106, 2.5, 4.9], [92, 86, 2.5, 0.6],
];

function paintGround(g: CanvasRenderingContext2D, w: number, h: number, k: number, t: number, ground: TonicGround) {
  const grad = g.createLinearGradient(ground.from[0] * w, ground.from[1] * h, ground.to[0] * w, ground.to[1] * h);
  ground.colors.forEach((c, i) => grad.addColorStop(ground.colors.length === 1 ? 0 : i / (ground.colors.length - 1), c));
  g.fillStyle = grad;
  g.fillRect(0, 0, w, h);
  const dy = (h - 218 * k) / 2;
  ground.lobes.forEach((lb, i) => {
    const d = DRIFTS[i % 3];
    const e = ease(t, d.period);
    const ox = d.from[0] + (d.to[0] - d.from[0]) * e;
    const oy = d.from[1] + (d.to[1] - d.from[1]) * e;
    const sc = d.from[2] + (d.to[2] - d.from[2]) * e;
    const [bx, by, bw, bh] = lb.box;
    g.save();
    g.translate((bx + bw / 2 + ox) * k, (by + bh / 2 + oy) * k + dy);
    g.scale((bw / 2) * k * sc, (bh / 2) * k * sc);
    const r = g.createRadialGradient(0, 0, 0, 0, 0, 1);
    r.addColorStop(0, lb.color);
    r.addColorStop(lb.core, lb.color);
    r.addColorStop(1, lb.color.replace(/,[\d.]+\)$/, ",0)"));
    g.fillStyle = r;
    g.beginPath();
    g.arc(0, 0, 1, 0, Math.PI * 2);
    g.fill();
    g.restore();
  });
  GRAIN ??= { light: specks(7), dark: specks(19) };
  g.save();
  g.globalCompositeOperation = "overlay";
  g.globalAlpha = 0.34;
  const sx = w / 300, sy = h / 380;
  g.fillStyle = "rgba(255,255,255,.5)";
  for (const [x, y] of GRAIN.light) g.fillRect(x * sx, y * sy, sx, sy);
  g.fillStyle = "rgba(0,0,0,.5)";
  for (const [x, y] of GRAIN.dark) g.fillRect(x * sx, y * sy, sx, sy);
  g.restore();
}

/* the drawings, in the 182 × 218 tile */
function wave(g: CanvasRenderingContext2D, t: number) {
  const W = 158, mid = 28, ph = 0.9 + t * 1.05;
  const env = (x: number) => Math.min(1, 0.22 + (x / W) * 1.25);
  const a = (x: number) => Math.sin((x / W) * Math.PI * 2.7 - ph) * 12 * env(x);
  const b = (x: number) => Math.sin((x / W) * Math.PI * 2.7 - ph + Math.PI * 0.84) * 9 * env(x);
  g.save();
  g.translate(12, 118);
  const fade = (c: string, alpha: number) => {
    const lg = g.createLinearGradient(0, 0, W, 0);
    lg.addColorStop(0, rgba(c, 0));
    lg.addColorStop(0.22, rgba(c, alpha));
    return lg;
  };
  const trace = (f: (x: number) => number) => {
    g.beginPath();
    for (let x = 0; x <= W; x += 3) (x === 0 ? g.moveTo : g.lineTo).call(g, x, mid + f(x));
  };
  g.lineCap = "round";
  g.lineJoin = "round";
  g.beginPath();
  g.moveTo(0, mid);
  g.lineTo(W, mid);
  g.strokeStyle = fade("#ffffff", 0.7);
  g.lineWidth = 1;
  g.stroke();
  trace(b);
  g.strokeStyle = fade("#fbffd6", 0.6);
  g.stroke();
  trace(a);
  g.strokeStyle = fade("#fbffd6", 1);
  g.lineWidth = 1.4;
  g.stroke();
  const mx = W * 0.72, my = mid + a(mx) - 3;
  g.beginPath();
  g.moveTo(mx - 4.5, my - 7.5);
  g.lineTo(mx + 4.5, my - 7.5);
  g.lineTo(mx, my);
  g.closePath();
  g.fillStyle = "#fff";
  g.fill();
  g.restore();
}

function bubbles(g: CanvasRenderingContext2D, t: number) {
  g.beginPath();
  g.moveTo(16, 118);
  g.lineTo(166, 118);
  g.moveTo(91, 62);
  g.lineTo(91, 174);
  g.strokeStyle = "rgba(255,255,255,.2)";
  g.lineWidth = 1;
  g.stroke();
  for (const [hx, hy, r, ph] of HOMES) {
    const x = hx + Math.sin(t * 0.7 + ph) * 4.5;
    const y = hy + Math.cos(t * 0.55 + ph * 1.7) * 4.5;
    const rr = r * (1 + 0.14 * Math.sin(t * 1.3 + ph));
    g.save();
    g.globalAlpha = r < 3 ? 0.55 : 1;
    const halo = g.createRadialGradient(x, y, rr * 0.6, x, y, rr + 3);
    halo.addColorStop(0, "rgba(63,168,255,.35)");
    halo.addColorStop(1, "rgba(63,168,255,0)");
    g.fillStyle = halo;
    g.beginPath();
    g.arc(x, y, rr + 3, 0, Math.PI * 2);
    g.fill();
    const body = g.createRadialGradient(x - rr * 0.28, y - rr * 0.4, 0, x - rr * 0.28, y - rr * 0.4, rr * 1.2);
    body.addColorStop(0, "#a6d6ff"); // the blue mixed 55% with white
    body.addColorStop(0.55, "#3fa8ff");
    body.addColorStop(1, "#3084d9"); // mixed 24% with deep blue
    g.fillStyle = body;
    g.beginPath();
    g.arc(x, y, rr, 0, Math.PI * 2);
    g.fill();
    g.restore();
  }
}

function bars(g: CanvasRenderingContext2D, t: number) {
  const count = 25;
  const total = count * 1.5 + (count - 1) * 3.5;
  let x = (182 - total) / 2;
  for (let i = 0; i < count; i++) {
    const h = 5 + 34 * Math.exp(-Math.pow(i - 12, 2) / 26);
    const d = 0.5 + ((i * 37) % 11) * 0.06;
    const delay = -((i * 53) % 17) * 0.09;
    const u = ((((t - delay) / d) % 2) + 2) % 2;
    const e = (1 - Math.cos(Math.PI * (u < 1 ? u : 2 - u))) / 2;
    const hh = h * (0.38 + 0.62 * e);
    g.fillStyle = Math.abs(i - 12) < 3 ? "#ffc46b" : "rgba(255,255,255,.5)";
    g.beginPath();
    g.roundRect(x, 150 - hh / 2, 1.5, hh, 0.75);
    g.fill();
    x += 5;
  }
}

function ring(g: CanvasRenderingContext2D, t: number, value: number) {
  const cx = 91, cy = 116, r = 44;
  g.beginPath();
  g.arc(cx, cy, r, 0, Math.PI * 2);
  g.strokeStyle = "rgba(255,255,255,.3)";
  g.lineWidth = 1;
  g.stroke();
  const share = Math.max(0, Math.min(1, value));
  const end = (-90 + 360 * share) * (Math.PI / 180);
  if (share > 0.006) {
    g.beginPath();
    g.arc(cx, cy, r, -Math.PI / 2, end);
    g.strokeStyle = "#fff";
    g.lineWidth = 2.25;
    g.lineCap = "round";
    g.stroke();
  }
  const bx = cx + Math.cos(end) * r, by = cy + Math.sin(end) * r;
  const e = ease(t, 2.4);
  const halo = 9 * (0.72 + 0.46 * e);
  const dot = (rad: number, a: number) => {
    g.beginPath();
    g.arc(bx, by, rad, 0, Math.PI * 2);
    g.fillStyle = rgba("#e9f78a", a);
    g.fill();
  };
  dot(halo, 0.2 - 0.12 * e);
  dot(5.5, 0.3);
  dot(3, 1);
}

function dots(g: CanvasRenderingContext2D, value: number) {
  const lit = Math.round(value * 7);
  for (let i = 0; i < 7; i++) {
    const x = 14 + i * (154 / 6);
    const on = i < lit;
    g.beginPath();
    g.arc(x, 150, on ? 4 : 2, 0, Math.PI * 2);
    g.fillStyle = on ? "#fff" : "rgba(255,255,255,.5)";
    g.fill();
  }
}

function slider(g: CanvasRenderingContext2D, value: number) {
  const v = Math.max(0, Math.min(1, value));
  const x0 = 12, x1 = 170, y = 150;
  g.fillStyle = "rgba(255,255,255,.22)";
  g.beginPath();
  g.roundRect(x0, y, x1 - x0, 3, 1.5);
  g.fill();
  const w = (x1 - x0) * v;
  if (w > 1) {
    const lg = g.createLinearGradient(x0, y, x0 + w, y);
    lg.addColorStop(0, "rgba(255,255,255,0)");
    lg.addColorStop(0.7, "#ffe2c4");
    lg.addColorStop(1, "#fff");
    g.fillStyle = lg;
    g.beginPath();
    g.roundRect(x0, y, w, 3, 1.5);
    g.fill();
  }
  const tx = x0 + w;
  g.beginPath();
  g.moveTo(tx, y + 7.6);
  g.lineTo(tx + 5.2, y + 15.4);
  g.lineTo(tx - 5.2, y + 15.4);
  g.closePath();
  g.fillStyle = "#fff";
  g.fill();
}

type Props = {
  title: string;
  line: string;
  number?: string;
  unit?: string;
  /** the words along the bottom; two make the ends */
  words: string[];
  drawing: Drawing;
  ground: TonicGround;
  /** 0 to 1: the ring's share, the slider's value, or how many of seven dots are lit (× 7) */
  value?: number;
  /** only words, in the middle of the tile: the title and this text (no drawing, number or labels) */
  center?: string;
  /** moves only when true (in a deck, only the front card moves, as in the app) */
  live?: boolean;
  className?: string;
  style?: CSSProperties;
};

export default function Tonic({ title, line, number = "", unit = "", words, drawing, ground, value = 0, center, live = true, className, style }: Props) {
  const box = useRef<HTMLDivElement>(null);
  const cv = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const el = box.current;
    const c = cv.current;
    const g = c?.getContext("2d");
    if (!el || !c || !g) return;
    const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    let raf = 0;
    let on = false;
    let w = 0, h = 0, dpr = 1;
    const paint = (t: number) => {
      if (!w || !h) return;
      const k = w / 182;
      g.setTransform(dpr, 0, 0, dpr, 0, 0);
      g.clearRect(0, 0, w, h);
      paintGround(g, w, h, k, t, ground);
      if (center !== undefined) return; // words only: the ground, no drawing
      g.save();
      g.translate(0, (h - 218 * k) / 2);
      g.scale(k, k);
      if (drawing === "wave") wave(g, t);
      else if (drawing === "bubbles") bubbles(g, t);
      else if (drawing === "bars") bars(g, t);
      else if (drawing === "ring") ring(g, t, value);
      else if (drawing === "dots") dots(g, value);
      else slider(g, value);
      g.restore();
    };
    const frame = (ms: number) => {
      paint(ms / 1000);
      raf = on ? requestAnimationFrame(frame) : 0;
    };
    const fit = () => {
      const r = el.getBoundingClientRect();
      dpr = Math.min(2, window.devicePixelRatio || 1);
      w = r.width;
      h = r.height;
      // a card taller than the tile's 182 × 218: the drawing and the number sit in its middle, as in the app
      el.style.setProperty("--dy", `${Math.max(0, (h - (218 * w) / 182) / 2).toFixed(1)}px`);
      c.width = Math.max(1, Math.round(w * dpr));
      c.height = Math.max(1, Math.round(h * dpr));
      paint(still ? 0 : performance.now() / 1000);
    };
    fit();
    const ro = new ResizeObserver(fit);
    ro.observe(el);
    const io = new IntersectionObserver(([e]) => {
      on = e.isIntersecting && !still && live;
      if (on && !raf) raf = requestAnimationFrame(frame);
    });
    io.observe(el);
    return () => {
      cancelAnimationFrame(raf);
      ro.disconnect();
      io.disconnect();
    };
  }, [drawing, ground, value, live, center]);

  return (
    <div ref={box} className={`tnc${className ? " " + className : ""}`} style={style}>
      <style>{css}</style>
      <canvas ref={cv} className="tnc-cv" aria-hidden="true" />
      {center !== undefined ? (
        <div className="tnc-center">
          <b>{title}</b>
          <p>{center}</p>
        </div>
      ) : (
      <>
      <div className="tnc-top">
        <b>{title}</b>
        <span>{line}</span>
      </div>
      {number && (
        <p className="tnc-num" data-d={drawing} aria-hidden="true">
          {number}
          {unit && <small>{unit}</small>}
        </p>
      )}
      <p className="tnc-words" aria-hidden="true">
        {words.map((x) => (
          <span key={x}>{x}</span>
        ))}
      </p>
      </>
      )}
    </div>
  );
}

/* sizes follow the tile's width (182 design units across), as the app scales its tile to the card */
const css = `
/* the app's 28pt corner on a card about 340pt wide (a percentage of its own width and height, so it scales with it) */
.tnc{position:relative;container-type:inline-size;aspect-ratio:182/218;width:100%;border-radius:8.2% / 6.9%;overflow:hidden;color:#fff;isolation:isolate}
.tnc::after{content:"";position:absolute;inset:0;border-radius:inherit;pointer-events:none;
  box-shadow:inset 0 0 0 1px rgba(255,255,255,.1);
  background:linear-gradient(180deg,rgba(255,255,255,.16),rgba(255,255,255,0) 4%) top/100% 1px no-repeat}
.tnc-cv{position:absolute;inset:0;width:100%;height:100%;display:block}
.tnc-top{position:absolute;left:calc(13/182*100cqw);right:calc(13/182*100cqw);top:calc(12/182*100cqw);display:flex;flex-direction:column;gap:1px}
.tnc-top b{font-size:5.9cqw;font-weight:600;letter-spacing:-.02em;line-height:1.2}
.tnc-top span{font-size:4.6cqw;font-weight:500;opacity:.56;line-height:1.3}
.tnc-num{position:absolute;left:0;right:0;top:calc(62/182*100cqw + var(--dy,0px));margin:0;text-align:center;font-size:18.6cqw;font-weight:500;letter-spacing:-.04em;line-height:1;font-variant-numeric:tabular-nums}
.tnc-num[data-d="ring"]{top:calc(96/182*100cqw + var(--dy,0px))}
.tnc-num[data-d="dots"],.tnc-num[data-d="slider"]{top:calc(70/182*100cqw + var(--dy,0px))}
.tnc-num small{font-size:4cqw;font-weight:500;letter-spacing:0;opacity:.7;margin-left:3px}
.tnc-center{position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:4.4cqw;padding:0 11cqw;text-align:center}
.tnc-center b{font-size:9.4cqw;font-weight:600;letter-spacing:-.03em;line-height:1.08;text-wrap:balance}
.tnc-center p{margin:0;font-size:4.9cqw;font-weight:500;line-height:1.45;opacity:.78;text-wrap:pretty}
.tnc-words{position:absolute;left:calc(13/182*100cqw);right:calc(13/182*100cqw);bottom:calc(12/182*100cqw);margin:0;display:flex;justify-content:space-between;gap:8px;font-size:4cqw;font-weight:500;opacity:.6}
`;
