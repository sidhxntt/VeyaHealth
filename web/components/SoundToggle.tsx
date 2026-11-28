"use client";
// The splash and onboarding's music and its mute button, as the app has them (Services/CalmSound.swift,
// Design/SoundToggle.swift): Mind's soft pad, made in the browser (no audio file), a slow warm pad drifting through four
// chords (A minor, F, C, G), a chord every 10 s crossfading over the last 3, two slightly detuned sines per note, a slow
// swell, a soft lowpass; it fades in over 2 s and out over 1.5 s. The button is the app's: a small glass circle with
// the speaker, bottom right.
//
// On the web a page can't start sound by itself, so it starts muted; the choice is remembered. The button is the
// site's one sound switch: muted, every other sound on the page is silent too (<html data-cd-mute="1">).

import { useEffect, useRef, useState } from "react";

const KEY = "intro.soundMuted";
const CHORDS = [
  [110.0, 220.0, 261.63, 329.63, 493.88],
  [87.31, 174.61, 220.0, 261.63, 392.0],
  [130.81, 196.0, 261.63, 329.63, 392.0],
  [98.0, 196.0, 246.94, 293.66, 440.0],
];

/* the four chords, 40 s, rendered once into a buffer that loops (the swell is a live gain on top) */
function render(a: AudioContext) {
  const rate = a.sampleRate;
  const len = Math.round(rate * 40);
  const buf = a.createBuffer(1, len, rate);
  const out = buf.getChannelData(0);
  const chord = (i: number, t: number) => {
    let sum = 0;
    CHORDS[i].forEach((f, voice) => {
      const level = voice === 0 ? 0.9 : 0.55 / voice;
      sum += level * (Math.sin(2 * Math.PI * f * t) + Math.sin(2 * Math.PI * f * 1.003 * t)) * 0.5;
    });
    return sum;
  };
  let low = 0;
  for (let n = 0; n < len; n++) {
    const t = n / rate;
    const index = Math.floor(t / 10) % 4;
    const frac = (t % 10) / 10;
    const blend = frac < 0.7 ? 0 : (1 - Math.cos(((frac - 0.7) / 0.3) * Math.PI)) / 2;
    const sample = ((1 - blend) * chord(index, t) + blend * chord((index + 1) % 4, t)) * 0.07;
    low += (sample - low) * (0.08 * 44100) / rate; // the app's soft lowpass, at any sample rate
    out[n] = Math.max(-1, Math.min(1, low));
  }
  return buf;
}

export default function SoundToggle() {
  const [muted, setMuted] = useState(true);
  const audio = useRef<{ ctx: AudioContext; out: GainNode } | null>(null);

  // the remembered choice
  useEffect(() => {
    let m = true;
    try {
      m = localStorage.getItem(KEY) !== "0";
    } catch {}
    setMuted(m);
  }, []);

  useEffect(() => {
    document.documentElement.dataset.cdMute = muted ? "1" : "0";
    try {
      localStorage.setItem(KEY, muted ? "1" : "0");
    } catch {}
    const a = audio.current;
    if (!a) return;
    const t = a.ctx.currentTime;
    a.out.gain.cancelScheduledValues(t);
    a.out.gain.setValueAtTime(a.out.gain.value, t);
    if (muted) a.out.gain.linearRampToValueAtTime(0, t + 1.5);
    else {
      void a.ctx.resume();
      a.out.gain.linearRampToValueAtTime(1, t + 2);
    }
  }, [muted]);

  // remembered as on: it starts with the visitor's first touch of the page
  useEffect(() => {
    if (muted) return;
    const first = () => start();
    window.addEventListener("pointerdown", first, { once: true });
    window.addEventListener("keydown", first, { once: true });
    return () => {
      window.removeEventListener("pointerdown", first);
      window.removeEventListener("keydown", first);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [muted]);

  // quiet while the tab is hidden
  useEffect(() => {
    const vis = () => {
      const a = audio.current;
      if (!a) return;
      if (document.hidden) void a.ctx.suspend();
      else if (!muted) void a.ctx.resume();
    };
    document.addEventListener("visibilitychange", vis);
    return () => document.removeEventListener("visibilitychange", vis);
  }, [muted]);

  useEffect(() => () => void audio.current?.ctx.close().catch(() => {}), []);

  function start() {
    if (audio.current) {
      void audio.current.ctx.resume();
      return;
    }
    const AC = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
    if (!AC) return;
    const ctx = new AC();
    const out = ctx.createGain();
    out.gain.value = 0;
    out.connect(ctx.destination);
    // the swell: 0.85 + 0.15 · sin(2π · 0.08 · t)
    const swell = ctx.createGain();
    swell.gain.value = 0.85;
    const lfo = ctx.createOscillator();
    lfo.frequency.value = 0.08;
    const depth = ctx.createGain();
    depth.gain.value = 0.15;
    lfo.connect(depth).connect(swell.gain);
    lfo.start();
    swell.connect(out);
    const src = ctx.createBufferSource();
    src.buffer = render(ctx);
    src.loop = true;
    src.connect(swell);
    src.start();
    audio.current = { ctx, out };
    out.gain.linearRampToValueAtTime(1, ctx.currentTime + 2);
  }

  return (
    <button
      type="button"
      className="snd"
      aria-label={muted ? "Turn music on" : "Mute music"}
      aria-pressed={!muted}
      onClick={() => {
        if (muted) start();
        setMuted((m) => !m);
      }}
    >
      <style>{css}</style>
      <svg viewBox="0 0 24 24" aria-hidden="true">
        <path d="M4 9.5h3.2L12 5.5v13l-4.8-4H4z" fill="currentColor" />
        {muted ? (
          <path d="M16 9.5l5 5M21 9.5l-5 5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
        ) : (
          <path d="M15.5 9.2a4 4 0 0 1 0 5.6M18.2 6.6a7.6 7.6 0 0 1 0 10.8" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
        )}
      </svg>
    </button>
  );
}

/* the app's: a 38 pt glass circle in a 44 pt target; dark glass here so it reads on the night and on white */
const css = `
.snd{position:fixed;right:max(16px,env(safe-area-inset-right));bottom:max(16px,env(safe-area-inset-bottom));z-index:60;width:44px;height:44px;
  display:grid;place-items:center;padding:0;border:0;background:none;cursor:pointer;color:#f3f7f8;-webkit-tap-highlight-color:transparent}
.snd::before{content:"";position:absolute;inset:3px;border-radius:50%;background:rgba(4,22,29,.55);box-shadow:inset 0 0 0 1px rgba(255,255,255,.18);
  -webkit-backdrop-filter:blur(12px);backdrop-filter:blur(12px);transition:transform .25s cubic-bezier(.3,1.4,.5,1)}
.snd:active::before{transform:scale(.92)}
.snd:focus-visible{outline:2px solid #f3f7f8;outline-offset:2px;border-radius:50%}
.snd svg{position:relative;width:18px;height:18px}
/* on a phone it sits above the hero's bottom strip instead of over its words */
@media (max-width:640px){.snd{bottom:max(76px,calc(env(safe-area-inset-bottom) + 60px))}}
`;
