"use client";
// Construct Design · torus (the aura deck), as the Veya Health app's CardDeck (Views/SymptomRegistry/NoteDeckView.swift),
// the deck of Mind's tools, the symptom notes and Choose Your Challenge. Its motion is tuned by hand: leave the
// springs and the poses.
//
// A loose pile you flick through (drag up and down), a hand you fan out (then flick sideways), and the front card
// lifting up large when you tap it, with a panel under it. Under the deck: a tick per card and the count, a line about
// the front card, then fan / gather on the left and a pill in the front card's colour. Tap a card behind to bring it
// forward. Keyboard: arrows move through the cards, Enter lifts the front one (or puts it back), Escape puts it back.
// Reduced motion: the cards change places without the springs. Sound: tiny synthesized ticks, silent until the
// visitor has touched the page, and when <html data-cd-mute="1">.
//
// Veya Health's web version: on the site's dark ground, so the ticks, icons and glass are light; the card's shadow is a
// soft dark ellipse; everything else is the app's numbers.

import { useCallback, useEffect, useRef, useState, type ReactNode } from "react";

export type DeckItem = {
  key: string;
  /** the card's colour: the light it throws and the pill's colour */
  glow: string;
  /** what a screen reader hears for it */
  describe: string;
  card: (front: boolean) => ReactNode;
  info: ReactNode;
  panel: ReactNode;
};

type Props = {
  items: DeckItem[];
  /** a card's height when it's 300 wide */
  cardHeight?: number;
  words?: { title: string; one: string; many: string };
  /** the pill under the deck (leave out for none) */
  action?: { title: (i: number) => string; short: string; label: string; perform: (i: number) => void };
  /** how much bigger than the app's 300-wide cards the whole deck is drawn (its poses scale with it) */
  zoom?: number;
  /** a tap on the front card lifts it with its panel; false: cards can't be lifted (only flicked and fanned) */
  lift?: boolean;
  className?: string;
};

/* ---- springs: damped, solved in closed form, read at any moment without stepping ---- */
class Spring {
  x0 = 0;
  v0 = 0;
  target = 0;
  t0 = 0;
  constructor(readonly k: number, readonly c: number) {}
  state(t: number) {
    const tau = Math.max(0, t - this.t0);
    const w = Math.sqrt(this.k), z = Math.min(0.999, this.c / (2 * w)), wd = w * Math.sqrt(1 - z * z);
    const a = this.x0 - this.target, b = (this.v0 + z * w * a) / wd;
    const e = Math.exp(-z * w * tau), cs = Math.cos(wd * tau), sn = Math.sin(wd * tau);
    return { x: this.target + e * (a * cs + b * sn), v: e * (-z * w * (a * cs + b * sn) + wd * (b * cs - a * sn)) };
  }
  value(t: number) {
    return this.state(t).x;
  }
  go(to: number, t: number, velocity?: number) {
    const now = this.state(t);
    this.x0 = now.x;
    this.v0 = velocity ?? now.v;
    this.target = to;
    this.t0 = t;
  }
  hold(x: number, t: number) {
    this.x0 = x;
    this.v0 = 0;
    this.target = x;
    this.t0 = t;
  }
}
const lerp = (a: number, b: number, k: number) => a + (b - a) * k;
const clamp = (x: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, x));
const now = () => performance.now() / 1000;

/* the design's numbers */
const CARD_W = 300;
const TILT = [-3.2, 2.6, -2.2, 3.4, -2.8, 2.1];
const SHIFT = [-9, 8, -6, 10, -8, 6];

