"use client";
// Construct Design · talk-box. Its motion is tuned by hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=talk-box

/**
 * TALK BOX, as Care+ in the Veya Health app.
 *
 * The app's Care+ is this device (Design/TalkBox.swift, TalkDemo.swift): a small moulded box you speak to, with a
 * pale inset screen, a speaker grill of punched holes, a keyboard key, a white "Hold to speak" key and a dark send
 * key. A request types onto the screen while the grill runs as a level meter, the send key goes down, and the screen
 * answers by assembling a tiny app in six strokes (a list, a ring, a split, a calendar), ticks its own boxes, then
 * clears for the next one. It leans toward the pointer; its light and its shadow move with it.
 *
 * Veya Health's version: Care+'s teal body (#1FA5BA) with its ink (#042630) for the wall and the shadows, and the glint
 * (#B0ECF6) as the light through the grill; it plays the app's own demo requests (the health score as a ring, each
 * part of the Health Profile as a split, today's medicines as a list, symptom notes as a calendar), plus what to do
 * about a lab value. The split shows each part's own value. Everything else is the design's.
 *
 * Press and hold the white key: the grill becomes a meter (made-up levels, no microphone is opened) and the request
 * writes itself; let go and it is sent. The keyboard key types the next request, the send key sends or clears.
 * Left alone, it plays by itself. Reduced motion: nothing plays by itself, it doesn't lean, things appear at once.
 * Paused off screen. Sound: silent until the visitor interacts, when `sound` is false, and when
 * <html data-cd-mute="1">.
 *
 * Props
 *   tone      the colour of the body                             "#1fa5ba"
 *   cta       the label on the white key                         "Hold to speak"
 *   size      1 = 348×516 px                                     1
 *   sound     tiny synthesized sounds on interaction             true
 *   autoplay  plays requests by itself while nobody touches it   true
 *   onSpeak   called when a person starts holding the white key
 *   onSend    called with the request when it is sent by a person
 */

import { useCallback, useEffect, useRef, useState, type CSSProperties, type RefObject } from "react";

type Props = {
  tone?: string;
  cta?: string;
  size?: number;
  sound?: boolean;
  autoplay?: boolean;
  onSpeak?: () => void;
  onSend?: (text: string) => void;
};

/* ---- the device: data ------------------------------------------------- */
/* A request and the small app it gets back. `a` holds the words that app shows. Sample data, as Care+ builds it
   from a person's records in the app. */
type Kind = "list" | "ring" | "split" | "month";
type Ask = { say: string; kind: Kind; a: string[] };
const ASKS: Ask[] = [
  { say: "What should I do about my LDL?", kind: "list", a: ["LDL cholesterol · 118", "Care+ · next steps", "Two more fibre meals a week", "A walk after dinner", "Recheck in 3 months", "Stop your statin", "ask first"] },
  { say: "How is my health score doing?", kind: "ring", a: ["Health score · Good", "72", "out of 100", "6", "5 helping · 5 to watch"] },
  { say: "How is each part of my health doing?", kind: "split", a: ["Your Health Profile", "72", "Metrics", "Labs", "Prescriptions", "Symptoms", "78", "64", "81", "70"] },
  { say: "Which medicines are due today?", kind: "list", a: ["Medicines today", "2 of 3 taken", "Metformin 500 mg", "Atorvastatin 10 mg", "Vitamin D3 60K", "Paracetamol 650", "as needed"] },
  { say: "When did I note symptoms lately?", kind: "month", a: ["Symptom notes", "Last 4 weeks", "Last: Tuesday", "8 notes"] },
];

/* ---- the device: sound ------------------------------------------------ */
type Blip = { f: number; to?: number; d?: number; g?: number; type?: OscillatorType; at?: number };
const SOUNDS: Record<string, Blip[]> = {
  down: [{ f: 320, to: 520, d: 0.05, g: 0.04, type: "triangle" }],
  key: [{ f: 1400, to: 900, d: 0.018, g: 0.022, type: "square" }],
  send: [{ f: 520, to: 240, d: 0.05, g: 0.045, type: "triangle" }],
  done: [
    { f: 1046.5, d: 0.06, g: 0.04 },
    { f: 1568, d: 0.06, g: 0.04, at: 0.08 },
  ],
};
function useBlip(on: boolean) {
  const ctx = useRef<AudioContext | null>(null);
  useEffect(() => () => void ctx.current?.close().catch(() => {}), []);
  return useCallback(
    (name: string) => {
      if (!on || typeof window === "undefined") return;
      if (document.documentElement.dataset.cdMute === "1") return;
      const ua = (navigator as unknown as { userActivation?: { hasBeenActive: boolean } }).userActivation;
      if (ua && !ua.hasBeenActive) return;
      try {
        const AC = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
        if (!AC) return;
        const a = (ctx.current ??= new AC());
        if (a.state === "suspended") void a.resume();
        for (const b of SOUNDS[name] ?? []) {
          const t = a.currentTime + (b.at ?? 0);
          const d = Math.min(b.d ?? 0.035, 0.06);
          const amp = a.createGain();
          amp.gain.setValueAtTime(0.0001, t);
          amp.gain.exponentialRampToValueAtTime(Math.min(b.g ?? 0.035, 0.06), t + 0.004);
          amp.gain.exponentialRampToValueAtTime(0.0001, t + d);
          amp.connect(a.destination);
          const o = a.createOscillator();
          o.type = b.type ?? "sine";
          o.frequency.setValueAtTime(b.f, t);
          if (b.to) o.frequency.exponentialRampToValueAtTime(b.to, t + d);
          o.connect(amp);
          o.start(t);
          o.stop(t + d + 0.01);
        }
      } catch {
        /* sound is a nicety; never let it break the block */
      }
    },
    [on],
  );
}

