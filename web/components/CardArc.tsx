"use client";
// Construct Design · card-arc. Its motion is tuned by hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=card-arc

/**
 * CARD ARC, with Veya Health's cards
 *
 * A card picker shaped like the inside of a ring: tall cards stand on an arc, the ones at the sides lean in and grow a
 * little, the centre one sits highest, and at both ends the arc fades into ghost cards of frosted glass. Behind the
 * cards, horizontal streaks of coloured light shoot sideways.
 *
 * Turn it with the arrows, a drag (it carries your speed), a click on a side card, or the left and right keys; it
 * lands on a card with a small spring and says which one is chosen. Left alone it turns by itself every few seconds.
 *
 * Veya Health's version: the cards are the app's depth cards (My Health's board: a gradient from the lighter shade to the
 * card's colour, a lit top edge, white words), each a part of the app, in place of the design's halftone bank cards
 * (no dot screen); a card can carry the app's own 3D art for that part (a Lottie, `art`), drawn on the right between
 * its title and its words; the streaks are in the app's card colours; the site's font. The arc, its spring, the drag,
 * the ghosts, the streaks and the timing are the design's, untouched.
 *
 *   <CardArc cards={[{ title, text, line, tint: [colour, lighter], art? }, …]} />
 *
 * Props
 *   cards     { title, text, line, tint, art? }[]  title may have line breaks; art: a Lottie or picture
 *   start     the card in the centre at first                    0
 *   interval  seconds between turns while left alone             3.6
 *   streaks   how much light runs behind, 0–1.4                  1
 *   onChange  called with the card that comes to the centre
 *   sound     a soft tick as a card lands                        true
 *   autoplay  turns by itself, silently, while nobody is on it   true
 *
 * Keyboard: Tab to the arc, left and right turn it; the two round buttons do the same. The chosen card is announced.
 * Reduced motion: the arc changes card at once, still streaks.
 * Sound: silent until the visitor interacts, when `sound` is false, and under <html data-cd-mute="1">.
 */

import { useCallback, useEffect, useRef, useState, type CSSProperties, type KeyboardEvent as ReactKeyboardEvent } from "react";
import Art from "./Art";

export type ArcCard = { title: string; text: string; line: string; tint: [string, string]; art?: string };
type Props = {
  cards: ArcCard[];
  start?: number;
  interval?: number;
  streaks?: number;
  onChange?: (card: ArcCard, index: number) => void;
  sound?: boolean;
  autoplay?: boolean;
};

const STEP = 14; // degrees between cards on the ring
const r2 = (n: number) => Math.round(n * 100) / 100;

/* ------------------------------------------------------------------ sound */
function useTick(on: boolean) {
  const ctx = useRef<AudioContext | null>(null);
  useEffect(() => () => void ctx.current?.close().catch(() => {}), []);
  return useCallback(() => {
    if (!on || typeof window === "undefined") return;
    if (document.documentElement.dataset.cdMute === "1") return;
    const ua = (navigator as unknown as { userActivation?: { hasBeenActive: boolean } }).userActivation;
    if (ua && !ua.hasBeenActive) return;
    try {
      const AC = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
      if (!AC) return;
      const a = (ctx.current ??= new AC());
      if (a.state === "suspended") void a.resume();
      const t = a.currentTime;
      const amp = a.createGain();
      amp.gain.setValueAtTime(0.0001, t);
      amp.gain.exponentialRampToValueAtTime(0.03, t + 0.004);
      amp.gain.exponentialRampToValueAtTime(0.0001, t + 0.028);
      amp.connect(a.destination);
      const o = a.createOscillator();
      o.type = "sine";
      o.frequency.setValueAtTime(1700, t);
      o.frequency.exponentialRampToValueAtTime(1100, t + 0.028);
      o.connect(amp);
      o.start(t);
      o.stop(t + 0.04);
    } catch {
      /* no sound is fine */
    }
  }, [on]);
}

/* ------------------------------------------------------------------ streaks
   drawn small and scaled up: the scaling is the motion blur. In the app's card colours. */
