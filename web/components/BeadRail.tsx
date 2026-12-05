"use client";
// Construct Design · bead-rail. Its motion is tuned by hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=bead-rail

/**
 * BEAD RAIL
 *
 * A quantity you count the old way: beads on a rail. Slide one across and it
 * takes every bead in its path with it; flick it and it carries its speed,
 * knocks into the others and passes the blow along. Beads let go short of the
 * middle slide back home. The ones on the left are the number.
 *
 * One file, React only. Paste it anywhere in a React 18+ project.
 *
 *   <BeadRail label="seats" defaultValue={4} count={10} idle={false} onChange={setSeats} />
 *
 * Props
 *   label         what is being counted (after the number)     "seats"
 *   value         controlled value (leave out for uncontrolled)
 *   defaultValue  starting value when uncontrolled             4
 *   count         how many beads there are (the maximum)       10
 *   onChange      called with the new value
 *   tone          the colour of the counted beads              "#1f8a5b"
 *   sound         a clack when beads meet, louder the harder they hit   true
 *   idle          flicks its own beads while nobody touches it (turn off in a product)  true
 *   readOnly      a bar, not a control: no number above, beads can't be moved, read as `ariaLabel`   false
 *   ariaLabel     what it says to a screen reader when readOnly
 *
 * Keyboard: Tab to the rail; Right/Up flicks one more across, Left/Down sends
 * one back, Home and End move them all. It is a role="slider".
 * Reduced motion: the keys move beads at once; dragging still works by hand.
 *
 * Veya Health's version: the counted beads in My Health's purple (#A792EF); the number, posts and rod follow the text
 * colour around it (currentColor), so it sits on the site's dark sections as well as its white ones, and the uncounted
 * beads take --bdr-off (white by default). The site's font. Motion and timing are the design's, untouched.
 */

import { useCallback, useEffect, useRef, useState, type CSSProperties } from "react";

/* ------------------------------------------------------------------ sound
   A tiny synthesized click, made in the browser (no audio files, nothing to
   load). Silent when `sound` is false, when the page sets
   <html data-cd-mute="1">, and until the visitor has interacted with the
   page. The AudioContext is created on the first sound, not before.
   To make the block silent for good, delete this hook and its calls. */
type Blip = {
  f: number; //          start frequency, Hz (for noise: the band's centre)
  to?: number; //        glide to this frequency over the sound
  d?: number; //         length in seconds (≤ 0.06)
  g?: number; //         peak gain (capped at 0.06)
  type?: OscillatorType; // "sine" | "triangle" | "square" | "sawtooth"
  noise?: boolean; //    a filtered noise burst instead of a tone (clicks, taps)
  at?: number; //        start this many seconds from now
};
function useBlip(on: boolean) {
  const ctx = useRef<AudioContext | null>(null);
  useEffect(() => () => void ctx.current?.close().catch(() => {}), []);
  return useCallback(
    (b: Blip) => {
      if (!on || typeof window === "undefined") return;
      if (document.documentElement.dataset.cdMute === "1") return;
      const ua = (navigator as unknown as { userActivation?: { hasBeenActive: boolean } }).userActivation;
      if (ua && !ua.hasBeenActive) return;
      try {
        const AC =
          window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
        if (!AC) return;
        const a = (ctx.current ??= new AC());
        if (a.state === "suspended") void a.resume();
        const t = a.currentTime + (b.at ?? 0);
        const d = Math.min(b.d ?? 0.035, 0.06);
        const amp = a.createGain();
        amp.gain.setValueAtTime(0.0001, t);
        amp.gain.exponentialRampToValueAtTime(Math.min(b.g ?? 0.035, 0.06), t + 0.003);
        amp.gain.exponentialRampToValueAtTime(0.0001, t + d);
        amp.connect(a.destination);
        let src: AudioScheduledSourceNode;
        if (b.noise) {
          const buf = a.createBuffer(1, Math.ceil(a.sampleRate * d), a.sampleRate);
          const ch = buf.getChannelData(0);
          for (let i = 0; i < ch.length; i++) ch[i] = Math.random() * 2 - 1;
          const n = a.createBufferSource();
          n.buffer = buf;
          const bp = a.createBiquadFilter();
          bp.type = "bandpass";
          bp.frequency.value = b.f;
          bp.Q.value = 1.4;
          n.connect(bp).connect(amp);
          src = n;
        } else {
          const o = a.createOscillator();
          o.type = b.type ?? "sine";
          o.frequency.setValueAtTime(b.f, t);
          if (b.to) o.frequency.exponentialRampToValueAtTime(b.to, t + d);
          o.connect(amp);
          src = o;
        }
        src.start(t);
        src.stop(t + d + 0.01);
      } catch {
        /* sound is a nicety; never let it break the block */
      }
    },
    [on],
  );
}

