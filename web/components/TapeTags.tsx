"use client";
// Construct Design · tape-tags. Its motion is tuned by hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=tape-tags

/**
 * TAPE TAGS
 *
 * Five washi-tape labels stuck on the page at small angles, their ends torn.
 * Point at one (or focus it) and it peels up from one end: the free part
 * lifts toward you, catches the light and throws a soft shadow, while the
 * other end stays stuck. Leave and it lies back down with a little bounce.
 * Click it and it is pressed back at a new small angle.
 *
 * Left alone, a breeze passes every few seconds and the labels lift one
 * after another. It stops for six seconds after you touch anything.
 *
 *   <TapeTags />
 *   <TapeTags labels={["Billing", "Search", "Onboarding"]} palette="candy" />
 *
 * Props
 *   labels   up to five labels                       ["Interaction", "Prototyping", "User research", "Motion", "Systems"]
 *   palette  "pastel" | "candy" | "kraft"            "pastel"
 *   breeze   lift them by itself when idle           true
 *   sound    a tiny tick when one is pressed back    true
 *   onPick(label)  called when a label is clicked
 *
 * Keyboard: every label is a button. Focus peels it; Enter or Space presses
 * it back at a new angle.
 * Reduced motion: nothing lifts by itself and nothing peels; a click still
 * re-sticks the label at its new angle, without the bounce.
 * Sound: silent until the visitor interacts, when `sound` is false, and when
 * <html data-cd-mute="1">.
 *
 * Veya Health's version: the "pastel" palette leads with My Health's lilac (#C4B6F6), the labels are in the site's font
 * (uppercase, tracked, as the design sets them), and there is `TapeTag`, one label on its own in the flow of a
 * page, used for every section's tag: the same peel, press and breeze, its own gust every 3.6 s (`delay` staggers
 * them). Motion and timing are the design's, untouched.
 */

import { useCallback, useEffect, useRef, useState, type CSSProperties } from "react";

type Props = {
  labels?: string[];
  palette?: "pastel" | "candy" | "kraft";
  breeze?: boolean;
  sound?: boolean;
  onPick?: (label: string) => void;
};

/* ------------------------------------------------------------------ sound
   A tiny synthesized tick or tap, made in the browser. Silent when `sound`
   is false, when <html data-cd-mute="1">, and until the visitor has
   interacted. Delete this hook and its calls to make it silent. */
type Blip = { f: number; to?: number; d?: number; g?: number; noise?: boolean; q?: number };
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
        const AC = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
        if (!AC) return;
        const a = (ctx.current ??= new AC());
        if (a.state === "suspended") void a.resume();
        const t = a.currentTime;
        const d = Math.min(b.d ?? 0.04, 0.06);
        const amp = a.createGain();
        amp.gain.setValueAtTime(0.0001, t);
        amp.gain.exponentialRampToValueAtTime(Math.min(b.g ?? 0.03, 0.06), t + 0.005);
        amp.gain.exponentialRampToValueAtTime(0.0001, t + d);
        amp.connect(a.destination);
        if (b.noise) {
          const buf = a.createBuffer(1, Math.ceil(a.sampleRate * d), a.sampleRate);
          const ch = buf.getChannelData(0);
          for (let i = 0; i < ch.length; i++) ch[i] = Math.random() * 2 - 1;
          const n = a.createBufferSource();
          n.buffer = buf;
          const bp = a.createBiquadFilter();
          bp.type = "bandpass";
          bp.frequency.setValueAtTime(b.f, t);
          if (b.to) bp.frequency.exponentialRampToValueAtTime(b.to, t + d);
          bp.Q.value = b.q ?? 0.9;
          n.connect(bp).connect(amp);
          n.start(t);
          n.stop(t + d + 0.01);
        } else {
          const o = a.createOscillator();
          o.type = "triangle";
          o.frequency.setValueAtTime(b.f, t);
          if (b.to) o.frequency.exponentialRampToValueAtTime(b.to, t + d);
          o.connect(amp);
          o.start(t);
          o.stop(t + d + 0.01);
        }
      } catch {
        /* no sound is fine */
      }
    },
    [on],
  );
}


