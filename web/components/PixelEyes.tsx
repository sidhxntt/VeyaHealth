"use client";
// Construct Design · pixel-eyes, as the app has it (Design/PixelEyes.swift), for the web. Leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=pixel-eyes
//
// A field of 14 × 10 squares with a pair of eyes set in lit ones: Veya Health's little face, beside the wordmark as
// on the splash. They blink (every 3.4 s) and wander (a step every 1.3 s). Press and hold and they become a level
// meter, as if you were talking to it; let go and it squints for a moment (0.62 s, the squint sliding side to
// side), then answers with small eyes and a mouth that moves (1.7 s). Each square switches by itself; a change of
// shape runs through the field in a quick stagger (9 ms a column, 5.4 ms a row). A square's colour changes over
// 80 ms (linear) and a lit one swells to 103% over 180 ms (cubic-bezier(.3,1.35,.45,1)). Left alone it listens
// and answers by itself every few seconds, and stops for six seconds after a touch.
// The app's version: only the lit squares show, in My Health's purple, no glow. Reduced motion: still eyes;
// a hold shows one still meter, the answer one still face; it doesn't listen by itself.

import { useEffect, useRef } from "react";

const COLS = 14;
const ROWS = 10;
const COUNT = COLS * ROWS;
type Mode = "idle" | "listen" | "think" | "speak";

const EYE = [6, 15, 15, 15, 15, 6];
const EYE_SMALL = [6, 15, 15, 6];
const WANDER: [number, number][] = [[0, 0], [1, 0], [0, 0], [-1, 0], [0, 0], [0, -1], [1, -1], [0, 0], [-1, 1], [0, 0]];

const put = (bm: Uint8Array, c: number, r: number) => {
  if (c >= 0 && c < COLS && r >= 0 && r < ROWS) bm[r * COLS + c] = 1;
};

/** open: 3 = the whole eye, 2 and 1 = closing, 0 = a line. */
function drawEyes(bm: Uint8Array, dx: number, dy: number, open: number) {
  const from = open === 3 ? 0 : open === 2 ? 1 : open === 1 ? 2 : 3;
  const to = open === 3 ? 5 : open === 2 ? 4 : 3;
  for (const ox of [2, 8]) {
    for (let r = from; r <= to; r++) {
      const mask = open === 3 ? EYE[r] : 15;
      for (let c = 0; c < 4; c++) if (mask & (8 >> c)) put(bm, ox + c + dx, 2 + r + dy);
    }
  }
}

function drawMeter(bm: Uint8Array, t: number) {
  for (let c = 0; c < COLS; c++) {
    const env = Math.pow(Math.sin((Math.PI * (c + 0.5)) / COLS), 0.7);
    const lv = Math.abs(Math.sin(t * 0.011 + c * 0.9) * Math.sin(t * 0.0047 + c * 2.3));
    const h = Math.max(1, Math.round(env * (1.2 + 7 * lv)));
    const top = 5 - Math.ceil(h / 2);
    for (let k = 0; k < h; k++) put(bm, c, top + k);
  }
}

function drawSpeak(bm: Uint8Array, t: number) {
  for (const ox of [2, 8]) {
    EYE_SMALL.forEach((mask, r) => {
      for (let c = 0; c < 4; c++) if (mask & (8 >> c)) put(bm, ox + c, 1 + r);
    });
  }
  const envelope = [0.5, 0.85, 1, 1, 0.85, 0.5];
  for (let i = 0; i < 6; i++) {
    const lv = Math.abs(Math.sin(t * 0.012 + i * 1.7) * Math.sin(t * 0.0043 + i));
    const h = Math.max(1, Math.round(envelope[i] * (1 + 2.4 * lv)));
    const top = 7 - Math.floor(h / 2);
    for (let k = 0; k < h; k++) put(bm, 4 + i, top + k);
  }
}

/** cubic-bezier(.3, 1.35, .45, 1) at x. */
function bezier(x: number) {
  const at = (t: number, a: number, b: number) => {
    const u = 1 - t;
    return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t;
  };
  let lo = 0;
  let hi = 1;
  for (let i = 0; i < 16; i++) {
    const mid = (lo + hi) / 2;
    if (at(mid, 0.3, 0.45) < x) lo = mid;
    else hi = mid;
  }
  return at((lo + hi) / 2, 1.35, 1);
}