/* ---- sound: the app's deck tones ---- */
type Tone = { f: number; to?: number; d: number; g: number; noise?: boolean; at?: number };
const TONES: Record<string, Tone[]> = {
  open: [{ f: 220, to: 470, d: 0.06, g: 0.035 }, { f: 1900, d: 0.02, g: 0.02, noise: true }],
  close: [{ f: 470, to: 230, d: 0.06, g: 0.03 }],
  fan: [{ f: 420, to: 780, d: 0.06, g: 0.03 }, { f: 2400, d: 0.015, g: 0.02, noise: true }],
  gather: [{ f: 780, to: 400, d: 0.06, g: 0.03 }],
  pick: [{ f: 880, d: 0.05, g: 0.03 }, { f: 1320, d: 0.05, g: 0.03, at: 0.07 }],
};
function useTones() {
  const ctx = useRef<AudioContext | null>(null);
  useEffect(() => () => void ctx.current?.close().catch(() => {}), []);
  return useCallback((tones: Tone[]) => {
    if (typeof window === "undefined" || document.documentElement.dataset.cdMute === "1") return;
    const ua = (navigator as unknown as { userActivation?: { hasBeenActive: boolean } }).userActivation;
    if (ua && !ua.hasBeenActive) return;
    try {
      const AC = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
      if (!AC) return;
      const a = (ctx.current ??= new AC());
      if (a.state === "suspended") void a.resume();
      for (const b of tones) {
        const t = a.currentTime + (b.at ?? 0);
        const amp = a.createGain();
        amp.gain.setValueAtTime(0.0001, t);
        amp.gain.exponentialRampToValueAtTime(Math.min(b.g, 0.06), t + 0.004);
        amp.gain.exponentialRampToValueAtTime(0.0001, t + b.d);
        amp.connect(a.destination);
        let src: AudioScheduledSourceNode;
        if (b.noise) {
          const buf = a.createBuffer(1, Math.ceil(a.sampleRate * b.d), a.sampleRate);
          const ch = buf.getChannelData(0);
          for (let i = 0; i < ch.length; i++) ch[i] = Math.random() * 2 - 1;
          const n = a.createBufferSource();
          n.buffer = buf;
          const bp = a.createBiquadFilter();
          bp.type = "bandpass";
          bp.frequency.value = b.f;
          n.connect(bp).connect(amp);
          src = n;
        } else {
          const o = a.createOscillator();
          o.frequency.setValueAtTime(b.f, t);
          if (b.to) o.frequency.exponentialRampToValueAtTime(b.to, t + b.d);
          o.connect(amp);
          src = o;
        }
        src.start(t);
        src.stop(t + b.d + 0.01);
      }
    } catch {
      /* sound is a nicety */
    }
  }, []);
}

/* the pill's strip: 12 × 5 dots with a pulse scrolling through, 7 columns a second (12 when lifted) */
const BEAT = [2, 2, 2, 2, 2, 1, 0, 4, 3, 2, 2, 2];
function PulseStrip({ fast }: { fast: boolean }) {
  const cv = useRef<HTMLCanvasElement>(null);
  const fastRef = useRef(fast);
  fastRef.current = fast;
  useEffect(() => {
    const c = cv.current;
    const g = c?.getContext("2d");
    if (!c || !g) return;
    const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const W = 60, H = 25, dpr = Math.min(2, window.devicePixelRatio || 1);
    c.width = W * dpr;
    c.height = H * dpr;
    let raf = 0, last = 0;
    const draw = (t: number) => {
      g.setTransform(dpr, 0, 0, dpr, 0, 0);
      g.clearRect(0, 0, W, H);
      const px = W / 12, py = H / 5, d = Math.min(px, py) * 0.68;
      const step = Math.floor(t * (fastRef.current ? 12 : 7));
      for (let col = 0; col < 12; col++) {
        const row = BEAT[(col + step) % BEAT.length];
        for (let r = 0; r < 5; r++) {
          g.fillStyle = `rgba(255,255,255,${r === row ? 0.85 : 0.16})`;
          g.beginPath();
          g.arc(col * px + px / 2, r * py + py / 2, d / 2, 0, Math.PI * 2);
          g.fill();
        }
      }
    };
    const frame = (ms: number) => {
      raf = requestAnimationFrame(frame);
      if (ms - last < 1000 / 24) return;
      last = ms;
      draw(ms / 1000);
    };
    if (still) draw(0);
    else raf = requestAnimationFrame(frame);
    return () => cancelAnimationFrame(raf);
  }, []);
  return <canvas ref={cv} className="cdk-pulse" aria-hidden="true" />;
}

type Pose = { x: number; y: number; scale: number; rotation: number; h: number; dim: number; opacity: number; z: number };

