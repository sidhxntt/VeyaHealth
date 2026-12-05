"use client";
// Construct Design · auge, made Veya Health's landing page. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=auge
//
// VEYAHEALTH'S VERSION. The design's studio site, turned into the app's site, with the app's own splash as the hero:
// the man in the amber visor (the splash's LookUpFigure and its depth map, the same pictures) stands in front of
// Drift's night (the splash's moving landscape, components/DriftSky.tsx) instead of the design's grey ground. He
// raises his head and the light comes up with him: the visor flares, a beam pours down and a warm dawn wash rises
// over the night (the design's white ground), the name behind him (VEYAHEALTH in the app's purple) goes from ghost to
// solid. The hero's words are the splash's white. Every number on the page is true of the app; no ratings, logos
// or testimonials. The sheet's sections are rewritten for the app and three are added (Inside, How it works,
// Privacy, FAQ, and My Fitness: everything about food, training and weight, in one section); the accent is My Health's purple (#A792EF, deep #5E4BB0), the visor's amber kept for its ember
// and the closing glint. Layout, type scale and every motion constant are the design's.

/**
 * AUGE · a website that scrolls
 *
 * The site of a small product and brand studio. The first screen is in low
 * light: a cool grey ground, a man facing us as a black silhouette in an
 * amber visor that glows like an ember, a tight headline running behind his
 * head, the studio's name as a faint ghost behind his shoulders.
 *
 * The signature: he raises his head, slowly, and the whole screen lights up
 * with him. The visor flares (a bloom and one thin streak), light pours down
 * from the top, runs along his brow, his cheekbones and his shoulders, the
 * ground rises to near white, the name behind him goes from ghost to solid
 * and the headline to full ink. He holds, lowers his head, and the light
 * eases back. One loop is about nine seconds, on one eased curve. Move the
 * pointer up and he looks up with it.
 *
 * He is ONE photograph (a transparent cut-out) and a depth map, drawn in a
 * small WebGL shader: the head pitches about the base of the skull, so the
 * visor, the nose and the chin come up and forward, the visor's curve opens,
 * the neck lengthens under the jaw and the crown tips back and down, while
 * the shoulders stay. The light is top light: brow, the bridge of the nose,
 * cheekbones and shoulders catch it first; under the jaw stays dark. No
 * second photograph, no cross-fade.
 *
 * Then a short scroll: a white sheet slides over the hero (a globe drawn in
 * vertical hatching that turns, and what the studio does in two tones), a
 * row of four big pills whose words change, the work on one black card that
 * changes project by itself, and a closing line over the name.
 *
 * One file, React only, a little WebGL and two small canvases (no library).
 * Typeface from Google Fonts (loaded in the CSS): Inter Tight.
 *
 *   <Auge />
 *   <Auge flow onCta={(which) => router.push("/" + which)} />
 *
 * Props
 *   brand      the name (the nav and the giant word)            "Auge"
 *   kicker     the small line over the headline                 "Product & brand studio"
 *   headline   three lines                                      ["We begin with", "nothing, and ship", "only what counts."]
 *   proof      the line beside the stars                        "214 products shipped"
 *   cta        the black button                                 "Start a project"
 *   second     the glass button                                 "See the work"
 *   slides     the lines of the glass card                      three
 *   partners   the names under "Trusted by"                     seven
 *   facts      the three notes on the glass bar                 ["Est. 2015", "Lisbon, 38.7° N", "The work is below"]
 *   statement  what the studio does: the ink part, the grey part
 *   words      the pills: sets of three words                   four sets
 *   works      the projects on the black card                   three
 *   closing    the last line, two parts                         ["Bring nothing.", "Leave with the part that matters."]
 *   figure     the photograph, a transparent cut-out            "/design/websites/auge/figure.webp"
 *   depth      its map: R = how far each pixel rises (signed,   "/design/websites/auge/depth.webp"
 *              0.5 = stays), G = the top light, B = the lens
 *   pace       how fast the hero runs, 1 = nine seconds a loop   1
 *   lift       how far he looks up, 1 = about 24 degrees         1
 *   autoplay   he looks up by himself, the cards change          true
 *   tour       left alone, the page scrolls itself through its
 *              sections and comes back (never under reduced
 *              motion; any wheel, touch, press or key stops it
 *              for 8 s)                                          true
 *   flow       for a real page: the site is as tall as its
 *              content and the PAGE scrolls it (the hero is
 *              100svh, no inner scroller, no tour)               false
 *   sound      a tick when you change the pills or the project  true
 *   onCta      called with "start" or "work"
 *   store      the App Store link: the big download buttons are
 *              real links to it (they work with JavaScript off)
 *   qr         its QR code, shown by the last download button to
 *              visitors on a computer
 *
 * In a box (the default) it fills its container's width, its height is
 * var(--design-h, 100svh), never under 640px, and it scrolls inside itself:
 * the scroller is [data-design-scroll], and `--design-scroll: hidden` on any
 * parent closes it to the wheel (the tour still moves it).
 * Responsive by container query: under 640px every section is recomposed in
 * one column (the headline over the figure, the pills two by two).
 * Everything pauses off screen and in a hidden tab.
 * Reduced motion: the lit hero, still; every section finished; no tour.
 * Without WebGL the photograph itself is lit and lifted a little.
 * Keyboard: every control is a real button; on the pills and on the work
 * card the arrow keys change the words and the project.
 */

import { Fragment, useCallback, useEffect, useRef, useState, type CSSProperties, type KeyboardEvent as RKeyboardEvent, type ReactNode } from "react";
import DriftSky from "./DriftSky";
import ClayWord from "./ClayWord";
import PixelEyes from "./PixelEyes";
import Art from "./Art";
import Kin from "./Kin";
import TalkBox from "./TalkBox";
import BeadRail from "./BeadRail";
import { TapeTag } from "./TapeTags";
import CardArc from "./CardArc";
import Tonic, { lobe, type Drawing, type TonicGround } from "./Tonic";
import CardDeck, { type DeckItem } from "./CardDeck";
import LayerStack, { type Layer } from "./LayerStack";
import { useVisitor } from "./Visitor";

type Work = { name: string; line: string; figure: string; note: string; tags: string[] };
type Props = {
  brand?: string;
  kicker?: string;
  headline?: [string, string, string];
  proof?: string;
  cta?: string;
  second?: string;
  slides?: string[];
  partners?: string[];
  facts?: [string, string, string];
  statement?: [string, string];
  words?: [string, string, string][];
  works?: Work[];
  closing?: [string, string];
  figure?: string;
  depth?: string;
  pace?: number;
  lift?: number;
  autoplay?: boolean;
  tour?: boolean;
  flow?: boolean;
  sound?: boolean;
  onCta?: (which: "start" | "work") => void;
  store?: string;
  qr?: ReactNode;
};

const SLIDES = ["Every metric, read together.", "One report on all of you.", "Care+ says what to do."];
/** each slide's feature, drawn in squares like the pixel eyes (9 × 9): metrics linked, the report, a chat */
const SLIDE_ICONS: string[][] = [
  ["XX.....XX", "XX.....XX", "..X...X..", "...XXX...", "...XXX...", "...XXX...", "..X...X..", "XX.....XX", "XX.....XX"],
  [".XXXXXX..", ".X....XX.", ".X.XX..X.", ".X.....X.", ".X.XXX.X.", ".X.....X.", ".X.XXX.X.", ".X.....X.", ".XXXXXXX."],
  [".........", "XXXXXXXXX", "X.......X", "X.X.X.X.X", "X.......X", "XXXXXXXXX", ".XX......", ".X.......", "........."],
];

const PixelIcon = ({ rows, on }: { rows: string[]; on: boolean }) => (
  <svg viewBox="0 0 9 9" className={on ? "aug-on" : undefined} aria-hidden="true">
    {rows.flatMap((row, r) =>
      Array.from(row).map((ch, c) =>
        ch === "X" ? (
          <rect key={`${r}-${c}`} x={c + 0.06} y={r + 0.06} width={0.88} height={0.88} rx={0.2}
            style={{ "--d": `${Math.round((c + r * 0.6) * 9)}ms` } as CSSProperties} />
        ) : null,
      ),
    )}
  </svg>
);
/* what's inside the app (where the design lists its clients) */
const PARTNERS = ["Health Profile", "Care+", "Lab reports", "Medicines", "Sleep", "Mind", "Cycle"];
const WORDS: [string, string, string][] = [
  ["Insights", "Become", "Actions"],
  ["Labs", "Meet", "Sleep"],
  ["You", "Ask", "Care+"],
  ["Data", "Becomes", "A plan"],
];
/* what the app does, one true number each */
const WORKS: Work[] = [
  { name: "Your Health Profile", line: "Labs, sleep, medicines, steps, heart and symptoms, analysed together into one report: what’s connected, what’s changed and what matters most.", figure: "1", note: "report across every metric you have", tags: ["Cross-metric", "Score", "History"] },
  { name: "Care+", line: "Ask about any part of your report. Care+ answers from your own records and ends with what to do: a habit to change, a test to repeat, a question for your doctor.", figure: "24/7", note: "answers from your own records", tags: ["Ask", "Explain", "Next step"] },
  { name: "Lab reports", line: "Scan a report and Veya Health reads every value, flags what’s out of range and adds it to your Health Profile.", figure: "10", note: "pages a scan: paper, photos or PDFs", tags: ["Scan", "Read", "Connect"] },
  { name: "Set up", line: "Eight answers over five short screens, so your ranges, your report and Care+ fit you from day one.", figure: "1 min", note: "to set up, about", tags: ["Onboarding", "Goals", "Care+"] },
];

/* every kind of data Veya Health reads, each with the app's own art for it, and how it comes in */
const SOURCES: { title: string; line: string; via: string; art: string }[] = [
  { title: "Lab reports", line: "Paper, photos or PDFs, up to ten pages. Every value read and checked against your ranges.", via: "Scan", art: "/art/labs.webp" },
  { title: "Prescriptions", line: "Snap a prescription and the medicines and doses on it come in with it.", via: "Scan", art: "/art/prescriptions.webp" },
  { title: "Medicines", line: "Every dose you take or skip, straight from your reminders.", via: "Log", art: "/art/medicine.json" },
  { title: "Vitals", line: "Resting heart rate from your watch, and the blood pressure you log. More vitals coming soon.", via: "Apple Health · Log", art: "/art/vitals.json" },
  { title: "Sleep", line: "How long you slept, every night.", via: "Apple Health", art: "/art/sleep.webp" },
  { title: "Symptoms", line: "Notes in your own words: what, when and how bad.", via: "Log", art: "/art/symptoms.webp" },
  { title: "Apple Health", line: "Connect once and your sleep, steps and resting heart rate come in by themselves, and food and weigh-ins go both ways.", via: "Connect", art: "/art/apple-health.json" },
];

/* How it works as Construct's layer stack: the three steps are its plates, top first, each with a line and one true
   figure, and the drawing that fits it (a grid of dots for your records, a wire graph for the connections, a screen
   for Care+) */
const HOW: Layer[] = [
  { name: "Bring it in", caption: "Scan labs and prescriptions, connect Apple Health.", meta: "1 min", face: 2 },
  { name: "Your report", caption: "Every metric read together, and how they connect.", meta: "1 report", face: 1 },
  { name: "Care+", caption: "Clear next steps, from your own records.", meta: "24/7", face: 0 },
];


/* the rest of the app, on the depth cards of My Health's board: its title as the app sets it, what it is, a live line
   (sample), its tint [colour, the lighter shade its gradient starts from] */
const MORE: { title: string; text: string; line: string; tint: [string, string]; art?: string }[] = [
  { title: "Women’s\nHealth", text: "Cycle, pregnancy, after birth and menopause, whichever fits you.", line: "Day 12 · follicular", tint: ["#e76f8a", "#f4a7b9"], art: "/art/health/AreaWomensHealth.json" },
  { title: "Men’s\nHealth", text: "Heart, prostate and the screening checks for your age.", line: "2 screenings due", tint: ["#3a6fc4", "#8db2ec"], art: "/art/health/AreaMensHealth.json" },
  { title: "Water", text: "A glass at a tap, through the day, toward your own goal.", line: "6 of 8 glasses", tint: ["#2f8fd6", "#8cc8f2"] },
  { title: "Medicines\nReminder\nLogging", text: "Reminders on time, and every dose taken or skipped in a tap.", line: "Next: 9:00 pm", tint: ["#c18d61", "#d6ae8a"], art: "/art/health/AreaMedicationTiming.json" },
  { title: "Personal\nChallenges", text: "Quit smoking, cut alcohol, a digital detox or your own. One streak at a time, with rewards.", line: "Quit smoking · day 12", tint: ["#ef8ab8", "#f6b6d3"], art: "/art/health/QuitSmoking.json" },
  { title: "Personal\nGoals and\nChecks", text: "Goals for sleep, energy, resting heart rate, labs and more, with the checks that go with them.", line: "3 set · 2 areas", tint: ["#f1a25f", "#f7c08d"], art: "/art/health/AreaSleep.json" },
  { title: "Daily\nMetrics", text: "Sleep, steps and resting heart rate from Apple Health, told as a short story each morning.", line: "7,412 steps today", tint: ["#367bc6", "#6fa8e0"], art: "/art/health/AreaRestingHeart.json" },
  { title: "Symptom\nNotes", text: "Write it down the way you’d tell a doctor, on a note of your own.", line: "8 notes this month", tint: ["#d9a441", "#f0cf7f"], art: "/art/health/AreaSymptoms.json" },
  { title: "Today at\na Glance", text: "Doses, workouts, check-ins and what’s left, on one screen.", line: "4 left today", tint: ["#a792ef", "#c4b6f6"] },
  { title: "History\nand Reports", text: "Your score week by week and month by month, and a PDF for your doctor.", line: "Report ready", tint: ["#6d55c9", "#b3a2f2"] },
];

/* Mind, as Construct's Calder Health mental-health band: a warm room on the page (an amber photograph under a dark
   wash, cream words, a dark glass card). The chips are the app's own mood tags (MindStyle.tags) and each answers with
   the Mind tool the app has for it; the badges and the help line are the app's (MindHelp: Tele-MANAS, India's free
   24/7 line). */
const FEELINGS: [string, string][] = [
  ["Calm", "Lovely. Log it, and your mood log shows what keeps it that way."],
  ["Overwhelmed", "Panic SOS is one tap away. It calms you down now, step by step."],
  ["Stressed", "Try Breathe: one to five minutes, with calm sound."],
  ["Hopeful", "Hold on to that. Three good things helps it grow."],
  ["Tired", "Wind down tonight: a guided routine before sleep."],
  ["Anxious", "Ground yourself: 5-4-3-2-1, when your mind races."],
];
/* the order it tries the moods by itself until the visitor picks one (Calder's) */
const FEEL_ORDER = [0, 3, 2, 4];
const MindIcon = ({ i }: { i: number }) => (
  <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    {i === 4 && <><path d="M6.6 3.5h2.6l1.5 4.2-2 1.4a12 12 0 0 0 6.2 6.2l1.4-2 4.2 1.5v2.6a2.1 2.1 0 0 1-2.2 2.1A16.6 16.6 0 0 1 4.5 5.7 2.1 2.1 0 0 1 6.6 3.5Z" /></>}
  </svg>
);
/* the heading's words rise one by one out of their own masks (Calder's split headline) */
const Rise = ({ text, step = 60 }: { text: string; step?: number }) => (
  <>{text.split(" ").map((w, i) => <Fragment key={i}>{i > 0 && " "}<span className="aug-kw"><span style={{ "--w": i, "--ws": `${step}ms` } as CSSProperties}>{w}</span></span></Fragment>)}</>
);

/* My Fitness: the second board the app adds next to My Health (turned on in Profile or onboarding), on its own
   section so nothing in My Health is said twice. Everything here is the app's: its diet plans and their plates (the
   app's 3D renders), and the rest of the board in words, named as the app names it, each with its colour
   (Theme.Depth's fitness colours, never used on My Health's board). */
const PLATES: { title: string; line: string; goal: string; art: string; tint: [string, string] }[] = [
  { title: "Balanced Thali", line: "Dal, sabzi, roti or rice and curd at every main meal, in the right amounts.", goal: "Stay fit", art: "/art/fitness/plate-thali.webp", tint: ["#D9961C", "#F1C463"] },
  { title: "High-Protein", line: "Paneer, eggs, dal and curd at every meal, for muscle that grows.", goal: "Build muscle", art: "/art/fitness/plate-protein.webp", tint: ["#5A57D1", "#9896EE"] },
  { title: "Lean Plate", line: "Big plates of veg and protein, lighter on rice and roti, for steady fat loss.", goal: "Lose fat", art: "/art/fitness/plate-lean.webp", tint: ["#6FA83A", "#A9D27A"] },
  { title: "Endurance Fuel", line: "More rice, oats and fruit to keep long sessions going.", goal: "Build stamina", art: "/art/fitness/plate-fuel.webp", tint: ["#1E9AB5", "#6FCBE0"] },
];
const FOOD: [string, string][] = [
  ["8,493 foods", "Indian dishes included."],
  ["Barcode or photo", "Scan a packet or snap your plate."],
  ["Your recipes", "Log a bowl of what you cook."],
  ["Your target", "Set from your body and how active you are. From your watch: coming soon."],
];
const FIT: { title: string; text: string; tint: [string, string] }[] = [
  { title: "Personal Workout Plans", text: "A plan built from your answers, a week at a time.", tint: ["#6FA83A", "#A9D27A"] },
  { title: "Weight and Body", text: "Weigh-ins and a trend line on the way to your goal.", tint: ["#5A57D1", "#9896EE"] },
  { title: "Fitness Goals and Checks", text: "Fat loss, muscle, endurance or cardio. Care+ can suggest them.", tint: ["#D9961C", "#F1C463"] },
  { title: "Activity", text: "Steps from your watch. Active calories and workouts: coming soon.", tint: ["#1E9AB5", "#6FCBE0"] },
];

/* what Care+ does, beside the talk box */
const CARE: [string, string][] = [
  ["Answers from your own records", "Your labs, medicines, sleep, steps and notes, not the internet's averages."],
  ["Every answer ends in a step", "A habit to change, a test to repeat, or a question to take to your doctor."],
  ["Speak or type", "Hold the key and talk, or type it out. It reads every word you've logged."],
  ["Knows its limits", "It doesn't diagnose or change your medicines. When something needs a doctor, it says so."],
];

/* what's inside the Health Profile, as the app builds it */
/* each point on a Tonic tile, as Mind's tools and the Personal Challenges chooser draw them in the app: its short line,
   number, words, drawing and value, and a ground from Mind's own tools (Wind down, Breathe, Ground, Thought check,
   Three good things, Mood boosters) */