/* ------------------------------------------------------------- idle self-play
   While nobody is touching the block (and it is on screen) `play` runs every
   `every` ms, so a tile in a gallery shows what it does. The pointer arriving,
   or keyboard focus, stops it at once (`stop`). It never calls onChange and
   never makes a sound. In a real product pass idle={false}, or delete this. */
function useIdle(
  root: { current: HTMLElement | null },
  on: boolean,
  every: number,
  play: (n: number) => void,
  stop: () => void,
) {
  const fn = useRef({ play, stop });
  useEffect(() => {
    fn.current = { play, stop };
  });
  useEffect(() => {
    const el = root.current;
    if (!on || !el || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    let seen = true;
    let hot = false;
    let n = 0;
    let timer = 0;
    const io = new IntersectionObserver((e) => (seen = e[0]?.isIntersecting ?? true));
    io.observe(el);
    const loop = () => {
      if (seen && !hot && !document.hidden) fn.current.play(n++);
      timer = window.setTimeout(loop, every);
    };
    const enter = () => {
      hot = true;
      clearTimeout(timer);
      fn.current.stop();
    };
    const leave = () => {
      hot = false;
      clearTimeout(timer);
      timer = window.setTimeout(loop, 2400);
    };
    el.addEventListener("pointerenter", enter);
    el.addEventListener("pointerleave", leave);
    el.addEventListener("focusin", enter);
    el.addEventListener("focusout", leave);
    timer = window.setTimeout(loop, 1100);
    return () => {
      io.disconnect();
      clearTimeout(timer);
      el.removeEventListener("pointerenter", enter);
      el.removeEventListener("pointerleave", leave);
      el.removeEventListener("focusin", enter);
      el.removeEventListener("focusout", leave);
    };
  }, [root, on, every]);
}

type Props = {
  label?: string;
  value?: number;
  defaultValue?: number;
  count?: number;
  onChange?: (value: number) => void;
  tone?: string;
  sound?: boolean;
  idle?: boolean;
  readOnly?: boolean;
  ariaLabel?: string;
};

const W = 318; // the free length of the rail, px
const B = 22; // one bead and the hair of air beside it
const PULL = 1500; // the rail leans a bead toward the nearer end, px/s²
const RUB = 3; // friction, 1/s

export default function BeadRail({
  label = "seats",
  value,
  defaultValue = 4,
  count = 10,
  onChange,
  tone = "#a792ef",
  sound = true,
  idle = true,
  readOnly = false,
  ariaLabel,
}: Props) {
  const n = Math.max(2, Math.min(13, Math.round(count)));
  const blip = useBlip(sound);
  const quiet = useRef(false);
  const [inner, setInner] = useState(defaultValue);
  const val = Math.max(0, Math.min(n, value ?? inner));
  const root = useRef<HTMLDivElement>(null);
  const els = useRef<(HTMLSpanElement | null)[]>([]);
  const [held, setHeld] = useState(-1);
  // Bead i lives between lo(i) (everything packed left) and hi(i) (packed right).
  const lo = (i: number) => i * B;
  const hi = (i: number) => W - (n - i) * B;
  const gap = W - n * B; // the empty stretch a bead crosses; past half of it, it counts
  const [start] = useState(val); // where the beads are drawn before the physics takes over
  const [s] = useState(() => ({
    x: [] as number[],
    v: [] as number[],
    n: 0,
    count: val,
    drag: -1,
    grab: 0,
    px: 0,
    pt: 0,
    pv: 0,
    said: 0,
  }));
  if (s.n !== n) {
    // first render, or the number of beads changed: lay them out at rest
    s.n = n;
    s.count = val;
    s.x = Array.from({ length: n }, (_, i) => (i < val ? lo(i) : hi(i)));
    s.v = s.x.map(() => 0);
  }
  const run = useRef(() => {});
  const live = useRef({ val, value, onChange });
  useEffect(() => {
    live.current = { val, value, onChange };
  });

  const clack = useCallback(
    (speed: number) => {
      const now = performance.now();
      if (quiet.current || speed < 110 || now - s.said < 34) return;
      s.said = now;
      blip({ f: 1700 + Math.min(900, speed * 0.5), noise: true, d: 0.022, g: Math.min(0.06, 0.012 + speed / 26000) });
      blip({ f: 520, to: 380, d: 0.03, g: Math.min(0.03, speed / 40000) });
    },
    [blip, s],
  );

  useEffect(() => {
    let raf = 0;
    let last = 0;
    const paint = () => {
      let c = 0;
      for (let i = 0; i < n; i++) {
        const el = els.current[i];
        const on = s.x[i]! < lo(i) + gap / 2;
        if (on) c++;
        if (!el) continue;
        el.style.transform = `translate3d(${s.x[i]!.toFixed(2)}px,0,0)`;
        if (el.dataset.on !== (on ? "1" : "0")) el.dataset.on = on ? "1" : "0";
      }
      if (c !== s.count) {
        s.count = c;
        const l = live.current;
        if (l.value === undefined) setInner(c);
        if (!quiet.current && c !== l.val) l.onChange?.(c);
      }
    };
    const tick = (now: number) => {
      const dt = Math.min(0.032, (now - last) / 1000);
      last = now;
      const h = dt / 4;
      let busy = s.drag >= 0;
      for (let step = 0; step < 4; step++) {
        for (let i = 0; i < n; i++) {
          if (i === s.drag) continue;
          const home = s.x[i]! < lo(i) + gap / 2 ? lo(i) : hi(i);
          if (s.x[i] === home && s.v[i] === 0) continue;
          s.v[i] = s.v[i]! + ((home < s.x[i]! ? -PULL : PULL) - RUB * s.v[i]!) * h;
          s.x[i] = s.x[i]! + s.v[i]! * h;
        }
        // beads cannot pass through each other: the one being held wins, two free ones share the blow
        for (let pass = 0; pass < n; pass++) {
          for (let i = 0; i < n - 1; i++) {
            const over = s.x[i]! + B - s.x[i + 1]!;
            if (over <= 0) continue;
            const rel = s.v[i]! - s.v[i + 1]!;
            if (i === s.drag) {
              s.x[i + 1] = s.x[i]! + B;
              if (rel > 0) (s.v[i + 1] = s.v[i]!), clack(rel);
            } else if (i + 1 === s.drag) {
              s.x[i] = s.x[i + 1]! - B;
              if (rel > 0) (s.v[i] = s.v[i + 1]!), clack(rel);
            } else {
              s.x[i] = s.x[i]! - over / 2;
              s.x[i + 1] = s.x[i + 1]! + over / 2;
              if (rel > 0) {
                const e = rel > 90 ? 0.34 : 0; // a real knock bounces, a nudge just pushes
                const a = s.v[i]!;
                const b = s.v[i + 1]!;
                s.v[i] = ((1 - e) * a + (1 + e) * b) / 2;
                s.v[i + 1] = ((1 + e) * a + (1 - e) * b) / 2;
                clack(rel);
              }
            }
          }
        }
        // the ends of the rail (for a bead: its own place in the packed row)
        for (let i = 0; i < n; i++) {
          if (i === s.drag) continue;
          const [a, b] = [lo(i), hi(i)];
          if (s.x[i]! <= a || s.x[i]! >= b) {
            const wall = s.x[i]! <= a ? a : b;
            const into = wall === a ? -s.v[i]! : s.v[i]!;
            s.x[i] = wall;
            if (into > 130) (s.v[i] = (wall === a ? 1 : -1) * into * 0.26), clack(into);
            else if (into >= 0) s.v[i] = 0;
          }
          if (Math.abs(s.v[i]!) > 2 || (s.x[i] !== a && s.x[i] !== b)) busy = true;
        }
      }
      paint();
      raf = busy ? requestAnimationFrame(tick) : 0;
    };
    run.current = () => {
      if (raf) return;
      last = performance.now();
      raf = requestAnimationFrame(tick);
    };
    paint();
    run.current();
    return () => {
      cancelAnimationFrame(raf);
      raf = 0;
      run.current = () => {};
    };
  }, [n, s, clack]); // (lo, hi and gap only depend on n)

  // Move beads without a hand: the keyboard, the idle loop, a controlled value.
  const send = useCallback(
    (to: number, speed: number) => {
      const c = s.count;
      const t = Math.max(0, Math.min(n, to));
      if (t === c) return;
      if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
        for (let i = 0; i < n; i++) (s.x[i] = i < t ? lo(i) : hi(i)), (s.v[i] = 0);
      } else if (t > c) for (let i = c; i < t; i++) s.v[i] = -speed; // flick the ones that should cross
      else for (let i = t; i < c; i++) s.v[i] = speed;
      run.current();
    },
    [n, s], // (lo and hi only depend on n)
  );
  useEffect(() => {
    if (value !== undefined && s.drag < 0 && value !== s.count) send(value, 1300);
  }, [value, s, send]);

  const local = (e: { clientX: number }) => e.clientX - root.current!.querySelector(".bdr-rail")!.getBoundingClientRect().left;
  const drop = () => {
    if (s.drag < 0) return;
    s.v[s.drag] = Math.max(-2800, Math.min(2800, s.pv)); // it leaves with the speed of your hand
    s.drag = -1;
    setHeld(-1);
    run.current();
  };

  // Idle: four beads over, one at a time, then one shove sends them all back.
  useIdle(
    root,
    idle && !readOnly,
    1250,
    (k) => {
      if (s.drag >= 0) return;
      quiet.current = true;
      const base = Math.min(n - 4, Math.max(0, defaultValue));
      if (k % 5 < 4) send(Math.min(n, s.count + 1), 1050);
      else send(base, 1500);
    },
    () => {
      quiet.current = false;
    },
  );

  return (
    <>
      <style>{css}</style>
      <div ref={root} className={readOnly ? "bdr bdr-still" : "bdr"} style={{ "--tone": tone } as CSSProperties}>
        {!readOnly && (
          <div className="bdr-read" aria-hidden>
            <span className="bdr-num" key={val}>
              {val}
            </span>
            <span className="bdr-label">{label}</span>
          </div>
        )}
        <div
          className="bdr-rail"
          {...(readOnly
            ? { role: "img", "aria-label": ariaLabel ?? `${val} of ${n} ${label}` }
            : { role: "slider", tabIndex: 0, "aria-label": label, "aria-valuemin": 0, "aria-valuemax": n, "aria-valuenow": val })}
          onKeyDown={(e) => {
            if (readOnly) return;
            const to =
              e.key === "ArrowRight" || e.key === "ArrowUp" ? s.count + 1
              : e.key === "ArrowLeft" || e.key === "ArrowDown" ? s.count - 1
              : e.key === "Home" ? 0
              : e.key === "End" ? n
              : null;
            if (to === null) return;
            e.preventDefault();
            quiet.current = false;
            send(to, e.key === "Home" || e.key === "End" ? 1700 : 1100);
          }}
          onPointerMove={(e) => {
            const i = s.drag;
            if (i < 0) return;
            const x = Math.max(lo(i), Math.min(hi(i), local(e) - s.grab));
            const dt = Math.max(1, e.timeStamp - s.pt) / 1000;
            s.pv = s.pv * 0.55 + ((x - s.px) / dt) * 0.45;
            s.px = x;
            s.pt = e.timeStamp;
            s.x[i] = x;
            s.v[i] = s.pv;
          }}
          onPointerUp={drop}
          onPointerCancel={drop}
        >
          <span className="bdr-post" />
          <span className="bdr-rod" />
          <span className="bdr-post bdr-right" />
          <span className="bdr-beads">
            {Array.from({ length: n }, (_, i) => (
              <span
                key={i}
                ref={(el) => {
                  els.current[i] = el;
                }}
                className="bdr-bead"
                data-on={i < start ? "1" : "0"}
                data-held={held === i}
                style={{ transform: `translate3d(${(i < start ? lo(i) : hi(i)).toFixed(2)}px,0,0)` }}
                onPointerDown={(e) => {
                  if (readOnly || e.button !== 0) return;
                  e.currentTarget.parentElement!.parentElement!.setPointerCapture(e.pointerId);
                  quiet.current = false;
                  s.drag = i;
                  s.grab = local(e) - s.x[i]!;
                  s.px = s.x[i]!;
                  s.pt = e.timeStamp;
                  s.pv = 0;
                  s.v[i] = 0;
                  setHeld(i);
                  run.current();
                }}
              />
            ))}
          </span>
        </div>
      </div>
    </>
  );
}