const PALETTES: Record<string, string[]> = {
  pastel: ["#c4b6f6", "#a9e5c5", "#f6d667", "#f7a9c8", "#b9cdf6"],
  candy: ["#37c47c", "#ffd23f", "#ff6aa2", "#4f86ff", "#ff8a3d"],
  kraft: ["#d9c7a3", "#e8dcc2", "#c9b48a", "#ded0b0", "#cdbb94"],
};
// where each label sits (px from the middle of the tile), which end peels, and the angles it cycles through
const SPOTS: { x: number; y: number; side: "l" | "r"; rot: number[] }[] = [
  { x: -100, y: -88, side: "r", rot: [-5, 3, -2, 6] },
  { x: 92, y: -62, side: "l", rot: [4, -3, 7, -1] },
  { x: -30, y: -6, side: "r", rot: [-2, 5, -6, 2] },
  { x: -112, y: 68, side: "l", rot: [6, -4, 2, -7] },
  { x: 96, y: 56, side: "r", rot: [-4, 2, -8, 4] },
];

export default function TapeTags({ labels = ["Interaction", "Prototyping", "User research", "Motion", "Systems"], palette = "pastel", breeze = true, sound = true, onPick }: Props) {
  const root = useRef<HTMLDivElement>(null);
  const blip = useBlip(sound);
  const [turn, setTurn] = useState<number[]>([0, 0, 0, 0, 0]); // which angle each label is at
  const [stuck, setStuck] = useState(-1); // the one just pressed back (it lies flat for a moment even under the pointer)
  const [lift, setLift] = useState(-1); // the one the breeze is lifting
  const touched = useRef(-1e9);
  const tones = PALETTES[palette] ?? PALETTES.pastel;
  const list = labels.slice(0, 5);

  // the breeze: every 3.6 s it runs over the labels, 260 ms apart. Remove this effect (or pass breeze={false}) to switch it off.
  useEffect(() => {
    const el = root.current;
    if (!el || !breeze) return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    let seen = true;
    const timers: number[] = [];
    const io = new IntersectionObserver(([e]) => (seen = e.isIntersecting));
    io.observe(el);
    const order = [0, 2, 1, 4, 3];
    const gust = () => {
      if (!seen || document.hidden || performance.now() - touched.current < 6000) return;
      order.forEach((i, n) => {
        timers.push(window.setTimeout(() => setLift(i), n * 260));
      });
      timers.push(window.setTimeout(() => setLift(-1), order.length * 260 + 520));
    };
    const first = window.setTimeout(gust, 900);
    const every = window.setInterval(gust, 3600);
    return () => {
      io.disconnect();
      window.clearTimeout(first);
      window.clearInterval(every);
      timers.forEach((t) => window.clearTimeout(t));
    };
  }, [breeze]);

  const press = useCallback(
    (i: number) => {
      touched.current = performance.now();
      setLift(-1);
      setTurn((t) => t.map((v, j) => (j === i ? v + 1 : v)));
      setStuck(i);
      blip({ f: 1900, to: 700, d: 0.035, g: 0.026, noise: true });
      onPick?.(list[i]);
      window.setTimeout(() => setStuck((s) => (s === i ? -1 : s)), 520);
    },
    [blip, onPick, list],
  );

  return (
    <div ref={root} className="tpt-root" onPointerMove={() => (touched.current = performance.now())}>
      <style>{css}</style>
      {list.map((label, i) => {
        const s = SPOTS[i];
        const rot = s.rot[turn[i] % s.rot.length];
        return (
          <button
            key={i}
            type="button"
            className="tpt-tag"
            data-side={s.side}
            data-lift={lift === i}
            data-stuck={stuck === i}
            style={{ "--x": `${s.x}px`, "--y": `${s.y}px`, "--r": `${rot}deg`, "--c": tones[i % tones.length] } as CSSProperties}
            onClick={() => press(i)}
          >
            <span className="tpt-sh" aria-hidden />
            <span className="tpt-half tpt-flat">
              <span>{label}</span>
            </span>
            <span className="tpt-half tpt-flap" aria-hidden>
              <span>{label}</span>
            </span>
          </button>
        );
      })}
    </div>
  );
}