type Props = {
  /** The lit squares: My Health's purple. */
  accent?: string;
  /** How often it listens by itself; 0 = never. */
  pace?: number;
  className?: string;
};

export default function PixelEyes({ accent = "#A792EF", pace = 1, className }: Props) {
  const ref = useRef<HTMLCanvasElement>(null);
  const api = useRef<{ down: () => void; up: () => void } | null>(null);

  useEffect(() => {
    const canvas = ref.current;
    const ctx = canvas?.getContext("2d");
    if (!canvas || !ctx) return;
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const now = () => performance.now();

    let mode: Mode = "idle";
    const idle = new Uint8Array(COUNT);
    drawEyes(idle, 0, 0, 3);
    const lit = Array.from(idle, (v) => v === 1);
    const switchedAt = new Array<number>(COUNT).fill(-10_000);
    const planned = Uint8Array.from(idle);
    const due = new Array<number>(COUNT).fill(-1);
    let lastSwitch = -10_000;
    let lastPlan = 0;
    let t0 = -1;
    let since = 0;
    let lastMode: Mode = "idle";
    let lastCheck = 0;
    let holding = false;
    let quiet = 0;
    let nextAt = now() + 4200;
    let timers: number[] = [];
    let raf = 0;
    let onScreen = true;
    let dirty = true;
    let cell = 4;
    let dpr = 1;

    const fit = () => {
      const r = canvas.getBoundingClientRect();
      dpr = Math.min(3, window.devicePixelRatio || 1);
      // The box is 14 squares and 13 gaps (a gap is 11% of a square) across.
      cell = r.width / (COLS + 0.11 * (COLS - 1));
      canvas.width = Math.max(1, Math.round(r.width * dpr));
      canvas.height = Math.max(1, Math.round(r.height * dpr));
      dirty = true;
      paint();
    };

    const paint = () => {
      const t = now();
      const gap = cell * 0.11;
      const radius = cell * 0.22;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, canvas.width, canvas.height);
      for (let i = 0; i < COUNT; i++) {
        const age = t - switchedAt[i];
        if (!lit[i] && age >= 200) continue;
        const p = Math.min(1, Math.max(0, age / 80));
        const q = bezier(Math.min(1, Math.max(0, age / 180)));
        const litness = lit[i] ? p : 1 - p;
        const scale = lit[i] ? 1 + 0.03 * q : 1.03 - 0.03 * q;
        const x = (i % COLS) * (cell + gap) + (cell * (1 - scale)) / 2;
        const y = Math.floor(i / COLS) * (cell + gap) + (cell * (1 - scale)) / 2;
        const s = cell * scale;
        ctx.save();
        ctx.beginPath();
        ctx.roundRect(x, y, s, s, radius * scale);
        ctx.globalAlpha = litness;
        ctx.fillStyle = accent;
        ctx.fill();
        ctx.clip();
        // A soft top light and a darker bottom line, as the design's lit square.
        ctx.fillStyle = "rgba(255,255,255,.34)";
        ctx.fillRect(x, y, s, Math.max(0.5, cell * 0.12));
        ctx.fillStyle = "rgba(0,0,0,.12)";
        ctx.fillRect(x, y + s - Math.max(0.5, cell * 0.12), s, Math.max(0.5, cell * 0.12));
        ctx.restore();
      }
    };

    const plan = (t: number) => {
      if (t0 < 0) {
        t0 = t;
        since = t;
      }
      const sweep = mode !== lastMode;
      if (sweep) since = t;
      lastMode = mode;
      const bm = new Uint8Array(COUNT);
      if (mode === "listen") drawMeter(bm, t);
      else if (mode === "speak") drawSpeak(bm, t);
      else if (mode === "think") {
        const dx = [-1, 0, 1, 0][Math.floor((t - since) / 170) % 4];
        for (const ox of [2, 8]) for (let c = 0; c < 4; c++) for (let r = 0; r < 2; r++) put(bm, ox + c + dx, 4 + r);
      } else {
        const [wx, wy] = WANDER[Math.floor((t - t0) / 1300) % WANDER.length];
        const b = (t - t0 + 1700) % 3400;
        const open = b < 270 ? [2, 1, 0, 0, 1, 2][Math.floor(b / 45)] : 3;
        drawEyes(bm, wx, wy, open);
      }
      for (let i = 0; i < COUNT; i++) {
        if (bm[i] === planned[i]) continue;
        planned[i] = bm[i];
        due[i] = sweep ? t + ((i % COLS) + Math.floor(i / COLS) * 0.6) * 9 : t;
      }
    };

    const still = () => {
      const bm = new Uint8Array(COUNT);
      if (mode === "listen") drawMeter(bm, 1234);
      else if (mode === "speak") drawSpeak(bm, 700);
      else if (mode === "think") drawEyes(bm, 0, 0, 1);
      else drawEyes(bm, 0, 0, 3);
      for (let i = 0; i < COUNT; i++) {
        lit[i] = bm[i] === 1;
        switchedAt[i] = -10_000;
      }
      paint();
    };

    const setMode = (m: Mode) => {
      mode = m;
      if (reduced) still();
    };
    const later = (ms: number, f: () => void) => {
      timers.push(window.setTimeout(f, ms));
    };
    const answer = () => {
      setMode("think");
      later(620, () => {
        setMode("speak");
        later(1700, () => {
          setMode("idle");
          nextAt = now() + 3600 / Math.max(0.4, pace > 0 ? pace : 1);
        });
      });
    };

    const step = () => {
      raf = 0;
      const t = now();
      let changed = false;
      for (let i = 0; i < COUNT; i++) {
        if (due[i] < 0 || t < due[i]) continue;
        due[i] = -1;
        const on = planned[i] === 1;
        if (lit[i] !== on) {
          lit[i] = on;
          switchedAt[i] = t;
          lastSwitch = t;
          changed = true;
        }
      }
      // Left alone, it listens and answers by itself (checked every 250 ms).
      if (t - lastCheck >= 250) {
        lastCheck = t;
        if (pace > 0 && !holding && mode === "idle" && t >= quiet && t >= nextAt) {
          setMode("listen");
          later(1500, answer);
        }
      }
      if (t - lastPlan >= 33) {
        lastPlan = t;
        plan(t);
      }
      if (changed || dirty || t - lastSwitch < 200) {
        dirty = false;
        paint();
      }
      if (onScreen && !document.hidden) raf = requestAnimationFrame(step);
    };
    const kick = () => {
      if (reduced) return;
      if (!raf && onScreen && !document.hidden) raf = requestAnimationFrame(step);
    };

    api.current = {
      down: () => {
        if (holding) return;
        holding = true;
        quiet = now() + 6000;
        timers.forEach(clearTimeout);
        timers = [];
        setMode("listen");
      },
      up: () => {
        if (!holding) return;
        holding = false;
        quiet = now() + 6000;
        answer();
      },
    };

    fit();
    if (reduced) still();
    const ro = new ResizeObserver(fit);
    ro.observe(canvas);
    const io = new IntersectionObserver(([e]) => {
      onScreen = e.isIntersecting;
      kick();
    });
    io.observe(canvas);
    document.addEventListener("visibilitychange", kick);
    kick();
    return () => {
      cancelAnimationFrame(raf);
      timers.forEach(clearTimeout);
      ro.disconnect();
      io.disconnect();
      document.removeEventListener("visibilitychange", kick);
      api.current = null;
    };
  }, [accent, pace]);

  return (
    <canvas
      ref={ref}
      className={className}
      role="button"
      tabIndex={0}
      aria-label="Veya Health's face. Press and hold to talk to it."
      style={{ display: "block", aspectRatio: `${COLS + 0.11 * (COLS - 1)} / ${ROWS + 0.11 * (ROWS - 1)}`, touchAction: "none", cursor: "pointer" }}
      onPointerDown={(e) => {
        e.currentTarget.setPointerCapture?.(e.pointerId);
        api.current?.down();
      }}
      onPointerUp={() => api.current?.up()}
      onPointerCancel={() => api.current?.up()}
      onKeyDown={(e) => {
        if ((e.key === " " || e.key === "Enter") && !e.repeat) {
          e.preventDefault();
          api.current?.down();
        }
      }}
      onKeyUp={(e) => {
        if (e.key === " " || e.key === "Enter") api.current?.up();
      }}
      onContextMenu={(e) => e.preventDefault()}
    />
  );
}