type Streak = { x: number; y: number; len: number; th: number; v: number; c: string; a: number; ph: number };
const COLS = ["196,182,246", "167,146,239", "31,165,186", "239,138,184", "241,162,95", "111,168,224", "142,211,199"];
function seedStreaks(w: number, h: number, count: number): Streak[] {
  let s = 11;
  const rnd = () => (s = (s * 16807) % 2147483647) / 2147483647;
  return Array.from({ length: count }, (_, i) => ({
    x: rnd() * w, y: h * (0.1 + 0.8 * rnd()), len: w * (0.05 + 0.16 * rnd()), th: 1.1 + 3 * rnd() * rnd(),
    v: (rnd() < 0.5 ? -1 : 1) * w * (0.015 + 0.06 * rnd()), c: COLS[i % COLS.length], a: 0.7 + 0.3 * rnd(), ph: rnd() * 6.28,
  }));
}
function drawStreaks(ctx: CanvasRenderingContext2D, list: Streak[], w: number, h: number, t: number, amount: number) {
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.clearRect(0, 0, w, h);
  ctx.globalCompositeOperation = "lighter";
  for (const s of list) {
    const span = w + s.len * 2;
    const x = ((((s.x + s.v * t) % span) + span) % span) - s.len;
    const pulse = 0.62 + 0.38 * Math.sin(t * 0.9 + s.ph);
    const a = s.a * pulse * amount;
    if (a < 0.02) continue;
    const len = s.len * (0.75 + 0.35 * pulse);
    const g = ctx.createLinearGradient(x, 0, x + len, 0);
    g.addColorStop(0, `rgba(${s.c},0)`);
    g.addColorStop(s.v > 0 ? 0.72 : 0.28, `rgba(${s.c},${r2(Math.min(1, a))})`);
    g.addColorStop(1, `rgba(${s.c},0)`);
    ctx.fillStyle = g;
    ctx.fillRect(x, s.y - s.th / 2, len, s.th);
    if (s.th > 1.6) {
      ctx.fillStyle = `rgba(255,250,235,${r2(Math.min(1, a * 0.5))})`;
      ctx.fillRect(x + len * 0.28, s.y - 0.4, len * 0.5, 0.8);
    }
  }
  ctx.globalCompositeOperation = "source-over";
}