const PROFILE_TILES: { line: string; number?: string; unit?: string; words: string[]; drawing: Drawing; value?: number; ground: TonicGround }[] = [
  { line: "Out of 100, from what connects", number: "72", unit: "/100", words: ["Good", "5 helping"], drawing: "ring", value: 0.72,
    ground: { colors: ["#6a5bc4", "#2a2558"], from: [0.3, 0], to: [0.7, 1], lobes: [lobe("#b9a8ff", 1, 0.18, 40, -70, 230, 230), lobe("#15123a", 1, 0.3, -90, 90, 240, 240), lobe("#7fa8e8", 0.6, 0.2, 60, 110, 190, 170)] } },
  { line: "A medicine and a lab value, together", number: "14", unit: "found", words: ["Moving together"], drawing: "wave",
    ground: { colors: ["#18a7a0", "#0c6f78"], from: [0.3, 0], to: [0.7, 1], lobes: [lobe("#7df3e6", 1, 0.18, 40, -70, 230, 230), lobe("#06454f", 1, 0.3, -90, 90, 240, 240), lobe("#28bee6", 0.7, 0.2, 60, 110, 190, 170)] } },
  { line: "What it read from each", words: ["Metrics", "Symptoms"], drawing: "bubbles",
    ground: { colors: ["#071226", "#030812"], from: [0.5, 0], to: [0.5, 1], lobes: [lobe("#1c60d6", 0.62, 0.18, -4, 20, 200, 200), lobe("#1496aa", 0.3, 0.2, 70, 120, 170, 150), lobe("#3e7c8c", 0.35, 0.2, -60, -80, 220, 180)] } },
  { line: "Answers that end in a step", words: ["Ask about any link"], drawing: "bars",
    ground: { colors: ["#4a64a8", "#2e3f7a", "#1c2c4a"], from: [0.5, 0], to: [0.5, 1], lobes: [lobe("#0e1830", 1, 0.34, -9, 24, 200, 210), lobe("#8fa8f0", 0.8, 0.3, -60, -120, 300, 200), lobe("#6a5bc4", 0.5, 0.2, 60, 120, 180, 160)] } },
  { line: "A PDF for your doctor", number: "12", unit: "weeks", words: ["Week by week"], drawing: "dots", value: 5 / 7,
    ground: { colors: ["#d8431a", "#d99a3b", "#7a4a2e"], from: [0, 0.5], to: [1, 0.5], lobes: [lobe("#ff6a1f", 1, 0.26, -70, -50, 200, 200), lobe("#f2c46b", 1, 0.24, 76, -34, 150, 150), lobe("#180e28", 0.6, 0.2, 30, 120, 150, 110)] } },
  { line: "Ranges set for India and for you", number: "23", unit: "BMI cut-off", words: ["Your normal"], drawing: "slider", value: 0.6,
    ground: { colors: ["#93505b", "#93505b"], from: [0.5, 0], to: [0.5, 1], lobes: [lobe("#e57455", 1, 0.22, 10, -20, 220, 170), lobe("#463e60", 0.9, 0.3, 80, -60, 190, 170), lobe("#e2a0b2", 0.5, 0.06, -40, 120, 260, 130)] } },
];
const PROFILE: [string, string][] = [
  ["One score, from what connects", "A score out of 100 built from how your measures affect each other, with how many are helping and how many to watch."],
  ["Connections", "When two sources move together, it shows the link: a new medicine and a lab value, short sleep and headaches. Each is marked helping, watch or context."],
  ["Every source, standing", "Daily metrics, labs, prescriptions, and symptoms and mood each get a standing, and you can see exactly what it read from each."],
  ["Care+ on every link", "Ask Care+ about any connection. It answers from your own records and ends with what to do next."],
  ["History and reports", "Your score week by week and month by month, and a PDF report to take to your doctor."],
  ["Your normal, not the average", "Ranges set for India and for you: your age, sex, history and the Asian-Indian BMI cut-offs."],
];

/* the six as deck cards: each a Tonic tile (only the front one moves), its line under the deck, and lifted, the whole of it */
const PROFILE_DECK: DeckItem[] = PROFILE.map(([h, l], i) => {
  const t = PROFILE_TILES[i];
  return {
    key: h,
    glow: t.ground.colors[0],
    describe: `${h}. ${l}`,
    card: (front: boolean) => (
      <Tonic title={h} line={t.line} words={t.words} drawing={t.drawing} ground={t.ground} center={l} live={front} style={{ height: "100%" }} />
    ),
    info: <p className="aug-hp-info">{t.line}</p>,
    panel: <p className="aug-hp-panel">{t.line}</p>,
  };
});

/* watches and rings: anything that writes to Apple Health, which is what Veya Health reads */
const WEARABLES = ["Apple Watch", "Fitbit", "Pixel Watch", "Garmin", "Oura", "Whoop", "Withings", "Polar", "Suunto", "Coros", "Amazfit", "Ultrahuman"];

/* the three privacy points on the page (the rest is on /privacy): title, line, which drawn icon */
const PRIVACY: [string, string, number][] = [
  ["On your iPhone first", "Everything you add is kept on your phone and worked on there. The backup that syncs it is encrypted and belongs to your account alone.", 0],
  ["You choose what Apple Health shares", "Veya Health reads sleep, steps, resting heart rate, food and weight only with your permission, and only what you allow.", 5],
  ["A crisis goes to people, not AI", "If a message sounds like a crisis, it’s answered with local help lines and never sent to the AI model.", 7],
];

/* only what people really ask before downloading, answered from what the app does (and the app's own policy) */
const FAQ: [string, string][] = [
  ["Which watches and rings does it work with?", "Any that sync to Apple Health. That covers Apple Watch, Fitbit and Pixel Watch (through the Google Health app), Garmin, Oura, Whoop, Withings, Polar, Suunto, Coros, Amazfit and Ultrahuman. Turn on Apple Health syncing in your watch’s app, then connect Apple Health in Veya Health."],
  ["Which iPhones does it run on?", "Any iPhone on iOS 18 or later."],
  ["Can I add reports from any lab?", "Yes. Scan the paper, take a photo or add a PDF, up to ten pages at a time. Veya Health reads each value, flags what’s out of range, adds it to your Health Profile and keeps the original pages."],
  ["Does it work offline?", "Mostly. Your score, connections, reminders and the Mind tools all work without a connection. Reading a new scan and Care+ need one, unless your iPhone does them itself with Apple Intelligence."],
  ["Do I need Apple Intelligence?", "No. With it, Care+ answers and reads scans on your iPhone. Without it, they’re done on Veya Health’s servers, and everything else works the same."],
  ["Is it for women’s and men’s health too?", "Both: cycle, pregnancy, after birth and menopause, or heart, prostate and the screening checks for your age. Turn on what fits you."],
  ["Does it count calories and workouts?", "Yes, with My Fitness on. Log food from 8,493 foods, a barcode or a photo of your plate, follow a diet plan made for your goal, and keep your workout plan, weigh-ins, steps and fitness challenges on a board of their own. Turn it on or off any time in Profile."],
  ["Who can see my data?", "Your records belong to your account. They’re encrypted on our servers, which read them only to read your scans and answer Care+, nothing about your health is logged, and they aren’t used to train AI models. Lock the app with Face ID, and delete everything from Profile any time."],
  ["Is Veya Health a doctor?", "No. It helps you understand your records and know what to ask your doctor. It doesn’t diagnose or change your medicines. If something feels urgent, call your local emergency number."],
];

/* the picture's own geometry, as fractions of figure.webp (1536 × 1024) */
const PIC = { w: 1536, h: 1024, lensY: 0.335, rise: 0.078 } as const;

const VERT = "attribute vec2 p;varying vec2 uv;void main(){uv=vec2(p.x*.5+.5,.5-p.y*.5);gl_Position=vec4(p,0.,1.);}";
/* F = the photograph (premultiplied). D: r = how far each pixel rises when the head is fully up, as a share of the
   picture's height (0.5 + 4 × rise; signed: a pitch about the base of the skull, so the visor, nose and chin come up,
   the crown drops a little, and everything from the collar down is 0), g = the top light (0.5 = none), b = the lens.
   The pull is solved backwards in ten damped steps (the neck stretches to more than twice its length: a plain
   two-pass lookup would double the chin). The top of the head also narrows 5% as it tips away. */
const FRAG = `precision mediump float;
varying vec2 uv;uniform sampler2D F,D;uniform float pitch,yaw,lit,flare,ember;
void main(){
  vec2 s=uv;
  for(int i=0;i<10;i++){
    float d=(texture2D(D,s).r-.5)*.25;
    s+=.45*(uv+vec2(d*yaw*.16,d*pitch)-s);
  }
  float tw=smoothstep(.47,.03,s.y)*smoothstep(.27,.19,abs(s.x-.5));
  s.x=.5+(s.x-.5)*(1.+pitch*.05*tw);
  vec4 c=texture2D(F,s);
  vec3 m=texture2D(D,s).rgb;
  float L=(m.g-.5)*2.,hi=max(L,0.),lo=max(-L,0.);
  vec3 un=c.a>.02?c.rgb/c.a:vec3(0.);
  vec3 col=un*(mix(.4,.62,lit*lit)+lit*hi*1.3)*(1.-lit*lo*.5);
  col+=vec3(.92,.95,1.)*lit*hi*hi*.16;
  vec3 lens=un*(.62+.25*ember+.85*lit+.6*flare)+vec3(1.,.5,.07)*(.03+.05*ember+.1*lit+.26*flare);
  col=mix(col,lens,m.b);
  gl_FragColor=vec4(col*c.a,c.a);
}`;

/* ------------------------------------------------------------ the map
   Land on a 180 × 90 grid (2° cells, north to south, from 180° W), one row per "." and run-length encoded: each
   character is a run of sea, then of land, then sea… as 0–63 in the alphabet below. Made from Natural Earth's
   1:110m land (public domain); Antarctica is left off. */
const AL = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_";
const MASK = "_0_0S._0_0S._0_0S.N8ba_0D.H11b2pS1G.B243154og5B4C.u2a1254rh1G2B.y3311116bjC2ddd312f.s3113131121412ahB2cl12q.01a2f1274228ad11n2d15319j1a21a1.876192321211312348dm9c3121L15.35F455aoe111c1R.0223D11367694d524111_07.8B921174p52_0g.771s84b3o62_0421144.948m8421z63X51319.b1bm77s251123W948.81go2ap3515Wa39.po2bn2122_0761b.qAq21_0611i.r11r1132q_0811i.su51p_0721i.ss12u71821152Gm.sru73225642F32i.sqw44122141a2C51j.sox581121c2w4161j.tnz243116b2y2232k.umz871311G3124k.vjAacG52n.whAe141Kt.y871zt1At.x11681xo172xu.y115Go27115ru.B472wq1b5n21t.B44241ts196928A.C42281rr28765611z.E6Ar26a46761t.I4xt14c39561t.K2yt11e39651t.L144qu22c2912281r.M11118nwd1118121B.Panvf1l1r.Pdl2114lo11252v.Peuiq11143v.Ofuhr24411t.Ohrht23462n.Okpfv22312311113j.Nnoew18174h.Onnex3d541b.PloeC1317211619.Pkqd_07.Qjpe41E331i.Qjpe41B632a16.Sgqd33A822h.Tfqc43Ach.Tfrb42yh717.Tdtb42xif.Tbva51yje.Tbw8Fkd.Sbx8Fkd.Sby6Hjd.Saz5I459e.S7_0o1a6b13.R9_0z5c12.R6_0T21.R411_0E2c22.S4_0G1b23.R4_0S24.R4_0Y.Q4_051T.Q3_0-.R3_0Z.S2_0Z._0_0S._0_0S._0_0S._0_0S._0_0S._0_0S._0_0S._0_0S._0_0S._0_0S._0_0S._0_0S._0_0S._0_0S._0_0S._0_0S._0_0S";
let GRID: Uint8Array | null = null;
function grid() {
  if (GRID) return GRID;
  const g = new Uint8Array(180 * 90);
  MASK.split(".").forEach((row, j) => {
    let i = 0;
    let land = 0;
    for (const ch of row) {
      const n = AL.indexOf(ch);
      if (land) g.fill(1, j * 180 + i, j * 180 + i + n);
      i += n;
      land ^= 1;
    }
  });
  return (GRID = g);
}

/** The same map four times finer (0.5° cells), its coasts rounded: each fine cell asks its four coarse neighbours. */
let FINE: Uint8Array | null = null;
function fine() {
  if (FINE) return FINE;
  const g = grid(), f = new Uint8Array(720 * 360);
  for (let j = 0; j < 360; j++) {
    const y = (j + 0.5) / 4 - 0.5, y0 = Math.max(0, Math.min(89, Math.floor(y))), y1 = Math.min(89, y0 + 1), ty = Math.min(1, Math.max(0, y - y0));
    for (let i = 0; i < 720; i++) {
      const x = (i + 0.5) / 4 - 0.5, xf = Math.floor(x), tx = x - xf, x0 = (xf + 180) % 180, x1 = (xf + 181) % 180;
      const v = (g[y0 * 180 + x0] * (1 - tx) + g[y0 * 180 + x1] * tx) * (1 - ty) + (g[y1 * 180 + x0] * (1 - tx) + g[y1 * 180 + x1] * tx) * ty;
      f[j * 720 + i] = v > 0.5 ? 1 : 0;
    }
  }
  return (FINE = f);
}

const clamp = (v: number, a = 0, b = 1) => Math.min(b, Math.max(a, v));
const smooth = (a: number, b: number, v: number) => { const t = clamp((v - a) / (b - a)); return t * t * (3 - 2 * t); };
const smoother = (t: number) => { const u = clamp(t); return u * u * u * (u * (u * 6 - 15) + 10); };
const inOut = (t: number) => (t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2);

/** How far the head is up, 0 to 1, t seconds into the nine-second loop. */
const LOOP = 9;
function headAt(t: number) {
  if (t < 1.3) return 0;
  if (t < 3.9) return smoother((t - 1.3) / 2.6);
  if (t < 6.2) return 1;
  if (t < 8.6) return 1 - smoother((t - 6.2) / 2.4);
  return 0;
}

/* the studio's mark: a disc with a visor cut out of it */
const Arrow = ({ className }: { className?: string }) => (
  <svg className={className} viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d="M2.5 8h11M9.5 4l4 4-4 4" />
  </svg>
);
/* an iPhone, for the proof line and the download key */
const Phone = () => (
  <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.4" strokeLinejoin="round" aria-hidden="true">
    <rect x="4.2" y="1.6" width="7.6" height="12.8" rx="2" />
    <path d="M7 3.4h2" strokeLinecap="round" />
  </svg>
);
/* the four privacy keys: a lock, a face, a quiet bell, a bin */
const Lock = ({ i }: { i: number }) => (
  <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    {i === 0 && <><rect x="5" y="10.5" width="14" height="9.5" rx="2.4" /><path d="M8.5 10.5V8a3.5 3.5 0 0 1 7 0v2.5" /></>}
    {i === 1 && <><path d="M4 8V6a2 2 0 0 1 2-2h2M16 4h2a2 2 0 0 1 2 2v2M20 16v2a2 2 0 0 1-2 2h-2M8 20H6a2 2 0 0 1-2-2v-2" /><path d="M9 9.5v1M15 9.5v1M12 9.5v4h-1M9.5 16a4 4 0 0 0 5 0" /></>}
    {i === 2 && <><path d="M6.5 16.5V11a5.5 5.5 0 0 1 11 0v5.5l1.5 1.5H5l1.5-1.5ZM10 20.5h4" /></>}
    {i === 3 && <><path d="M5 7h14M10 7V5h4v2M7 7l1 12.5h8L17 7M10.5 11v5M13.5 11v5" /></>}
    {i === 4 && <><circle cx="8.5" cy="12" r="3.5" /><path d="M12 12h8M17 12v3M20 12v2" /></>}
    {i === 5 && <><path d="M12 20s-7-4.4-7-9.5A3.8 3.8 0 0 1 12 8a3.8 3.8 0 0 1 7 2.5C19 15.6 12 20 12 20Z" /></>}
    {i === 6 && <><rect x="9" y="3.5" width="6" height="10.5" rx="3" /><path d="M6 11a6 6 0 0 0 12 0M12 17v3.5" /></>}
    {i === 7 && <><path d="M12 4.5a4 4 0 1 1 0 8 4 4 0 0 1 0-8ZM5 20a7 7 0 0 1 14 0" /><path d="M17.5 4.5l2-1.5M19 8h2.5" /></>}
  </svg>
);
const NAV: [string, string][] = [["Home", "top"], ["Sources", "inside"], ["Health Profile", "profile"], ["Care+", "care"], ["Mind", "mind"], ["My Fitness", "fitness"], ["More", "more"], ["Privacy", "privacy"], ["Questions", "faq"]];
/* small drawn glyphs for the partners' names (invented marks) */
const GLYPHS = [
  <path key="0" d="M2 12 8 3l6 9H2Z" />,
  <path key="1" d="M8 2a6 6 0 1 0 0 12V2Z" />,
  <path key="2" d="M2 3h5v5H2zM9 8h5v5H9z" />,
  <path key="3" d="M3 13V8a5 5 0 0 1 10 0v5h-3V8a2 2 0 0 0-4 0v5H3Z" />,
  <path key="4" d="M8 2 14 8 8 14 2 8 8 2Z" />,
  <path key="5" d="M2 8a3 3 0 1 1 6 0 3 3 0 1 1 6 0 3 3 0 1 1-6 0 3 3 0 1 1-6 0Z" />,
  <path key="6" d="M2 13V3l6 6 6-6v10h-3V9l-3 3-3-3v4H2Z" />,
];
/* a glyph for each thing the app does: a scanned page, a score ring, a clock, a leaf */
const WORK_MARKS = [
  <g key="0"><path fillRule="evenodd" d="M14 6h24l12 12v36H14V6Zm6 6v36h24V21h-9V12H20Z" /><path d="M24 30h16v4H24zM24 38h12v4H24z" /></g>,
  <g key="1"><path fillRule="evenodd" d="M30 6a24 24 0 1 0 0 48 24 24 0 0 0 0-48Zm0 8a16 16 0 1 1 0 32 16 16 0 0 1 0-32Z" /><circle cx="30" cy="30" r="6" /></g>,
  <g key="2"><path fillRule="evenodd" d="M30 6a24 24 0 1 0 0 48 24 24 0 0 0 0-48Zm-3 10h6v13l9 6-3 5-12-8V16Z" /></g>,
  <g key="3"><path d="M50 8C24 8 10 22 10 40c0 4 1 8 3 12 4-12 12-20 24-26-9 7-15 15-18 26 3 1 6 2 9 2 18 0 24-16 22-46Z" /></g>,
];

/** Lines of text in one place: the one that is on, the one that just left (it goes up), the rest wait below. */
function Stack({ items, at, className }: { items: string[]; at: number; className?: string }) {
  const n = Math.max(1, items.length);
  const on = ((at % n) + n) % n;
  const out = (on - 1 + n) % n;
  return (
    <span className={`aug-stack${className ? ` ${className}` : ""}`}>
      {items.map((s, i) => (
        <span key={i} className={i === on ? "aug-on" : i === out && n > 1 ? "aug-out" : "aug-wait"} aria-hidden={i !== on}>
          {s}
        </span>
      ))}
    </span>
  );
}

