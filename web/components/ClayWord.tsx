// The splash's wordmark, for the web: "VEYAHEALTH" in clay, as the app's ScriptOver(clay: true) draws it.
// Same build, layer for layer (sizes in the app's own units: 88pt type, so 1 unit = 1/88 em):
//   a soft shadow on the ground (black 30%, 13 down, blur 7), the side (eight copies stepping down a unit at a
//   time, each darker toward the bottom: the tone mixed with black by .22 + .16·k/8), a lit lip (white 70%,
//   1.2 up), the face in the tone with a soft light from the top left and a little shade toward the bottom.
// Motion is the app's: each letter rises in (from below, .95 s, cubic-bezier(.2,.9,.25,1), .08 s + .06 s a
// letter), then breathes (1% taller and back, 5.5 s each way, each letter .18 s ahead), and the whole word
// sways slowly (7° about a nearly upright axis on a 9 s round, 3° forward and back on 13 s). Still under
// reduced motion. Type: Archivo at its narrowest and heaviest, the web's nearest to SF Compressed Heavy.

import type { CSSProperties } from "react";

type Props = {
  word?: string;
  /** The word's colour: My Health's purple, as on the splash. */
  tone?: string;
  className?: string;
  label?: string;
};

const hex = (h: string) => {
  const n = parseInt(h.replace("#", ""), 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
};

export default function ClayWord({ word = "VEYAHEALTH", tone = "#A792EF", className, label = "Veya Health" }: Props) {
  const [r, g, b] = hex(tone);
  const u = (n: number) => `${(n / 88).toFixed(4)}em`;
  const shade = (k: number) => {
    const a = 1 - (0.22 + (0.16 * k) / 8);
    return `rgb(${Math.round(r * a)},${Math.round(g * a)},${Math.round(b * a)})`;
  };
  // First shadow is on top: the lip, then the side from the top step down, then the ground shadow.
  const side = [
    `0 ${u(-1.2)} 0 rgba(255,255,255,.7)`,
    ...Array.from({ length: 8 }, (_, i) => `0 ${u(i + 1)} 0 ${shade(i + 1)}`),
    `0 ${u(13)} ${u(7)} rgba(0,0,0,.3)`,
  ].join(",");
  const letters = Array.from(word);
  const n = letters.length;

  return (
    <span className={`cw${className ? " " + className : ""}`} role="img" aria-label={label}
      style={{ "--cw-tone": tone, "--cw-side": side, "--cw-s1": shade(1) } as CSSProperties}>
      <span className="cw-sway" aria-hidden="true">
        <span className="cw-tilt">
          {letters.map((ch, i) => {
            // The light from the top left (22% across, 10% down) across the whole word, letter by letter.
            const d = Math.min(1, Math.abs((i + 0.5) / n - 0.22) / 0.78);
            const light = (0.5 * (1 - d) ** 1.4).toFixed(3);
            return (
              <span key={i} className="cw-l" style={{ "--i": i, "--lt": light } as CSSProperties}>
                <span className="cw-in">
                  <span className="cw-b">
                    <span className="cw-side">{ch}</span>
                    <span className="cw-face">{ch}</span>
                  </span>
                </span>
              </span>
            );
          })}
        </span>
      </span>
      <style>{css}</style>
    </span>
  );
}

const css = `
.cw{display:inline-block;font-family:"Archivo Variable","Archivo",var(--font-sans),sans-serif;font-weight:900;font-stretch:62%;
  line-height:1.12;letter-spacing:0;white-space:nowrap;user-select:none}
.cw-sway{display:inline-block;transform-style:preserve-3d;animation:cw-sway 9s ease-in-out infinite}
.cw-tilt{display:inline-flex;transform-style:preserve-3d;animation:cw-tilt 13s ease-in-out -2.07s infinite}
.cw-l{position:relative;display:inline-block;clip-path:inset(-.12em -.08em -.32em -.08em)}
.cw-in{display:inline-block;animation:cw-rise .95s cubic-bezier(.2,.9,.25,1) calc(.08s + var(--i) * .06s) both}
.cw-b{position:relative;display:inline-block;transform-origin:50% 100%;
  animation:cw-breath 5.5s cubic-bezier(.42,0,.58,1) calc(1.4s - var(--i) * .18s) infinite alternate}
.cw-side{display:block;color:var(--cw-s1);text-shadow:var(--cw-side)}
.cw-face{position:absolute;inset:0;color:var(--cw-tone);
  background:linear-gradient(180deg,rgba(0,0,0,0) 50%,rgba(0,0,0,.14) 100%),
    linear-gradient(160deg,rgba(255,255,255,var(--lt)) 0%,rgba(255,255,255,0) 85%),var(--cw-tone);
  -webkit-background-clip:text;background-clip:text;-webkit-text-fill-color:transparent}
@keyframes cw-rise{from{transform:translateY(135%)}to{transform:none}}
@keyframes cw-breath{from{transform:scaleY(1)}to{transform:scaleY(1.01)}}
/* sin(t·2π/9)·7° about (0.18, 1, 0), and sin(t·2π/13 + 1)·3° about x, with the app's perspective */
@keyframes cw-sway{
  0%,100%{transform:perspective(8em) rotate3d(.18,1,0,0deg)}
  25%{transform:perspective(8em) rotate3d(.18,1,0,7deg)}
  75%{transform:perspective(8em) rotate3d(.18,1,0,-7deg)}}
@keyframes cw-tilt{
  0%,100%{transform:rotateX(0deg)}
  25%{transform:rotateX(3deg)}
  75%{transform:rotateX(-3deg)}}
@media (prefers-reduced-motion:reduce){.cw-sway,.cw-tilt,.cw-in,.cw-b{animation:none}}
`;