export default function CardArc({ cards, start = 0, interval = 3.6, streaks = 1, onChange, sound = true, autoplay = true }: Props) {
  const list = cards;
  const N = list.length;
  const root = useRef<HTMLDivElement>(null);
  const stage = useRef<HTMLDivElement>(null);
  const streakCv = useRef<HTMLCanvasElement>(null);
  const cardEls = useRef<(HTMLDivElement | null)[]>([]);
  const s0 = ((Math.round(start) % N) + N) % N;
  const [center, setCenter] = useState(s0);
  const tick = useTick(sound);
  const api = useRef({ go: (_d: number, _user: boolean) => {} });
  const live = useRef({ interval, streaks, autoplay, onChange, tick, list });
  live.current = { interval, streaks, autoplay, onChange, tick, list };
  const key = list.map((c) => c.title).join("|");

  useEffect(() => {
    const el = root.current, st = stage.current, sc = streakCv.current;
    if (!el || !st || !sc) return;
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)");
    const wrap = (v: number) => ((((v + N / 2) % N) + N) % N) - N / 2;
    let seen = true, raf = 0, prev = 0, T = 0, frameNo = 0;
    let lastTouch = -1e9, nextTurn = 2.4;
    let off = s0, vel = 0, target = s0, centreIdx = s0;
    let drag: { x: number; off: number; id: number; moved: boolean; t: number; v: number; hit: number } | null = null;
    let cw = 128, ch = 186, sw = 160, sh = 60;
    let streakList: Streak[] = [];
    const sctx = sc.getContext("2d");

    const rebuild = () => {
      const c0 = cardEls.current[0];
      if (!c0) return;
      cw = c0.offsetWidth || cw;
      ch = c0.offsetHeight || ch;
      sw = Math.max(60, Math.round(sc.offsetWidth / 2.5));
      sh = Math.max(24, Math.round(sc.offsetHeight / 2.5));
      sc.width = sw;
      sc.height = sh;
      streakList = seedStreaks(sw, sh, 30);
      if (sctx) drawStreaks(sctx, streakList, sw, sh, T + 3, live.current.streaks);
    };

    const spacing = () => cw * 1.04;
    const place = () => {
      const R = spacing() / Math.sin((STEP * Math.PI) / 180);
      let best = 0, bestD = 9;
      list.forEach((_, i) => {
        const c = cardEls.current[i];
        if (!c) return;
        const s = wrap(i - off), as = Math.abs(s);
        if (as < bestD) { bestD = as; best = i; }
        const a = (s * STEP * Math.PI) / 180;
        const near = Math.max(0, 1 - as);
        const ghost = Math.min(1, Math.max(0, (as - 1.15) / 0.7));
        const vis = Math.min(1, Math.max(0, (2.75 - as) / 0.55));
        c.style.transform = `translate3d(${r2(R * Math.sin(a))}px, ${r2(-ch * 0.05 * near)}px, ${r2(R * (1 - Math.cos(a)))}px) rotateY(${r2(-s * STEP)}deg) scale(${r2(1 - ghost * 0.08)})`;
        c.style.opacity = String(r2(vis));
        c.style.zIndex = String(10 - Math.round(as * 2));
        c.style.setProperty("--g", String(r2(ghost)));
        c.style.visibility = vis < 0.01 ? "hidden" : "visible";
      });
      if (best !== centreIdx) {
        centreIdx = best;
        setCenter(best);
        const card = live.current.list[best];
        if (card) live.current.onChange?.(card, best);
      }
    };
    const frame = (dt: number, now: number) => {
      T += dt / 1000;
      frameNo++;
      if (live.current.autoplay && now - lastTouch > 6000 && !drag) {
        nextTurn -= dt / 1000;
        if (nextTurn <= 0) { nextTurn = Math.max(1.5, live.current.interval); target += 1; }
      }
      if (!drag) {
        const a = (target - off) * 70 - vel * 13;
        vel += a * (dt / 1000);
        off += vel * (dt / 1000);
        if (Math.abs(target - off) < 0.0005 && Math.abs(vel) < 0.001) { off = target; vel = 0; }
      }
      place();
      if (frameNo % 2 === 0 && sctx) drawStreaks(sctx, streakList, sw, sh, T, live.current.streaks);
    };
    const loop = (now: number) => {
      raf = 0;
      const dt = Math.min(50, now - (prev || now));
      prev = now;
      frame(dt, now);
      if (seen && !document.hidden && !reduced.matches) raf = requestAnimationFrame(loop);
      else prev = 0;
    };
    const kick = () => {
      if (reduced.matches) { off = target; vel = 0; place(); return; }
      if (!raf && seen && !document.hidden) raf = requestAnimationFrame(loop);
    };
    api.current.go = (d: number, user: boolean) => {
      if (user) { lastTouch = performance.now(); nextTurn = live.current.interval; live.current.tick(); }
      target = Math.round(target + d);
      kick();
    };

    const now = () => performance.now();
    const down = (e: PointerEvent) => {
      if ((e.target as HTMLElement).closest("button")) return;
      lastTouch = now();
      const hitEl = (e.target as HTMLElement).closest("[data-crc-i]") as HTMLElement | null;
      drag = { x: e.clientX, off, id: e.pointerId, moved: false, t: now(), v: 0, hit: hitEl ? Number(hitEl.dataset.crcI) : -1 };
      vel = 0;
      try { st.setPointerCapture(e.pointerId); } catch { /* fine */ }
    };
    const move = (e: PointerEvent) => {
      if (!drag || e.pointerId !== drag.id) return;
      lastTouch = now();
      const k = el.getBoundingClientRect().width / (el.offsetWidth || 1) || 1;
      const dx = (e.clientX - drag.x) / k;
      if (Math.abs(dx) > 4) drag.moved = true;
      const n = drag.off - dx / spacing();
      drag.v = (n - off) / Math.max(1, now() - drag.t);
      drag.t = now();
      off = n;
      place();
      kick();
    };
    const up = (e: PointerEvent) => {
      if (!drag || e.pointerId !== drag.id) return;
      const d = drag;
      drag = null;
      if (d.moved) {
        const t2 = Math.round(off + Math.max(-0.8, Math.min(0.8, d.v * 120)));
        if (t2 !== target) live.current.tick();
        target = t2;
        vel = d.v * 500;
        if (reduced.matches) { off = target; vel = 0; place(); }
      } else if (d.hit >= 0) {
        const s = Math.round(wrap(d.hit - off));
        if (s !== 0) api.current.go(s, true);
      }
      kick();
    };
    st.addEventListener("pointerdown", down);
    st.addEventListener("pointermove", move);
    st.addEventListener("pointerup", up);
    st.addEventListener("pointercancel", up);
    const touch = () => { lastTouch = now(); };
    el.addEventListener("pointerenter", touch);
    const ro = new ResizeObserver(() => { rebuild(); place(); });
    ro.observe(el);
    const io = new IntersectionObserver(([e]) => { seen = e.isIntersecting; kick(); });
    io.observe(el);
    document.addEventListener("visibilitychange", kick);
    reduced.addEventListener?.("change", kick);
    rebuild();
    place();
    kick();
    return () => {
      cancelAnimationFrame(raf);
      ro.disconnect();
      io.disconnect();
      document.removeEventListener("visibilitychange", kick);
      reduced.removeEventListener?.("change", kick);
      st.removeEventListener("pointerdown", down);
      st.removeEventListener("pointermove", move);
      st.removeEventListener("pointerup", up);
      st.removeEventListener("pointercancel", up);
      el.removeEventListener("pointerenter", touch);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, N]);

  const onKey = (e: ReactKeyboardEvent) => {
    if (e.key === "ArrowRight") { e.preventDefault(); api.current.go(1, true); }
    else if (e.key === "ArrowLeft") { e.preventDefault(); api.current.go(-1, true); }
  };
  const cur = list[center] ?? list[0];

  return (
    <div ref={root} className="crc-root">
      <style>{css}</style>
      <div className="crc-in">
        <div className="crc-view">
          <canvas ref={streakCv} className="crc-streaks" aria-hidden />
          <div ref={stage} className="crc-stage" tabIndex={0} role="group" aria-roledescription="carousel" aria-label="More in the app. Left and right arrows turn the arc." onKeyDown={onKey}>
            {list.map((c, i) => (
              <div key={c.title} ref={(n) => { cardEls.current[i] = n; }} className="crc-card" data-crc-i={i} aria-hidden={i !== center} style={{ "--b": c.tint[0], "--l": c.tint[1] } as CSSProperties}>
                <div className="crc-face">
                  {c.art && <Art src={c.art} className="crc-art" />}
                  <b>{c.title}</b>
                  <div>
                    <p>{c.text}</p>
                    <span>{c.line}</span>
                  </div>
                </div>
                <i className="crc-glass" />
              </div>
            ))}
          </div>
        </div>
        <div className="crc-bar">
          <button type="button" className="crc-btn" aria-label="Previous" onClick={() => api.current.go(-1, true)}>
            <svg viewBox="0 0 12 12" aria-hidden><path d="M7.4 2.6 4 6l3.4 3.4" /></svg>
          </button>
          <p className="crc-now" aria-live="polite">
            <span className="crc-dot" style={{ background: cur.tint[0], color: cur.tint[0] }} />
            <span key={center} className="crc-who">{cur.title.replace(/\n/g, " ")} ·· {cur.line}</span>
          </p>
          <button type="button" className="crc-btn" aria-label="Next" onClick={() => api.current.go(1, true)}>
            <svg viewBox="0 0 12 12" aria-hidden><path d="M4.6 2.6 8 6 4.6 9.4" /></svg>
          </button>
        </div>
      </div>
    </div>
  );
}

