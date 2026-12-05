"use client";
// Construct Design · kin. Its motion is tuned by hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=kin

/**
 * KIN, made Veya Health's Health Profile section.
 *
 * The design's glass tube of blood stays (lab reports are where most of the profile starts), but the beam now reads
 * one person's whole cross-metric profile along it: labs, vitals, sleep, activity, medicines, symptoms and mind, each
 * measure a tick on the scale (the ones outside their range in red). Wherever the beam stands, that measure rides
 * on the glass, and the strip shows its range and what Care+ says to do about it. Left alone, the beam glides between
 * the eight measures worth talking about. Layout, type scale, motion and sound are the design's, untouched.
 *
 *   <Kin onCta={...} onMore={...} />
 *
 * Props
 *   image      the wide photo (tube lying across)   "/design/websites/kin/tube.webp"
 *   imageTall  the phone photo (tube standing)      "/design/websites/kin/tube-tall.webp"
 *   brand      the label at the top left            "Health Profile"
 *   cta        the main button                      "Download for iPhone"
 *   sound      a soft tick per measure read         true
 *   onCta      the main button
 *   onMore     the link beside it and "Ask Care+"
 *
 * Fills its container's width; height is var(--design-h, 100svh), never under 640px. Phone (≤640px container):
 * the tube stands upright and the beam reads it top to bottom. Paused off screen. The scale is a slider (arrow keys,
 * Page Up/Down ten, Home/End). Sound: silent until the first click or key, and whenever <html data-cd-mute="1">.
 * Reduced motion: the beam rests on LDL cholesterol, no glide; the keys still read every measure.
 */

import { useEffect, useRef, useState, type CSSProperties, type KeyboardEvent } from "react";

type Props = {
  image?: string;
  imageTall?: string;
  brand?: string;
  cta?: string;
  sound?: boolean;
  onCta?: () => void;
  onMore?: () => void;
};

type Marker = { name: string; panel: string; value: string; unit: string; low: number; high: number; min: number; max: number };

// One person's sample Health Profile: name | source | value | unit | range low | range high | scale min | scale max.
// Sample data for the site, not a real patient. BMI uses the Asian-Indian cut-offs, as the app does.
const RAW = `Total cholesterol|Labs|196|mg/dL|125|200|100|300
LDL cholesterol|Labs|118|mg/dL|0|100|40|220
HDL cholesterol|Labs|48|mg/dL|40|90|20|110
Triglycerides|Labs|142|mg/dL|0|150|20|300
Fasting glucose|Labs|94|mg/dL|70|100|50|160
HbA1c|Labs|5.4|%|4|5.7|4|8
ALT|Labs|28|U/L|7|40|0|120
AST|Labs|24|U/L|10|40|0|120
Creatinine|Labs|0.9|mg/dL|0.7|1.2|0.3|2
eGFR|Labs|104|mL/min|90|130|30|140
Urea|Labs|26|mg/dL|15|40|5|60
Uric acid|Labs|5.8|mg/dL|3.5|7.2|2|10
TSH|Labs|2.1|mIU/L|0.4|4|0|8
Haemoglobin|Labs|14.6|g/dL|13|17|10|20
Platelets|Labs|248|×10⁹/L|150|410|50|500
White cells|Labs|6.2|×10⁹/L|4|11|2|14
Ferritin|Labs|62|ng/mL|30|300|5|400
Vitamin D|Labs|18|ng/mL|30|100|5|120
Vitamin B12|Labs|310|pg/mL|200|900|100|1400
hs-CRP|Labs|1.2|mg/L|0|3|0|10
Resting heart rate|Vitals|64|bpm|50|75|40|110
Blood pressure, top|Vitals|124|mmHg|90|130|80|180
Blood pressure, bottom|Vitals|80|mmHg|60|85|50|120
Heart rate variability|Vitals|42|ms|35|100|10|120
Blood oxygen|Vitals|98|%|95|100|85|100
Breathing rate|Vitals|15|/min|12|20|8|28
BMI|Vitals|24.1|kg/m²|18.5|23|15|35
Waist|Vitals|88|cm|0|90|60|120
Sleep|Sleep|6.4|h a night|7|9|4|10
Deep sleep|Sleep|58|min|60|120|0|150
REM sleep|Sleep|96|min|80|130|0|180
Bedtime consistency|Sleep|74|%|70|100|0|100
Awake at night|Sleep|18|min|0|30|0|90
Steps|Activity|6120|a day|8000|12000|0|16000
Active energy|Activity|410|kcal|350|700|0|1000
Workouts|Activity|3|a week|3|5|0|7
Exercise|Activity|162|min a week|150|300|0|400
Stand hours|Activity|10|h|8|12|0|16
Doses taken|Medicines|94|%|90|100|50|100
Missed doses|Medicines|2|this month|0|3|0|10
Headache days|Symptoms|3|this month|0|4|0|15
Tired days|Symptoms|2|this month|0|4|0|15
Mood|Mind|3.8|of 5|3.5|5|1|5
Calm sessions|Mind|9|this month|8|30|0|30
Water|Habits|8|glasses a day|8|12|0|14`;