export default function Auge({
  brand = "Veya Health",
  kicker = "Not just insights. Next steps.",
  headline = ["Know what", "your body", "needs next."],
  proof = "",
  cta = "Download for iPhone",
  second = "What it reads",
  slides = SLIDES,
  partners = PARTNERS,
  facts = ["A cross-metric report", "Care+ says what to do", "Works with Apple Health"],
  statement = ["Other health apps stop at insights: a chart, a trend, one number at a time. Veya Health reads your labs, prescriptions, medicines, sleep, steps, heart rate and symptoms together,", "and Care+ tells you exactly what to do next."],
  words = WORDS,
  works = WORKS,
  closing = ["Stop guessing.", "Know what your body needs next."],
  figure = "/hero/figure.webp",
  depth = "/hero/depth.webp",
  pace = 1,
  lift = 1,
  autoplay = true,
  tour = true,
  flow = false,
  sound = true,
  onCta,
  store,
  qr,
}: Props) {
  /* what they're on and where (after load): Android hears the app is iPhone only, a computer gets the QR code, and
     the help line on Mind is India's in India and the world's list elsewhere */
  const visitor = useVisitor();
  const android = visitor?.device === "android";
  const computer = visitor?.device === "computer";
  const india = visitor?.india ?? true;
  /* the big download buttons: a link when there's a store link, else a button that calls onCta (a function, not a
     component, so the page's frequent redraws keep the same element and its focus) */
  const get = (className: string, children: ReactNode) =>
    store ? <a className={className} href={store}>{children}</a>
      : <button type="button" className={className} onClick={() => onCta?.("start")}>{children}</button>;
  /* the phone menu, and the Inside gallery's place */
  const [menu, setMenu] = useState(false);
  /* which questions are open (any number at once) */
  const [openQs, setOpenQs] = useState<number[]>([]);
  const shelf = useRef<HTMLDivElement>(null);
  /* How it works: the layer stack is 416 × 280 px; on a wide page it's zoomed to fill its column (never on a phone,
     where it's laid out in one column instead) */
  const howBox = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const box = howBox.current, inner = box?.firstElementChild as HTMLElement | null;
    if (!box || !inner) return;
    const fit = () => { const w = box.clientWidth; inner.style.zoom = w < 560 ? "1" : String(Math.min(1.75, w / 416)); };
    fit();
    const ro = new ResizeObserver(fit);
    ro.observe(box);
    return () => ro.disconnect();
  }, []);

  /* Mind: the photograph settles from a 1.12 zoom as the band scrolls in (Calder's data-zoom), on whatever scrolls */
  useEffect(() => {
    const sec = mindRef.current, pic = mindPic.current;
    if (!sec || !pic || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const target: HTMLElement | Window = flow ? window : scroller.current ?? window;
    let raf = 0;
    const draw = () => {
      raf = 0;
      const H = target === window ? window.innerHeight : (target as HTMLElement).clientHeight;
      const top0 = target === window ? 0 : (target as HTMLElement).getBoundingClientRect().top;
      const r = sec.getBoundingClientRect(), top = r.top - top0;
      if (r.bottom - top0 < 0 || top > H) return;
      const k = clamp((H - top) / (H + r.height)), e = 1 - Math.pow(1 - clamp(k * 1.6), 3);
      pic.style.transform = `scale(${(1.12 - 0.12 * e).toFixed(4)})`;
    };
    const on = () => { if (!raf) raf = requestAnimationFrame(draw); };
    draw();
    target.addEventListener("scroll", on, { passive: true });
    window.addEventListener("resize", on);
    return () => { cancelAnimationFrame(raf); target.removeEventListener("scroll", on); window.removeEventListener("resize", on); };
  }, [flow]);

  /* Mind's card answers once by itself after it comes in; with autoplay it keeps trying the other moods (while it's on
     screen) until the visitor picks one. Reduced motion: it answers once, at once, and stays. */
  useEffect(() => {
    const card = feelCard.current;
    if (!card) return;
    const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    let vis = false, started = false, i = 0, first = 0, loop = 0;
    const io = new IntersectionObserver(([e]) => {
      vis = e.isIntersecting;
      if (!vis || started) return;
      started = true;
      first = window.setTimeout(() => {
        if (!feelUser.current) setFeel(FEEL_ORDER[0]);
        if (!autoplay || still) return;
        loop = window.setInterval(() => {
          if (feelUser.current || !vis || document.hidden) return;
          i++;
          setFeel(FEEL_ORDER[i % FEEL_ORDER.length]);
        }, 2300);
      }, still ? 0 : 1100);
    }, { threshold: 0.3 });
    io.observe(card);
    return () => { io.disconnect(); window.clearTimeout(first); window.clearInterval(loop); };
  }, [autoplay]);
  const go = (id: string) => {
    setMenu(false);
    const el = document.getElementById(id);
    if (!el) return;
    const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (flow) el.scrollIntoView({ behavior: still ? "auto" : "smooth", block: "start" });
    else scroller.current?.scrollTo({ top: el.getBoundingClientRect().top - (scroller.current?.getBoundingClientRect().top ?? 0) + (scroller.current?.scrollTop ?? 0), behavior: still ? "auto" : "smooth" });
  };
  const slideShelf = (d: number) => {
    const el = shelf.current;
    if (!el) return;
    const card = el.querySelector<HTMLElement>(".aug-src");
    const by = card ? card.offsetWidth + parseFloat(getComputedStyle(el).columnGap || "0") : el.clientWidth * 0.8;
    el.scrollBy({ left: d * by, behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth" });
    tick(1500);
  };
  const root = useRef<HTMLDivElement>(null);
  const scroller = useRef<HTMLDivElement>(null);
  const hero = useRef<HTMLElement>(null);
  const cv = useRef<HTMLCanvasElement>(null);
  const globe = useRef<HTMLCanvasElement>(null);
  const [gl, setGl] = useState(false);
  const [armed, setArmed] = useState(false);
  const [slide, setSlide] = useState(0);
  const [set, setSet] = useState(0);
  const [work, setWork] = useState(0);
  const live = useRef({ pace, lift, autoplay, sound });
  live.current = { pace, lift, autoplay, sound };
  /* what is on screen, and when a hand last touched each part (the self-play waits 6 s after it) */
  /* My Fitness's diet plans: which plate is on (a running count, like the pills) */
  const [plate, setPlate] = useState(0);
  /* Mind's "How are you feeling today?": which chip is on; once the visitor picks one, it stops picking by itself */
  const [feel, setFeel] = useState<number | null>(null);
  const feelUser = useRef(false);
  const mindRef = useRef<HTMLElement>(null);
  const mindPic = useRef<HTMLImageElement>(null);
  const feelCard = useRef<HTMLDivElement>(null);
  const seen = useRef({ hero: true, about: false, pills: false, works: false, fit: false });
  const held = useRef({ slide: -1e9, pills: -1e9, works: -1e9, plate: -1e9 });
  const resetHero = useRef<() => void>(() => {});

  /* ---- sound: one small tick, made in the browser; silent before a gesture and when the page is muted ---- */
  const audio = useRef<AudioContext | null>(null);
  const tick = useCallback((freq = 1500) => {
    if (!live.current.sound) return;
    try {
      if (document.documentElement.dataset.cdMute === "1") return;
      const ua = (navigator as Navigator & { userActivation?: { hasBeenActive: boolean } }).userActivation;
      if (ua && !ua.hasBeenActive) return;
      const AC = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
      if (!AC) return;
      const ctx = (audio.current ??= new AC());
      if (ctx.state === "suspended") void ctx.resume();
      const o = ctx.createOscillator(), g = ctx.createGain(), t = ctx.currentTime;
      o.type = "triangle"; o.frequency.setValueAtTime(freq, t); o.frequency.exponentialRampToValueAtTime(freq * 0.55, t + 0.045);
      g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(0.05, t + 0.004); g.gain.exponentialRampToValueAtTime(0.0001, t + 0.05);
      o.connect(g); g.connect(ctx.destination); o.start(t); o.stop(t + 0.06);
    } catch {
      /* sound is a nicety; never let it break the page */
    }
  }, []);
  useEffect(() => () => { void audio.current?.close(); }, []);

  /* ---- the hero: the head, the light ---- */
  useEffect(() => {
    const el = hero.current, canvas = cv.current, box = root.current;
    if (!el || !canvas || !box) return;
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)");
    let dead = false;
    let ctx: WebGLRenderingContext | null = null;
    const U: Record<string, WebGLUniformLocation | null> = {};
    const load = (src: string) => new Promise<HTMLImageElement>((res, rej) => { const im = new Image(); im.crossOrigin = "anonymous"; im.onload = () => res(im); im.onerror = rej; im.src = src; });
    Promise.all([load(figure), load(depth)]).then(([f, d]) => {
      if (dead) return;
      canvas.width = PIC.w; canvas.height = PIC.h;
      const g = canvas.getContext("webgl", { premultipliedAlpha: true, alpha: true, antialias: false });
      if (!g) return;
      const sh = (type: number, src: string) => { const s = g.createShader(type)!; g.shaderSource(s, src); g.compileShader(s); return s; };
      const pr = g.createProgram()!;
      g.attachShader(pr, sh(g.VERTEX_SHADER, VERT)); g.attachShader(pr, sh(g.FRAGMENT_SHADER, FRAG)); g.linkProgram(pr);
      if (!g.getProgramParameter(pr, g.LINK_STATUS)) return;
      g.useProgram(pr);
      g.bindBuffer(g.ARRAY_BUFFER, g.createBuffer());
      g.bufferData(g.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), g.STATIC_DRAW);
      const loc = g.getAttribLocation(pr, "p");
      g.enableVertexAttribArray(loc); g.vertexAttribPointer(loc, 2, g.FLOAT, false, 0, 0);
      [f, d].forEach((im, unit) => {
        g.activeTexture(g.TEXTURE0 + unit); g.bindTexture(g.TEXTURE_2D, g.createTexture());
        g.pixelStorei(g.UNPACK_PREMULTIPLY_ALPHA_WEBGL, unit === 0 ? 1 : 0);
        g.texImage2D(g.TEXTURE_2D, 0, g.RGBA, g.RGBA, g.UNSIGNED_BYTE, im);
        g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MIN_FILTER, g.LINEAR); g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MAG_FILTER, g.LINEAR);
        g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE); g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE);
      });
      g.uniform1i(g.getUniformLocation(pr, "F"), 0); g.uniform1i(g.getUniformLocation(pr, "D"), 1);
      for (const n of ["pitch", "yaw", "lit", "flare", "ember"]) U[n] = g.getUniformLocation(pr, n);
      g.enable(g.BLEND); g.blendFunc(g.ONE, g.ONE_MINUS_SRC_ALPHA);
      ctx = g;
      frame(0);
      setGl(true);
      kick();
    }).catch(() => {});

    /* the pointer steers while it moves; three seconds after it rests, he goes on by himself */
    const ptr = { x: 0, y: 0, at: -1e9 };
    let T = 0, k = 0, lit = 0, yaw = 0, burst = 0, w = 0;
    resetHero.current = () => { T = 0; };
    const frame = (dt: number) => {
      const still = reduced.matches, L = live.current;
      const s = (dt / 1000) * Math.max(0.25, L.pace);
      if (!still && L.autoplay) T = (T + s) % LOOP;
      const now = performance.now();
      const steer = now - ptr.at < 3000 ? 1 : 0;
      w += (steer - w) * (1 - Math.exp(-dt / 420));
      const auto = L.autoplay ? headAt(T) : 0;
      const want = still ? 1 : auto * (1 - w) + ptr.y * w;
      const follow = 1 - Math.exp(-dt / (90 + 240 * w));
      k = still ? 1 : k + (want - k) * follow;
      const wantLit = smooth(0.28, 0.98, k);
      const before = lit;
      lit = still ? 1 : lit + (wantLit - lit) * (1 - Math.exp(-dt / 260));
      /* the flare: the light that is there, and a little more while it is arriving */
      const rate = dt > 0 ? Math.max(0, (lit - before) / (dt / 1000)) : 0;
      burst = still ? 0 : burst + (Math.min(1, rate * 0.9) - burst) * (1 - Math.exp(-dt / 220));
      const flare = clamp(lit * 0.72 + burst * 0.5);
      const wantYaw = still ? 0 : Math.sin(T * ((Math.PI * 2) / LOOP)) * 0.22 * (1 - w) + ptr.x * 0.9 * w;
      yaw += (wantYaw - yaw) * (1 - Math.exp(-dt / 380));
      const ember = still ? 0.6 : 0.5 + 0.5 * Math.sin(T * ((Math.PI * 2) / LOOP) * 4);
      const pitch = k * clamp(L.lift, 0, 1.3);
      if (ctx) {
        ctx.viewport(0, 0, canvas.width, canvas.height);
        ctx.uniform1f(U.pitch, pitch); ctx.uniform1f(U.yaw, yaw); ctx.uniform1f(U.lit, lit); ctx.uniform1f(U.flare, flare); ctx.uniform1f(U.ember, ember);
        ctx.clearColor(0, 0, 0, 0); ctx.clear(ctx.COLOR_BUFFER_BIT); ctx.drawArrays(ctx.TRIANGLE_STRIP, 0, 4);
      }
      el.style.setProperty("--k", pitch.toFixed(4));
      el.style.setProperty("--lit", lit.toFixed(4));
      el.style.setProperty("--fl", flare.toFixed(4));
      el.style.setProperty("--yw", yaw.toFixed(4));
      el.style.setProperty("--em", ember.toFixed(3));
    };

    let raf = 0, prev = 0, onScreen = true, covered = false;
    const loop = (now: number) => {
      raf = 0;
      const dt = Math.min(50, now - (prev || now));
      prev = now;
      frame(dt);
      if (onScreen && !covered && !document.hidden && !reduced.matches) raf = requestAnimationFrame(loop);
      else prev = 0;
    };
    const kick = () => {
      if (reduced.matches) { frame(0); return; }
      if (!raf && onScreen && !covered && !document.hidden) raf = requestAnimationFrame(loop);
    };
    const move = (e: PointerEvent) => {
      if (e.pointerType !== "mouse") return;
      const r = el.getBoundingClientRect();
      if (!r.width || !r.height) return;
      ptr.x = clamp(((e.clientX - r.left) / r.width) * 2 - 1, -1, 1);
      /* the top third of the screen is "up"; the bottom third is "level" */
      ptr.y = clamp(1.25 - ((e.clientY - r.top) / r.height) * 1.9);
      ptr.at = performance.now();
    };
    el.addEventListener("pointermove", move);
    /* the scroll: the sheet comes over the hero; under it the figure sinks a little and the loop rests */
    const sc = scroller.current;
    let sraf = 0;
    const onScroll = () => {
      if (sraf) return;
      sraf = requestAnimationFrame(() => {
        sraf = 0;
        const h = el.offsetHeight || 1;
        const y = flow ? -box.getBoundingClientRect().top : (sc?.scrollTop ?? 0);
        const p = clamp(y / h);
        el.style.setProperty("--sc", p.toFixed(4));
        const was = covered;
        covered = p > 0.985;
        /* Once the sheet has covered it, the hero is not drawn at all: a pinned hero still drawn under the page
           showed through as a flash of light wherever the browser had not painted the sheet yet in a fast scroll */
        if (covered !== was) el.style.visibility = covered ? "hidden" : "";
        if (was && !covered) kick();
      });
    };
    const target: EventTarget | null = flow ? window : sc;
    target?.addEventListener("scroll", onScroll, { passive: true });
    onScroll();
    const io = new IntersectionObserver(([e]) => { onScreen = e.isIntersecting; seen.current.hero = onScreen; if (onScreen) kick(); });
    io.observe(box);
    document.addEventListener("visibilitychange", kick);
    reduced.addEventListener?.("change", kick);
    kick();
    return () => {
      dead = true;
      cancelAnimationFrame(raf); cancelAnimationFrame(sraf);
      io.disconnect();
      document.removeEventListener("visibilitychange", kick);
      reduced.removeEventListener?.("change", kick);
      el.removeEventListener("pointermove", move);
      target?.removeEventListener("scroll", onScroll);
      ctx?.getExtension("WEBGL_lose_context")?.loseContext();
    };
  }, [figure, depth, flow]);

  /* ---- what has come into view: sections reveal once, and their own loops run only while they are seen ---- */
  useEffect(() => {
    const box = root.current;
    if (!box || typeof IntersectionObserver === "undefined") return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const base = flow ? null : scroller.current;
    const rv = Array.from(box.querySelectorAll<HTMLElement>(".aug-rv"));
    /* only what is below the fold waits; what is already there stays */
    const view = base ? base.getBoundingClientRect() : { top: 0, bottom: window.innerHeight };
    for (const n of rv) { const r = n.getBoundingClientRect(); if (r.top < view.bottom && r.bottom > view.top) n.classList.add("aug-in"); }
    setArmed(true);
    const io = new IntersectionObserver((es) => { for (const e of es) if (e.isIntersecting) { e.target.classList.add("aug-in"); io.unobserve(e.target); } }, { root: base, threshold: 0.12 });
    rv.forEach((n) => io.observe(n));
    const parts: [string, "about" | "pills" | "works" | "fit"][] = [[".aug-about", "about"], [".aug-pills", "pills"], [".aug-works", "works"], [".aug-fit-room", "fit"]];
    const io2 = new IntersectionObserver((es) => {
      for (const e of es) { const p = parts.find(([s]) => e.target.matches(s)); if (p) seen.current[p[1]] = e.isIntersecting; }
    }, { root: base, threshold: 0.3 });
    parts.forEach(([s]) => { const n = box.querySelector(s); if (n) io2.observe(n); });
    return () => { io.disconnect(); io2.disconnect(); };
  }, [flow]);

  /* ---- the small loops: the glass card, the pills, the work ---- */
  useEffect(() => {
    if (!autoplay) return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    let n = 0;
    const id = window.setInterval(() => {
      if (document.hidden) return;
      n++;
      const now = performance.now(), S = seen.current, H = held.current;
      if (n % 17 === 0 && S.hero && now - H.slide > 6000) setSlide((v) => v + 1);
      if (n % 12 === 0 && S.pills && now - H.pills > 6000) setSet((v) => v + 1);
      if (n % 19 === 0 && S.works && now - H.works > 6000) setWork((v) => v + 1);
      if (n % 23 === 0 && S.fit && now - H.plate > 8000) setPlate((v) => v + 1);
    }, 200);
    return () => window.clearInterval(id);
  }, [autoplay]);

  /* ---- the globe: land as vertical hatching, turning ---- */
  useEffect(() => {
    const canvas = globe.current, box = root.current;
    if (!canvas || !box) return;
    const g2 = canvas.getContext("2d");
    if (!g2) return;
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)");
    const N = 720, R = N * 0.485, STEP = 6, TILT = (-20 * Math.PI) / 180;
    canvas.width = N; canvas.height = N;
    /* for each column, the points of the sphere it crosses: their row of the map, their longitude before the turn, how much they face us */
    const cols: { x: number; y0: number; n: number; row: Uint16Array; lon: Float32Array; z: Float32Array }[] = [];
    const ct = Math.cos(TILT), st = Math.sin(TILT);
    for (let x = STEP / 2; x < N; x += STEP) {
      const nx = (x - N / 2) / R;
      if (Math.abs(nx) >= 1) continue;
      const half = Math.sqrt(1 - nx * nx) * R;
      const y0 = Math.ceil(N / 2 - half), y1 = Math.floor(N / 2 + half);
      const n = Math.max(0, Math.floor((y1 - y0) / 2) + 1);
      const row = new Uint16Array(n), lon = new Float32Array(n), z = new Float32Array(n);
      for (let i = 0; i < n; i++) {
        const ny = (N / 2 - (y0 + i * 2)) / R;
        const nz = Math.sqrt(Math.max(0, 1 - nx * nx - ny * ny));
        const Y = ny * ct - nz * st, Z = ny * st + nz * ct;
        row[i] = Math.min(359, Math.max(0, Math.floor((90 - (Math.asin(clamp(Y, -1, 1)) * 180) / Math.PI) * 2)));
        lon[i] = (Math.atan2(nx, Z) * 180) / Math.PI;
        z[i] = nz;
      }
      cols.push({ x, y0, n, row, lon, z });
    }
    const map = fine();
    let turn = 12;
    const draw = () => {
      g2.clearRect(0, 0, N, N);
      g2.lineWidth = 1.25;
      g2.lineCap = "butt";
      for (const c of cols) {
        let start = -1, zsum = 0, zn = 0;
        for (let i = 0; i <= c.n; i++) {
          let land = false;
          if (i < c.n) {
            const lo = (((c.lon[i] + turn + 180) % 360) + 360) % 360;
            land = map[c.row[i] * 720 + Math.min(719, Math.floor(lo * 2))] === 1;
          }
          if (land) { if (start < 0) { start = i; zsum = 0; zn = 0; } zsum += c.z[i]; zn++; }
          else if (start >= 0) {
            const a = Math.pow(zsum / zn, 0.8);
            g2.strokeStyle = `rgba(22,22,26,${(0.05 + 0.34 * a).toFixed(3)})`;
            g2.beginPath(); g2.moveTo(c.x, c.y0 + start * 2 - 1); g2.lineTo(c.x, c.y0 + (i - 1) * 2 + 1); g2.stroke();
            start = -1;
          }
        }
      }
    };
    let raf = 0, prev = 0;
    const loop = (now: number) => {
      raf = 0;
      const dt = Math.min(50, now - (prev || now));
      prev = now;
      turn = (turn - (dt / 1000) * 7 * Math.max(0.25, live.current.pace) + 360) % 360; // eastwards, like the real one
      draw();
      if (seen.current.about && !document.hidden && !reduced.matches) raf = requestAnimationFrame(loop);
      else prev = 0;
    };
    draw();
    /* it turns only while the sheet it lives on is seen */
    const id = window.setInterval(() => { if (!raf && seen.current.about && !document.hidden && !reduced.matches) raf = requestAnimationFrame(loop); }, 300);
    return () => { cancelAnimationFrame(raf); window.clearInterval(id); };
  }, []);

  /* ---- the tour: left alone, the page shows itself ---- */
  useEffect(() => {
    const box = root.current, sc = scroller.current;
    if (!tour || flow || !box || !sc) return;
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)");
    if (reduced.matches) return;
    let stops: number[] = [0];
    const measure = () => {
      const sheet = box.querySelector<HTMLElement>(".aug-sheet");
      if (!sheet) return;
      const max = Math.max(0, sc.scrollHeight - sc.clientHeight), view = sc.clientHeight;
      const tops = Array.from(sheet.querySelectorAll<HTMLElement>("[data-stop]")).map((n) => sheet.offsetTop + n.offsetTop - Number(n.dataset.stop || 0) * view);
      const out = [0];
      for (const t of tops) { const y = Math.min(max, Math.max(0, Math.round(t))); if (y - out[out.length - 1] > view * 0.5) out.push(y); }
      if (max - out[out.length - 1] > view * 0.25) out.push(max); else out[out.length - 1] = max;
      stops = out;
    };
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(sc);
    const sheetEl = box.querySelector(".aug-sheet");
    if (sheetEl) ro.observe(sheetEl);
    document.fonts?.ready.then(measure).catch(() => {});
    /* how long it rests at each stop: the hero plays its whole rise first */
    const rest = (i: number, n: number) => (i === 0 ? 6400 : i === n - 1 ? 3600 : 4400) / Math.max(0.5, live.current.pace);
    let raf = 0, onScreen = false, pausedUntil = 0;
    let phase: "rest" | "move" = "rest", t0 = performance.now(), from = 0, to = 0, dur = 0, wait = rest(0, 2);
    const step = (now: number) => {
      raf = 0;
      if (!onScreen || document.hidden) return;
      if (now < pausedUntil) { raf = requestAnimationFrame(step); return; }
      if (phase === "move") {
        const u = clamp((now - t0) / dur);
        sc.scrollTop = from + (to - from) * inOut(u);
        if (u >= 1) {
          phase = "rest"; t0 = now;
          const i = stops.indexOf(to);
          wait = rest(i < 0 ? 1 : i, stops.length);
          if (to === 0) resetHero.current();
        }
      } else if (now - t0 >= wait) {
        const y = sc.scrollTop;
        const next = stops.find((s) => s > y + 8);
        from = y; to = next ?? 0;
        dur = next === undefined ? 1700 : clamp(900 + Math.abs(to - from) * 0.45, 1100, 1600);
        phase = "move"; t0 = now;
      }
      raf = requestAnimationFrame(step);
    };
    const kick = () => { if (!raf && onScreen && !document.hidden) { t0 = performance.now(); raf = requestAnimationFrame(step); } };
    /* a hand on the page: the tour waits 8 s, then goes on from where the page was left */
    const pause = () => { pausedUntil = performance.now() + 8000; phase = "rest"; t0 = pausedUntil; wait = 900; };
    const evs = ["wheel", "touchstart", "pointerdown", "keydown"] as const;
    evs.forEach((e) => box.addEventListener(e, pause, { passive: true }));
    const io = new IntersectionObserver(([e]) => { onScreen = e.isIntersecting; if (onScreen) kick(); });
    io.observe(box);
    document.addEventListener("visibilitychange", kick);
    return () => {
      cancelAnimationFrame(raf);
      ro.disconnect(); io.disconnect();
      document.removeEventListener("visibilitychange", kick);
      evs.forEach((e) => box.removeEventListener(e, pause));
    };
  }, [tour, flow]);

  const nextSet = (d: number) => { held.current.pills = performance.now(); setSet((v) => v + d + words.length * 8); tick(1500); };
  const nextWork = (d: number) => { held.current.works = performance.now(); setWork((v) => v + d + works.length * 8); tick(1150); };
  const nextSlide = (d: number) => { held.current.slide = performance.now(); setSlide((v) => v + d + slides.length * 8); tick(1700); };
  const nextPlate = (d: number) => { held.current.plate = performance.now(); setPlate((v) => v + d + PLATES.length * 8); tick(1300); };
  const pickPlate = (i: number) => { held.current.plate = performance.now(); setPlate((v) => v - (((v % PLATES.length) + PLATES.length) % PLATES.length) + i + PLATES.length * 8); tick(1300); };
  const keys = (fn: (d: number) => void) => (e: RKeyboardEvent) => {
    if (e.key === "ArrowRight" || e.key === "ArrowDown") { e.preventDefault(); fn(1); }
    if (e.key === "ArrowLeft" || e.key === "ArrowUp") { e.preventDefault(); fn(-1); }
  };

  const NW = Math.max(1, words.length), NK = Math.max(1, works.length), NS = Math.max(1, slides.length);
  const wAt = ((work % NK) + NK) % NK, sAt = ((slide % NS) + NS) % NS;
  const col = (i: number) => words.map((s) => s[i]);
  const NP = PLATES.length, pAt = ((plate % NP) + NP) % NP;

  return (
    <div ref={root} className={`aug-root${flow ? " aug-flow" : ""}${armed ? " aug-armed" : ""}`}>
      <style>{css}</style>
      <div ref={scroller} className="aug-scroll" data-design-scroll="">
        {/* ------------------------------------------------ the hero */}
        <section ref={hero} id="top" className="aug-hero" aria-label={`${brand}: ${kicker}`}>
          {/* the splash's night (Drift), with the dawn wash that rises as he looks up */}
          <div className="aug-ground" aria-hidden="true"><DriftSky className="aug-sky" /></div>
          <div className="aug-beam" aria-hidden="true" />
          <div className="aug-word" aria-hidden="true"><span>{brand.toUpperCase()}</span></div>

          <div className="aug-left">
            <p className="aug-kicker">{kicker}</p>
            <h1 className="aug-h">
              {headline.map((l, i) => <span key={i}>{l}</span>)}
            </h1>
            {proof && (
              <p className="aug-proof">
                <span className="aug-phone" aria-hidden="true"><Phone /></span>
                {proof}
              </p>
            )}
            <div className="aug-cta">
              {get("aug-btn aug-btn-a", <>{cta}<i><Arrow /></i></>)}
              <button type="button" className="aug-btn aug-btn-b" onClick={() => onCta?.("work")}>{second}</button>
            </div>
            {android && <p className="aug-only">Veya Health is for iPhone only. There&rsquo;s no Android version yet.</p>}
          </div>

          <div className="aug-fig" aria-hidden="true">
            <img className={`aug-photo${gl ? " aug-off" : ""}`} src={figure} alt="" draggable={false} />
            <canvas ref={cv} className="aug-canvas" />
            <span className="aug-bloom" />
            <span className="aug-streak" />
          </div>

          <header className="aug-nav">
            <div className="aug-brand"><ClayWord className="aug-clay" label={brand} /><PixelEyes className="aug-eyes" /></div>
            <nav className="aug-links" aria-label="Sections">
              {NAV.map(([n, id], i) => (
                <button key={n} type="button" className={i === 0 ? "aug-on" : undefined} onClick={() => go(id)}>{n}</button>
              ))}
            </nav>
            <div className="aug-meta">
              <span className="aug-zone"><small>For iPhone</small>iOS 18 or later</span>
              <button type="button" className="aug-menu" aria-expanded={menu} aria-controls="aug-menu-list" onClick={() => setMenu((m) => !m)}><span aria-hidden="true"><i /><i /></span>{menu ? "Close" : "Menu"}</button>
            </div>
            <div id="aug-menu-list" className="aug-menu-list" data-open={menu} aria-hidden={!menu} inert={!menu}>
              {NAV.map(([n, id], i) => <button key={n} type="button" style={{ "--i": i } as CSSProperties} onClick={() => go(id)}>{n}</button>)}
              <button type="button" className="aug-menu-cta" style={{ "--i": NAV.length } as CSSProperties} onClick={() => { setMenu(false); onCta?.("start"); }}>{cta}<Arrow /></button>
            </div>
          </header>

          <div className="aug-foot">
            <span>{facts[0]}</span><span>{facts[1]}</span><span>{facts[2]}</span>
          </div>
          <div className="aug-veil" aria-hidden="true" />
        </section>

        {/* ------------------------------------------------ the sheet */}
        <div className="aug-sheet">
          <section className="aug-about" id="idea" data-stop="0" aria-label="The idea">
            <div className="aug-globe" aria-hidden="true"><span><canvas ref={globe} /></span></div>
            <span className="aug-tag aug-tag-a aug-rv"><TapeTag label="The idea" tone="#c4b6f6" side="r" look={0} delay={0} /></span>
            <p className="aug-hub aug-rv">
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.4" aria-hidden="true"><circle cx="12" cy="12" r="9" /><path d="M3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18" /></svg>
              <span>Health ranges set for India,<br />with Asian-Indian BMI cut-offs</span>
            </p>
            <div className="aug-say">
              <p className="aug-state aug-rv"><b>{statement[0]}</b> <span>{statement[1]}</span></p>
              <p className="aug-find aug-rv">Get the app</p>
              <div className="aug-social aug-rv">
                <button type="button" className="aug-hot" aria-label={cta} onClick={() => onCta?.("start")}><Phone /></button>
                <button type="button" className="aug-more" onClick={() => go("how")}>How it works<Arrow /></button>
              </div>
            </div>
          </section>

          <section className="aug-pills aug-rv" data-stop="0.5" aria-label="What you do with it, in three words" onKeyDown={keys(nextSet)}>
            <button type="button" className="aug-pill aug-pill-1" onClick={() => nextSet(1)}><Stack items={col(0)} at={set} /></button>
            <button type="button" className="aug-pill aug-pill-2" onClick={() => nextSet(1)}><Stack items={col(1)} at={set} /></button>
            <button type="button" className="aug-pill aug-pill-3" aria-label="Next words" onClick={() => nextSet(1)}>
              <span key={set % NW} className="aug-long"><svg viewBox="0 0 96 36" fill="none" stroke="currentColor" strokeWidth="3.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="M3 18h88M76 4l15 14-15 14" /></svg></span>
            </button>
            <button type="button" className="aug-pill aug-pill-4" onClick={() => nextSet(1)}><Stack items={col(2)} at={set} /></button>
          </section>

          <section className="aug-inside" id="inside" data-stop="0.02" aria-label="What it reads">
            <div className="aug-inside-h">
              <div>
                <span className="aug-tag aug-rv"><TapeTag label="What it reads" tone="#a9e5c5" side="l" look={1} delay={260} /></span>
                <h2 className="aug-h2 aug-rv">Every source of your health,<br /><span>read as one.</span></h2>
              </div>
              <div className="aug-inside-keys aug-rv">
                <button type="button" aria-label="Previous sources" onClick={() => slideShelf(-1)}><Arrow className="aug-flip" /></button>
                <button type="button" aria-label="Next sources" onClick={() => slideShelf(1)}><Arrow /></button>
              </div>
            </div>
            <div ref={shelf} className="aug-shelf aug-rv" role="list" aria-label="Every source Veya Health reads">
              {SOURCES.map((x) => (
                <figure key={x.title} className="aug-src" role="listitem">
                  <span className="aug-src-tile">
                    <span className="aug-src-via">{x.via}</span>
                    <Art src={x.art} className="aug-src-art" />
                  </span>
                  <figcaption><b>{x.title}</b><span>{x.line}</span></figcaption>
                </figure>
              ))}
            </div>
            <div className="aug-wear aug-rv">
              <p>Works with any watch or ring that syncs to Apple Health</p>
              <ul>{WEARABLES.map((w) => <li key={w}>{w}</li>)}</ul>
            </div>
          </section>

          {/* the Health Profile: Construct's kin, reading one person's whole cross-metric report along the glass */}
          <section className="aug-kin" id="profile" data-stop="0" aria-label="Your Health Profile">
            <Kin onCta={() => onCta?.("start")} onMore={() => go("how")} />
          </section>

          {/* the Health Profile in detail: the same dark ground, so it reads as one section with the tube */}
          <section className="aug-hp" aria-label="Inside your Health Profile">
            <div className="aug-hp-h">
              <span className="aug-tag aug-tag-d aug-rv"><TapeTag label="Inside your Health Profile" tone="#c4b6f6" side="r" look={2} delay={520} /></span>
              <h2 className="aug-h2 aug-rv">Not another dashboard.<br /><span>A report that connects.</span></h2>
            </div>
            <div className="aug-hp-grid">
              <div className="aug-hp-demo aug-rv" aria-label="An example from a Health Profile">
                <div className="aug-hp-score">
                  <span className="aug-hp-k">Health score</span>
                  <b>72<i>/100</i></b>
                  <span className="aug-hp-s">Good · 5 helping · 5 to watch</span>
                  <span className="aug-hp-rail">
                    <BeadRail readOnly value={7} count={10} idle={false} sound={false} ariaLabel="Health score 72 out of 100" />
                  </span>
                </div>
                <div className="aug-hp-link">
                  <p className="aug-hp-top"><span>Prescriptions × Labs</span><em>Watch</em></p>
                  <b>ALT above range two months into Atorvastatin 10 mg</b>
                  <p>ALT was 48 U/L (range under 40) on 4 Nov. Atorvastatin can affect it.</p>
                  <div className="aug-hp-care">
                    <span>Care+</span>
                    <p>Bring this up at your next visit rather than stopping anything yourself. Shorter sleep lately may add to it, so ask about monitoring the two together.</p>
                  </div>
                </div>
              </div>
              {/* the six as the app's card deck (Mind's tools, symptom notes): flick the pile, fan it, tap to lift one */}
              <div className="aug-hp-deck aug-rv">
                <CardDeck
                  items={PROFILE_DECK}
                  cardHeight={380}
                  words={{ title: "Inside your Health Profile", one: "card", many: "cards" }}
                  zoom={1.3}
                  lift={false}
                />
              </div>
            </div>
          </section>

          {/* Care+: the app's own talk box, playing what people ask it */}
          <section className="aug-care" id="care" data-stop="0.02" aria-label="Care+">
            <div className="aug-care-t">
              <span className="aug-tag aug-rv"><TapeTag label="Care+" tone="#9fdde6" side="l" look={0} delay={780} /></span>
              <h2 className="aug-h2 aug-rv">Ask anything.<br /><span>Get what to do.</span></h2>
              <p className="aug-care-p aug-rv">Hold to speak or type, the way you&rsquo;d ask a friend who knows your records. Care+ answers from your Health Profile, builds the answer as a little card you can use, and ends with your next step.</p>
              <ul className="aug-care-l">
                {CARE.map(([h, l], i) => (
                  <li key={h} className="aug-rv" style={{ "--i": i } as CSSProperties}>
                    <b>{h}</b>
                    <span>{l}</span>
                  </li>
                ))}
              </ul>
            </div>
            <div className="aug-care-box aug-rv">
              <TalkBox />
            </div>
          </section>

          {/* Mind: Calder Health's mental-health band, made the app's Mind. A change of light: the amber photograph, the
              cream words, the dark glass card that asks how you are and answers with a Mind tool. */}
          <section ref={mindRef} className="aug-mind" id="mind" data-stop="0" aria-labelledby="aug-mind-h">
            <div className="aug-mind-media" aria-hidden="true">
              <img ref={mindPic} src="/design/websites/calder-health/calm.webp" alt="" loading="lazy" draggable={false}
                onError={(e) => { e.currentTarget.style.display = "none"; }} />
            </div>
            <div className="aug-mind-in">
              <div className="aug-mind-copy">
                <span className="aug-tag aug-mind-tag aug-rv aug-m-fade"><TapeTag label="Mind · Mental health" tone="#f6c79b" side="l" look={2} delay={820} /></span>
                <h2 id="aug-mind-h" className="aug-mind-h aug-rv aug-m-words"><Rise text="Your mind deserves a check-in too." /></h2>
                <p className="aug-mind-p aug-rv aug-m-up" style={{ "--md": "300ms" } as CSSProperties}>A mood log in one tap, seven calm tools and Panic SOS for right now, and the PHQ-9 and GAD-7 checks doctors use. Private, and encrypted.</p>
                <div className="aug-mind-btns aug-rv aug-m-up" style={{ "--md": "420ms" } as CSSProperties}>
                  {get("aug-mind-btn aug-mind-cream", cta)}
                  {/* India's Tele-MANAS, dialled from a phone (a computer can't call it, so there it's the number to
                      write down); outside India, the world's list of free lines */}
                  {!india ? (
                    <a className="aug-mind-btn aug-mind-ghost" href="https://findahelpline.com" rel="noopener"><MindIcon i={4} />Find a helpline near you</a>
                  ) : visitor && !visitor.canCall ? (
                    <span className="aug-mind-btn aug-mind-ghost aug-mind-num" aria-label="Tele-MANAS, India’s free 24/7 mental health line: 14416"><MindIcon i={4} />Talk to someone · 14416</span>
                  ) : (
                    <a className="aug-mind-btn aug-mind-ghost" href="tel:14416" aria-label="Call Tele-MANAS, India’s free 24/7 mental health line, on 14416"><MindIcon i={4} />Talk to someone · 14416</a>
                  )}
                </div>
              </div>
              <div ref={feelCard} className="aug-mind-feel aug-rv aug-m-blur" style={{ "--md": "350ms" } as CSSProperties}>
                <p className="aug-mind-q" id="aug-mind-q">How are you feeling today?</p>
                <div className="aug-mind-chips" role="group" aria-labelledby="aug-mind-q">
                  {FEELINGS.map(([w], i) => (
                    <button key={w} type="button" aria-pressed={feel === i} onClick={() => { feelUser.current = true; setFeel(i); tick(1300); }}>{w}</button>
                  ))}
                </div>
                <p key={feel ?? -1} className={`aug-mind-a${feel !== null ? " aug-mind-new" : ""}`} aria-live="polite">{feel === null ? "“Every feeling is valid. Your log starts wherever you are.”" : FEELINGS[feel][1]}</p>
                {india ? (
                  <p className="aug-mind-note">Tele-MANAS: free, 24/7, in 20 languages. In danger right now, call 112. Outside India, <a href="https://findahelpline.com" rel="noopener">findahelpline.com</a> lists free lines near you.</p>
                ) : (
                  <p className="aug-mind-note"><a href="https://findahelpline.com" rel="noopener">findahelpline.com</a> lists free, confidential lines in your country. In danger right now, call your local emergency number.</p>
                )}
              </div>
            </div>
          </section>

          {/* My Fitness: the board the app adds next to My Health. Everything about food, training and weight is here and
              only here: the diet plans' plates (the app's renders) and the rest of the board in words. */}
          <section className="aug-fit" id="fitness" data-stop="0.02" aria-label="My Fitness">
            <div className="aug-fit-in">
              <div className="aug-fit-h">
                <div>
                  <span className="aug-tag aug-rv"><TapeTag label="My Fitness" tone="#c8e3a6" side="r" look={1} delay={840} /></span>
                  <h2 className="aug-h2 aug-rv">Food, training and weight.<br /><span>On a board of their own.</span></h2>
                </div>
                <div className="aug-fit-mode aug-rv">
                  <span className="aug-fit-bar" aria-hidden="true"><i>My Health</i><i className="aug-on">My Fitness</i></span>
                  <p>Turn it on in Profile, any time.</p>
                </div>
              </div>

              <div className="aug-fit-food">
                {/* the diet plans, as the app's chooser shows them: the plate in its plan's colour */}
                <div className="aug-fit-room aug-rv">
                  {PLATES.map((x, i) => (
                    <span key={x.title} className={`aug-fit-bg${i === pAt ? " aug-on" : ""}`} style={{ "--b": x.tint[0], "--l": x.tint[1] } as CSSProperties} aria-hidden="true" />
                  ))}
                  <span className="aug-fit-for"><Stack items={PLATES.map((x) => `For: ${x.goal}`)} at={plate} /></span>
                  <span className="aug-fit-plates" aria-hidden="true">
                    {PLATES.map((x, i) => <img key={x.title} src={x.art} alt="" loading="lazy" draggable={false} className={i === pAt ? "aug-on" : undefined} />)}
                  </span>
                  <div className="aug-fit-plan" aria-live="polite">
                    <Stack className="aug-fit-t" items={PLATES.map((x) => x.title)} at={plate} />
                    <Stack className="aug-fit-pl" items={PLATES.map((x) => x.line)} at={plate} />
                  </div>
                  <div className="aug-fit-sw" role="group" aria-label="Diet plans" onKeyDown={keys(nextPlate)}>
                    {PLATES.map((x, i) => (
                      <button key={x.title} type="button" aria-label={x.title} aria-pressed={i === pAt} style={{ "--c": x.tint[0] } as CSSProperties} onClick={() => pickPlate(i)} />
                    ))}
                  </div>
                </div>
                <div className="aug-fit-copy">
                  <p className="aug-fit-k aug-rv">Food and Calories</p>
                  <h3 className="aug-fit-h3 aug-rv">Log a meal in seconds.<br /><span>Or let a diet plan set the plate.</span></h3>
                  <p className="aug-fit-p aug-rv">Four plans, each made for your goal, calories, diet (veg, non-veg, vegan or Jain) and meals a day. Every portion is a real food, and a tick logs it.</p>
                  <ul className="aug-fit-l">
                    {FOOD.map(([h, l], i) => (
                      <li key={h} className="aug-rv" style={{ "--i": i } as CSSProperties}>
                        <b>{h}</b>
                        <span>{l}</span>
                      </li>
                    ))}
                  </ul>
                </div>
              </div>

              {/* the rest of the board, in words: each named as the app names it, its colour as a thin rule over it */}
              <ul className="aug-fit-words" aria-label="On the My Fitness board">
                {FIT.map((c, i) => (
                  <li key={c.title} className="aug-rv" style={{ "--b": c.tint[0], "--i": i } as CSSProperties}>
                    <b>{c.title}</b>
                    <span>{c.text}</span>
                  </li>
                ))}
              </ul>
            </div>
          </section>

          {/* and much more: everything else in the app, on the depth cards of My Health's board */}
          <section className="aug-more-s" id="more" data-stop="0.02" aria-label="And much more">
            <span className="aug-tag aug-rv"><TapeTag label="And much more" tone="#f7a9c8" side="l" look={2} delay={900} /></span>
            <h2 className="aug-h2 aug-rv">Everything else your health needs.<br /><span>In the same app.</span></h2>
            {/* Construct's card arc, its cards the app's depth cards */}
            <div className="aug-more-arc aug-rv">
              <CardArc cards={MORE} />
            </div>
          </section>

          <section className="aug-how" id="how" data-stop="0.02" aria-label="How it works">
            <span className="aug-tag aug-rv"><TapeTag label="How it works" tone="#f6d667" side="r" look={1} delay={1040} /></span>
            <h2 className="aug-h2 aug-rv">From your data to your next step.</h2>
            <p className="aug-how-p aug-rv">Bring your labs, prescriptions, medicines and Apple Health in once, about a minute to set up. Your Health Profile reads every metric together, and Care+ turns it into a few clear steps. Pick a layer, or drag the stack up to pull it apart.</p>
            {/* Construct's layer stack, drawn larger on wide screens (zoom, so its springs and drag are untouched) */}
            <div ref={howBox} className="aug-how-stack aug-rv">
              <div className="aug-how-zoom"><LayerStack layers={HOW} sound={sound} /></div>
            </div>
          </section>

          <section className="aug-private" id="privacy" data-stop="0" aria-label="Privacy">
            <div className="aug-private-in">
              <span className="aug-tag aug-tag-d aug-rv"><TapeTag label="Privacy" tone="#b9cdf6" side="l" look={2} delay={1300} /></span>
              <h2 className="aug-h2 aug-rv">Your health is yours.<br /><span>Worked out on your phone.</span></h2>
              <p className="aug-private-p aug-rv">Your score, the connections and your whole Health Profile are worked out on your iPhone, from what&rsquo;s stored on it, and they keep working offline. A backup syncs across your devices, encrypted. Reading a scanned report and answering in Care+ go through our server, encrypted at rest, and nothing about your health is logged.</p>
              <ul className="aug-locks">
                {PRIVACY.map(([h, l, icon], i) => (
                  <li key={h} className="aug-rv" style={{ "--i": i } as CSSProperties}>
                    <span className="aug-lock" aria-hidden="true"><Lock i={icon} /></span>
                    <b>{h}</b>
                    <span>{l}</span>
                  </li>
                ))}
              </ul>
              <a className="aug-private-more aug-rv" href="/legal/privacy">Read the full privacy policy<Arrow /></a>
            </div>
          </section>

          <section className="aug-faq" id="faq" data-stop="0.02" aria-label="Questions">
            <span className="aug-tag aug-rv"><TapeTag label="Questions" tone="#f7a9c8" side="r" look={0} delay={1560} /></span>
            <h2 className="aug-h2 aug-rv">Asked before you download.</h2>
            <div className="aug-qs aug-rv">
              {FAQ.map(([q, a], i) => {
                const on = openQs.includes(i);
                return (
                  <div key={q} className="aug-q" data-open={on}>
                    <button type="button" className="aug-q-h" aria-expanded={on} aria-controls={`aug-q-${i}`}
                      onClick={() => setOpenQs((o) => (o.includes(i) ? o.filter((x) => x !== i) : [...o, i]))}>
                      <span>{q}</span><i aria-hidden="true" />
                    </button>
                    <div className="aug-q-b" id={`aug-q-${i}`} role="region" aria-hidden={!on}>
                      <div><p>{a}</p></div>
                    </div>
                  </div>
                );
              })}
            </div>
          </section>

          <section className={`aug-end${computer && qr ? " aug-end-qr" : ""}`} id="download" data-stop="0" aria-label="Download Veya Health">
            <DriftSky className="aug-end-sky" start={300} />
            <h2 className="aug-end-h aug-rv"><span>{closing[0]}</span> <b>{closing[1]}</b></h2>
            <div className="aug-end-c aug-rv">
              {get("aug-btn aug-btn-a", <>{cta}<i><Arrow /></i></>)}
              {computer && qr ? (
                <span className="aug-qr">
                  <span className="aug-qr-tile">{qr}</span>
                  <span>Scan with your iPhone&rsquo;s camera<small>For iPhone · iOS 18 or later</small></span>
                </span>
              ) : (
                <span>{android ? "For iPhone only, not on Android yet" : "For iPhone · iOS 18 or later"}</span>
              )}
            </div>
            <footer className="aug-footer aug-rv">
              <span>© 2026 {brand}</span>
              <span>Not a medical device. In an emergency, call your local emergency number.</span>
              <span className="aug-footer-l"><button type="button" onClick={() => go("profile")}>Health Profile</button><button type="button" onClick={() => go("care")}>Care+</button><button type="button" onClick={() => go("mind")}>Mind</button><button type="button" onClick={() => go("fitness")}>My Fitness</button><a href="/legal/privacy">Privacy</a><a href="/legal/terms">Terms</a><a href="/legal/help">Help</a><button type="button" onClick={() => go("faq")}>Questions</button></span>
            </footer>
            <div className="aug-end-w aug-rv" aria-hidden="true"><span>{brand.toUpperCase()}</span></div>
          </section>
        </div>
      </div>
    </div>
  );
}