/* the design's CSS; the card itself is the app's depth card (gradient from the lighter shade to the colour at 62%, a lit
   top edge, white words), fading to frosted glass at the ends of the arc as the design's cards do */
const css = `
.crc-root { width: min(100%, 1040px); aspect-ratio: 440 / 300; container-type: inline-size; position: relative; font-family: inherit; color: #fff; user-select: none; -webkit-user-select: none; }
.crc-root *, .crc-root *::before, .crc-root *::after { box-sizing: border-box; }
.crc-in { --cw: 25cqw; --ch: calc(var(--cw) * 1.45); position: absolute; inset: 0; overflow: hidden;
  -webkit-mask-image: linear-gradient(90deg, transparent, #000 9%, #000 91%, transparent); mask-image: linear-gradient(90deg, transparent, #000 6%, #000 94%, transparent); }
.crc-view { position: absolute; left: 0; right: 0; top: 0; height: calc(13cqw + var(--ch) * .93);
  -webkit-mask-image: linear-gradient(180deg, #000 80%, transparent 100%); mask-image: linear-gradient(180deg, #000 80%, transparent 100%); }
.crc-streaks { position: absolute; left: 0; top: calc(12cqw); width: 100%; height: calc(var(--ch) * .85); filter: blur(1.1px) saturate(1.2); pointer-events: none;
  -webkit-mask-image: linear-gradient(180deg, transparent, #000 20%, #000 80%, transparent); mask-image: linear-gradient(180deg, transparent, #000 20%, #000 80%, transparent); }
.crc-stage { position: absolute; left: 0; right: 0; top: 13cqw; height: var(--ch); perspective: calc(var(--cw) * 5.4); perspective-origin: 50% 100%;
  touch-action: pan-y; cursor: grab; outline: none; border-radius: 14px; }
.crc-stage:active { cursor: grabbing; }
.crc-stage:focus-visible { box-shadow: 0 0 0 2px rgba(196,182,246,.7); }
.crc-card { --g: 0; position: absolute; left: calc(50% - var(--cw) / 2); top: 0; width: var(--cw); height: var(--ch); border-radius: calc(var(--cw) * .075); overflow: hidden;
  will-change: transform; font-size: calc(var(--cw) * .066);
  background: linear-gradient(162deg, var(--l) 0%, var(--b) 62%);
  box-shadow: 0 22px 40px -22px rgba(0,0,0,calc(.9 - var(--g) * .9)), inset 0 1px 0 rgba(255,255,255,calc(.45 - var(--g) * .45)); }
.crc-face { position: absolute; inset: 0; padding: 1.3em 1.2em calc(var(--ch) * .14); display: flex; flex-direction: column; justify-content: space-between; opacity: calc(1 - var(--g) * 1.4); }
.crc-art { position: absolute; right: .7em; top: 30%; width: 36%; aspect-ratio: 1; display: flex; align-items: center; justify-content: center; pointer-events: none; }
.crc-art img, .crc-art svg { max-width: 100%; max-height: 100%; }
.crc-face b { font-size: 1.62em; font-weight: 600; letter-spacing: -.03em; line-height: 1.1; white-space: pre-line; }
.crc-face p { margin: 0 0 .7em; font-size: .9em; line-height: 1.42; font-weight: 500; opacity: .92; }
.crc-face span { font-size: .8em; font-weight: 600; opacity: .82; }
.crc-glass { position: absolute; inset: 0; border-radius: inherit; pointer-events: none; opacity: var(--g);
  background: linear-gradient(180deg, rgba(40,40,52,.9), rgba(24,24,32,.88) 45%, rgba(18,18,24,.86));
  box-shadow: inset 0 1px 0 rgba(255,255,255,.16), inset 0 0 0 1px rgba(255,255,255,.07); -webkit-backdrop-filter: blur(3px); backdrop-filter: blur(3px); }
.crc-bar { position: absolute; left: 0; right: 0; bottom: 5cqw; display: flex; align-items: center; justify-content: center; gap: 12px; }
.crc-btn { width: 30px; height: 30px; border-radius: 50%; border: 0; padding: 0; display: grid; place-items: center; cursor: pointer; color: #ececf1; background: #1b1b22;
  box-shadow: inset 0 0 0 1px rgba(255,255,255,.07); transition: transform .2s cubic-bezier(.3,1.4,.5,1), background .2s; }
.crc-btn:hover { background: #26262e; }
.crc-btn:active { transform: scale(.9); }
.crc-btn:focus-visible { outline: 2px solid #c4b6f6; outline-offset: 2px; }
.crc-btn svg { width: 12px; height: 12px; fill: none; stroke: currentColor; stroke-width: 1.6; stroke-linecap: round; stroke-linejoin: round; }
.crc-now { margin: 0; min-width: 168px; display: flex; align-items: center; justify-content: center; gap: 8px; font-size: 12.5px; font-weight: 500; color: #c9c9d2; font-variant-numeric: tabular-nums; white-space: nowrap; overflow: hidden; }
.crc-dot { width: 7px; height: 7px; border-radius: 50%; flex: none; transition: background .3s; box-shadow: 0 0 10px currentColor; }
.crc-who { display: inline-block; animation: crc-in .4s cubic-bezier(.3,1.3,.5,1); }
@keyframes crc-in { from { opacity: 0; transform: translateY(6px); } }
/* phone: bigger cards on a taller stage, so the words stay readable */
@media (max-width: 640px) { .crc-root { aspect-ratio: 390 / 470; } }
@container (max-width: 640px) { .crc-in { --cw: 52cqw; } }
@media (prefers-reduced-motion: reduce) { .crc-who { animation: none; } }
`;
