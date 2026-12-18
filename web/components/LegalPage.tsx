import Link from "next/link";
import ClayWord from "./ClayWord";

/* The app's own legal documents (Views/Profile/LegalView.swift), word for word, so the site and the app never
   disagree. Change them there and here together. */
export const UPDATED = "17 November 2026";
export type Doc = { slug: string; title: string; lead: string; sections: [string, string][] };

export const DOCS: Doc[] = [
  {
    slug: "privacy",
    title: "Privacy Policy",
    lead: "Your health records are kept on your iPhone and in your Veya Health account, encrypted. Here's what Veya Health keeps, where, and what you control.",
    sections: [
      ["What we keep", "Your symptom notes, lab reports, prescriptions, medicines and dose logs, goals, challenges and workout plans, food and weight logs, and the profile details you enter (name, date of birth, height, weight, blood group)."],
      ["Where it's kept", "On your iPhone, in Veya Health's own storage, and on Veya Health's servers so your account can be restored on a new iPhone. Records and scanned pages are encrypted before they're stored on our servers. The servers can read them, to read your scans and answer Care+ questions; it isn't end-to-end encryption."],
      ["Care+ and Apple Intelligence", "With Apple Intelligence, Care+ writes answers and suggestions on your iPhone. Without it, your question and a summary of your Health Profile go to Veya Health's servers, which write the answer with an AI model (Anthropic's Claude). Veya Health's servers don't keep the conversation. Scans are read the same way when your iPhone can't read them itself. Veya Health doesn't use your records to train models."],
      ["Daily Metrics", "When you connect Apple Health, Veya Health reads sleep, steps, heart rate (resting and through the day), workouts and the other vitals your iPhone and watch record, with your permission. These readings stay on your iPhone and aren't sent to our servers. You can turn this off in Settings at any time."],
      ["My Fitness", "Food and weigh-ins you log are kept like your other records. A barcode you scan is looked up on Open Food Facts; only the number is sent. A meal photo is read on your iPhone first; if it needs more, it goes to Veya Health's servers, is read with Anthropic's Claude and isn't kept. With Apple Health turned on in My Fitness, Veya Health saves your food and weigh-ins there and reads food and weigh-ins from your other apps. You can turn it off at any time."],
      ["Notifications", "Reminders for medicines and challenges are scheduled on your iPhone. You can turn them off per medicine, or for the whole app in Settings."],
      ["Your choices", "You can edit or delete any record, and delete all your data from Profile › Delete all my data, here and on our servers. Delete account removes your account and everything in it from our servers. Deleting the app only removes this iPhone's copy."],
      ["Children", "Veya Health is meant for adults. It isn't designed for children under 16."],
      ["Changes", "If this policy changes, we'll show the new version in the app with its date."],
    ],
  },
  {
    slug: "terms",
    title: "Terms of Service",
    lead: "The rules for using Veya Health, in plain words.",
    sections: [
      ["Using Veya Health", "Veya Health is a personal health tracker. You're responsible for the information you enter and for keeping your iPhone secure."],
      ["Not medical care", "Veya Health, its insights and Care+ give general information. They are not a diagnosis, treatment or medical advice. See the Medical Disclaimer."],
      ["Your content", "Your records belong to you. You give Veya Health permission to store and process them on your device and on Veya Health's servers to provide the app's features."],
      ["Fair use", "Don't misuse the app, try to break it, or use it for anyone else's records without their permission."],
      ["Availability", "Features such as Care+ depend on your device and iOS version and may not be available everywhere."],
      ["Liability", "Veya Health is provided as is. To the extent the law allows, we aren't liable for decisions made from information in the app."],
      ["Changes", "We may update these terms. If we do, the new version will be shown in the app with its date."],
    ],
  },
  {
    slug: "disclaimer",
    title: "Medical Disclaimer",
    lead: "Veya Health and Care+ help you keep track. They don't replace your doctor.",
    sections: [
      ["Not a doctor", "Care+ answers, health scores, connections, trends, suggested goals and the health magazine are general information based on your records. They can be wrong or incomplete."],
      ["Your health score", "The score counts how your own records connect. It isn't a diagnosis or a measure of how healthy you are, and a high score doesn't mean nothing needs attention. It's built only from what you've added, so it can't see what isn't in your records."],
      ["When records disagree", "When two of your records point different ways, or nothing in them explains how you feel, Veya Health says so. It can't tell which is right. That's a question for your doctor."],
      ["Medicines", "Veya Health never suggests a medicine, supplement or remedy to take. Never start, stop or change a medicine or dose because of something in Veya Health. Ask your doctor or pharmacist."],
      ["Exercise", "Workout plans are general. Check with your doctor before starting a new exercise plan, especially with a health condition, and stop if anything hurts or you feel unwell."],
      ["Food and calories", "Calories and nutrients are estimates, from USDA data, standard recipes, product labels or photos. Targets are general. If you have a condition such as diabetes, kidney disease or an eating disorder, agree your targets with your doctor or dietitian."],
      ["Emergencies", "If you have chest pain, trouble breathing, fainting, confusion or any other urgent symptom, call your local emergency number right away."],
      ["Sample data", "Until you connect Apple Health, Daily Metrics shows sample numbers for sleep, steps and heart rate. They're labelled as samples everywhere they appear, aren't yours, and never count towards your score, checks or doctor reports."],
    ],
  },
  {
    slug: "help",
    title: "Help & Support",
    lead: "Answers to common questions, and how to reach us.",
    sections: [
      ["Adding a report or prescription", "Open Lab Reports or Prescriptions from Home and tap Upload. Scan it, or pick a photo or file. Care+ reads it on your iPhone, or on Veya Health's servers when your iPhone can't."],
      ["Asking Care+", "Tap Ask Care+ on My Health, or Ask Care+ on any insight. Care+ answers with your whole Health Profile and shows which records it used."],
      ["Connecting a watch or ring", "Veya Health reads what's in Apple Health. Turn on Apple Health syncing in your watch's or ring's own app (Apple Watch does this by itself; Fitbit and Pixel Watch through the Google Health app; Garmin, Oura, Whoop and others in their own apps), then connect Apple Health in Veya Health."],
      ["Medicine reminders", "Add a medicine in Medicines Reminder Logging and turn reminders on. Allow notifications when asked."],
      ["Your workout plan", "Turn on My Fitness in Profile, switch My Health to My Fitness, and open Personal Workout Plans. Tap Build my plan; use Adjust to change your answers or delete the plan."],
      ["Logging food", "In My Fitness, open Food and Calories and tap + on a meal. Search for it, scan a barcode, snap your plate or add the calories yourself."],
      ["Deleting data", "Long-press most cards to delete them, or use Profile › Delete all my data to start fresh."],
      ["Still stuck?", "Tell us what happened from the App Store page, and include your iOS version."],
    ],
  },
];