const css = `
.aug-root{container-type:inline-size;position:relative;isolation:isolate;overflow:hidden;width:100%;height:var(--design-h,100svh);min-height:640px;
  --ink:#131316;--mut:#8e9299;--amber:#ff8a1e;--bronze:#5e4bb0;--pale:#e9ebee;
  --purple:#a792ef;--deep:#5e4bb0;--lilac:#f6f3fe;--night:#04161d;--white:#f3f7f8;
  box-sizing:border-box;font-size:16px;line-height:1.21;
  background:var(--night);color:var(--ink);font-family:var(--font-sans,"Inter Tight"),ui-sans-serif,system-ui,-apple-system,"Segoe UI",sans-serif;-webkit-font-smoothing:antialiased;text-rendering:optimizeLegibility}
/* its own reset, so it looks the same inside any site's base styles and with none */
.aug-root *,.aug-root *::before,.aug-root *::after{box-sizing:border-box}
.aug-root :where(button){font:inherit;letter-spacing:inherit;text-transform:none;color:inherit;border:0;border-radius:0;background:none;margin:0;padding:0;cursor:pointer;-webkit-appearance:none;appearance:none}
.aug-root :where(p,h1,h2,ul,li){margin:0;padding:0;list-style:none}
.aug-root :where(h1,h2){font-size:inherit;font-weight:inherit}
.aug-root :where(svg,img,canvas){display:block;max-width:none}
.aug-root button:focus-visible{outline:2px solid var(--amber);outline-offset:2px}
.aug-scroll{position:absolute;inset:0;overflow-x:hidden;overflow-y:var(--design-scroll,auto);overscroll-behavior:var(--design-overscroll,contain);scrollbar-width:none}
.aug-scroll::-webkit-scrollbar{display:none}
.aug-root.aug-flow{height:auto;min-height:0;overflow:visible}
.aug-flow .aug-scroll{position:static;overflow:visible}

/* ------------------------------------------------ the hero */
.aug-hero{position:sticky;top:0;height:100%;min-height:640px;overflow:hidden;z-index:0;--k:0;--lit:0;--fl:0;--yw:0;--em:.6;--sc:0}
.aug-flow .aug-hero{height:100svh}
/* the ground: the splash's night (Drift), and over it a dawn wash that rises with the light */
.aug-ground{position:absolute;inset:0;background:var(--night)}
.aug-ground .aug-sky{position:absolute;inset:0}
.aug-ground::before{content:"";position:absolute;inset:0;z-index:1;pointer-events:none;
  background:radial-gradient(95% 78% at 50% 6%,rgba(255,240,222,.62) 0%,rgba(255,214,176,.3) 38%,rgba(255,190,140,.08) 78%,rgba(255,190,140,0) 100%);opacity:var(--lit)}
/* the hero's words sit on the night: a soft shade on the left keeps them clear of the moon and the sky */
.aug-ground::after{content:"";position:absolute;inset:0;z-index:1;pointer-events:none;
  background:linear-gradient(90deg,rgba(2,12,18,.55) 0%,rgba(2,12,18,.25) 34%,rgba(2,12,18,0) 52%),linear-gradient(180deg,rgba(2,12,18,.35) 0%,rgba(2,12,18,0) 22%)}
/* the light that pours down */
.aug-beam{position:absolute;left:50%;top:-14%;width:78cqi;height:126%;translate:-50% 0;pointer-events:none;transform-origin:50% 0;
  background:radial-gradient(50% 62% at 50% 0%,rgba(255,255,255,.98),rgba(255,255,255,.42) 38%,rgba(255,255,255,0) 72%);
  opacity:calc(.06 + var(--lit)*.42);transform:scale(calc(.82 + var(--lit)*.18),calc(.55 + var(--lit)*.45));will-change:transform,opacity}

/* the name, behind his shoulders: a ghost, then solid */
.aug-word{position:absolute;left:0;right:0;bottom:-3.6cqi;display:flex;justify-content:center;pointer-events:none;
  opacity:calc(.16 + var(--lit)*.84);transform:translate3d(calc(var(--yw)*-.5cqi),calc(var(--sc)*-5cqi + (1 - var(--lit))*.8cqi),0);will-change:transform,opacity}
.aug-word span{font-weight:600;font-size:19.85cqi;line-height:.8;letter-spacing:-.005em;white-space:nowrap;
  background:linear-gradient(180deg,#efeaff 0%,#c4b6f6 26%,#a792ef 52%,#5e4bb0 100%);-webkit-background-clip:text;background-clip:text;-webkit-text-fill-color:transparent;color:transparent}

/* left: what it is */
.aug-left{position:absolute;left:2.5cqi;top:21.5%;z-index:1;display:flex;flex-direction:column;align-items:flex-start;color:var(--white)}
.aug-kicker{font-size:1.02cqi;font-weight:500;letter-spacing:-.01em;padding-left:.75cqi;border-left:1.5px solid currentColor;line-height:1;opacity:.8}
.aug-h{margin-top:2.1cqi !important;font-weight:500;font-size:5.5cqi;line-height:.9;letter-spacing:-.066em;opacity:calc(.74 + var(--lit)*.26)}
.aug-h span{display:block;white-space:nowrap;padding-bottom:.14em;margin-bottom:-.14em;
  background:linear-gradient(90deg,#f3f7f8 0%,#f3f7f8 44%,#c9d5d8 62%,#8fa4aa 100%);background-size:46cqi 100%;-webkit-background-clip:text;background-clip:text;-webkit-text-fill-color:transparent;color:transparent}
.aug-proof{margin-top:2.5cqi !important;display:flex;align-items:center;gap:1cqi;font-size:1.02cqi;font-weight:500;letter-spacing:-.01em}
.aug-phone{display:inline-flex;color:var(--purple)}
.aug-phone svg{width:1.2cqi;height:1.2cqi}
.aug-cta{margin-top:4.2cqi;display:flex;gap:.45cqi}
.aug-btn{height:3.5cqi;border-radius:1.75cqi;font-size:1.02cqi;font-weight:600;letter-spacing:-.01em;display:inline-flex;align-items:center;transition:transform .2s cubic-bezier(.3,1.4,.5,1)}
.aug-btn:active{transform:scale(.97)}
.aug-btn-a{background:var(--ink) !important;color:#fff !important;padding:0 .38cqi 0 1.35cqi !important;gap:1.1cqi}
.aug-btn-a i{width:2.74cqi;height:2.74cqi;border-radius:50%;background:#fff;color:var(--ink);display:grid;place-items:center;transition:transform .35s cubic-bezier(.3,1.4,.5,1)}
.aug-btn-a:hover i{transform:translateX(.25cqi)}
.aug-btn-a svg{width:1.05cqi;height:1.05cqi}
/* on the night, the splash's own button: white with ink words, and an ink disc */
.aug-hero .aug-btn-a{background:var(--white) !important;color:var(--ink) !important}
.aug-hero .aug-btn-a i{background:var(--ink);color:#fff}
.aug-btn-b{padding:0 1.5cqi !important;color:#fff !important;background:rgba(255,255,255,.12) !important;box-shadow:inset 0 0 0 1px rgba(255,255,255,.22),inset 0 1px 0 rgba(255,255,255,.3)}
.aug-root a.aug-btn{text-decoration:none}
.aug-btn:focus-visible{outline:2px solid var(--white);outline-offset:3px}
/* on Android: the app is for iPhone only */
.aug-only{margin-top:1.2cqi;font-size:.92cqi;font-weight:500;letter-spacing:-.01em;color:rgba(243,247,248,.78)}

/* the man */
.aug-fig{position:absolute;left:50%;bottom:0;height:84%;aspect-ratio:3/2;translate:-50% 0;z-index:2;pointer-events:none;
  transform:translate3d(0,calc(var(--sc)*7%),0);will-change:transform}
.aug-fig img,.aug-canvas{position:absolute;inset:0;width:100%;height:100%;display:block;user-select:none;-webkit-user-drag:none}
.aug-photo{filter:brightness(calc(.4 + var(--lit)*.9));transform:translateY(calc(var(--k)*-3%))}
.aug-photo.aug-off{opacity:0}
/* the flare on the visor: a bloom with depth and one thin streak; they ride up with the lens */
.aug-bloom,.aug-streak{position:absolute;left:50%;top:calc(${(PIC.lensY * 100).toFixed(1)}% - var(--k)*${(PIC.rise * 100).toFixed(1)}%);translate:-50% -50%;pointer-events:none;mix-blend-mode:screen;will-change:transform,opacity}
.aug-bloom{width:44%;aspect-ratio:3.4;border-radius:50%;
  background:radial-gradient(closest-side,rgba(255,206,140,.95),rgba(255,150,50,.5) 34%,rgba(255,120,20,.14) 62%,rgba(255,120,20,0) 100%);
  opacity:calc(.1 + var(--em)*.05 + var(--fl)*.6);transform:translateX(calc(var(--yw)*.6cqi)) scale(calc(.62 + var(--fl)*.5))}
.aug-streak{width:92%;height:.52cqi;border-radius:50%;
  background:radial-gradient(closest-side,rgba(255,236,210,1),rgba(255,170,80,.7) 26%,rgba(255,140,40,0) 100%);filter:blur(.08cqi);
  opacity:calc(var(--fl)*var(--fl)*.8);transform:translateX(calc(var(--yw)*1.2cqi)) scaleX(calc(.3 + var(--fl)*.7))}

/* nav */
.aug-nav{position:absolute;left:0;right:0;top:0;z-index:6;display:flex;align-items:center;justify-content:space-between;padding:1.9cqi 2.5cqi 0;color:var(--white)}
/* the splash's lockup: VEYAHEALTH in clay, and the pixel eyes beside it, both in My Health's purple */
.aug-brand{display:flex;align-items:center;gap:.9cqi}
.aug-clay{font-size:3.1cqi}
.aug-eyes{width:3.3cqi;margin-top:-.2cqi}
.aug-links{position:absolute;left:50%;translate:-50% 0;display:flex;gap:1.9cqi;font-size:.94cqi;font-weight:500;letter-spacing:-.01em}
.aug-links button{position:relative;opacity:.74;padding:.4cqi 0 !important}
.aug-links button.aug-on{opacity:1}
.aug-links button.aug-on::after{content:"";position:absolute;left:50%;bottom:-.5cqi;width:.34cqi;height:.34cqi;margin-left:-.17cqi;border-radius:50%;border:1.5px solid currentColor}
.aug-meta{display:flex;align-items:center;gap:2.6cqi}
.aug-zone{font-size:.8cqi;font-weight:500;letter-spacing:-.01em;padding-left:.6cqi;border-left:1px solid rgba(243,247,248,.4);line-height:1.25;font-variant-numeric:tabular-nums}
.aug-zone small{display:block;font-size:.62cqi;opacity:.6}
.aug-menu{height:2.3cqi;padding:0 .95cqi !important;border-radius:.5cqi;display:inline-flex;gap:.55cqi;align-items:center;font-size:.68cqi;font-weight:600;letter-spacing:.06em;text-transform:uppercase;line-height:1;
  background:rgba(255,255,255,.12) !important;box-shadow:inset 0 0 0 1px rgba(255,255,255,.28)}
.aug-menu-list{position:absolute;right:2.5cqi;top:calc(100% + .8cqi);min-width:18cqi;display:flex;flex-direction:column;padding:.6cqi;border-radius:1.4cqi;
  background:rgba(8,26,34,.82);-webkit-backdrop-filter:blur(1cqi) saturate(1.2);backdrop-filter:blur(1cqi) saturate(1.2);box-shadow:inset 0 0 0 1px rgba(255,255,255,.16);
  /* it opens from the button: a spring down and out, its items a beat apart; it closes faster, all at once */
  transform-origin:100% 0;opacity:0;visibility:hidden;transform:translateY(-.6cqi) scale(.94);
  transition:opacity .2s ease,transform .26s cubic-bezier(.4,0,.6,1),visibility 0s linear .26s}
.aug-menu-list[data-open="true"]{opacity:1;visibility:visible;transform:none;
  transition:opacity .28s ease,transform .5s cubic-bezier(.3,1.3,.4,1),visibility 0s}
.aug-menu-list>button{opacity:0;transform:translateY(-.4cqi);transition:opacity .15s ease,transform .2s ease}
.aug-menu-list[data-open="true"]>button{opacity:1;transform:none;transition:opacity .3s ease calc(var(--i) * 35ms + 60ms),transform .45s cubic-bezier(.3,1.3,.4,1) calc(var(--i) * 35ms + 60ms)}
.aug-menu-list button{text-align:left;padding:.75cqi 1cqi !important;border-radius:.8cqi;font-size:1cqi;font-weight:500}
.aug-menu-list button:hover{background:rgba(255,255,255,.08) !important}
.aug-menu-list .aug-menu-cta{margin-top:.4cqi;display:flex;justify-content:space-between;align-items:center;background:var(--white) !important;color:var(--ink) !important;font-weight:600}
.aug-menu-list .aug-menu-cta svg{width:1cqi;height:1cqi}
.aug-menu span{display:grid;gap:.26cqi}
.aug-menu i{display:block;width:.95cqi;height:1.5px;background:currentColor;border-radius:2px}
/* the nav links are enough on a wide screen: the menu is for phones only */
.aug-nav .aug-menu{display:none}

/* right: a glass card, and who trusts them */
.aug-right{position:absolute;right:2.5cqi;top:22%;bottom:16%;width:23.4cqi;z-index:3;display:flex;flex-direction:column;justify-content:space-between;align-items:flex-end}
.aug-card{position:relative;width:100%;height:10.8cqi;border-radius:1.9cqi;padding:.62cqi;display:flex;gap:1.1cqi;overflow:hidden;
  background:linear-gradient(135deg,rgba(66,70,78,.46),rgba(66,70,78,.3));box-shadow:inset 0 0 0 1px rgba(255,255,255,.22),inset 0 1px 0 rgba(255,255,255,.34),0 1.6cqi 3cqi -2cqi rgba(20,22,28,.5)}
.aug-card::after{content:"";position:absolute;inset:0;pointer-events:none;background:linear-gradient(105deg,rgba(255,255,255,0) 30%,rgba(255,255,255,.5) 48%,rgba(255,255,255,0) 64%);
  transform:translateX(calc(-80% + var(--lit)*150%));opacity:calc(var(--lit)*(1 - var(--lit))*3.2)}
.aug-tile{flex:none;height:100%;aspect-ratio:1/1.07;border-radius:1.4cqi;background:#050506;color:#fff;display:grid;place-items:center;box-shadow:0 .8cqi 1.6cqi -.8cqi rgba(0,0,0,.6)}
/* the feature in purple squares; a change of slide runs through the squares in the pixel eyes' stagger */
.aug-tile{position:relative;overflow:hidden;background:radial-gradient(80% 80% at 30% 20%,#1d1830 0%,#0b0a10 70%)}
.aug-tile svg{position:absolute;left:24%;top:24%;width:52%;height:52%;overflow:visible}
.aug-tile rect{fill:#a792ef;opacity:0;transform:scale(.6);transform-box:fill-box;transform-origin:center;
  transition:opacity 80ms linear,transform 180ms cubic-bezier(.3,1.35,.45,1)}
.aug-tile svg.aug-on rect{opacity:1;transform:none;transition-delay:var(--d)}
.aug-card-t{flex:1;min-width:0;display:flex;flex-direction:column;padding:.55cqi .5cqi .35cqi 0;color:#fff}
.aug-card-n{font-size:.62cqi;font-weight:500;opacity:.7;font-variant-numeric:tabular-nums}
.aug-card-h{margin-top:.75cqi;font-size:1.72cqi;font-weight:500;line-height:1.02;letter-spacing:-.045em;max-width:9.5cqi}
.aug-card-f{margin-top:auto;display:flex;align-items:center;gap:.38cqi}
.aug-bar{flex:1;height:1.5px;margin-right:1.4cqi;background:rgba(255,255,255,.3);border-radius:2px;overflow:hidden}
.aug-bar i{display:block;height:100%;width:100%;background:#fff;transform-origin:0 50%;transform:scaleX(var(--p));transition:transform .7s cubic-bezier(.3,1.2,.4,1)}
.aug-card-f button{width:1.72cqi;height:1.72cqi;border-radius:50%;background:rgba(40,42,48,.42) !important;color:#fff !important;display:grid;place-items:center;transition:transform .2s cubic-bezier(.3,1.4,.5,1),background-color .2s}
.aug-card-f button:hover{background:rgba(20,20,24,.7) !important}
.aug-card-f button:active{transform:scale(.9)}
.aug-card-f svg{width:.8cqi;height:.8cqi}
.aug-flip{transform:scaleX(-1)}
.aug-partners{text-align:right;margin-bottom:2cqi;color:var(--white)}
.aug-partners p{font-size:.94cqi;font-weight:500;letter-spacing:-.01em}
.aug-partners ul{margin-top:1.3cqi !important;display:flex;flex-wrap:wrap;justify-content:flex-end;gap:1.1cqi 1.6cqi;width:21cqi;margin-left:auto !important}
.aug-partners li{display:inline-flex;align-items:center;gap:.35cqi;font-size:.84cqi;font-weight:600;letter-spacing:-.02em;color:rgba(243,247,248,.55)}
.aug-partners li.aug-first{font-size:1.1cqi;color:var(--white)}
.aug-partners svg{width:.84cqi;height:.84cqi}
.aug-partners li.aug-first svg{width:1cqi;height:1cqi}

/* the glass bar at the foot, across his chest */
.aug-foot{position:absolute;left:3.2cqi;right:3.2cqi;bottom:2.6cqi;height:3.5cqi;border-radius:1.75cqi;z-index:3;display:grid;grid-template-columns:1fr auto 1fr;align-items:center;padding:0 2cqi;
  color:#fff;font-size:.88cqi;font-weight:500;letter-spacing:-.01em;
  --aug-end:rgba(30,31,36,.34);
  background:linear-gradient(90deg,var(--aug-end) 0%,rgba(30,31,36,.3) 17%,rgba(12,12,15,.34) 50%,rgba(30,31,36,.3) 83%,var(--aug-end) 100%);
  -webkit-backdrop-filter:blur(.7cqi) saturate(1.2);backdrop-filter:blur(.7cqi) saturate(1.2);
  box-shadow:inset 0 0 0 1px rgba(255,255,255,.16),inset 0 1px 0 rgba(255,255,255,calc(.22 + var(--lit)*.4)),0 1cqi 2cqi -1.4cqi rgba(0,0,0,.6)}
.aug-foot span{display:inline-flex;align-items:center;gap:.5cqi}
.aug-foot span::before{content:"";width:.26cqi;height:.26cqi;border-radius:50%;background:currentColor}
/* the two end notes sit on the ground, not on him: white in low light, ink once the ground is lit */
/* on the night the end notes stay white (the design turns them to ink on its lit ground) */
.aug-foot span:nth-child(odd){color:#fff}
.aug-foot span:nth-child(2){justify-self:center}
.aug-foot span:nth-child(3){justify-self:end}
/* the sheet is coming: the hero dims under it */
.aug-veil{position:absolute;inset:0;z-index:5;pointer-events:none;background:#0b0b0e;opacity:calc(var(--sc)*.42)}

/* lines that change in place */
.aug-stack{display:inline-grid;vertical-align:top}
.aug-stack>span{grid-area:1/1;transition:transform .62s cubic-bezier(.3,1.25,.4,1),opacity .36s ease}
.aug-stack>.aug-out{opacity:0;transform:translateY(-55%)}
.aug-stack>.aug-wait{opacity:0;transform:translateY(55%);transition:none}

/* ------------------------------------------------ the sheet */
/* clip, not hidden: a hidden overflow is a scroll container, and the page could not snap to the sections inside */
.aug-sheet{position:relative;z-index:1;background:#fff;border-radius:2.6cqi 2.6cqi 0 0;box-shadow:0 -2.4cqi 5cqi -1cqi rgba(8,8,12,.28);overflow:hidden;overflow:clip}
.aug-rv{transition:opacity .8s ease,transform .9s cubic-bezier(.2,.8,.2,1)}
.aug-armed .aug-rv:not(.aug-in){opacity:0;transform:translateY(2.4cqi)}
/* each section's tag is a strip of washi tape (Construct's tape tags): the wrapper only places it */
.aug-tag{display:inline-flex;align-items:center;padding:.3cqi .2cqi}
.aug-tag .tpt-tag{font-size:.8cqi}

.aug-about{position:relative;height:35cqi}
/* two masks: the globe fades to its own edge, and fades out downwards before the section ends (it is taller than the section) */
.aug-globe{position:absolute;left:-13cqi;top:-1.5cqi;width:44cqi;aspect-ratio:1;pointer-events:none;
  -webkit-mask-image:linear-gradient(180deg,#000 0%,#000 44%,transparent 66%);mask-image:linear-gradient(180deg,#000 0%,#000 44%,transparent 66%)}
.aug-globe span{position:absolute;inset:0;display:block;
  -webkit-mask-image:radial-gradient(closest-side at 46% 44%,#000 52%,rgba(0,0,0,.5) 78%,transparent 100%);mask-image:radial-gradient(closest-side at 46% 44%,#000 52%,rgba(0,0,0,.5) 78%,transparent 100%)}
.aug-globe canvas{width:100%;height:100%;display:block}
.aug-tag-a{position:absolute;left:5.4cqi;top:9.2cqi}
.aug-hub{position:absolute;left:5.4cqi;top:20cqi;display:flex;align-items:center;gap:.85cqi;font-size:.8cqi;font-weight:500;line-height:1.3;letter-spacing:-.015em}
.aug-hub svg{width:1.9cqi;height:1.9cqi;flex:none}
.aug-hub span{padding-left:.8cqi;border-left:1px solid var(--ink)}
.aug-say{position:absolute;left:49.5%;right:5.6cqi;top:6.4cqi}
.aug-state{font-size:2.7cqi;line-height:1.16;letter-spacing:-.05em;font-weight:450;text-indent:6.4cqi}
.aug-state b{font-weight:450}
.aug-state span{color:#a6a8ad}
.aug-find{margin-top:3.4cqi !important;padding-bottom:1.3cqi;border-bottom:1px solid rgba(19,19,22,.12);font-size:.86cqi;color:#6f7278;font-weight:500}
.aug-social{margin-top:1.5cqi;display:flex;align-items:center;gap:.9cqi}
.aug-social button{width:2.7cqi;height:2.7cqi;border-radius:50%;background:#f1f1f2 !important;display:grid;place-items:center;transition:transform .25s cubic-bezier(.3,1.4,.5,1)}
.aug-social button:hover{transform:translateY(-.2cqi)}
.aug-social button.aug-hot{background:linear-gradient(140deg,#a792ef,#5e4bb0) !important;color:#fff !important}
.aug-social svg{width:1.05cqi;height:1.05cqi}
.aug-social .aug-more{width:auto;height:3.1cqi;padding:0 1.3cqi !important;border-radius:1.55cqi;background:#fff !important;box-shadow:inset 0 0 0 1px rgba(19,19,22,.14);display:inline-flex;gap:1.1cqi;font-size:.96cqi;font-weight:500}

/* the four pills */
.aug-pills{display:flex;padding:1.4cqi 5.8cqi 0;height:12.6cqi}
.aug-pill{position:relative;flex:1 1 0;min-width:0;height:11.2cqi;border-radius:5.6cqi;display:grid;place-items:center;overflow:hidden;font-size:2.72cqi;font-weight:500;letter-spacing:-.05em;line-height:1.15;
  transition:flex-grow .6s cubic-bezier(.3,1.3,.4,1),transform .2s ease}
.aug-pill:hover{flex-grow:1.34}
.aug-pill:active{transform:scale(.985)}
.aug-pill-1{background:#f2f2f3 !important;box-shadow:inset 0 -1cqi 2cqi -1cqi rgba(19,19,22,.06)}
.aug-pill-2{background:linear-gradient(100deg,#b9a8f4 0%,#8e77e0 48%,#5e4bb0 100%) !important;color:#f1ecff !important}
.aug-pill-3{background:#050506 !important;color:#fff !important}
.aug-pill-4{background:#e9e4f8 !important;color:#a39bc6 !important}
.aug-pill .aug-stack>span{white-space:nowrap;text-align:center}
.aug-long{display:block;width:6.4cqi;animation:aug-arrow .8s cubic-bezier(.3,1.2,.4,1) both}
.aug-long svg{display:block;width:100%;height:auto;overflow:visible}
.aug-pill-3:hover .aug-long svg{animation:aug-nudge .9s cubic-bezier(.4,0,.2,1) infinite}
@keyframes aug-arrow{0%{transform:translateX(-14cqi);opacity:0}100%{transform:none;opacity:1}}
@keyframes aug-nudge{50%{transform:translateX(.9cqi)}}

/* the work */
.aug-works{padding:7.4cqi 5.8cqi 5cqi;display:flex;flex-direction:column;align-items:center}
.aug-h2{margin-top:1.3cqi !important;font-size:3.75cqi;font-weight:450;letter-spacing:-.06em;line-height:1.1}
.aug-case{position:relative;margin-top:3.3cqi;width:100%;height:40cqi;border-radius:3cqi;overflow:hidden;color:#fff;
  background:radial-gradient(60% 50% at 50% 42%,#17171a 0%,#0a0a0c 55%,#040405 100%)}
.aug-case-n{position:absolute;left:3.1cqi;top:2.6cqi;font-size:.84cqi;font-weight:500;opacity:.55;font-variant-numeric:tabular-nums;letter-spacing:.02em}
.aug-case-p{position:absolute;right:3.1cqi;top:2.9cqi;display:flex;gap:.36cqi}
.aug-case-p i{width:1.5cqi;height:2px;border-radius:2px;background:rgba(255,255,255,.22);transition:background-color .4s,width .5s cubic-bezier(.3,1.3,.4,1)}
.aug-case-p i.aug-on{width:3cqi;background:#fff}
/* one soft light crossing the black, so the card is never a dead field */
.aug-case::before{content:"";position:absolute;left:-34%;top:-45%;width:64%;height:190%;pointer-events:none;border-radius:50%;
  background:radial-gradient(closest-side,rgba(255,255,255,.1),rgba(255,255,255,.035) 55%,rgba(255,255,255,0));animation:aug-sweep 9s ease-in-out infinite alternate;will-change:transform}
@keyframes aug-sweep{0%{transform:translateX(0)}100%{transform:translateX(170%)}}
/* the project's one number, large */
.aug-case-f{position:absolute;left:4.6cqi;top:6.6cqi}
.aug-case-fig{display:grid;font-size:10.4cqi;font-weight:500;letter-spacing:-.075em;line-height:.92;font-variant-numeric:tabular-nums}
.aug-case-fig>span{padding-right:.08em;background:linear-gradient(180deg,#fff 12%,rgba(255,255,255,.3) 96%);-webkit-background-clip:text;background-clip:text;-webkit-text-fill-color:transparent;color:transparent}
.aug-case-note{display:grid;margin-top:1cqi;padding-left:.5cqi;font-size:.92cqi;letter-spacing:-.01em;color:rgba(255,255,255,.62)}
.aug-case-m{position:absolute;left:54%;top:39%;width:10.4cqi;height:10.4cqi;translate:-50% -50%;filter:drop-shadow(0 0 2.4cqi rgba(255,255,255,.34))}
.aug-case-m::before{content:"";position:absolute;inset:-90%;border-radius:50%;background:radial-gradient(closest-side,rgba(255,255,255,.1),rgba(255,255,255,0))}
.aug-case-m svg{position:absolute;inset:0;width:100%;height:100%;transition:transform .8s cubic-bezier(.3,1.2,.4,1),opacity .45s ease,filter .5s ease}
.aug-case-m .aug-out{opacity:0;transform:scale(.72) rotate(-14deg);filter:blur(.4cqi)}
.aug-case-m .aug-wait{opacity:0;transform:scale(1.3) rotate(10deg);transition:none}
.aug-case-go{position:absolute;left:78%;top:39%;width:6cqi;height:6cqi;translate:-50% -50%;border-radius:50%;background:#2b2b2e !important;color:#fff !important;display:grid;place-items:center;
  transition:transform .35s cubic-bezier(.3,1.5,.5,1),background-color .25s}
.aug-case-go:hover{transform:scale(1.08);background:#3a3a3e !important}
.aug-case-go:active{transform:scale(.94)}
.aug-case-go svg{width:1.5cqi;height:1.5cqi}
.aug-case-b{position:absolute;left:4.6cqi;right:6cqi;bottom:3.3cqi;display:flex;align-items:flex-end;justify-content:space-between;gap:3cqi}
.aug-case-h{display:grid;font-size:2.72cqi;font-weight:500;letter-spacing:-.05em;line-height:1.1}
.aug-case-l{display:grid;margin-top:1.5cqi;max-width:22cqi;font-size:.92cqi;line-height:1.5;letter-spacing:-.015em;color:rgba(255,255,255,.72)}
.aug-case-t{display:flex;gap:.7cqi;flex:none}
.aug-case-t li{height:2.5cqi;padding:0 1.3cqi;border-radius:1.25cqi;display:inline-flex;align-items:center;font-size:.86cqi;font-weight:500;box-shadow:inset 0 0 0 1px rgba(255,255,255,.26);animation:aug-tag .6s cubic-bezier(.3,1.3,.4,1) both;animation-delay:calc(var(--i)*70ms + 120ms)}
@keyframes aug-tag{0%{opacity:0;transform:translateY(.8cqi)}100%{opacity:1;transform:none}}

/* what it reads: a shelf of every source, each on a pale lilac tile with the app's own art for it */
.aug-inside{padding:7.4cqi 0 2cqi}
.aug-inside-h{display:flex;align-items:flex-end;justify-content:space-between;gap:3cqi;padding:0 5.8cqi}
.aug-inside-keys{display:flex;gap:.6cqi}
.aug-inside-keys button{width:3.4cqi;height:3.4cqi;border-radius:50%;background:#f1eefb !important;color:var(--ink) !important;display:grid;place-items:center;transition:transform .2s cubic-bezier(.3,1.4,.5,1),background-color .2s}
.aug-inside-keys button:hover{background:#e6e0fa !important}
.aug-inside-keys button:active{transform:scale(.92)}
.aug-inside-keys svg{width:1.2cqi;height:1.2cqi}
.aug-shelf{margin-top:3.3cqi;display:flex;column-gap:2.2cqi;overflow-x:auto;scroll-snap-type:x mandatory;padding:0 5.8cqi 2.6cqi;scroll-padding:0 5.8cqi;scrollbar-width:none;overscroll-behavior-x:contain}
.aug-shelf::-webkit-scrollbar{display:none}
.aug-src{flex:0 0 17.4cqi;scroll-snap-align:start;margin:0;display:flex;flex-direction:column;gap:1.3cqi}
.aug-src-tile{position:relative;display:block;aspect-ratio:1/1.08;border-radius:2.2cqi;overflow:hidden;
  background:linear-gradient(160deg,#f6f3fe 0%,#ebe5fb 100%)}
.aug-src-art{position:absolute;left:14%;right:14%;top:18%;bottom:10%;display:flex;align-items:center;justify-content:center}
.aug-src-art img,.aug-src-art svg{max-width:100%;max-height:100%;width:auto;height:auto;object-fit:contain;user-select:none;-webkit-user-drag:none}
.aug-src-via{position:absolute;left:1.2cqi;top:1.2cqi;z-index:1;padding:.35cqi .7cqi;border-radius:2cqi;background:rgba(255,255,255,.75);
  color:var(--ink);font-size:.78cqi;font-weight:500;letter-spacing:-.01em}
.aug-src figcaption{display:flex;flex-direction:column;gap:.35cqi;padding:0 .3cqi}
.aug-src b{font-size:1.1cqi;font-weight:600;letter-spacing:-.02em}
.aug-src figcaption span{font-size:.92cqi;line-height:1.4;color:#6f7278;letter-spacing:-.01em}
.aug-inside .aug-h2 span{color:#a6a8ad}

/* works with: the watches and rings that sync to Apple Health */
.aug-wear{margin:2.6cqi 5.8cqi 0;display:flex;align-items:center;gap:1.6cqi;flex-wrap:wrap}
.aug-wear p{font-size:.94cqi;font-weight:500;color:#6f7278;letter-spacing:-.01em}
.aug-wear ul{display:flex;flex-wrap:wrap;gap:.5cqi}
.aug-wear li{height:2.3cqi;padding:0 .95cqi;border-radius:1.15cqi;display:inline-flex;align-items:center;font-size:.86cqi;font-weight:500;color:var(--ink);background:#f1eefb}
/* the Health Profile section: kin, full width and square, a section of its own */
/* it fills the screen, so the page settles on it exactly when you scroll near: no sliver of the section above */
.aug-kin{margin:5.4cqi 0 0;overflow:hidden;isolation:isolate;scroll-snap-align:start}

/* the Health Profile in detail, on kin's ground */
.aug-hp{background:#05080c;color:var(--white);padding:5.4cqi 5.8cqi 7cqi}
.aug-hp .aug-h2 span{color:#8fa4aa}
/* the example (score over a connection) on the left, the deck of six on the right */
.aug-hp-grid{margin-top:3.6cqi;display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:4cqi;align-items:center}
.aug-hp-demo{display:flex;flex-direction:column;gap:1.2cqi}
.aug-hp-score,.aug-hp-link{border-radius:1.8cqi;padding:1.8cqi;background:rgba(255,255,255,.05);box-shadow:inset 0 0 0 1px rgba(255,255,255,.08)}
.aug-hp-score{display:grid;grid-template-columns:auto 1fr;align-items:end;column-gap:2cqi;row-gap:.8cqi}
.aug-hp-k{grid-column:1 / -1;font-size:.86cqi;font-weight:500;color:rgba(243,247,248,.6)}
.aug-hp-score b{font-size:4.6cqi;font-weight:500;letter-spacing:-.06em;line-height:.9;font-variant-numeric:tabular-nums}
.aug-hp-score b i{font-style:normal;font-size:1cqi;letter-spacing:0;margin-left:.4cqi;color:rgba(243,247,248,.5)}
.aug-hp-s{align-self:end;padding-bottom:.5cqi;font-size:.9cqi;color:rgba(243,247,248,.72)}
/* the bead rail as the score's bar: 72 of 100 is seven of the ten beads across, in purple; no number over it (the 72
   is beside it). The beads still slide and knock under a finger. */
.aug-hp-rail .bdr-read{display:none}
.aug-hp-rail .bdr{gap:0}
.aug-hp-rail{grid-column:1 / -1;display:flex;justify-content:center;padding-top:1cqi;color:var(--white);--bdr-off:#3a3d44}
.aug-hp-link{display:flex;flex-direction:column;gap:.8cqi}
.aug-hp-top{display:flex;justify-content:space-between;align-items:center;font-size:.82cqi;font-weight:500;color:rgba(243,247,248,.6)}
.aug-hp-top em{font-style:normal;padding:.25cqi .7cqi;border-radius:2cqi;background:rgba(255,138,30,.16);color:#ffb56a}
.aug-hp-link>b{font-size:1.3cqi;font-weight:500;letter-spacing:-.03em;line-height:1.2}
.aug-hp-link>p{font-size:.92cqi;line-height:1.5;color:rgba(243,247,248,.66)}
.aug-hp-care{margin-top:.4cqi;padding:1.1cqi 1.2cqi;border-radius:1.2cqi;background:rgba(167,146,239,.12)}
.aug-hp-care span{font-size:.8cqi;font-weight:600;color:#c4b6f6}
.aug-hp-care p{margin-top:.4cqi !important;font-size:.92cqi;line-height:1.5;color:var(--white)}
/* the deck of six, beside the example */
.aug-hp-deck{height:840px;max-width:660px;width:100%;justify-self:center}
.aug-hp-info{font-size:13px;line-height:1.45;color:rgba(243,247,248,.7);max-width:520px;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
.aug-hp-panel{padding:16px;border-radius:22px;font-size:14px;line-height:1.5;color:#f3f7f8;background:rgba(255,255,255,.08);box-shadow:inset 0 0 0 1px rgba(255,255,255,.14);-webkit-backdrop-filter:blur(14px);backdrop-filter:blur(14px)}

/* Care+: words on the left, the talk box on the right */
/* the talk box on the left, the words on the right */
.aug-care{padding:7.4cqi 5.8cqi 6cqi;display:grid;grid-template-columns:auto minmax(0,1fr);gap:5cqi;align-items:center}
.aug-care-box{grid-column:1;grid-row:1}
.aug-care-t{grid-column:2;grid-row:1}
.aug-care .aug-h2 span{color:#a6a8ad}
.aug-care-p{margin-top:2cqi !important;font-size:1.25cqi;line-height:1.5;letter-spacing:-.015em;color:#5c5a66;max-width:42cqi}
.aug-care-l{margin-top:3cqi !important;display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:2.2cqi 2.6cqi;max-width:52cqi}
.aug-care-l li{display:flex;flex-direction:column;gap:.5cqi;padding-top:1.2cqi;border-top:1px solid rgba(19,19,22,.12)}
.aug-care-l b{font-size:1.1cqi;font-weight:600;letter-spacing:-.02em}
.aug-care-l li>span{font-size:.94cqi;line-height:1.5;color:#6f7278;letter-spacing:-.01em}
.aug-care-box{display:grid;place-items:center;margin-left:2cqi}
.aug-care .tkb-root{--tkb-k:1.02 !important}

/* Mind: Calder Health's warm band, its numbers kept (Figtree's sizes and weights in the site's face) */
.aug-mind{position:relative;display:flex;overflow:hidden;color:#fff4e8;background:radial-gradient(70% 90% at 78% 40%,#c8743a 0%,#7a3a14 38%,#3a1c0a 72%)}
.aug-mind-media{position:absolute;inset:0;overflow:hidden}
.aug-mind-media img{width:100%;height:100%;object-fit:cover;object-position:70% 35%;transform:scale(1.12);will-change:transform}
.aug-mind-media::after{content:"";position:absolute;inset:0;background:linear-gradient(90deg,rgba(46,21,6,.92) 0%,rgba(74,34,10,.72) 36%,rgba(200,116,58,0) 66%),linear-gradient(0deg,rgba(46,21,6,.55),rgba(46,21,6,0) 40%)}
.aug-mind-in{position:relative;z-index:1;width:100%;display:grid;grid-template-columns:1fr auto;align-items:end;gap:40px;padding:clamp(48px,4.4cqi,64px) 5.8cqi clamp(40px,3.6cqi,52px)}
/* its tag is the site's washi-tape sticker, like every section's, a little wider and larger on the band */
.aug-mind .aug-mind-tag{display:flex;width:fit-content;margin-bottom:22px}
.aug-mind .aug-mind-tag .tpt-tag{font-size:max(13px,.9cqi)}
.aug-mind .aug-mind-tag .tpt-half{padding-left:2.2em;padding-right:2.2em}
.aug-mind-h{font-size:clamp(40px,4.6cqi,68px);line-height:1.02;letter-spacing:-.035em;font-weight:500;max-width:720px;text-wrap:balance;color:#fff4e8}
.aug-mind-p{font-size:clamp(17px,1.3cqi,19px);line-height:1.5;max-width:520px;margin:16px 0 24px !important;color:rgba(255,244,232,.86)}
.aug-mind-btns{display:flex;gap:12px;flex-wrap:wrap}
.aug-mind-btn{display:inline-flex;align-items:center;gap:10px;height:54px;padding:0 26px !important;border-radius:999px;font-size:16px;font-weight:600;letter-spacing:-.005em;white-space:nowrap;text-decoration:none;transition:transform .35s cubic-bezier(.16,1,.3,1),background-color .3s}
.aug-mind-btn:hover{transform:translateY(-2px)}
.aug-mind-btn svg{width:20px;height:20px}
.aug-mind-btn:focus-visible{outline:2px solid #fff4e8;outline-offset:3px}
.aug-mind-cream{background:#fff4e8 !important;color:#3a1c08 !important}
.aug-mind-ghost{border:1.5px solid rgba(255,244,232,.55);color:#fff4e8}
.aug-mind-ghost:hover{background:rgba(255,244,232,.12)}
.aug-mind-feel{width:430px;padding:22px;border-radius:22px;background:rgba(60,28,8,.38);border:1px solid rgba(255,236,214,.32);-webkit-backdrop-filter:blur(20px) saturate(1.2);backdrop-filter:blur(20px) saturate(1.2);box-shadow:0 30px 60px -30px rgba(0,0,0,.5)}
.aug-mind-q{font-size:20px;font-weight:600;letter-spacing:-.015em;margin-bottom:14px !important}
.aug-mind-chips{display:flex;flex-wrap:wrap;gap:8px}
.aug-mind-chips button{height:38px;padding:0 14px 0 12px !important;border-radius:10px;font-size:15px;font-weight:500;color:#fff4e8 !important;background:rgba(255,236,214,.12) !important;border:1px solid rgba(255,236,214,.24);display:inline-flex;align-items:center;gap:6px;transition:background-color .35s,color .35s,transform .2s}
.aug-mind-chips button::before{content:"+";font-weight:400;opacity:.8}
.aug-mind-chips button:hover{background:rgba(255,236,214,.22) !important}
.aug-mind-chips button:active{transform:scale(.96)}
.aug-mind-chips button:focus-visible{outline:2px solid #fff4e8;outline-offset:2px}
.aug-mind-chips button[aria-pressed="true"]{background:#fff4e8 !important;color:#3a1c08 !important}
.aug-mind-chips button[aria-pressed="true"]::before{content:"✓"}
.aug-mind-a{margin-top:14px !important;padding:12px 14px;border-radius:12px;border:1px solid rgba(255,236,214,.28);font-size:16px;font-style:italic;line-height:1.45;color:rgba(255,244,232,.92);min-height:50px}
.aug-mind-new{animation:aug-mind-in .6s cubic-bezier(.16,1,.3,1) both}
@keyframes aug-mind-in{from{opacity:0;transform:translateY(14px)}}
.aug-mind-note{margin-top:12px !important;font-size:13px;line-height:1.45;color:rgba(255,244,232,.66)}
.aug-mind-note a{color:#fff4e8;text-decoration:underline;text-underline-offset:2px}
/* on a computer the number is to write down, not to tap */
.aug-mind-num{cursor:text;user-select:text}
.aug-mind-num:hover{transform:none;background:none}
/* its reveals, on Calder's curves: words rise from masks (quint, 1 s, 60 ms apart), the rest rises 42 px (expo,
   1.1 s), the card comes out of a soft scale (blur); each keeps its own delay (--md) */
.aug-mind .aug-rv{transition:opacity .7s ease var(--md,0ms),transform 1.1s cubic-bezier(.16,1,.3,1) var(--md,0ms)}
.aug-armed .aug-mind .aug-m-up:not(.aug-in){opacity:0;transform:translateY(42px)}
.aug-armed .aug-mind .aug-m-fade:not(.aug-in){opacity:0;transform:none}
.aug-armed .aug-mind .aug-m-blur:not(.aug-in){opacity:0;transform:scale(1.04)}
.aug-mind .aug-m-words{opacity:1 !important;transform:none !important;transition:none}
.aug-kw{display:inline-block;overflow:hidden;vertical-align:top;padding-bottom:.12em;margin-bottom:-.12em}
.aug-kw>span{display:inline-block;transition:transform 1s cubic-bezier(.22,1,.36,1) calc(var(--w) * var(--ws))}
.aug-armed .aug-m-words:not(.aug-in) .aug-kw>span{transform:translate3d(0,112%,0) rotate(3deg)}

/* My Fitness: on a pale green card (the app's fitness green, #4F8A3C), the diet plans' room, the board's cards in
   their own colours */
.aug-fit{padding:5cqi 5.8cqi}
.aug-fit-in{border-radius:2.6cqi;padding:3.4cqi 3.4cqi 3cqi;background:linear-gradient(160deg,#eef6e6 0%,#f6f4ea 100%)}
.aug-fit .aug-h2{font-size:2.9cqi}
.aug-fit .aug-h2 span,.aug-fit-h3 span{color:#909b88}
.aug-fit-h{display:flex;align-items:flex-end;justify-content:space-between;gap:4cqi}
.aug-fit-mode{display:flex;flex-direction:column;align-items:flex-end;gap:.7cqi;text-align:right}
.aug-fit-mode p{font-size:.86cqi;line-height:1.4;color:#5f6a58;letter-spacing:-.01em}
.aug-fit-bar{display:inline-flex;flex:none;padding:.3cqi;border-radius:2cqi;background:rgba(255,255,255,.78);box-shadow:inset 0 0 0 1px rgba(61,107,44,.12),0 .8cqi 1.8cqi -1cqi rgba(61,107,44,.35)}
.aug-fit-bar i{font-style:normal;white-space:nowrap;padding:.45cqi 1cqi;border-radius:1.6cqi;font-size:.82cqi;font-weight:600;color:#7a8572;letter-spacing:-.01em}
.aug-fit-bar i.aug-on{background:#4F8A3C;color:#fff}
.aug-fit-food{margin-top:2.4cqi;display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:3cqi;align-items:center}
.aug-fit-room{position:relative;aspect-ratio:1/.6;border-radius:2cqi;overflow:hidden;isolation:isolate;color:#fff}
.aug-fit-bg{position:absolute;inset:0;z-index:-1;opacity:0;transition:opacity .7s ease;
  background:radial-gradient(85% 70% at 70% 40%,var(--l) 0%,var(--b) 60%,color-mix(in srgb,var(--b) 60%,#0e0e12) 100%)}
.aug-fit-bg.aug-on{opacity:1}
.aug-fit-plates{position:absolute;right:5%;top:12%;width:46%;aspect-ratio:549/510}
.aug-fit-plates::before{content:"";position:absolute;left:8%;right:8%;bottom:-2%;height:18%;border-radius:50%;background:radial-gradient(closest-side,rgba(10,10,14,.34),rgba(10,10,14,0))}
.aug-fit-plates img{position:absolute;inset:0;width:100%;height:100%;object-fit:contain;user-select:none;-webkit-user-drag:none;opacity:0;transform:rotate(-40deg) scale(.84);
  transition:opacity .4s ease,transform .95s cubic-bezier(.3,1.25,.4,1)}
.aug-fit-plates img.aug-on{opacity:1;transform:none}
.aug-fit-for{position:absolute;left:1.6cqi;top:1.6cqi;padding:.35cqi .8cqi;border-radius:2cqi;background:rgba(255,255,255,.2);font-size:.78cqi;font-weight:600;-webkit-backdrop-filter:blur(8px);backdrop-filter:blur(8px)}
.aug-fit-plan{position:absolute;left:1.8cqi;width:42%;bottom:4.6cqi;display:flex;flex-direction:column;gap:.4cqi}
.aug-fit-t{font-size:1.7cqi;font-weight:600;letter-spacing:-.045em;line-height:1.1}
.aug-fit-pl{font-size:.84cqi;line-height:1.4;opacity:.92;letter-spacing:-.01em}
.aug-fit-sw{position:absolute;left:1.8cqi;bottom:1.7cqi;display:flex;gap:.6cqi}
.aug-fit-sw button{width:1.6cqi;height:1.6cqi;border-radius:50%;background:var(--c) !important;box-shadow:0 0 0 .16cqi rgba(255,255,255,.5);transition:transform .25s cubic-bezier(.3,1.4,.5,1),box-shadow .25s}
.aug-fit-sw button:hover{transform:scale(1.1)}
.aug-fit-sw button[aria-pressed="true"]{box-shadow:0 0 0 .22cqi #fff;transform:scale(1.15)}
.aug-fit-sw button:focus-visible{outline:2px solid #fff;outline-offset:3px}
.aug-fit-k{font-size:.82cqi;font-weight:600;color:#4F8A3C;letter-spacing:-.01em}
.aug-fit-h3{margin-top:.6cqi !important;font-size:1.8cqi;font-weight:450;letter-spacing:-.05em;line-height:1.12}
.aug-fit-p{margin-top:1cqi !important;font-size:.95cqi;line-height:1.5;letter-spacing:-.012em;color:#5c5a66;max-width:38cqi}
.aug-fit-l{margin-top:1.6cqi !important;display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:1.1cqi 2cqi}
.aug-fit-l li{display:flex;flex-direction:column;gap:.25cqi;padding-top:.8cqi;border-top:1px solid rgba(61,107,44,.18)}
.aug-fit-l b{font-size:.95cqi;font-weight:600;letter-spacing:-.02em}
.aug-fit-l li>span{font-size:.84cqi;line-height:1.45;color:#6f7278;letter-spacing:-.01em}
/* the rest of the board, in words across: a thin rule in each card's colour over its name and one line */
.aug-fit-words{margin-top:2.4cqi;display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:2cqi}
.aug-fit-words li{display:flex;flex-direction:column;gap:.4cqi;padding-top:1cqi;border-top:2px solid var(--b)}
.aug-fit-words b{font-size:1.05cqi;font-weight:600;letter-spacing:-.02em}
.aug-fit-words span{font-size:.86cqi;line-height:1.45;color:#6f7278;letter-spacing:-.01em}

/* and much more: on the night, the card arc of the app's depth cards */
.aug-more-s{padding:7.4cqi 5.8cqi 4cqi;background:#05080c;color:var(--white)}
.aug-more-s .aug-h2 span{color:#8fa4aa}
.aug-more-arc{margin-top:2cqi;display:flex;justify-content:center}

/* how it works: three numbered steps on the pale lilac */
.aug-how{margin:7.4cqi 5.8cqi 0;padding:5.4cqi 4.6cqi 5cqi;border-radius:3cqi;background:linear-gradient(160deg,var(--lilac),#ebe5fb)}
/* the words on the left, the layer stack on the right */
.aug-how{display:grid;grid-template-columns:minmax(0,.85fr) minmax(0,1.15fr);grid-template-rows:auto auto 1fr;column-gap:4cqi;align-items:start}
.aug-how>.aug-tag{grid-column:1;justify-self:start}
.aug-how>.aug-h2{grid-column:1}
.aug-how-p{grid-column:1;margin-top:2cqi !important;font-size:1.15cqi;line-height:1.55;letter-spacing:-.012em;color:#5c5a66;max-width:36cqi}
.aug-how-stack{grid-column:2;grid-row:1 / span 3;align-self:center;min-width:0}

/* privacy: back on the night */
.aug-private{padding:7.4cqi 5.8cqi 0}
.aug-private-p{margin-top:2cqi !important;max-width:56cqi;font-size:1.2cqi;line-height:1.55;letter-spacing:-.012em;color:rgba(243,247,248,.72)}
.aug-private-in{border-radius:3cqi;padding:5.4cqi 4.6cqi 4.4cqi;color:var(--white);
  background:radial-gradient(70% 90% at 85% 0%,#0b3440 0%,#06202a 45%,#020d12 100%)}
.aug-private .aug-h2 span{color:#8fa4aa}
.aug-locks{margin-top:3.6cqi !important;display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:3.6cqi 3cqi}
.aug-private-more{margin-top:3.6cqi;display:inline-flex;align-items:center;gap:.8cqi;height:3.1cqi;padding:0 1.4cqi;border-radius:1.55cqi;
  background:rgba(255,255,255,.1);box-shadow:inset 0 0 0 1px rgba(255,255,255,.22);color:var(--white);text-decoration:none;font-size:.96cqi;font-weight:500;
  transition:background-color .2s,transform .25s cubic-bezier(.3,1.4,.5,1)}
.aug-private-more:hover{background:rgba(255,255,255,.16)}
.aug-private-more:active{transform:scale(.96)}
.aug-private-more:focus-visible{outline:2px solid var(--white);outline-offset:3px}
.aug-private-more svg{width:1cqi;height:1cqi}
.aug-locks li{display:flex;flex-direction:column;gap:.8cqi}
.aug-lock{width:3.4cqi;height:3.4cqi;border-radius:1cqi;display:grid;place-items:center;background:rgba(167,146,239,.16);color:#c4b6f6;margin-bottom:.6cqi}
.aug-lock svg{width:1.7cqi;height:1.7cqi}
.aug-locks b{font-size:1.2cqi;font-weight:500;letter-spacing:-.03em;line-height:1.2}
.aug-locks li>span:last-child{font-size:.94cqi;line-height:1.5;color:rgba(243,247,248,.66);letter-spacing:-.01em}

/* questions */
.aug-faq{padding:7.4cqi 5.8cqi 2cqi;display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1.6fr);column-gap:4cqi;align-items:start}
.aug-faq .aug-tag{grid-column:1;justify-self:start}
.aug-faq .aug-h2{grid-column:1}
.aug-qs{grid-column:2;grid-row:1 / span 2}
.aug-q{border-bottom:1px solid rgba(19,19,22,.12)}
.aug-q-h{width:100%;text-align:left;list-style:none;cursor:pointer;display:flex;justify-content:space-between;align-items:center;gap:2cqi;padding:1.6cqi 0;font-size:1.36cqi;font-weight:500;letter-spacing:-.03em}
.aug-q-h:focus-visible{outline:2px solid var(--amber);outline-offset:2px;border-radius:4px}
.aug-q-h i{flex:none;position:relative;width:1.4cqi;height:1.4cqi}
.aug-q-h i::before,.aug-q-h i::after{content:"";position:absolute;left:0;right:0;top:50%;height:1.5px;margin-top:-.75px;background:currentColor;border-radius:2px;transition:transform .35s cubic-bezier(.3,1.3,.4,1)}
.aug-q-h i::after{transform:rotate(90deg)}
.aug-q[data-open="true"] .aug-q-h i::after{transform:rotate(0deg)}
/* the answer opens and closes by its real height (a grid row from 0fr to 1fr), its words easing in a beat behind */
.aug-q-b{display:grid;grid-template-rows:0fr;transition:grid-template-rows .42s cubic-bezier(.4,0,.2,1)}
.aug-q[data-open="true"] .aug-q-b{grid-template-rows:1fr;transition:grid-template-rows .5s cubic-bezier(.3,1,.4,1)}
.aug-q-b>div{overflow:hidden;min-height:0}
.aug-q-b p{opacity:0;transform:translateY(-.5cqi);transition:opacity .2s ease,transform .3s ease}
.aug-q[data-open="true"] .aug-q-b p{opacity:1;transform:none;transition:opacity .35s ease .1s,transform .5s cubic-bezier(.3,1.2,.4,1) .08s}
.aug-q p{padding:0 4cqi 1.8cqi 0;font-size:1cqi;line-height:1.6;color:#5c5a66;letter-spacing:-.01em;max-width:46cqi}

/* the end */
/* the end is a scene again: the splash's night, near dawn, so the page closes where the app opens */
.aug-end{position:relative;isolation:isolate;overflow:hidden;padding:6cqi 5.8cqi 0;height:46cqi;text-align:center;color:var(--white);
  background:var(--night);border-radius:2.6cqi 2.6cqi 0 0;margin-top:4cqi}
.aug-end-sky{position:absolute;inset:0;z-index:-1}
.aug-end::before{content:"";position:absolute;inset:0;z-index:-1;pointer-events:none;
  background:linear-gradient(180deg,rgba(2,12,18,.5) 0%,rgba(2,12,18,.18) 40%,rgba(2,12,18,0) 60%)}
.aug-end .aug-btn-a{background:var(--white) !important;color:var(--ink) !important}
.aug-end .aug-btn-a i{background:var(--ink);color:#fff}
.aug-end-h{font-size:4.9cqi;font-weight:500;letter-spacing:-.066em;line-height:.96}
.aug-end-h span{display:block;color:#8fa4aa}
.aug-end-h b{font-weight:500;display:block}
.aug-end-c{margin-top:2.6cqi;display:inline-flex;align-items:center;gap:1.6cqi;font-size:1.02cqi;font-weight:500;letter-spacing:-.01em}
/* on a computer: the App Store link as a QR code beside the button, never under 96 px so a phone can read it; the
   section grows by the tile's height and the footer moves down with it */
.aug-qr{display:inline-flex;align-items:center;gap:1.1cqi;text-align:left;line-height:1.3}
.aug-qr small{display:block;margin-top:.25cqi;font-size:.82cqi;opacity:.62}
.aug-qr-tile{flex:none;width:max(6.4cqi,96px);height:max(6.4cqi,96px);border-radius:max(.7cqi,10px);overflow:hidden;background:#fff;box-shadow:0 .4cqi 1.4cqi rgba(0,0,0,.28)}
.aug-qr-code{display:block;width:100%;height:100%}
.aug-end-qr{height:calc(42.5cqi + max(6.4cqi,96px))}
.aug-end-qr .aug-footer{top:calc(20.1cqi + max(6.4cqi,96px))}
.aug-footer{position:absolute;left:5.8cqi;right:5.8cqi;top:23.6cqi;display:grid;grid-template-columns:1fr auto 1fr;align-items:center;padding-top:1.3cqi;border-top:1px solid rgba(243,247,248,.18);font-size:.86cqi;font-weight:500;color:rgba(243,247,248,.62);text-align:left;z-index:1}
.aug-footer-l{justify-self:end;display:flex;gap:1.8cqi;color:var(--white)}
.aug-footer-l a{color:inherit;text-decoration:none}
.aug-footer-l a:hover,.aug-footer-l button:hover{opacity:.8}
.aug-end-w{position:absolute;left:0;right:0;bottom:-5.1cqi;display:flex;justify-content:center;pointer-events:none}
.aug-end-w span{position:relative;font-weight:600;font-size:19.85cqi;line-height:.8;letter-spacing:-.005em;white-space:nowrap;
  background:linear-gradient(100deg,rgba(243,247,248,.9) 0%,rgba(243,247,248,.9) 40%,#ffd9b0 48%,#ff8a1e 50%,#a792ef 53%,rgba(243,247,248,.9) 60%,rgba(243,247,248,.9) 100%) no-repeat;background-size:320% 100%;background-position:100% 0;
  -webkit-background-clip:text;background-clip:text;-webkit-text-fill-color:transparent;color:transparent}
.aug-end-w.aug-in span{animation:aug-glint 5.2s cubic-bezier(.4,0,.2,1) 0.5s infinite}
@keyframes aug-glint{0%{background-position:100% 0}55%,100%{background-position:0% 0}}

/* ------------------------------------------------ phone */
@container (max-width:640px){
  .aug-nav{padding:5cqi 5cqi 0}
  .aug-brand{gap:2.6cqi}
  .aug-clay{font-size:9.4cqi}
  .aug-eyes{width:10cqi;margin-top:-.6cqi}
  .aug-links,.aug-zone,.aug-right{display:none}
  .aug-nav .aug-menu{display:inline-flex}
  .aug-menu{height:8cqi;padding:0 3.2cqi !important;border-radius:1.8cqi;gap:1.8cqi;font-size:2.5cqi}
  .aug-menu span{gap:.9cqi}
  .aug-menu i{width:3.4cqi}
  /* on a phone the head rises into the words: keep the headline and the buttons in front of it */
  .aug-left{left:5cqi;right:5cqi;top:19cqi;z-index:4}
  .aug-kicker{font-size:3.5cqi;padding-left:2.2cqi}
  .aug-h{margin-top:5cqi !important;font-size:13.2cqi;line-height:.9}
  .aug-h span{background-size:92cqi 100%}
  .aug-proof{margin-top:5.5cqi !important;gap:2.6cqi;font-size:3.5cqi}
  .aug-cta{margin-top:7cqi;gap:1.6cqi}
  .aug-btn{height:11.5cqi;border-radius:5.75cqi;font-size:3.6cqi}
  .aug-btn-a{padding:0 1.25cqi 0 4.4cqi !important;gap:3cqi}
  .aug-btn-a i{width:9cqi;height:9cqi}
  .aug-btn-a svg{width:3.5cqi;height:3.5cqi}
  .aug-btn-b{padding:0 4.6cqi !important}
  .aug-fig{height:auto;width:168cqi;max-height:60%}
  .aug-streak{height:1.5cqi}
  .aug-word{display:none}
  /* it ends short of the sound button, which keeps its place in the bottom-right corner (SoundToggle.tsx), centred on it */
  .aug-foot{left:4cqi;right:calc(max(16px,env(safe-area-inset-right)) + 52px);bottom:calc(max(16px,env(safe-area-inset-bottom)) + 22px - 5.5cqi);height:11cqi;border-radius:5.5cqi;padding:0 4cqi;font-size:3.1cqi;grid-template-columns:1fr auto;column-gap:2cqi}
  .aug-foot{--aug-end:rgba(30,31,36,.34)}
  .aug-foot span{gap:1.6cqi}
  .aug-foot span:nth-child(odd){color:#fff}
  .aug-foot span::before{width:.9cqi;height:.9cqi}
  .aug-foot span:nth-child(2){justify-self:end}
  .aug-foot span:nth-child(3){display:none}

  .aug-sheet{border-radius:7cqi 7cqi 0 0}
  .aug-armed .aug-rv:not(.aug-in){transform:translateY(6cqi)}
  .aug-tag .tpt-tag{font-size:3cqi}
  .aug-about{height:auto;padding:0 6cqi 10cqi}
  .aug-globe{left:auto;right:-34cqi;top:-6cqi;width:104cqi}
  .aug-tag-a{position:relative;left:auto;top:auto;margin-top:12cqi}
  .aug-hub{position:relative;left:auto;top:auto;margin-top:30cqi !important;gap:3cqi;font-size:3.2cqi}
  .aug-hub svg{width:7cqi;height:7cqi}
  .aug-hub span{padding-left:3cqi}
  .aug-say{position:relative;left:auto;right:auto;top:auto;margin-top:12cqi}
  .aug-state{font-size:7.4cqi;line-height:1.14;text-indent:0}
  .aug-find{margin-top:10cqi !important;padding-bottom:4cqi;font-size:3.3cqi}
  .aug-social{margin-top:4.5cqi;gap:2.6cqi}
  .aug-social button{width:10.5cqi;height:10.5cqi}
  .aug-social svg{width:4cqi;height:4cqi}
  .aug-social .aug-more{height:11cqi;padding:0 4.6cqi !important;border-radius:5.5cqi;gap:3cqi;font-size:3.5cqi}
  .aug-more svg{width:3.6cqi !important;height:3.6cqi !important}
  .aug-pills{flex-wrap:wrap;height:auto;padding:2cqi 5cqi 0}
  .aug-pill{flex:0 0 50%;height:27cqi;border-radius:13.5cqi;font-size:8.4cqi}
  .aug-pill:hover{flex-grow:0}
  .aug-long{width:18cqi}
  .aug-works{padding:20cqi 5cqi 12cqi;align-items:flex-start}
  .aug-h2{margin-top:4cqi !important;font-size:11.5cqi}
  .aug-case{margin-top:8cqi;height:138cqi;border-radius:8cqi}
  .aug-case-f{left:7cqi;top:17cqi}
  .aug-case-fig{font-size:25cqi}
  .aug-case-note{margin-top:2.6cqi;padding-left:1.2cqi;font-size:3.4cqi}
  .aug-case-n{left:7cqi;top:7cqi;font-size:3.1cqi}
  .aug-case-p{right:7cqi;top:8cqi;gap:1.2cqi}
  .aug-case-p i{width:4.5cqi}
  .aug-case-p i.aug-on{width:9cqi}
  .aug-case-m{left:auto;right:9cqi;top:48%;translate:0 -50%;width:24cqi;height:24cqi}
  .aug-case-go{left:auto;right:7cqi;top:auto;bottom:7cqi;translate:none;width:15cqi;height:15cqi}
  .aug-case-go svg{width:4.4cqi;height:4.4cqi}
  .aug-case-b{left:7cqi;right:7cqi;bottom:7cqi;flex-direction:column;align-items:flex-start;gap:6cqi;padding-right:18cqi}
  .aug-case-h{font-size:9cqi}
  .aug-case-l{margin-top:3.6cqi;max-width:none;font-size:3.5cqi}
  .aug-case-t{flex-wrap:wrap;gap:1.8cqi}
  .aug-case-t li{height:8cqi;padding:0 3.4cqi;border-radius:4cqi;font-size:3.1cqi}
  .aug-end{padding:20cqi 6cqi 0;height:150cqi;text-align:left;border-radius:8cqi 8cqi 0 0;margin-top:10cqi}
  .aug-end-h{font-size:12.4cqi}
  .aug-end-c{margin-top:9cqi;flex-direction:column;align-items:flex-start;gap:5cqi;font-size:3.6cqi}
  .aug-end-qr .aug-footer{top:98cqi}
  .aug-qr{display:none}
  .aug-only{margin-top:4cqi;font-size:3.4cqi}
  .aug-footer{left:6cqi;right:6cqi;top:98cqi;grid-template-columns:1fr;gap:2cqi;padding-top:4cqi;font-size:3.2cqi}
  .aug-footer-l{justify-self:start;gap:5cqi;margin-top:1cqi}
  .aug-end-w{bottom:-3cqi}
  .aug-end-w span{font-size:19.85cqi}

  .aug-menu-list{right:5cqi;min-width:60cqi;padding:2cqi;border-radius:5cqi}
  .aug-menu-list button{padding:3cqi 3.4cqi !important;border-radius:3cqi;font-size:4cqi}
  .aug-menu-list .aug-menu-cta svg{width:4cqi;height:4cqi}
  .aug-phone svg{width:3.8cqi;height:3.8cqi}
  .aug-inside{padding:20cqi 0 4cqi}
  .aug-inside-h{padding:0 5cqi}
  .aug-inside-keys{display:none}
  .aug-shelf{margin-top:8cqi;column-gap:4cqi;padding:0 5cqi 6cqi;scroll-padding:0 5cqi}
  .aug-src{flex-basis:62cqi;gap:4cqi}
  .aug-src-tile{border-radius:7cqi}
  .aug-src-via{left:4cqi;top:4cqi;padding:1.2cqi 2.4cqi;border-radius:5cqi;font-size:3cqi}
  .aug-src b{font-size:4.2cqi}
  .aug-src figcaption span{font-size:3.5cqi}
  .aug-kin{margin-top:12cqi}
  .aug-wear{margin:6cqi 5cqi 0;gap:3cqi}
  .aug-wear p{font-size:3.4cqi}
  .aug-wear ul{gap:1.8cqi}
  .aug-wear li{height:8cqi;padding:0 3.2cqi;border-radius:4cqi;font-size:3.2cqi}
  .aug-fit{padding:10cqi 4cqi}
  .aug-fit-in{border-radius:7cqi;padding:8cqi 5cqi 6cqi}
  .aug-fit .aug-h2{font-size:8.6cqi}
  .aug-fit-h{flex-direction:column;align-items:flex-start;gap:4cqi}
  .aug-fit-mode{flex-direction:row;align-items:center;text-align:left;gap:3cqi}
  .aug-fit-mode p{font-size:3.2cqi}
  .aug-fit-bar{padding:1cqi;border-radius:6cqi}
  .aug-fit-bar i{padding:1.6cqi 3.4cqi;border-radius:5cqi;font-size:3.1cqi}
  .aug-fit-food{grid-template-columns:1fr;gap:6cqi;margin-top:6cqi}
  .aug-fit-room{aspect-ratio:1/.9;border-radius:6cqi}
  .aug-fit-plates{right:3%;top:16%;width:52%}
  .aug-fit-for{left:4.5cqi;top:4.5cqi;padding:1.2cqi 2.6cqi;border-radius:5cqi;font-size:2.9cqi}
  .aug-fit-plan{left:4.5cqi;width:44%;bottom:14cqi;gap:1.2cqi}
  .aug-fit-t{font-size:5.6cqi}
  .aug-fit-pl{font-size:3cqi}
  .aug-fit-sw{left:4.5cqi;bottom:5cqi;gap:2.6cqi}
  .aug-fit-sw button{width:5.6cqi;height:5.6cqi;box-shadow:0 0 0 .5cqi rgba(255,255,255,.5)}
  .aug-fit-sw button[aria-pressed="true"]{box-shadow:0 0 0 .8cqi #fff}
  .aug-fit-k{font-size:3.1cqi}
  .aug-fit-h3{margin-top:1.6cqi !important;font-size:6cqi}
  .aug-fit-p{margin-top:2.6cqi !important;font-size:3.6cqi;max-width:none}
  .aug-fit-l{margin-top:4cqi !important;gap:3.4cqi 4cqi}
  .aug-fit-l li{gap:.8cqi;padding-top:2.4cqi}
  .aug-fit-l b{font-size:3.6cqi}
  .aug-fit-l li>span{font-size:3.1cqi}
  .aug-fit-words{margin-top:7cqi;grid-template-columns:repeat(2,minmax(0,1fr));gap:5cqi 4cqi}
  .aug-fit-words li{gap:1cqi;padding-top:2.6cqi}
  .aug-fit-words b{font-size:3.6cqi}
  .aug-fit-words span{font-size:3.1cqi}
  .aug-more-s{padding:20cqi 5cqi 6cqi}
  .aug-more-arc{margin-top:6cqi}
  .aug-care{padding:20cqi 5cqi 8cqi;grid-template-columns:1fr;gap:10cqi}
  .aug-care-p{margin-top:5cqi !important;font-size:4cqi;max-width:none}
  .aug-care-l{margin-top:8cqi !important;grid-template-columns:1fr;gap:6cqi;max-width:none}
  .aug-care-l li{gap:1.6cqi;padding-top:4cqi}
  .aug-care-l b{font-size:4.4cqi}
  .aug-care-l li>span{font-size:3.6cqi}
  .aug-care-box{margin-left:0;grid-row:2}
  .aug-care-t{grid-column:1}
  .aug-care .tkb-root{--tkb-k:.8 !important}
  .aug-hp{padding:12cqi 5cqi 16cqi}
  .aug-hp-grid{grid-template-columns:1fr;gap:10cqi;margin-top:9cqi}
  .aug-hp-demo{gap:3cqi}
  .aug-hp-score,.aug-hp-link{border-radius:6cqi;padding:6cqi}
  .aug-hp-score{column-gap:5cqi;row-gap:2.4cqi}
  .aug-hp-k,.aug-hp-top{font-size:3.2cqi}
  .aug-hp-score b{font-size:16cqi}
  .aug-hp-score b i{font-size:3.6cqi}
  .aug-hp-s{font-size:3.4cqi}
  .aug-hp-rail .bdr{zoom:.82}
  .aug-hp-link{gap:2.6cqi}
  .aug-hp-top em{padding:1cqi 2.4cqi;border-radius:5cqi}
  .aug-hp-link>b{font-size:4.8cqi}
  .aug-hp-link>p,.aug-hp-care p{font-size:3.5cqi}
  .aug-hp-care{padding:4cqi;border-radius:4cqi}
  .aug-hp-care span{font-size:3.1cqi}
  .aug-hp-deck{height:660px}
  .aug-how{margin:16cqi 5cqi 0;padding:12cqi 7cqi 10cqi;border-radius:8cqi}
  .aug-how{display:block}
  .aug-how-p{margin-top:5cqi !important;font-size:3.9cqi;max-width:none}
  /* on a phone the stack stands over its list, at its own size */
  .aug-how-stack{margin-top:2cqi}
  .aug-how-stack .lys-root{grid-template-columns:1fr;height:auto;gap:4cqi}
  .aug-how-stack .lys-stack{height:236px}
  .aug-how-stack .lys-list{height:216px}
  .aug-private{padding:20cqi 5cqi 0}
  .aug-private-in{border-radius:8cqi;padding:12cqi 7cqi}
  .aug-private-p{margin-top:5cqi !important;max-width:none;font-size:3.8cqi}
  .aug-locks{grid-template-columns:1fr;gap:8cqi;margin-top:9cqi !important}
  .aug-private-more{margin-top:9cqi;height:11cqi;padding:0 5cqi;border-radius:5.5cqi;gap:3cqi;font-size:3.6cqi}
  .aug-private-more svg{width:3.6cqi;height:3.6cqi}
  .aug-locks li{gap:2.4cqi}
  .aug-lock{width:11cqi;height:11cqi;border-radius:3.2cqi;margin-bottom:1.6cqi}
  .aug-lock svg{width:5.6cqi;height:5.6cqi}
  .aug-locks b{font-size:4.8cqi}
  .aug-locks li>span:last-child{font-size:3.6cqi}
  .aug-faq{padding:20cqi 5cqi 6cqi;display:block}
  .aug-faq .aug-h2{margin-bottom:6cqi}
  .aug-q-h{padding:5cqi 0 !important;font-size:4.6cqi;gap:5cqi}
  .aug-q-h i{width:4.4cqi;height:4.4cqi}
  .aug-q p{padding:0 0 5cqi;font-size:3.8cqi;max-width:none}
}

@container (max-width:900px){
  .aug-mind-media::after{background:linear-gradient(180deg,rgba(46,21,6,.9) 0%,rgba(74,34,10,.78) 50%,rgba(46,21,6,.9) 100%)}
  .aug-mind-in{grid-template-columns:1fr;gap:24px;padding:48px 5cqi 32px}
  .aug-mind-feel{width:100%}
}
@container (max-width:520px){
  .aug-mind-btn{height:52px;padding:0 22px !important;font-size:15.5px}
}

@media (prefers-reduced-motion:reduce){
  .aug-mind .aug-rv,.aug-kw>span,.aug-mind-chips button,.aug-mind-btn{transition:none !important}
  .aug-mind-new{animation:none}
  .aug-mind-media img{transform:none !important}
  .aug-hero{--k:1;--lit:1;--fl:.72}
  .aug-rv,.aug-stack>span,.aug-pill,.aug-case-m svg,.aug-bar i,.aug-btn,.aug-btn-a i{transition:none}
  .aug-long,.aug-case-t li,.aug-end-w.aug-in span,.aug-pill-3:hover .aug-long svg,.aug-case::before{animation:none}
  .aug-q-h i::before,.aug-q-h i::after,.aug-inside-keys button,.aug-q-b,.aug-q-b p,.aug-menu-list,.aug-menu-list>button{transition:none !important}
  .aug-fit-bg,.aug-fit-plates img,.aug-fit-sw button{transition:none !important}
}
`;