const css = `
.bdr {
  display: inline-grid;
  justify-items: center;
  gap: 22px;
  color: inherit;
  font-family: inherit;
}
.bdr-read { display: flex; align-items: baseline; gap: 8px; }
.bdr-num {
  display: inline-block;
  min-width: 0.62em;
  text-align: right;
  font-size: 56px;
  font-weight: 500;
  line-height: 1;
  letter-spacing: -0.04em;
  font-variant-numeric: tabular-nums;
  transform-origin: 50% 80%;
  animation: bdr-pop 300ms cubic-bezier(.3, 1.5, .5, 1);
}
@keyframes bdr-pop { from { transform: translateY(5px) scale(0.94); } }
.bdr-label { font-size: 15px; font-weight: 500; color: color-mix(in srgb, currentColor 58%, transparent); }

.bdr-rail {
  position: relative;
  width: 334px;   /* 318 of rail and an 8px post at each end */
  height: 64px;
  border-radius: 12px;
  outline: none;
  touch-action: none;
  user-select: none;
  -webkit-user-select: none;
  -webkit-tap-highlight-color: transparent;
}
.bdr-rail:focus-visible { outline: 2px solid var(--tone); outline-offset: 8px; }
.bdr-post { position: absolute; top: 0; left: 0; width: 6px; height: 100%; border-radius: 3px; background: currentColor; }
.bdr-right { left: auto; right: 0; }
.bdr-rod { position: absolute; left: 6px; right: 6px; top: 50%; height: 3px; margin-top: -1.5px; background: color-mix(in srgb, currentColor 26%, transparent); }
.bdr-beads { position: absolute; left: 8px; top: 7px; width: 318px; height: 50px; }

.bdr-bead {
  position: absolute;
  left: 1px;
  top: 0;
  width: 20px;
  height: 50px;
  border-radius: 10px;
  background:
    linear-gradient(90deg, rgba(0, 0, 0, 0.07), rgba(255, 255, 255, 0) 30%, rgba(255, 255, 255, 0) 70%, rgba(0, 0, 0, 0.08)),
    linear-gradient(180deg, rgba(255, 255, 255, 0.55), rgba(255, 255, 255, 0) 34%, rgba(0, 0, 0, 0) 62%, rgba(0, 0, 0, 0.1)),
    var(--c, var(--bdr-off, #fff));
  box-shadow: 0 0 0 0.5px rgba(0, 0, 0, 0.1), 0 1px 1.5px rgba(0, 0, 0, 0.12), 0 6px 10px -4px rgba(0, 0, 0, 0.2);
  cursor: grab;
  will-change: transform;
}
.bdr-bead::after {   /* a little more to hold on to than the bead itself */
  content: "";
  position: absolute;
  inset: -6px -1px;
}
.bdr-bead[data-on="1"] { --c: var(--tone); }
.bdr-bead[data-held="true"] { cursor: grabbing; box-shadow: 0 0 0 0.5px rgba(0, 0, 0, 0.12), 0 2px 3px rgba(0, 0, 0, 0.14), 0 12px 16px -6px rgba(0, 0, 0, 0.3); }

.bdr-still .bdr-bead { cursor: default; }
.bdr-still .bdr-bead::after { display: none; }
@media (prefers-reduced-motion: reduce) {
  .bdr-num { animation: none; }
}
`;