export function LegalPage({ slug }: { slug: string }) {
  const doc = DOCS.find((d) => d.slug === slug) ?? DOCS[0];
  return (
    <main className="pp">
      <style>{css}</style>
      <header className="pp-top">
        <Link href="/" className="pp-home" aria-label="Veya Health, home">
          <ClayWord className="pp-word" />
        </Link>
        <Link href="/" className="pp-back">
          <svg viewBox="0 0 16 16" aria-hidden="true"><path d="M10 3.5 5.5 8l4.5 4.5" /></svg>
          Back to the site
        </Link>
      </header>
      <nav className="pp-tabs" aria-label="Legal">
        {DOCS.map((d) => (
          <Link key={d.slug} href={`/legal/${d.slug}`} className={d.slug === doc.slug ? "pp-on" : undefined} aria-current={d.slug === doc.slug ? "page" : undefined}>
            {d.title}
          </Link>
        ))}
      </nav>
      <article className="pp-doc">
        <p className="pp-k">Updated {UPDATED}</p>
        <h1>{doc.title}</h1>
        <p className="pp-lead">{doc.lead}</p>
        <ol>
          {doc.sections.map(([h, b], i) => (
            <li key={h}>
              <span className="pp-n">{i + 1}</span>
              <div>
                <h2>{h}</h2>
                <p>{b}</p>
              </div>
            </li>
          ))}
        </ol>
        <p className="pp-foot">Veya Health is not a medical device. In an emergency, call your local emergency number.</p>
      </article>
    </main>
  );
}