/* ---- one tape tag on its own, in the page's flow (a section's tag) ---- */
const ONE_ROT: number[][] = [[-3, 2, -1.5, 4], [2.5, -2, 4, -1], [-1.5, 3, -4, 1.5]];
export function TapeTag({
  label,
  tone = "#c4b6f6",
  side = "r",
  look = 0,
  delay = 0,
  breeze = true,
  sound = true,
  onPick,
  className,
}: {
  label: string;
  tone?: string;
  /** which end peels */
  side?: "l" | "r";
  /** which set of small angles it cycles through (0 to 2) */
  look?: number;
  /** ms after the breeze's beat that this one lifts, so tags down a page don't all lift together */
  delay?: number;
  breeze?: boolean;
  sound?: boolean;
  onPick?: (label: string) => void;
  className?: string;
}) {
  const root = useRef<HTMLButtonElement>(null);
  const blip = useBlip(sound);
  const [turn, setTurn] = useState(0);
  const [stuck, setStuck] = useState(false);
  const [lift, setLift] = useState(false);
  const touched = useRef(-1e9);
  const rots = ONE_ROT[look % ONE_ROT.length];

  // its own breeze: every 3.6 s (offset by `delay`) it lifts for 780 ms, as one label of the field does
  useEffect(() => {
    const el = root.current;
    if (!el || !breeze) return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    let seen = false;
    const timers: number[] = [];
    const io = new IntersectionObserver(([e]) => (seen = e.isIntersecting));
    io.observe(el);
    const gust = () => {
      if (!seen || document.hidden || performance.now() - touched.current < 6000) return;
      setLift(true);
      timers.push(window.setTimeout(() => setLift(false), 780));
    };
    const first = window.setTimeout(() => {
      gust();
      timers.push(window.setInterval(gust, 3600));
    }, 900 + delay);
    return () => {
      io.disconnect();
      window.clearTimeout(first);
      timers.forEach((t) => (window.clearTimeout(t), window.clearInterval(t)));
    };
  }, [breeze, delay]);

  const press = () => {
    touched.current = performance.now();
    setLift(false);
    setTurn((t) => t + 1);
    setStuck(true);
    blip({ f: 1900, to: 700, d: 0.035, g: 0.026, noise: true });
    onPick?.(label);
    window.setTimeout(() => setStuck(false), 520);
  };

  return (
    <button
      ref={root}
      type="button"
      className={`tpt-tag tpt-one${className ? " " + className : ""}`}
      data-side={side}
      data-lift={lift}
      data-stuck={stuck}
      style={{ "--r": `${rots[turn % rots.length]}deg`, "--c": tone } as CSSProperties}
      onPointerMove={() => (touched.current = performance.now())}
      onClick={press}
    >
      <style>{css}</style>
      <span className="tpt-sh" aria-hidden />
      <span className="tpt-half tpt-flat">
        <span>{label}</span>
      </span>
      <span className="tpt-half tpt-flap" aria-hidden>
        <span>{label}</span>
      </span>
    </button>
  );
}

const TORN_L = "0em 0%, .26em 9%, .04em 21%, .3em 34%, .08em 47%, .28em 60%, .02em 73%, .27em 86%, .06em 100%";
const TORN_R = "calc(100% - .05em) 100%, calc(100% - .28em) 88%, calc(100% - .03em) 75%, calc(100% - .3em) 62%, calc(100% - .07em) 49%, calc(100% - .27em) 36%, calc(100% - .02em) 23%, calc(100% - .26em) 10%, calc(100% - .06em) 0%";