/* ---- the device: the small apps --------------------------------------- */
const st = (i: number) => ({ "--i": i }) as CSSProperties;
const tk = (j: number) => ({ "--j": Math.round(j * 100) / 100 }) as CSSProperties;
const RING_C = 364.42; // the ring's circumference (r = 58)

function MiniApp({ ask }: { ask: Ask }) {
  const a = ask.a;
  if (ask.kind === "list") {
    return (
      <svg className="tkb-app" viewBox="0 0 264 232" aria-hidden>
        <g className="tkb-st" style={st(0)}>
          <rect x="0" y="0" width="264" height="46" rx="15" className="tkb-f-card" />
          <circle cx="24" cy="23" r="9" className="tkb-f-tone" />
          <text x="44" y="20" className="tkb-t-b">{a[0]}</text>
          <text x="44" y="35" className="tkb-t-s">{a[1]}</text>
        </g>
        {[0, 1, 2, 3].map((n) => (
          <g key={n} className="tkb-st" style={st(n + 1)}>
            <rect x="3" y={62 + n * 42} width="22" height="22" rx="7.5" className="tkb-f-box" />
            <text x="38" y={78 + n * 42} className={n === 3 ? "tkb-t-m tkb-t-off" : "tkb-t-m"}>{a[2 + n]}</text>
            {n === 3 ? (
              <>
                <line x1="36" y1={73.5 + n * 42} x2={Math.round(40 + (a[5] ?? "").length * 7.1)} y2={73.5 + n * 42} className="tkb-l-off" />
                <text x="264" y={77.5 + n * 42} textAnchor="end" className="tkb-t-x">{a[6]}</text>
              </>
            ) : null}
          </g>
        ))}
        {[0, 1].map((n) => (
          <g key={n} className="tkb-tk" style={tk(n)}>
            <rect x="3" y={62 + n * 42} width="22" height="22" rx="7.5" className="tkb-f-tone" />
            <path d={`M9 ${73.5 + n * 42}l3.6 3.6 6.6 -7.4`} className="tkb-l-check" />
          </g>
        ))}
        <g className="tkb-st" style={st(5)}>
          <rect x="0" y="228" width="264" height="1" className="tkb-f-line" />
        </g>
      </svg>
    );
  }
  if (ask.kind === "ring") {
    const filled = Math.max(0, Math.min(8, Number(a[3]) || 0));
    const off = Math.round(RING_C * (1 - filled / 8) * 100) / 100;
    return (
      <svg className="tkb-app" viewBox="0 0 264 232" aria-hidden>
        <g className="tkb-st" style={st(0)}>
          <text x="132" y="13" textAnchor="middle" className="tkb-t-b">{a[0]}</text>
        </g>
        <g className="tkb-st" style={st(1)}>
          <circle cx="132" cy="92" r="58" className="tkb-l-track" />
        </g>
        <circle cx="132" cy="92" r="58" className="tkb-l-ring" style={{ "--off": off, "--i": 2 } as CSSProperties} transform="rotate(-90 132 92)" />
        <g className="tkb-st" style={st(3)}>
          <text x="132" y="101" textAnchor="middle" className="tkb-t-big">{a[1]}</text>
          <text x="132" y="119" textAnchor="middle" className="tkb-t-s">{a[2]}</text>
        </g>
        <g className="tkb-st" style={st(4)}>
          {[0, 1, 2, 3, 4, 5, 6, 7].map((n) => (
            <rect key={n} x={32 + n * 26} y="166" width="18" height="24" rx="6" className={n < filled ? "tkb-f-tone" : "tkb-f-off"} />
          ))}
        </g>
        <g className="tkb-tk" style={tk(1)}>
          <rect x={32 + Math.min(7, filled) * 26} y="166" width="18" height="24" rx="6" className="tkb-f-tone" />
        </g>
        <g className="tkb-st" style={st(5)}>
          <rect x="52" y="202" width="160" height="30" rx="15" className="tkb-f-ink" />
          <text x="132" y="221.5" textAnchor="middle" className="tkb-t-w">{a[4]}</text>
        </g>
      </svg>
    );
  }
  if (ask.kind === "split") {
    // each part of the profile with its own value and bar, as the app's split
    const v = (n: number) => Math.max(0, Math.min(100, Number(a[6 + n]) || 0));
    return (
      <svg className="tkb-app" viewBox="0 0 264 232" aria-hidden>
        <g className="tkb-st" style={st(0)}>
          <text x="0" y="14" className="tkb-t-b">{a[0]}</text>
          <text x="264" y="14" textAnchor="end" className="tkb-t-b">{a[1]}</text>
          <rect x="0" y="26" width="264" height="1" className="tkb-f-line" />
        </g>
        {[0, 1, 2, 3].map((n) => (
          <g key={n} className="tkb-st" style={st(n + 1)}>
            <circle cx="16" cy={58 + n * 47} r="15" className={n === 3 ? "tkb-f-tone" : n === 0 ? "tkb-f-ink" : n === 1 ? "tkb-f-mid" : "tkb-f-soft"} />
            <text x="16" y={62 + n * 47} textAnchor="middle" className={n === 2 ? "tkb-t-i tkb-t-ink" : "tkb-t-i"}>{(a[2 + n] ?? "").slice(0, 1)}</text>
            <text x="42" y={54 + n * 47} className="tkb-t-m">{a[2 + n]}</text>
            <rect x="42" y={63 + n * 47} width="150" height="6" rx="3" className="tkb-f-off" />
            <text x="264" y={62 + n * 47} textAnchor="end" className="tkb-t-m">{a[6 + n]}</text>
          </g>
        ))}
        {[0, 1, 2, 3].map((n) => (
          <rect key={n} x="42" y={63 + n * 47} width={Math.round(1.5 * v(n))} height="6" rx="3" className={n === 3 ? "tkb-bar tkb-f-tone" : "tkb-bar tkb-f-ink"} style={tk(n * 0.7)} />
        ))}
        <g className="tkb-st" style={st(5)}>
          <rect x="0" y="228" width="264" height="1" className="tkb-f-line" />
        </g>
      </svg>
    );
  }
  const DAYS = ["M", "T", "W", "T", "F", "S", "S"];
  return (
    <svg className="tkb-app" viewBox="0 0 264 232" aria-hidden>
      <g className="tkb-st" style={st(0)}>
        <text x="4" y="14" className="tkb-t-b">{a[0]}</text>
        <text x="260" y="14" textAnchor="end" className="tkb-t-s">{a[1]}</text>
        {DAYS.map((d, c) => (
          <text key={c} x={18 + c * 38} y="36" textAnchor="middle" className="tkb-t-x">{d}</text>
        ))}
      </g>
      {[0, 1, 2, 3].map((r) => (
        <g key={r} className="tkb-st" style={st(r + 1)}>
          {DAYS.map((_, c) => (
            <rect key={c} x={4 + c * 38} y={46 + r * 34} width="28" height="28" rx="9" className="tkb-f-off" />
          ))}
        </g>
      ))}
      {[1, 4, 8, 11, 15, 18, 22, 25].map((d, j) => (
        <g key={d} className="tkb-tk" style={tk(j * 0.45)}>
          <rect x={4 + (d % 7) * 38} y={46 + Math.floor(d / 7) * 34} width="28" height="28" rx="9" className="tkb-f-tone" />
          <circle cx={18 + (d % 7) * 38} cy={60 + Math.floor(d / 7) * 34} r="3.2" className="tkb-f-card" />
        </g>
      ))}
      <g className="tkb-st" style={st(5)}>
        <rect x="0" y="192" width="264" height="38" rx="14" className="tkb-f-card" />
        <circle cx="20" cy="211" r="5" className="tkb-f-tone" />
        <text x="34" y="215.5" className="tkb-t-b">{a[2]}</text>
        <text x="250" y="215.5" textAnchor="end" className="tkb-t-s">{a[3]}</text>
      </g>
    </svg>
  );
}