const css = `
.pp{min-height:100svh;background:radial-gradient(70% 50% at 80% 0%,#0b3440 0%,#06202a 40%,#04161d 100%);color:#f3f7f8;padding:28px 24px 80px;
  font-family:var(--font-sans),ui-sans-serif,system-ui,sans-serif;-webkit-font-smoothing:antialiased}
.pp-top,.pp-tabs,.pp-doc{max-width:760px;margin-left:auto;margin-right:auto}
.pp-top{display:flex;align-items:center;justify-content:space-between;gap:16px}
.pp-home{display:inline-block;text-decoration:none;color:inherit}
.pp-word{font-size:34px}
.pp-back{display:inline-flex;align-items:center;gap:8px;height:40px;padding:0 16px;border-radius:20px;color:#f3f7f8;text-decoration:none;font-size:14px;font-weight:500;
  background:rgba(255,255,255,.1);box-shadow:inset 0 0 0 1px rgba(255,255,255,.2)}
.pp-back:hover{background:rgba(255,255,255,.16)}
.pp-back svg{width:14px;height:14px;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
.pp a:focus-visible{outline:2px solid #f3f7f8;outline-offset:3px;border-radius:20px}
.pp-tabs{margin-top:40px;display:flex;flex-wrap:wrap;gap:8px}
.pp-tabs a{height:36px;padding:0 14px;border-radius:18px;display:inline-flex;align-items:center;font-size:14px;font-weight:500;color:rgba(243,247,248,.72);text-decoration:none;
  box-shadow:inset 0 0 0 1px rgba(255,255,255,.16);transition:background-color .2s,color .2s}
.pp-tabs a:hover{background:rgba(255,255,255,.08);color:#f3f7f8}
.pp-tabs a.pp-on{background:#c4b6f6;color:#0b0d12;box-shadow:none}
.pp-doc{margin-top:48px}
.pp-k{margin:0;font-size:13px;font-weight:500;letter-spacing:.04em;text-transform:uppercase;color:#c4b6f6}
.pp h1{margin:14px 0 0;font-size:clamp(44px,7vw,72px);font-weight:500;letter-spacing:-.05em;line-height:.95}
.pp-lead{margin:24px 0 0;font-size:19px;line-height:1.55;color:rgba(243,247,248,.78);max-width:620px}
.pp ol{list-style:none;margin:48px 0 0;padding:0;display:flex;flex-direction:column}
.pp li{display:grid;grid-template-columns:44px 1fr;gap:12px;padding:26px 0;border-top:1px solid rgba(255,255,255,.12)}
.pp-n{width:30px;height:30px;border-radius:50%;display:grid;place-items:center;font-size:13px;font-weight:600;color:#0b0d12;background:#c4b6f6;font-variant-numeric:tabular-nums}
.pp h2{margin:3px 0 0;font-size:21px;font-weight:600;letter-spacing:-.02em}
.pp li p{margin:10px 0 0;font-size:16px;line-height:1.65;color:rgba(243,247,248,.72)}
.pp-foot{margin:40px 0 0;padding-top:24px;border-top:1px solid rgba(255,255,255,.12);font-size:14px;line-height:1.6;color:rgba(243,247,248,.55)}
@media (max-width:640px){.pp-word{font-size:26px}.pp-tabs{margin-top:28px}.pp-doc{margin-top:36px}.pp-lead{font-size:17px}.pp li{grid-template-columns:38px 1fr}}
`;