export default function CardDeck({ items, cardHeight = 380, words = { title: "Cards", one: "card", many: "cards" }, action, zoom = 1, lift = true, className }: Props) {
  const stage = useRef<HTMLDivElement>(null);
  const cards = useRef<(HTMLDivElement | null)[]>([]);
  const ambient = useRef<HTMLDivElement>(null);
  const read = useRef<HTMLDivElement>(null);
  const panelEl = useRef<HTMLDivElement>(null);
  const tones = useTones();

  const [focus, setFocus] = useState(0);
  const [fanned, setFanned] = useState(false);
  const [isOpen, setIsOpen] = useState(false);
  const [openIndex, setOpenIndex] = useState(0);

  // the live state, read by the frame loop and the gestures
  const st = useRef({
    pos: new Spring(150, 19),
    spread: new Spring(170, 19),
    opening: new Spring(120, 22), // critically damped: no overshoot when it lifts
    focus: 0,
    openIndex: 0,
    fanned: false,
    dragging: false,
    dragFrom: 0,
    w: 0,
    h: 0,
    raf: 0,
    until: 0,
    reduced: false,
  });
  const n = items.length;
  const room = Math.max(300, cardHeight);

  // never wider than the stage allows (a phone gets the app's size)
  const fit = (h: number) => Math.min(clamp((h - 190) / (room * zoom + 60), 0.55, 1) * zoom, Math.max(0.55, (st.current.w - 50) / CARD_W));
  const pileY = (h: number) => h - 135 - (fit(h) * room) / 2;
  const openPose = (w: number, h: number) => {
    const scale = Math.min((w - 40) / CARD_W, (h * 0.48) / cardHeight);
    return { y: 16 + (cardHeight * scale) / 2, scale };
  };
  const pose = (i: number, p: number, s: number, o: number, w: number, h: number): Pose => {
    const rel = i - p;
    const back = Math.max(0, rel), gone = Math.max(0, -rel), near = Math.min(1, Math.abs(rel));
    const k = fit(h);
    const cx = w / 2, cy = pileY(h), pivot = cy + 310 * k;
    const tilt = TILT[i % 6], shift = SHIFT[i % 6];
    // the pile
    const sx = cx + shift * near * k;
    const sy = cy + (-66 * back + 5 * back * back) * k + gone * 620;
    const ss = (1 - 0.075 * back) * k;
    const sr = tilt * near + gone * 9;
    const sdim = Math.min(0.17 * back, 0.6);
    const sop = clamp(3 - back, 0, 1) * clamp(1.6 - gone, 0, 1);
    // the hand
    const ang = (rel * 14 * Math.PI) / 180;
    const lift = Math.max(0, 1 - Math.abs(rel));
    const rc = (330 + 34 * lift) * k;
    const fx = cx + rc * Math.sin(ang), fy = pivot - rc * Math.cos(ang);
    const fs = (0.68 + 0.12 * lift) * k;
    const fdim = Math.min(0.12 * Math.abs(rel), 0.5);
    const fop = clamp(4.5 - Math.abs(rel), 0, 1);
    const ps: Pose = {
      x: lerp(sx, fx, s), y: lerp(sy, fy, s), scale: lerp(ss, fs, s), rotation: lerp(sr, rel * 14, s), h: cardHeight,
      dim: lerp(sdim, fdim, s), opacity: lerp(sop, fop, s), z: lerp(-rel, -Math.abs(rel), s),
    };
    if (i === st.current.openIndex && o > 0.001) {
      const lifted = openPose(w, h);
      ps.x = lerp(ps.x, cx, o);
      ps.y = lerp(ps.y, lifted.y, o);
      ps.scale = lerp(ps.scale, lifted.scale, o);
      ps.rotation = lerp(ps.rotation, 0, o);
      ps.dim = lerp(ps.dim, 0, o);
      ps.opacity = Math.max(ps.opacity, Math.min(1, o * 3));
      ps.z = 1000;
    } else if (o > 0.001) {
      ps.opacity *= Math.max(0, 1 - o);
    }
    return ps;
  };

  /* draw one moment of the deck straight onto the DOM (no React render per frame) */
  const paint = useCallback(() => {
    const S = st.current;
    const t = now();
    const p = S.pos.value(t), s = S.spread.value(t), o = clamp(S.opening.value(t), 0, 1);
    const { w, h } = S;
    if (!w || !h) return;
    const low = p - lerp(1.8, 4.8, s), high = p + lerp(3.4, 4.8, s);
    for (let i = 0; i < n; i++) {
      const el = cards.current[i];
      if (!el) continue;
      const show = (i >= low && i <= high) || (i === S.openIndex && o > 0.001);
      if (!show) {
        el.style.visibility = "hidden";
        continue;
      }
      const ps = pose(i, p, s, o, w, h);
      el.style.visibility = "visible";
      el.style.transform = `translate(${(ps.x - CARD_W / 2).toFixed(2)}px,${(ps.y - ps.h / 2).toFixed(2)}px) rotate(${ps.rotation.toFixed(3)}deg) scale(${ps.scale.toFixed(4)})`;
      el.style.opacity = ps.opacity.toFixed(3);
      el.style.zIndex = String(Math.round(ps.z * 10) + 2000);
      el.style.filter = ps.dim > 0.005 ? `brightness(${(1 - ps.dim * 0.35).toFixed(3)}) saturate(${(1 - ps.dim * 0.4).toFixed(3)})` : "";
      el.style.setProperty("--lift", (i === S.openIndex ? o : 0).toFixed(3));
    }
    const fade = Math.max(0, 1 - o * 2.5);
    if (ambient.current) {
      ambient.current.style.opacity = (0.2 * (1 - o)).toFixed(3);
      ambient.current.style.top = `${(pileY(h) + 12 - 310).toFixed(1)}px`;
    }
    if (read.current) read.current.style.opacity = fade.toFixed(3);
    if (panelEl.current) {
      const lifted = openPose(w, h);
      panelEl.current.style.opacity = clamp(o * 2.5 - 1.5, 0, 1).toFixed(3);
      panelEl.current.style.transform = `translateY(${(lifted.y + (cardHeight * lifted.scale) / 2 + 14 + 16 * (1 - o)).toFixed(1)}px)`;
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [n, cardHeight]);

  /* the clock runs only while something is moving, so a resting deck costs nothing */
  const kick = useCallback(() => {
    const S = st.current;
    S.until = performance.now() + 1800;
    if (S.raf) return;
    const frame = () => {
      paint();
      S.raf = S.dragging || performance.now() < S.until ? requestAnimationFrame(frame) : 0;
    };
    S.raf = requestAnimationFrame(frame);
  }, [paint]);

  const setF = (i: number) => {
    const S = st.current;
    if (i === S.focus) return;
    S.focus = i;
    setFocus(i);
    const key = i % 8;
    tones([{ f: 2600, d: 0.012, g: 0.03, noise: true }, { f: 660 + key * 70, d: 0.03, g: 0.016 }]);
  };
  const move = (index: number, velocity?: number) => {
    const S = st.current;
    const target = clamp(index, 0, n - 1);
    if (S.reduced) S.pos.hold(target, now());
    else S.pos.go(target, now(), velocity);
    setF(target);
    kick();
  };
  const toggleFan = () => {
    const S = st.current;
    S.fanned = !S.fanned;
    setFanned(S.fanned);
    if (S.reduced) S.spread.hold(S.fanned ? 1 : 0, now());
    else S.spread.go(S.fanned ? 1 : 0, now());
    tones(TONES[S.fanned ? "fan" : "gather"]);
    kick();
  };
  const open = (i: number) => {
    const S = st.current;
    S.openIndex = i;
    setOpenIndex(i);
    setIsOpen(true);
    if (S.reduced) S.opening.hold(1, now());
    else S.opening.go(1, now());
    tones(TONES.open);
    kick();
  };
  const close = () => {
    const S = st.current;
    setIsOpen(false);
    if (S.reduced) S.opening.hold(0, now());
    else S.opening.go(0, now());
    tones(TONES.close);
    kick();
  };

  /* size, reduced motion, and the deal: the cards rise into the pile, the first in front */
  useEffect(() => {
    const el = stage.current;
    if (!el) return;
    const S = st.current;
    S.reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const measure = () => {
      const r = el.getBoundingClientRect();
      S.w = r.width;
      S.h = r.height;
      paint();
    };
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    let dealt = false;
    const io = new IntersectionObserver(([e]) => {
      if (!e.isIntersecting || dealt) return;
      dealt = true;
      const t = now();
      S.opening.hold(0, t);
      if (S.reduced) S.pos.hold(0, t);
      else {
        S.pos.hold(-1.4, t);
        S.pos.go(0, t);
      }
      kick();
    }, { threshold: 0.2 });
    io.observe(el);
    // before it deals, the deck waits below, out of sight
    S.pos.hold(-1.4, now());
    paint();
    return () => {
      ro.disconnect();
      io.disconnect();
      cancelAnimationFrame(S.raf);
      S.raf = 0;
    };
  }, [paint, kick]);

  /* the gesture: drag the pile up and down (the hand sideways); a tap lifts the front card or brings one forward */
  const drag = useRef({ id: -1, x: 0, y: 0, moved: false, samples: [] as { x: number; y: number; t: number }[] });
  const tapAt = (px: number, py: number) => {
    const S = st.current;
    const t = now();
    const p = S.pos.value(t), s = S.spread.value(t), o = clamp(S.opening.value(t), 0, 1);
    const hits = items
      .map((_, i) => [i, pose(i, p, s, o, S.w, S.h)] as const)
      .filter(([, ps]) => ps.opacity > 0.3)
      .sort((a, b) => b[1].z - a[1].z);
    for (const [i, ps] of hits) {
      const a = (-ps.rotation * Math.PI) / 180;
      const dx = px - ps.x, dy = py - ps.y;
      const lx = dx * Math.cos(a) - dy * Math.sin(a), ly = dx * Math.sin(a) + dy * Math.cos(a);
      if (Math.abs(lx) <= (CARD_W * ps.scale) / 2 && Math.abs(ly) <= (ps.h * ps.scale) / 2) {
        if (i !== S.focus) move(i);
        else if (lift) open(i);
        return;
      }
    }
  };

  const onDown = (e: React.PointerEvent<HTMLDivElement>) => {
    if (e.button !== 0) return;
    const S = st.current;
    e.currentTarget.setPointerCapture(e.pointerId);
    const d = drag.current;
    d.id = e.pointerId;
    d.x = e.clientX;
    d.y = e.clientY;
    d.moved = false;
    d.samples = [{ x: e.clientX, y: e.clientY, t: e.timeStamp }];
    if (S.opening.target > 0.5) return;
    S.dragging = true;
    kick();
    const here = S.pos.value(now());
    S.pos.hold(here, now());
    S.dragFrom = here;
  };
  const onMove = (e: React.PointerEvent<HTMLDivElement>) => {
    const d = drag.current;
    if (d.id !== e.pointerId) return;
    const S = st.current;
    const tx = e.clientX - d.x, ty = e.clientY - d.y;
    d.samples.push({ x: e.clientX, y: e.clientY, t: e.timeStamp });
    if (d.samples.length > 6) d.samples.shift();
    if (S.opening.target > 0.5 || Math.hypot(tx, ty) <= 6) return;
    d.moved = true;
    const last = n - 1;
    let raw = S.dragFrom + (S.fanned ? -tx / 104 : ty / 250);
    if (raw < 0) raw *= 0.35;
    else if (raw > last) raw = last + (raw - last) * 0.35;
    S.pos.hold(raw, now());
    setF(clamp(Math.round(raw), 0, last));
  };
  const onUp = (e: React.PointerEvent<HTMLDivElement>) => {
    const d = drag.current;
    if (d.id !== e.pointerId) return;
    d.id = -1;
    const S = st.current;
    S.dragging = false;
    kick();
    const r = stage.current!.getBoundingClientRect();
    if (S.opening.target > 0.5) {
      if (!d.moved) close();
      return;
    }
    if (!d.moved) {
      tapAt(e.clientX - r.left, e.clientY - r.top);
      return;
    }
    const a = d.samples[0], b = d.samples[d.samples.length - 1];
    const dt = Math.max(0.016, (b.t - a.t) / 1000);
    const vx = (b.x - a.x) / dt, vy = (b.y - a.y) / dt;
    const v = clamp(S.fanned ? -vx / 104 : vy / 250, -14, 14);
    const current = S.pos.value(now());
    move(Math.round(current + clamp(v * 0.2, -2.6, 2.6)), v);
  };

  const onKey = (e: React.KeyboardEvent) => {
    const S = st.current;
    if (e.key === "Escape" && S.opening.target > 0.5) {
      e.preventDefault();
      close();
    } else if (e.key === "Enter" || e.key === " ") {
      e.preventDefault();
      if (S.opening.target > 0.5) close();
      else if (lift) open(S.focus);
    } else if (["ArrowDown", "ArrowRight"].includes(e.key)) {
      e.preventDefault();
      move(S.focus + 1);
    } else if (["ArrowUp", "ArrowLeft"].includes(e.key)) {
      e.preventDefault();
      move(S.focus - 1);
    }
  };

  const front = items[Math.min(focus, n - 1)];
  const shown = items[Math.min(isOpen ? openIndex : focus, n - 1)];
  const icon = isOpen ? "close" : fanned ? "stack" : "fan";

  return (
    <div ref={stage} className={`cdk${className ? " " + className : ""}`} style={{ "--pill": shown.glow } as React.CSSProperties}>
      <style>{css}</style>
      <div ref={ambient} className="cdk-ambient" style={{ background: `radial-gradient(closest-side, ${front.glow}, transparent)` }} aria-hidden="true" />
      <div
        className="cdk-cards"
        tabIndex={0}
        role="group"
        aria-roledescription="deck"
        aria-label={`${words.title}. ${words.one[0].toUpperCase() + words.one.slice(1)} ${focus + 1} of ${n}: ${front.describe}. Arrows move through the ${words.many}${lift ? ", Enter lifts it" : ""}.`}
        onPointerDown={onDown}
        onPointerMove={onMove}
        onPointerUp={onUp}
        onPointerCancel={onUp}
        onKeyDown={onKey}
      >
        {items.map((it, i) => (
          <div
            key={it.key}
            ref={(el) => {
              cards.current[i] = el;
            }}
            className="cdk-card"
            style={{ height: cardHeight, visibility: "hidden" }}
          >
            {it.card(i === focus)}
          </div>
        ))}
      </div>

      <div ref={read} className="cdk-read" aria-live="polite">
        <div className="cdk-ticks" aria-hidden="true">
          {n <= 30 && items.map((it, i) => <i key={it.key} className={i === focus ? "cdk-on" : undefined} />)}
          <span>
            {String(focus + 1).padStart(2, "0")} / {String(n).padStart(2, "0")}
          </span>
        </div>
        <div className="cdk-info" key={front.key}>
          {front.info}
        </div>
      </div>

      {lift && (
        <div ref={panelEl} className="cdk-panel" aria-hidden={!isOpen}>
          {items[Math.min(openIndex, n - 1)].panel}
        </div>
      )}

      <div className="cdk-bar">
        <button
          type="button"
          className="cdk-round"
          onClick={() => (isOpen ? close() : toggleFan())}
          aria-label={isOpen ? `Put the ${words.one} back` : fanned ? `Gather the ${words.many}` : `Fan the ${words.many} out`}
        >
          <span className="cdk-icon" data-k={icon} aria-hidden="true">
            <span className="cdk-i-fan">
              <i />
              <i />
              <i />
            </span>
            <span className="cdk-i-stack">
              <i />
              <i />
              <i />
            </span>
            <span className="cdk-i-close" />
          </span>
        </button>
        {action && (
        <button
          type="button"
          className="cdk-pill"
          aria-label={action.label}
          onClick={() => {
            tones(TONES.pick);
            action.perform(isOpen ? openIndex : focus);
          }}
        >
          <span>{action.title(isOpen ? openIndex : focus)}</span>
          <PulseStrip fast={isOpen} />
        </button>
        )}
      </div>
    </div>
  );
}

const css = `
.cdk{position:relative;width:100%;height:100%;min-height:600px;color:#f3f7f8;user-select:none;-webkit-user-select:none}
.cdk-ambient{position:absolute;left:50%;width:540px;height:620px;margin-left:-270px;pointer-events:none;filter:blur(40px);transition:background .8s ease}
.cdk-cards{position:absolute;left:0;right:0;top:0;bottom:70px;overflow:hidden;touch-action:none;cursor:grab;outline:none}
.cdk-cards *{cursor:inherit}
.cdk-cards:active{cursor:grabbing}
.cdk-cards:focus-visible{outline:2px solid rgba(255,255,255,.7);outline-offset:-4px;border-radius:18px}
.cdk-card{position:absolute;left:0;top:0;width:300px;transform-origin:50% 50%;will-change:transform}
/* the card's shadow, a soft dark ellipse rather than a live shadow */
.cdk-card::before{content:"";position:absolute;left:10%;right:10%;top:calc(92% - 9%);height:18%;border-radius:50%;z-index:-1;
  background:radial-gradient(closest-side,rgba(0,0,0,.9),rgba(0,0,0,0));filter:blur(11px);opacity:calc(.24 * (1 - var(--lift,0)));transform:translateY(30%)}
.cdk-read{position:absolute;left:0;right:0;bottom:70px;height:68px;display:flex;flex-direction:column;justify-content:flex-start;gap:10px;pointer-events:none;padding:0 6px}
.cdk-ticks{display:flex;align-items:flex-end;gap:5px;height:14px}
.cdk-ticks i{width:1.5px;height:7px;border-radius:1px;background:rgba(243,247,248,.25);transition:height .3s cubic-bezier(.3,1.3,.5,1),background .2s}
.cdk-ticks i.cdk-on{height:14px;background:#f3f7f8}
.cdk-ticks span{margin-left:6px;font-size:12px;font-weight:500;color:rgba(243,247,248,.6);font-variant-numeric:tabular-nums;line-height:1}
.cdk-info{animation:cdk-in .38s cubic-bezier(.3,1.2,.5,1)}
@keyframes cdk-in{from{opacity:0;transform:translateY(8px)}}
.cdk-panel{position:absolute;left:24px;right:24px;top:0;opacity:0;pointer-events:none}
.cdk-bar{position:absolute;left:-8px;right:-8px;bottom:4px;height:52px;display:flex;align-items:center;justify-content:space-between;gap:8px;padding:0 8px}
.cdk-round,.cdk-pill{border:0;font:inherit;cursor:pointer;transition:transform .25s cubic-bezier(.3,1.4,.5,1),background-color .8s ease}
.cdk-round:active,.cdk-pill:active{transform:scale(.92)}
.cdk-round:focus-visible,.cdk-pill:focus-visible{outline:2px solid #fff;outline-offset:3px}
.cdk-round{width:52px;height:52px;border-radius:26px;display:grid;place-items:center;color:#f3f7f8;
  background:rgba(255,255,255,.1);box-shadow:inset 0 0 0 1px rgba(255,255,255,.2);-webkit-backdrop-filter:blur(12px);backdrop-filter:blur(12px)}
.cdk-icon{position:relative;width:24px;height:24px}
.cdk-icon>span{position:absolute;inset:0;display:grid;place-items:center;transition:opacity .3s,transform .38s cubic-bezier(.3,1.3,.5,1);opacity:0;transform:scale(.4) rotate(-40deg)}
.cdk-icon[data-k="fan"] .cdk-i-fan,.cdk-icon[data-k="stack"] .cdk-i-stack,.cdk-icon[data-k="close"] .cdk-i-close{opacity:1;transform:none}
.cdk-i-fan i{position:absolute;left:8.4px;top:4px;width:7.2px;height:11.4px;border-radius:2.1px;background:rgba(243,247,248,.4);transform-origin:50% 144%}
.cdk-i-fan i:nth-child(1){transform:rotate(-27deg)}
.cdk-i-fan i:nth-child(2){transform:rotate(27deg)}
.cdk-i-fan i:nth-child(3){background:#f3f7f8;box-shadow:0 0 0 1.5px #0b0d12}
.cdk-i-stack{display:flex !important;flex-direction:column;align-items:center;justify-content:center;gap:1.4px}
.cdk-i-stack i{display:block;height:1.6px;border-radius:1px;background:#f3f7f8}
.cdk-i-stack i:nth-child(1){width:7px}
.cdk-i-stack i:nth-child(2){width:9.4px}
.cdk-i-stack i:nth-child(3){width:12px;height:9px;border-radius:2.4px}
.cdk-i-close::before,.cdk-i-close::after{content:"";position:absolute;left:5px;right:5px;top:50%;height:1.8px;margin-top:-.9px;border-radius:1px;background:#f3f7f8;transform:rotate(45deg)}
.cdk-i-close::after{transform:rotate(-45deg)}
.cdk-pill{flex:1;min-width:150px;height:52px;border-radius:26px;display:flex;align-items:center;justify-content:space-between;gap:12px;padding:0 20px 0 22px;
  color:#fff;font-size:15px;font-weight:600;letter-spacing:-.01em;white-space:nowrap;background:var(--pill);
  box-shadow:inset 0 1.5px 0 rgba(255,255,255,.55)}
.cdk-pulse{width:60px;height:25px;flex:none}
@media (prefers-reduced-motion:reduce){
  .cdk-info{animation:none}
  .cdk-ticks i,.cdk-icon>span{transition:none}
}
`;