const css = `
.tpt-root { --tpt-spring: cubic-bezier(.3, 1.5, .5, 1); position: relative; width: 380px; height: 260px; max-width: 100%; font-family: inherit; }
.tpt-root *, .tpt-root *::before, .tpt-root *::after { box-sizing: border-box; }
.tpt-tag {
  position: absolute; left: 50%; top: 50%; margin: 0; padding: 0; border: 0; background: none; color: rgba(23, 24, 26, .9);
  font: 600 12px/1 var(--font-sans, inherit), ui-sans-serif, system-ui, sans-serif; letter-spacing: .09em; text-transform: uppercase; white-space: nowrap;
  transform: translate(-50%, -50%) translate(var(--x), var(--y)) rotate(var(--r)); transition: transform .45s var(--tpt-spring);
  perspective: 300px; cursor: pointer; outline: none; -webkit-tap-highlight-color: transparent;
}
.tpt-tag:active { transition-duration: .08s; transform: translate(-50%, -50%) translate(var(--x), var(--y)) rotate(var(--r)) scale(.97); }
/* one tag on its own: in the flow, only its angle */
.tpt-tag.tpt-one { position: relative; left: auto; top: auto; display: inline-block; transform: rotate(var(--r)); box-sizing: border-box; }
.tpt-tag.tpt-one *, .tpt-tag.tpt-one *::before { box-sizing: border-box; }
.tpt-tag.tpt-one:active { transform: rotate(var(--r)) scale(.97); }
.tpt-half { display: block; padding: .78em 1.5em .82em; background: var(--c); background-image: linear-gradient(90deg, rgba(255, 255, 255, .25), rgba(255, 255, 255, 0) 30%, rgba(23, 24, 26, .05)); }
.tpt-flat { clip-path: polygon(${TORN_L}, 40% 100%, 40% 0%); }
.tpt-flap { position: absolute; inset: 0; clip-path: polygon(40% 0%, 40% 100%, ${TORN_R}); transform-origin: 40% 50%; transition: transform .5s var(--tpt-spring), filter .4s ease; }
.tpt-sh { position: absolute; inset: 14% 2% -8% 40%; background: rgba(23, 24, 26, .3); filter: blur(5px); opacity: 0; transition: opacity .35s ease, transform .5s var(--tpt-spring); }
.tpt-tag[data-side="l"] .tpt-flat { clip-path: polygon(60% 0%, 60% 100%, ${TORN_R}); }
.tpt-tag[data-side="l"] .tpt-flap { clip-path: polygon(${TORN_L}, 60% 100%, 60% 0%); transform-origin: 60% 50%; }
.tpt-tag[data-side="l"] .tpt-sh { inset: 14% 60% -8% 2%; }
.tpt-tag:hover .tpt-flap, .tpt-tag:focus-visible .tpt-flap, .tpt-tag[data-lift="true"] .tpt-flap { transform: rotateY(-52deg) rotateZ(-3deg) translateY(-1px); filter: brightness(1.08); }
.tpt-tag[data-side="l"]:hover .tpt-flap, .tpt-tag[data-side="l"]:focus-visible .tpt-flap, .tpt-tag[data-side="l"][data-lift="true"] .tpt-flap { transform: rotateY(52deg) rotateZ(3deg) translateY(-1px); }
.tpt-tag:hover .tpt-sh, .tpt-tag:focus-visible .tpt-sh, .tpt-tag[data-lift="true"] .tpt-sh { opacity: 1; transform: translate(3px, 5px) scaleX(.82); }
.tpt-tag[data-side="l"]:hover .tpt-sh, .tpt-tag[data-side="l"]:focus-visible .tpt-sh, .tpt-tag[data-side="l"][data-lift="true"] .tpt-sh { transform: translate(-3px, 5px) scaleX(.82); }
/* just pressed back: flat, whatever the pointer is doing */
.tpt-tag[data-stuck="true"] .tpt-flap { transform: none !important; filter: none; transition-duration: .16s; }
.tpt-tag[data-stuck="true"] .tpt-sh { opacity: 0 !important; transition-duration: .12s; }
.tpt-tag:focus-visible .tpt-flat { box-shadow: inset 0 0 0 1.5px #17181a; }
@media (prefers-reduced-motion: reduce) {
  .tpt-tag, .tpt-flap, .tpt-sh { transition-duration: 1ms; }
  .tpt-tag .tpt-flap { transform: none !important; filter: none !important; }
  .tpt-tag .tpt-sh { opacity: 0 !important; }
}
`;