const MARKERS: Marker[] = RAW.split("\n").map((r) => {
  const [name, panel, value, unit, low, high, min, max] = r.split("|");
  return { name, panel, value, unit, low: +low, high: +high, min: +min, max: +max };
});
const N = MARKERS.length;

// What Care+ says about the ones worth a conversation; the beam rests on these when left alone.
const NOTES: Record<string, string> = {
  "LDL cholesterol": "Up 12 since March · Care+: more fibre, recheck in 3 months",
  Sleep: "Short on 4 nights · Care+: lights out by 11",
  Steps: "Under goal on weekdays · Care+: a walk after lunch",
  "Vitamin D": "Low · Care+: ask your doctor about a supplement",
  "Resting heart rate": "Down 4 since you started walking",
  BMI: "Over the Asian-Indian cut-off of 23",
  "Doses taken": "Two missed this month · reminder moved to 9 pm",
  HbA1c: "Steady for a year",
};
const TOUR = Object.keys(NOTES).map((n) => MARKERS.findIndex((m) => m.name === n));
const START = TOUR[0];

const flagged = (m: Marker) => +m.value < m.low || +m.value > m.high;
const status = (m: Marker) => (+m.value < m.low ? "Low" : +m.value > m.high ? "High" : "In range");
const nf = (x: number) => (x >= 1000 ? x.toLocaleString("en-GB") : String(x));

// Where the blood sits in each photo (image pixels), so the beam and the scale line up at any size.
const WIDE = { w: 1536, h: 1024, a0: 150, a1: 1215, c: 613, t: 200, px: 0.5, py: 0.5 };
const TALL = { w: 1024, h: 1536, a0: 652, a1: 1300, c: 643, t: 130, px: 0.5, py: 0.5 };