/* ---- the device: the object ------------------------------------------- */
type Phase = "type" | "send" | "build" | "show" | "clear";
const COLS = 30;
const ROWS = 7;
const PITCH = 9.6;
/* light through a hole: Care+'s glint (#B0ECF6) up to white (16 steps, made once) */
const HOT = Array.from({ length: 16 }, (_, i) => `rgb(${Math.round(176 + (79 * i) / 15)},${Math.round(236 + (19 * i) / 15)},${Math.round(246 + (9 * i) / 15)})`);

function Device({
  asks,
  cta,
  sound,
  autoplay,
  area,
  onSpeak,
  onSend,
}: {
  asks: Ask[];
  cta: string;
  sound: boolean;
  autoplay: boolean;
  area?: RefObject<HTMLElement | null>;
  onSpeak?: () => void;
  onSend?: (text: string) => void;
}) {
  const fit = useRef<HTMLDivElement>(null);
  const cv = useRef<HTMLCanvasElement>(null);
  const [idx, setIdx] = useState(0);
  const [phase, setPhase] = useState<Phase>("type");
  const [typed, setTyped] = useState(asks[0].say.length);
  const [held, setHeld] = useState(false);
  const [spoken, setSpoken] = useState(true);
  const [active, setActive] = useState(false);
  const [calm, setCalm] = useState(false);
  const blip = useBlip(sound);

  const ask = asks[idx % asks.length];
  const full = ask.say.length;
  const hearing = held || (phase === "type" && typed < full && spoken);

  const touched = useRef(-1e9);
  const keyed = useRef(-1e9);
  const byHand = useRef(false);
  const hearRef = useRef(false);
  const pingAt = useRef(-1e9);
  hearRef.current = hearing;

  /* in view? reduced motion? */
  useEffect(() => {
    const el = fit.current;
    if (!el) return;
    const mq = window.matchMedia("(prefers-reduced-motion: reduce)");
    const onMq = () => setCalm(mq.matches);
    onMq();
    mq.addEventListener("change", onMq);
    const io = new IntersectionObserver(([e]) => setActive(e.isIntersecting), { threshold: 0.05 });
    io.observe(el);
    return () => {
      mq.removeEventListener("change", onMq);
      io.disconnect();
    };
  }, []);

  /* the loop: type → send → build → show → clear → the next request */
  useEffect(() => {
    if (!active) return;
    const auto = autoplay && !calm;
    let id = 0;
    const later = (fn: () => void, ms: number) => {
      id = window.setTimeout(fn, ms);
    };
    if (phase === "type") {
      if (typed < full) {
        if (calm) setTyped(full);
        else
          later(
            () => {
              if (!spoken) blip("key");
              setTyped((v) => Math.min(full, v + 1));
            },
            spoken ? 46 : 34,
          );
      } else if (!held && (auto || byHand.current)) {
        const quiet = Math.max(0, 6000 - (performance.now() - touched.current));
        later(() => setPhase("send"), byHand.current ? 420 : Math.max(620, quiet));
      }
    } else if (phase === "send") {
      later(() => setPhase("build"), calm ? 0 : 380);
    } else if (phase === "build") {
      later(
        () => {
          pingAt.current = performance.now();
          if (byHand.current) blip("done");
          setPhase("show");
        },
        calm ? 0 : 1650,
      );
    } else if (phase === "show") {
      if (auto) {
        const quiet = Math.max(0, 6000 - (performance.now() - touched.current));
        later(() => setPhase("clear"), Math.max(2100, quiet));
      }
    } else {
      later(
        () => {
          byHand.current = false;
          setIdx((v) => v + 1);
          setTyped(0);
          setSpoken(true);
          setPhase("type");
        },
        calm ? 0 : 440,
      );
    }
    return () => window.clearTimeout(id);
  }, [active, autoplay, calm, phase, typed, full, held, spoken, blip]);

  /* a person starts a new request (spoken or typed) */
  const begin = useCallback(
    (voice: boolean) => {
      touched.current = performance.now();
      byHand.current = true;
      setSpoken(voice);
      setIdx((v) => (phase === "type" && typed === 0 ? v : v + 1));
      setTyped(0);
      setPhase("type");
    },
    [phase, typed],
  );
  const send = useCallback(() => {
    touched.current = performance.now();
    byHand.current = true;
    blip("send");
    onSend?.(ask.say);
    setTyped(full);
    setPhase("send");
  }, [ask.say, blip, full, onSend]);

  const press = useCallback(() => {
    if (held) return;
    blip("down");
    onSpeak?.();
    setHeld(true);
    begin(true);
  }, [begin, blip, held, onSpeak]);
  const release = useCallback(() => {
    if (!held) return;
    setHeld(false);
    send();
  }, [held, send]);

  /* the lean and the grill, one loop */
  useEffect(() => {
    const el = fit.current;
    const c = cv.current;
    if (!el || !c) return;
    const g = c.getContext("2d");
    if (!g) return;
    const S = 2; // buffer pixels per design pixel
    c.width = Math.round(COLS * PITCH * S);
    c.height = Math.round(ROWS * PITCH * S);
    const lv = new Float32Array(COLS);
    const pk = new Float32Array(COLS);
    let mix = 0;
    let tx = 0, ty = 0, gx = 0, gy = 0, over = false;
    let raf = 0;
    let last = 0;

    const draw = (t: number) => {
      const hear = hearRef.current;
      mix += ((hear ? 1 : 0) - mix) * 0.16;
      const env = 0.3 + 0.6 * Math.abs(Math.sin(t * 2.9) * Math.sin(t * 1.3 + 0.6));
      const age = (performance.now() - pingAt.current) / 1000;
      g.clearRect(0, 0, c.width, c.height);
      for (let col = 0; col < COLS; col++) {
        const want = hear ? env * Math.pow(Math.abs(Math.sin(t * 6.1 + col * 0.83) * Math.sin(t * 2.3 + col * 0.31)), 0.7) : 0;
        lv[col] += (want - lv[col]) * (want > lv[col] ? 0.5 : 0.14);
        pk[col] = Math.max(lv[col], pk[col] - 0.012);
        const top = lv[col] * ROWS;
        const peak = Math.min(ROWS - 1, Math.floor(pk[col] * ROWS));
        for (let row = 0; row < ROWS; row++) {
          const x = (col + 0.5) * PITCH * S;
          const y = (row + 0.5) * PITCH * S;
          const up = ROWS - 1 - row; // 0 at the bottom row
          const dx = col - (COLS - 1) / 2;
          const dy = (row - (ROWS - 1) / 2) * 1.6;
          const dist = Math.hypot(dx, dy);
          // idle: a slow ring leaving the middle; listening: a bar from the bottom with a held peak
          const idle = 0.3 * Math.pow(Math.max(0, Math.sin(dist * 0.62 - t * 1.7)), 3);
          const bar = up < top ? 0.92 : up === peak && pk[col] > 0.08 ? 0.6 : 0;
          let lit = idle + (bar - idle) * mix;
          if (age < 1.1) {
            const ring = Math.exp(-Math.pow(dist - age * 20, 2) / 5) * (1 - age / 1.1);
            lit = Math.max(lit, ring);
          }
          // the hole: dark (shallower where the idle ring passes), with a thin lit lip on its lower edge
          g.globalAlpha = 1 - Math.min(0.75, lit * 1.5);
          g.fillStyle = "rgba(2,30,38,.52)";
          g.beginPath();
          g.arc(x, y, 2.5 * S, 0, 6.2832);
          g.fill();
          g.globalAlpha = 1;
          g.strokeStyle = "rgba(255,255,255,.2)";
          g.lineWidth = 0.7 * S;
          g.beginPath();
          g.arc(x, y - 0.25 * S, 2.6 * S, 0.5, 2.64);
          g.stroke();
          // above a third it starts to glow: light through the hole and a little around it
          const glow = Math.min(1, Math.max(0, (lit - 0.3) / 0.6));
          if (glow > 0.01) {
            g.fillStyle = HOT[Math.round(glow * 15)];
            g.globalAlpha = glow * 0.24;
            g.beginPath();
            g.arc(x, y, 4.4 * S, 0, 6.2832);
            g.fill();
            g.globalAlpha = Math.min(1, glow * 1.6);
            g.beginPath();
            g.arc(x, y, 2.5 * S, 0, 6.2832);
            g.fill();
          }
        }
      }
      g.globalAlpha = 1;
    };

    const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const frame = (ms: number) => {
      raf = requestAnimationFrame(frame);
      if (ms - last < 15) return; // 60 a second at most
      last = ms;
      const t = ms / 1000;
      if (!over) {
        gx = 0.42 * Math.sin(t * 0.52);
        gy = 0.3 * Math.sin(t * 0.37 + 1.1);
      }
      tx += (gx - tx) * 0.07;
      ty += (gy - ty) * 0.07;
      el.style.setProperty("--tkb-tx", tx.toFixed(3));
      el.style.setProperty("--tkb-ty", ty.toFixed(3));
      draw(t);
    };
    const target = area?.current ?? el;
    const move = (e: PointerEvent) => {
      if (e.pointerType === "touch") return;
      const r = el.getBoundingClientRect();
      over = true;
      gx = Math.max(-1, Math.min(1, (e.clientX - (r.left + r.width / 2)) / Math.max(r.width, 260)));
      gy = Math.max(-1, Math.min(1, (e.clientY - (r.top + r.height / 2)) / Math.max(r.height, 260)));
    };
    const leave = () => {
      over = false;
    };
    if (still) {
      draw(0.9);
    } else if (active) {
      target.addEventListener("pointermove", move);
      target.addEventListener("pointerleave", leave);
      raf = requestAnimationFrame(frame);
    } else {
      draw(0.9);
    }
    return () => {
      cancelAnimationFrame(raf);
      target.removeEventListener("pointermove", move);
      target.removeEventListener("pointerleave", leave);
    };
  }, [active, area]);

  const label = phase === "type" ? (hearing ? "Listening" : typed < full ? "Typing" : "Tap to type") : phase === "show" ? "From your records" : phase === "clear" ? "Tap to type" : "Reading your records";
  const keyLabel = hearing ? "Listening" : phase === "send" || phase === "build" ? "Thinking" : cta;
  const shown = Math.min(typed, full);

  return (
    <div ref={fit} className="tkb-fit" data-ph={phase} data-hear={hearing} data-held={held}>
      <div className="tkb-cast" aria-hidden />
      <div className="tkb-tilt">
        <div className="tkb-dev">
          <div className="tkb-body" aria-hidden />
          <button
            type="button"
            className="tkb-scr"
            aria-label={`Screen. ${phase === "show" || phase === "build" ? `Care+ answering: ${ask.say}` : ask.say}. Press to type the next request.`}
            onClick={() => {
              blip("key");
              begin(false);
            }}
          >
            <span className="tkb-say" aria-hidden>
              <span>
                {ask.say.slice(0, shown)}
                <i className="tkb-caret" />
                <span className="tkb-rest">{ask.say.slice(shown)}</span>
              </span>
            </span>
            <MiniApp key={idx} ask={ask} />
            <span className="tkb-tag" aria-hidden>
              <i />
              {label}
            </span>
            <span className="tkb-glare" aria-hidden />
          </button>
          <canvas ref={cv} className="tkb-grill" aria-hidden />
          <div className="tkb-keys">
            <button
              type="button"
              className="tkb-key tkb-key-a"
              aria-label="Type the next request"
              onClick={() => {
                blip("key");
                begin(false);
              }}
            >
              <svg viewBox="0 0 20 20" aria-hidden>
                <rect x="2.5" y="5" width="15" height="10" rx="2.6" />
                <path d="M6 8.4h.01M8.7 8.4h.01M11.3 8.4h.01M14 8.4h.01M7 11.6h6" />
              </svg>
            </button>
            <button
              type="button"
              className="tkb-key tkb-key-b"
              aria-pressed={held}
              onPointerDown={(e) => {
                if (e.button !== 0) return;
                e.currentTarget.setPointerCapture(e.pointerId);
                press();
              }}
              onPointerUp={release}
              onPointerCancel={release}
              onKeyDown={(e) => {
                if (e.key !== " " && e.key !== "Enter") return;
                e.preventDefault();
                keyed.current = performance.now();
                if (!e.repeat) press();
              }}
              onKeyUp={(e) => {
                if (e.key !== " " && e.key !== "Enter") return;
                keyed.current = performance.now();
                release();
              }}
              onBlur={release}
              onClick={(e) => {
                // a click that came from assistive tech (no press before it): play one request
                if (e.detail === 0 && !held && performance.now() - keyed.current > 700) {
                  blip("down");
                  begin(true);
                }
              }}
            >
              <svg viewBox="0 0 20 20" aria-hidden>
                <rect x="7.2" y="2.6" width="5.6" height="9.4" rx="2.8" />
                <path d="M4.6 9.6a5.4 5.4 0 0 0 10.8 0M10 15v2.4" />
              </svg>
              <span>{keyLabel}</span>
            </button>
            <button
              type="button"
              className="tkb-key tkb-key-c"
              aria-label={phase === "show" ? "Clear the screen" : "Send the request"}
              onClick={() => {
                if (phase === "show") {
                  touched.current = performance.now();
                  blip("send");
                  setPhase("clear");
                } else if (phase === "type") send();
              }}
            >
              <svg viewBox="0 0 20 20" aria-hidden>
                <path d="M10 15.5v-11M5.4 9.1 10 4.5l4.6 4.6" />
              </svg>
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
/* ---- end of the device ------------------------------------------------ */

export default function TalkBox({ tone = "#1fa5ba", cta = "Hold to speak", size = 1, sound = true, autoplay = true, onSpeak, onSend }: Props) {
  return (
    <div className="tkb-root" style={{ "--tkb-tone": tone, "--tkb-k": size } as CSSProperties}>
      <style>{css}</style>
      <Device asks={ASKS} cta={cta} sound={sound} autoplay={autoplay} onSpeak={onSpeak} onSend={onSend} />
    </div>
  );
}

/* Care+'s colours: the teal body, its ink (#042630 = 4,38,48) for the wall, the shadows and the screen's inset. */
const css = `
.tkb-root {
  --tkb-tone: #1fa5ba;
  --tkb-ink: #1d1a19;
  --tkb-k: 1;
  position: relative; display: inline-grid; place-items: center; padding: 6px 10px 14px;
  color: var(--tkb-ink); font-family: inherit; -webkit-font-smoothing: antialiased;
}
.tkb-fit {
  position: relative; flex: none; width: calc(348px * var(--tkb-k, 1)); height: calc(516px * var(--tkb-k, 1));
  -webkit-tap-highlight-color: transparent;
}
.tkb-cast {
  position: absolute; left: 7%; right: 3%; top: 11%; bottom: -5%; border-radius: 24%;
  background: rgba(4,38,48,.38); filter: blur(calc(30px * var(--tkb-k, 1)));
  transform: translate(calc(var(--tkb-tx, 0) * -16px + 10px), calc(var(--tkb-ty, 0) * -10px + 22px));
}
.tkb-tilt {
  position: absolute; inset: 0;
  transform: perspective(1500px) rotateX(calc(var(--tkb-ty, 0) * -6deg)) rotateY(calc(var(--tkb-tx, 0) * 8deg));
}
.tkb-dev { position: absolute; left: 0; top: 0; width: 348px; height: 516px; zoom: var(--tkb-k, 1); }
/* browsers without CSS zoom (Firefox before 126) scale it instead; the box around it is already sized */
@supports not (zoom: 1) { .tkb-dev { transform: scale(var(--tkb-k, 1)); transform-origin: 0 0; } }
.tkb-body {
  position: absolute; inset: 0; border-radius: 46px; background: var(--tkb-tone);
  --tkb-wall: color-mix(in srgb, var(--tkb-tone) 66%, #042630);
  box-shadow:
    inset 0 2px 1.5px rgba(255,255,255,.38),
    inset 2px 0 2px rgba(255,255,255,.16),
    inset 0 -4px 3px rgba(4,38,48,.26),
    inset -3px 0 3px rgba(4,38,48,.14),
    calc(var(--tkb-tx, 0) * -2px) calc(2.5px + var(--tkb-ty, 0) * 1px) 0 var(--tkb-wall),
    calc(var(--tkb-tx, 0) * -4px) calc(5px + var(--tkb-ty, 0) * 2px) 0 var(--tkb-wall),
    calc(var(--tkb-tx, 0) * -6px) calc(7.5px + var(--tkb-ty, 0) * 3px) 0 var(--tkb-wall),
    0 18px 22px -10px rgba(4,38,48,.34);
}
.tkb-body::before {
  content: ""; position: absolute; inset: 0; border-radius: inherit; pointer-events: none;
  background:
    radial-gradient(70% 46% at calc(16% - var(--tkb-tx, 0) * 26%) calc(2% - var(--tkb-ty, 0) * 16%), rgba(255,255,255,.26), rgba(255,255,255,0) 70%),
    linear-gradient(158deg, rgba(255,255,255,.07), rgba(255,255,255,0) 40%, rgba(4,38,48,.17));
}
.tkb-scr {
  position: absolute; left: 22px; top: 22px; width: 304px; height: 316px; padding: 0; border: 0; border-radius: 30px;
  font: inherit; color: var(--tkb-ink); text-align: center; cursor: text; overflow: hidden;
  background: linear-gradient(180deg, #f6f4f1, #f1eeea);
  box-shadow: inset 0 3px 8px rgba(4,38,48,.24), inset 0 0 0 1px rgba(4,38,48,.1), 0 1.5px 0 rgba(255,255,255,.3), 0 -1px 0 rgba(4,38,48,.2);
}
.tkb-scr:focus-visible { outline: 2px solid #fff; outline-offset: 2px; }
.tkb-say {
  position: absolute; left: 22px; right: 22px; top: 26px; bottom: 54px; display: flex; align-items: center; justify-content: center;
  font-size: 25px; font-weight: 600; line-height: 1.14; letter-spacing: -.025em; color: #8a8580; text-wrap: balance;
  transition: opacity .3s ease, transform .5s cubic-bezier(.3,1.3,.5,1);
}
.tkb-rest { opacity: 0; }
.tkb-caret { display: inline-block; width: 2.5px; height: .92em; margin: 0 1px -0.1em 2px; border-radius: 2px; background: var(--tkb-tone); animation: tkb-blink 1s steps(2, jump-none) infinite; }
.tkb-fit[data-hear="true"] .tkb-caret { animation: none; }
@keyframes tkb-blink { from { opacity: 1; } to { opacity: 0; } }
.tkb-fit:not([data-ph="type"]) .tkb-say { opacity: 0; transform: translateY(-16px) scale(.94); }
.tkb-fit[data-ph="send"] .tkb-say { transition-duration: .26s, .34s; transition-timing-function: ease-in, cubic-bezier(.5,0,.8,.4); }

.tkb-app { position: absolute; left: 20px; top: 22px; width: 264px; height: 232px; overflow: visible; font-family: inherit; }
.tkb-st { opacity: 0; transform: translateY(9px); transition: opacity .16s ease, transform .16s ease; }
.tkb-fit[data-ph="build"] .tkb-st, .tkb-fit[data-ph="show"] .tkb-st {
  opacity: 1; transform: none;
  transition: opacity .3s ease calc(var(--i) * 210ms + 120ms), transform .55s cubic-bezier(.3,1.45,.5,1) calc(var(--i) * 210ms + 120ms);
}
.tkb-fit[data-ph="clear"] .tkb-app { opacity: 0; transform: translateY(-10px); transition: opacity .3s ease, transform .4s ease; }
.tkb-l-ring { fill: none; stroke: var(--tkb-tone); stroke-width: 13; stroke-linecap: round; stroke-dasharray: 364.42; stroke-dashoffset: 364.42; opacity: 0; transition: opacity .1s; }
.tkb-fit[data-ph="build"] .tkb-l-ring, .tkb-fit[data-ph="show"] .tkb-l-ring {
  stroke-dashoffset: var(--off); opacity: 1;
  transition: stroke-dashoffset .9s cubic-bezier(.3,.9,.3,1) calc(var(--i) * 210ms + 120ms), opacity .1s calc(var(--i) * 210ms + 120ms);
}
.tkb-tk { opacity: 0; transform: scale(.4); transform-box: fill-box; transform-origin: center; transition: opacity .12s, transform .12s; }
.tkb-fit[data-ph="show"] .tkb-tk { opacity: 1; transform: none; transition: opacity .16s calc(var(--j) * 380ms + 320ms), transform .42s cubic-bezier(.3,1.6,.5,1) calc(var(--j) * 380ms + 320ms); }
.tkb-bar { transform: scaleX(0); transform-box: fill-box; transform-origin: left center; transition: transform .12s; }
.tkb-fit[data-ph="show"] .tkb-bar { transform: none; transition: transform .6s cubic-bezier(.3,1,.4,1) calc(var(--j) * 380ms + 320ms); }
.tkb-f-card { fill: #fff; }
.tkb-f-tone { fill: var(--tkb-tone); }
.tkb-f-ink { fill: #1d1a19; }
.tkb-f-mid { fill: #8a8580; }
.tkb-f-soft { fill: #d6d0c8; }
.tkb-f-off { fill: #e4dfd8; }
.tkb-f-line { fill: rgba(29,26,25,.1); }
.tkb-f-box { fill: #fff; stroke: #cfc8bf; stroke-width: 1.5; }
.tkb-l-track { fill: none; stroke: #e4dfd8; stroke-width: 13; }
.tkb-l-check { fill: none; stroke: #fff; stroke-width: 2.4; stroke-linecap: round; stroke-linejoin: round; }
.tkb-l-off { stroke: #a9a39c; stroke-width: 1.3; }
.tkb-t-b { font-size: 13.5px; font-weight: 600; letter-spacing: -.01em; fill: #1d1a19; font-variant-numeric: tabular-nums; }
.tkb-t-m { font-size: 14px; font-weight: 500; letter-spacing: -.01em; fill: #1d1a19; font-variant-numeric: tabular-nums; }
.tkb-t-s { font-size: 11.5px; font-weight: 500; fill: #8a8580; }
.tkb-t-off { fill: #a9a39c; }
.tkb-t-x { font: 500 9px ui-monospace, "SF Mono", Menlo, monospace; letter-spacing: .08em; text-transform: uppercase; fill: #a09a93; }
.tkb-t-big { font-size: 38px; font-weight: 700; letter-spacing: -.04em; fill: #1d1a19; font-variant-numeric: tabular-nums; }
.tkb-t-w { font-size: 12px; font-weight: 600; fill: #fff; }
.tkb-t-i { font-size: 12px; font-weight: 700; fill: #fff; }
.tkb-t-ink { fill: #1d1a19; }

.tkb-tag {
  position: absolute; left: 0; right: 0; bottom: 19px; display: flex; align-items: center; justify-content: center; gap: 7px;
  font: 500 9.5px ui-monospace, "SF Mono", Menlo, monospace; letter-spacing: .16em; text-transform: uppercase; color: #a09a93;
}
.tkb-tag i { width: 5px; height: 5px; border-radius: 50%; background: #c9c3bb; transition: background .2s, box-shadow .2s; }
.tkb-fit[data-hear="true"] .tkb-tag i { background: var(--tkb-tone); box-shadow: 0 0 0 3px color-mix(in srgb, var(--tkb-tone) 22%, transparent); }
.tkb-fit[data-ph="build"] .tkb-tag i { background: #1d1a19; animation: tkb-blink .5s steps(2, jump-none) infinite; }
.tkb-fit[data-ph="show"] .tkb-tag i { background: #28a45a; }
.tkb-glare {
  position: absolute; inset: 0; pointer-events: none; border-radius: inherit;
  background: linear-gradient(118deg, rgba(255,255,255,0) 30%, rgba(255,255,255,.5) 44%, rgba(255,255,255,0) 58%);
  opacity: .5; transform: translateX(calc(var(--tkb-tx, 0) * -34%));
}
.tkb-grill { position: absolute; left: 30px; top: 352px; width: 288px; height: 67.2px; display: block; }
.tkb-keys { position: absolute; left: 22px; right: 22px; top: 440px; height: 52px; display: flex; gap: 8px; }
.tkb-key {
  position: relative; flex: none; display: grid; place-items: center; height: 50px; padding: 0; border: 0; border-radius: 15px; font: inherit; cursor: pointer;
  box-shadow: 0 4px 0 rgba(4,38,48,.36), 0 6px 8px rgba(4,38,48,.24), inset 0 1px 0 rgba(255,255,255,.9), inset 0 -1.5px 0 rgba(29,26,25,.1);
  transition: transform .1s ease-out, box-shadow .1s ease-out; touch-action: none; user-select: none; -webkit-user-select: none;
}
.tkb-key svg { width: 20px; height: 20px; fill: none; stroke: currentColor; stroke-width: 1.7; stroke-linecap: round; stroke-linejoin: round; }
.tkb-key:active, .tkb-fit[data-hear="true"] .tkb-key-b, .tkb-fit[data-ph="send"] .tkb-key-c {
  transform: translateY(3.5px);
  box-shadow: 0 .5px 0 rgba(4,38,48,.36), 0 1px 2px rgba(4,38,48,.24), inset 0 1px 0 rgba(255,255,255,.9), inset 0 -1.5px 0 rgba(29,26,25,.1);
}
.tkb-key:focus-visible { outline: 2px solid #fff; outline-offset: 2px; }
.tkb-key-a { width: 46px; background: #f3f0ec; color: #5d5853; }
.tkb-key-b { flex: 1; display: flex; align-items: center; justify-content: center; gap: 8px; background: #fbfaf8; color: var(--tkb-ink); font-size: 15px; font-weight: 600; letter-spacing: -.01em; }
.tkb-key-b svg { width: 18px; height: 18px; transition: color .15s; }
.tkb-fit[data-hear="true"] .tkb-key-b svg { color: var(--tkb-tone); }
.tkb-key-c { width: 50px; background: #042630; color: #fff; box-shadow: 0 4px 0 rgba(2,18,24,.5), 0 6px 8px rgba(4,38,48,.26), inset 0 1px 0 rgba(255,255,255,.22); }
.tkb-key-c:active, .tkb-fit[data-ph="send"] .tkb-key-c { box-shadow: 0 .5px 0 rgba(2,18,24,.5), 0 1px 2px rgba(4,38,48,.26), inset 0 1px 0 rgba(255,255,255,.22); }
@media (prefers-reduced-motion: reduce) {
  .tkb-caret, .tkb-tag i { animation: none !important; }
  .tkb-say, .tkb-st, .tkb-tk, .tkb-bar, .tkb-l-ring, .tkb-app, .tkb-key { transition-duration: 1ms !important; transition-delay: 0s !important; }
  .tkb-tilt, .tkb-glare { transform: none; }
  .tkb-cast { transform: translate(10px, 22px); }
}
`;