export default function Kin({
  image = "/design/websites/kin/tube.webp",
  imageTall = "/design/websites/kin/tube-tall.webp",
  brand = "Health Profile",
  cta = "Download for iPhone",
  sound = true,
  onCta,
  onMore,
}: Props) {
  const root = useRef<HTMLDivElement>(null);
  const [idx, setIdx] = useState(START);
  const idxRef = useRef(START);
  const target = useRef(START / (N - 1));
  const manual = useRef(0); // time of the last pointer/key read; the tour waits 2.6 s after it
  const geo = useRef({ a0: 140, a1: 1140, tall: false });
  const ac = useRef<AudioContext | null>(null);
  const lastTick = useRef(0);
  const soundRef = useRef(sound);
  soundRef.current = sound;
  const m = MARKERS[idx];

  // A short glassy tick; a lower one for a flagged marker. Never before a gesture, never when muted.
  const tick = (flag: boolean) => {
    const a = ac.current;
    if (!a || !soundRef.current || document.documentElement.dataset.cdMute === "1") return;
    const now = performance.now();
    if (now - lastTick.current < 34) return;
    lastTick.current = now;
    const t = a.currentTime;
    const g = a.createGain();
    g.gain.setValueAtTime(0.0001, t);
    g.gain.exponentialRampToValueAtTime(flag ? 0.05 : 0.035, t + 0.004);
    g.gain.exponentialRampToValueAtTime(0.0001, t + 0.05);
    g.connect(a.destination);
    const o = a.createOscillator();
    o.type = "sine";
    o.frequency.setValueAtTime(flag ? 1180 : 2350, t);
    o.frequency.exponentialRampToValueAtTime(flag ? 1020 : 2150, t + 0.05);
    o.connect(g);
    o.start(t);
    o.stop(t + 0.055);
  };
  const unlock = () => {
    if (!soundRef.current || typeof window === "undefined") return;
    if (!ac.current) {
      const C = window.AudioContext || (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
      if (C) ac.current = new C();
    }
    if (ac.current && ac.current.state === "suspended") void ac.current.resume();
  };

  // Lay the beam's track over the blood in the photo (cover-fit maths), on every resize.
  useEffect(() => {
    const el = root.current;
    if (!el) return;
    const fit = () => {
      const w = el.clientWidth;
      const h = el.clientHeight;
      const tall = w <= 640;
      const I = tall ? TALL : WIDE;
      const s = Math.max(w / I.w, h / I.h);
      const ox = (w - I.w * s) * I.px;
      const oy = (h - I.h * s) * I.py;
      const along = tall ? oy : ox;
      const across = tall ? ox : oy;
      const a0 = along + I.a0 * s;
      const a1 = along + I.a1 * s;
      geo.current = { a0, a1, tall };
      el.style.setProperty("--kn-a0", `${a0.toFixed(1)}px`);
      el.style.setProperty("--kn-len", `${(a1 - a0).toFixed(1)}px`);
      el.style.setProperty("--kn-c", `${(across + I.c * s).toFixed(1)}px`);
      el.style.setProperty("--kn-t", `${(I.t * s).toFixed(1)}px`);
    };
    fit();
    const ro = new ResizeObserver(fit);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  // The beam: eased toward the pointer, or touring the eight notable markers when left alone.
  useEffect(() => {
    const el = root.current;
    if (!el) return;
    const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    let p = target.current;
    let raf = 0;
    let visible = true;
    let stop = 0;
    let rest = performance.now() + 1800; // the first rest is longer
    const place = () => {
      el.style.setProperty("--kn-p", p.toFixed(4));
      const n = Math.round(p * (N - 1));
      if (n !== idxRef.current) {
        idxRef.current = n;
        setIdx(n);
        if (performance.now() - manual.current < 400) tick(flagged(MARKERS[n]));
      }
    };
    const frame = (now: number) => {
      const human = now - manual.current < 2600;
      if (!human && now - rest > 3400) {
        stop = (stop + 1) % TOUR.length;
        target.current = TOUR[stop] / (N - 1);
        rest = now + 1400; // the glide itself takes about 1.4 s
      }
      p += (target.current - p) * (human ? 0.16 : 0.045);
      if (Math.abs(target.current - p) < 0.0004) p = target.current;
      place();
      if (visible) raf = requestAnimationFrame(frame);
    };
    place();
    if (still) {
      const id = setInterval(() => {
        if (p !== target.current) {
          p = target.current;
          place();
        }
      }, 60);
      return () => clearInterval(id);
    }
    const io = new IntersectionObserver(([e]) => {
      visible = e.isIntersecting;
      cancelAnimationFrame(raf);
      if (visible) raf = requestAnimationFrame(frame);
    });
    io.observe(el);
    const onVis = () => {
      cancelAnimationFrame(raf);
      if (!document.hidden && visible) raf = requestAnimationFrame(frame);
    };
    document.addEventListener("visibilitychange", onVis);
    return () => {
      cancelAnimationFrame(raf);
      io.disconnect();
      document.removeEventListener("visibilitychange", onVis);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const readAt = (clientX: number, clientY: number) => {
    const el = root.current;
    if (!el) return;
    const r = el.getBoundingClientRect();
    const g = geo.current;
    const v = g.tall ? clientY - r.top : clientX - r.left;
    target.current = Math.max(0, Math.min(1, (v - g.a0) / (g.a1 - g.a0)));
    manual.current = performance.now();
  };
  const step = (d: number) => {
    unlock();
    const n = Math.max(0, Math.min(N - 1, Math.round(target.current * (N - 1)) + d));
    target.current = n / (N - 1);
    manual.current = performance.now();
  };
  const onKey = (e: KeyboardEvent) => {
    const k = e.key;
    const d = k === "ArrowRight" || k === "ArrowDown" ? 1 : k === "ArrowLeft" || k === "ArrowUp" ? -1 : k === "PageDown" ? 10 : k === "PageUp" ? -10 : k === "Home" ? -N : k === "End" ? N : 0;
    if (!d) return;
    e.preventDefault();
    step(d);
  };

  const pct = (x: number) => Math.max(0, Math.min(100, ((x - m.min) / (m.max - m.min)) * 100));
  const at = Math.max(1.5, Math.min(98.5, pct(+m.value)));
  const flag = flagged(m);
  const note = NOTES[m.name] ?? (flag ? "Care+ has a next step for this" : "In range across your last readings");

  return (
    <div
      ref={root}
      className="kn-root"
      style={{ "--kn-img": `url("${image}")`, "--kn-img-tall": `url("${imageTall}")` } as CSSProperties}
      onPointerMove={(e) => {
        if (e.pointerType === "mouse" || (e.currentTarget as HTMLElement).hasPointerCapture(e.pointerId)) readAt(e.clientX, e.clientY);
      }}
      onPointerDown={(e) => {
        unlock();
        if ((e.target as HTMLElement).closest(".kn-scale")) {
          readAt(e.clientX, e.clientY);
          if (e.pointerType !== "mouse") (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
        }
      }}
      onPointerUp={(e) => {
        const el = e.currentTarget as HTMLElement;
        if (el.hasPointerCapture(e.pointerId)) el.releasePointerCapture(e.pointerId);
      }}
    >
      <style>{css}</style>
      <div className="kn-photo" aria-hidden />
      <div className="kn-beam" aria-hidden />
      <div className="kn-shade" aria-hidden />


      <h2 className="kn-title">
        <span>A full read</span>
        <span>of your health.</span>
      </h2>

      <div className="kn-side">
        <p className="kn-sub">Labs, vitals, sleep, activity, medicines and symptoms: {N} measures in one cross-metric report. Care+ reads it with you and says what to do next.</p>
        <div className="kn-actions">
          <button type="button" className="kn-btn" onClick={onCta}>
            {cta}
            <svg viewBox="0 0 16 16" aria-hidden>
              <path d="M3 8h10M9 4l4 4-4 4" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
            </svg>
          </button>
          <button type="button" className="kn-more" onClick={onMore}>
            How Care+ helps
          </button>
        </div>
      </div>

      {/* The reading rides the beam along the glass. */}
      <div className="kn-ride" aria-live="polite">
        <div className={flag ? "kn-read kn-flag" : "kn-read"} data-side={idx / (N - 1) > 0.56 ? "l" : "r"}>
          <p className="kn-meta">
            <span className="kn-num">{String(idx + 1).padStart(3, "0")}</span>
            <span>/ {N}</span>
            <span className="kn-panel">{m.panel}</span>
          </p>
          <p className="kn-name">{m.name}</p>
          <p className="kn-value" key={idx}>
            {nf(+m.value)}
            {m.unit && <span>{m.unit}</span>}
          </p>
        </div>
      </div>

      <div
        className="kn-scale"
        role="slider"
        tabIndex={0}
        aria-label="Health measure"
        aria-valuemin={1}
        aria-valuemax={N}
        aria-valuenow={idx + 1}
        aria-valuetext={`${m.name}, ${m.value} ${m.unit}, ${status(m)}`}
        onKeyDown={onKey}
      >
        {MARKERS.map((x, n) => (
          <i key={x.name} className={(flagged(x) ? "kn-f" : "") + (n === idx ? " kn-on" : "")} />
        ))}
      </div>

      <div className={flag ? "kn-strip kn-flag" : "kn-strip"}>
        <p className="kn-status">
          <span aria-hidden />
          {status(m)}
        </p>
        <div className="kn-range" aria-hidden>
          <div className="kn-track">
            <div className="kn-band" style={{ left: `${pct(m.low)}%`, width: `${pct(m.high) - pct(m.low)}%` }} />
            <div className="kn-knob" style={{ left: `${at}%` }} />
          </div>
          <div className="kn-ticks">
            <span>{nf(m.min)}</span>
            <span>
              optimal {nf(m.low)}–{nf(m.high)}
            </span>
            <span>{nf(m.max)}</span>
          </div>
        </div>
        <p className="kn-note">{note}</p>
        <p className="kn-sample">Sample profile · updated 08:12 today</p>
      </div>
    </div>
  );
}

const css = `

.kn-root {
  --kn-p: 0.04; --kn-a0: 140px; --kn-len: 1000px; --kn-c: 545px; --kn-t: 188px;
  --kn-pad: 5.8cqw; /* the site's side margin */
  --kn-ink: #05080c; --kn-fg: #eef2f6; --kn-dim: rgba(222,230,238,.62); --kn-red: #ff3347;
  container-type: inline-size;
  position: relative; isolation: isolate; overflow: hidden;
  width: 100%; height: var(--design-h, 100svh); min-height: 640px;
  background: var(--kn-ink); color: var(--kn-fg);
  font-family: var(--font-sans, "Inter Tight"), ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif; /* the site's type */
  -webkit-font-smoothing: antialiased; touch-action: pan-y;
}
.kn-photo {
  position: absolute; inset: 0; z-index: -4;
  background: var(--kn-img) 50% 50% / cover no-repeat;
  animation: kn-settle 2.2s cubic-bezier(.2,.7,.2,1) both;
}
@keyframes kn-settle { from { opacity: 0; filter: brightness(.4); } }

/* The beam: a cold column of light standing on the tube, screen-blended so the blood glows where it passes. */
.kn-beam {
  position: absolute; z-index: -2; pointer-events: none; mix-blend-mode: screen;
  left: calc(var(--kn-a0) + var(--kn-p) * var(--kn-len)); top: calc(var(--kn-c) - var(--kn-t) * 1.05);
  width: 230px; height: calc(var(--kn-t) * 2.1); transform: translateX(-50%);
  background:
    linear-gradient(90deg, transparent calc(50% - .5px), rgba(255,255,255,.85) calc(50% - .5px), rgba(255,255,255,.85) calc(50% + .5px), transparent calc(50% + .5px)) 50% 50% / 100% 100% no-repeat,
    radial-gradient(closest-side, rgba(255,140,150,.7), rgba(255,40,70,.3) 45%, transparent 100%);
  -webkit-mask: linear-gradient(180deg, transparent, #000 22%, #000 78%, transparent);
          mask: linear-gradient(180deg, transparent, #000 22%, #000 78%, transparent);
}
.kn-shade {
  position: absolute; inset: 0; z-index: -1; pointer-events: none;
  background: linear-gradient(180deg, rgba(5,8,12,.55) 0%, rgba(5,8,12,0) 24%, rgba(5,8,12,0) 72%, rgba(5,8,12,.7) 100%);
}

.kn-nav { position: absolute; inset: 26px 44px auto; display: flex; align-items: center; gap: 40px; z-index: 2; }
.kn-brand {
  display: inline-flex; align-items: center; gap: 9px; color: inherit; text-decoration: none;
  font-size: 21px; font-weight: 600; letter-spacing: -.03em;
}
.kn-brand svg { width: 28px; height: 28px; fill: none; stroke: currentColor; stroke-width: 1.5; }
.kn-links { display: flex; gap: 30px; font-size: 14px; }
.kn-links { margin: 0; }
.kn-links span, .kn-signin { color: var(--kn-dim); text-decoration: none; transition: color .2s; }
.kn-signin:hover { color: var(--kn-fg); }
.kn-signin { margin-left: auto; font-size: 14px; background: none; border: 0; padding: 0; font-family: inherit; cursor: pointer; }
.kn-root a:focus-visible, .kn-root button:focus-visible, .kn-scale:focus-visible { outline: 2px solid var(--kn-fg); outline-offset: 4px; border-radius: 6px; }

.kn-title {
  position: absolute; left: var(--kn-pad); top: 13%; margin: 0; z-index: 1;
  font-weight: 500; font-size: clamp(54px, 7.4cqi, 128px); line-height: .9; letter-spacing: -.05em;
}
.kn-title span { display: block; animation: kn-in 1.2s cubic-bezier(.2,.8,.2,1) both; }
.kn-title span + span { animation-delay: .1s; color: rgba(222,230,238,.42); }
@keyframes kn-in { from { opacity: 0; transform: translateY(22px); filter: blur(6px); } }

.kn-side {
  position: absolute; right: var(--kn-pad); top: calc(13% + 10px); width: 330px; z-index: 1;
  animation: kn-in 1.2s .25s cubic-bezier(.2,.8,.2,1) both;
}
.kn-sub { margin: 0; font-size: 16px; line-height: 1.5; color: var(--kn-dim); text-wrap: pretty; }
.kn-actions { display: flex; align-items: center; flex-wrap: wrap; gap: 14px 22px; margin-top: 24px; }
.kn-btn {
  display: inline-flex; align-items: center; gap: 10px; height: 48px; padding: 0 20px; border: 0; border-radius: 12px; cursor: pointer;
  font: inherit; font-size: 15px; font-weight: 600; color: var(--kn-ink); background: var(--kn-fg);
  transition: transform .25s cubic-bezier(.3,1.4,.5,1), background .2s;
}
.kn-btn svg { width: 16px; height: 16px; transition: transform .25s cubic-bezier(.3,1.4,.5,1); }
.kn-btn:hover { background: #fff; }
.kn-btn:hover svg { transform: translateX(3px); }
.kn-btn:active { transform: scale(.97); }
.kn-more { background: none; border: 0; padding: 0; font-family: inherit; cursor: pointer; color: var(--kn-fg); font-size: 14px; text-decoration: underline; text-underline-offset: 5px; text-decoration-color: rgba(238,242,246,.35); }

/* The reading on the glass. */
.kn-ride {
  position: absolute; top: calc(var(--kn-c) - var(--kn-t) * .5 - 74px); left: 0; z-index: 1; pointer-events: none;
  transform: translateX(calc(var(--kn-a0) + var(--kn-p) * var(--kn-len)));
}
.kn-read {
  position: absolute; left: 0; top: 0; white-space: nowrap;
  transform: translateX(34px); transition: transform .7s cubic-bezier(.3,1.25,.4,1);
}
.kn-read[data-side="l"] { transform: translateX(calc(-100% - 34px)); text-align: right; }
.kn-meta {
  margin: 0; display: flex; gap: 8px; align-items: baseline; font-size: 12px; font-weight: 500; letter-spacing: .02em;
  color: var(--kn-dim); font-variant-numeric: tabular-nums;
}
.kn-read[data-side="l"] .kn-meta { justify-content: flex-end; }
.kn-num { color: var(--kn-fg); }
.kn-panel { margin-left: 6px; text-transform: uppercase; letter-spacing: .12em; font-size: 11px; }
.kn-name { margin: 4px 0 calc(var(--kn-t) * .3); font-size: 22px; font-weight: 600; letter-spacing: -.02em; }
.kn-value {
  margin: 0; font-size: clamp(76px, 9.6cqi, 168px); font-weight: 300; line-height: .92; letter-spacing: -.06em;
  font-variant-numeric: tabular-nums; animation: kn-flip .28s cubic-bezier(.2,.9,.3,1.2) both;
  text-shadow: 0 2px 30px rgba(5,8,12,.45);
}
.kn-value span { font-size: 18px; font-weight: 500; letter-spacing: 0; margin-left: 10px; color: var(--kn-dim); }
.kn-flag .kn-name { color: var(--kn-red); }
@keyframes kn-flip { from { opacity: .55; transform: translateY(8px); } }

/* 112 ticks under the tube, the flagged ones in red. */
.kn-scale {
  position: absolute; z-index: 1; display: flex; justify-content: space-between; align-items: flex-start;
  left: var(--kn-a0); width: var(--kn-len); top: calc(var(--kn-c) + var(--kn-t) * .5 + 26px); height: 34px;
  cursor: ew-resize; outline-offset: 6px; touch-action: none;
}
.kn-scale i {
  display: block; width: 1px; height: 9px; background: rgba(222,230,238,.34);
  transition: height .35s cubic-bezier(.3,1.5,.5,1), background .2s;
}
.kn-scale i.kn-f { background: var(--kn-red); height: 13px; }
.kn-scale i.kn-on { height: 28px; background: #fff; width: 2px; }
.kn-scale i.kn-on.kn-f { background: var(--kn-red); }

.kn-strip {
  position: absolute; left: var(--kn-pad); right: var(--kn-pad); bottom: 34px; z-index: 1;
  display: grid; grid-template-columns: 116px 340px 1fr auto; gap: 28px; align-items: center;
  font-size: 13px; color: var(--kn-dim);
}
.kn-status { margin: 0; display: inline-flex; align-items: center; gap: 8px; font-size: 14px; font-weight: 600; color: var(--kn-fg); }
.kn-status span { width: 7px; height: 7px; border-radius: 50%; background: var(--kn-fg); }
.kn-flag .kn-status { color: var(--kn-red); }
.kn-flag .kn-status span { background: var(--kn-red); box-shadow: 0 0 0 4px rgba(255,51,71,.18); }
.kn-track { position: relative; height: 6px; border-radius: 4px; background: rgba(222,230,238,.14); }
.kn-band {
  position: absolute; top: 0; bottom: 0; border-radius: 4px; background: rgba(222,230,238,.5);
  transition: left .6s cubic-bezier(.5,0,.2,1), width .6s cubic-bezier(.5,0,.2,1);
}
.kn-knob {
  position: absolute; top: 50%; width: 14px; height: 14px; margin: -7px 0 0 -7px; border-radius: 50%;
  background: #fff; box-shadow: 0 0 0 3px var(--kn-ink);
  transition: left .75s cubic-bezier(.34,1.5,.5,1) .06s;
}
.kn-flag .kn-knob { background: var(--kn-red); }
.kn-ticks { display: flex; justify-content: space-between; margin-top: 9px; font-size: 11px; font-variant-numeric: tabular-nums; }
.kn-ticks span:nth-child(2) { color: var(--kn-fg); }
.kn-note { margin: 0; color: var(--kn-fg); font-size: 14px; }
.kn-sample { margin: 0; font-variant-numeric: tabular-nums; }

@container (max-width: 1180px) {
  .kn-links { display: none; }
  .kn-side { width: 290px; }
  .kn-title { font-size: 7cqi; }
  .kn-strip { grid-template-columns: 100px 280px 1fr; }
  .kn-sample { display: none; }
}

/* Phone: the tube stands up on the right, the beam reads it top to bottom, the reading sits beside it. */
@container (max-width: 640px) {
  .kn-photo { background-image: var(--kn-img-tall); }
  .kn-nav { inset: 18px 20px auto; }
  .kn-brand { font-size: 19px; }
  .kn-title { left: 20px; right: 20px; top: 76px; font-size: 12.4cqi; }
  .kn-side { position: static; width: auto; animation: none; }
  .kn-sub { position: absolute; left: 20px; right: 20px; top: 178px; font-size: 14px; line-height: 1.45; animation: kn-in 1.2s .25s cubic-bezier(.2,.8,.2,1) both; }
  .kn-actions { position: absolute; left: 20px; right: 20px; bottom: 20px; margin: 0; animation: kn-in 1.2s .35s cubic-bezier(.2,.8,.2,1) both; }
  .kn-btn { flex: 1; justify-content: center; height: 52px; }
  .kn-more { display: none; }
  .kn-beam {
    left: calc(var(--kn-c) - var(--kn-t) * .85); top: calc(var(--kn-a0) + var(--kn-p) * var(--kn-len));
    width: calc(var(--kn-t) * 1.7); height: 150px; transform: translateY(-50%);
    background:
      linear-gradient(180deg, transparent calc(50% - .5px), rgba(255,255,255,.85) calc(50% - .5px), rgba(255,255,255,.85) calc(50% + .5px), transparent calc(50% + .5px)),
      radial-gradient(closest-side, rgba(255,120,130,.55), rgba(255,40,70,.22) 45%, transparent 100%);
    -webkit-mask: linear-gradient(90deg, transparent, #000 22%, #000 78%, transparent);
            mask: linear-gradient(90deg, transparent, #000 22%, #000 78%, transparent);
  }
  .kn-ride {
    left: auto; right: calc(100cqi - var(--kn-c) + var(--kn-t) * .5 + 16px); top: 0;
    transform: translateY(calc(var(--kn-a0) + var(--kn-p) * var(--kn-len) - 58px));
  }
  .kn-read, .kn-read[data-side="l"] { position: relative; transform: none; text-align: right; }
  .kn-read .kn-meta { justify-content: flex-end; }
  .kn-name { font-size: 16px; margin-bottom: 2px; }
  .kn-value { font-size: 52px; }
  .kn-value span { display: block; margin: 6px 0 0; font-size: 13px; letter-spacing: 0; }
  .kn-scale {
    flex-direction: column; align-items: flex-start; cursor: ns-resize;
    left: calc(var(--kn-c) + var(--kn-t) * .5 + 14px); width: 34px; top: var(--kn-a0); height: var(--kn-len);
  }
  .kn-scale i { width: 9px; height: 1px; }
  .kn-scale i.kn-f { width: 13px; height: 1px; }
  .kn-scale i.kn-on { width: 24px; height: 2px; }
  .kn-strip { display: none; }
}
@media (prefers-reduced-motion: reduce) {
  .kn-photo, .kn-title span, .kn-side, .kn-sub, .kn-actions, .kn-value { animation: none; }
  .kn-read, .kn-knob, .kn-band, .kn-scale i { transition: none; }
}
`;
