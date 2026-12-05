# Handoff: 3D exercise demos for Veya Health

Written 5 Dec 2026, at the end of the session that built the pilot. Read it end to end before you touch anything.

## The goal

The person saw AHEAD's exercise demos (a dark card with a grey, muscle-sculpted figure doing the lift on its
equipment, the target muscle tinted red, the movement looping, "How to" steps under it) and wants the same kind of
quality for **Personal Workout Plans** in Veya Health.

Their terms, in their words: *"everything u need to only do, i am not filming myself, these exercises are standard so
you gotta do that"*. So: no filming, no buying assets, no asking them to run anything. Claude makes everything.
They also asked earlier whether connecting Blender would help; it isn't needed (see Environment).

## Where it stands

- **A pilot is done and was sent for review:** Biceps Curl (Cable). Preview video sent to the person as
  `Biceps curl cable preview.mp4` (the loop composited on a brown background like My Fitness).
- **They have not yet approved the look.** The last message asked them whether the look works or what to change
  (colour, camera angle, a female figure option, the whole machine in frame). **Wait for their answer before
  rendering the library.** If they come back with changes, do those on the pilot first.
- The app side is written and builds, but **nothing shows yet**: the pilot exercise isn't one the plans use, and no
  button opens the card yet.

## Files

In the repo (`/Users/sidhxntt/Desktop/Code/Products/VeyaStudio/VeyaWell`, mounted for device_bash at
`$HOME/mnt/VeyaWell`):

| File | What it is |
|---|---|
| `client/Sources/VeyaHealth/Design/ExerciseDemo.swift` | `ExerciseDemos` (the catalogue: exercise name → file, muscles, How-to steps), `ExerciseDemoPlayer` (plays the WebP loop), `ExerciseFrames` (decodes one frame at a time), `ExerciseDemoSheet` (the card). |
| `client/Sources/VeyaHealth/Resources/Exercises/biceps-curl-cable.webp` | The pilot loop: 450 × 600, 67 frames, 24 fps, animated WebP with alpha, ~2.9 MB. |
| `client/scripts/exercises/build_figure.py` | Builds the figure (`figure.blend`). |
| `client/scripts/exercises/look.py` | The house look: materials, lights, camera, render settings. |
| `client/scripts/exercises/rigkit.py` | Posing helpers (aim, twist, rotate about, curl fingers). |
| `client/scripts/exercises/curl.py` | The pilot exercise: highlight, equipment, motion, render. The template for every other exercise. |
| `DESIGN.md` | Has an "Exercise demos" entry (under My Health's cards). Update it as the library grows. |

Copies of all of these are in `/mnt/user-data/outputs/veyawell/` (same relative paths).

**The scripts hold absolute paths of the cloud workspace** (`/home/claude/work`, `/home/claude/mh`,
`/home/claude/mhrepo`). That workspace doesn't carry over to a new session: rebuild it as below and the paths work
again, or change them.

## Environment (how to rebuild the workspace)

Everything runs in Claude's cloud container, not on the person's Mac.

1. Blender as a Python module: `pip install --break-system-packages bpy` (gave bpy 5.3.0, Python 3.13). Rendering is
   Cycles on CPU (2 cores). EEVEE needs a GPU; don't use it.
2. MakeHuman assets, CC0 (free for commercial use; the repo's LICENSE.md, section C, says the base mesh, targets,
   skeleton and weights are CC0). GitHub is on the network allowlist; makehumancommunity.org and blender.org are not.
   ```bash
   mkdir -p /home/claude/mh && cd /home/claude/mh
   for p in makehuman/data/3dobjs/base.obj makehuman/data/rigs/default.mhskel makehuman/data/rigs/default_weights.mhw LICENSE.md; do
     curl -sL -o $(basename $p) https://raw.githubusercontent.com/makehumancommunity/makehuman/master/$p; done
   cd /home/claude && git clone --depth 1 --filter=blob:none --sparse https://github.com/makehumancommunity/makehuman.git mhrepo
   cd mhrepo && git sparse-checkout set makehuman/data/targets/macrodetails makehuman/data/targets/torso makehuman/data/targets/armslegs
   ```
3. Put the four scripts in `/home/claude/work`, then `cd /home/claude/work && python3 build_figure.py` (writes
   `figure.blend`; prints verts 13380, 163 bones).
4. Stills to check a pose: `python3 curl.py --still` (writes `curl_bottom.png`, `curl_top.png`; ~25 s each).
5. The loop: `mkdir -p curl && nohup python3 curl.py > curl.log 2>&1 &` (about 10 s a frame at 540 × 720, 20
   samples; the pilot's 67 frames took ~11 min). A foreground command is cut off at 10 minutes, so render in the
   background and poll `ls curl | wc -l`.
6. Encode:
   ```bash
   ffmpeg -framerate 24 -i curl/f_%03d.png -vf scale=450:600:flags=lanczos -c:v libwebp_anim -lossless 0 -quality 72 -loop 0 -pix_fmt yuva420p biceps-curl-cable.webp
   # preview for the person, on My Fitness's brown:
   ffmpeg -framerate 24 -i curl/f_%03d.png -filter_complex "color=c=0x30201a:s=540x720[bg];[bg][0:v]overlay=shortest=1,format=yuv420p" -c:v libx264 -crf 20 preview.mp4
   ```
   Why WebP: HEVC with alpha can't be encoded on Linux (no VideoToolbox; this ffmpeg's libx265 has no alpha),
   and iOS can't play VP9 alpha. ImageIO reads animated WebP. Lowering quality barely helps the size (q50 was still
   2.5 MB; the alpha is what costs), so cropping to the figure or fewer frames is the lever if size matters.
7. Copy the WebP into the app (`device_commit_files` from `/mnt/user-data/outputs/...` to the repo path), then
   build-check (below).

## How the pipeline works

**The figure (`build_figure.py`).** Reads MakeHuman's `base.obj` (Y-up, decimetres) and applies targets before
building the mesh:
- Macros: the three races at 1/3 each (male, young); `universal-male-young-maxmuscle-averageweight` 0.85 and
  `-averagemuscle-averageweight` 0.15; ideal proportions 1.0; max height 0.25.
- Athlete: torso dorsi 0.7, pectoral 0.6, V-shape 0.55, torso width 0.15; per arm and leg: upper-arm muscle 0.85,
  shoulder muscle 0.75, forearm muscle 0.6, thigh 0.6, calf 0.5, upper-arm width 0.2.

Converts to Blender's Z-up metres as (x, −z, y) × 0.1, so the figure faces −Y and its left is +X. It lifts the
figure so the lowest body vertex sits at z = 0, keeps only the `body` group's faces, and builds the armature from
`default.mhskel`. A joint is the mean of its listed vertices; bones get no roll; bone names are MakeHuman's
(`upperarm01.L`, `lowerarm02.R`, `wrist.L`, `finger2-1.L`, `spine05`, `clavicle.L`, …). It skins with
`default_weights.mhw`, deletes the helper vertices, and adds subdivision level 1. Height ≈ 1.91 m.

**The look (`look.py`).**
- Body: Principled BSDF, roughness 0.58, specular 0.35, subsurface 0.08. The base colour mixes cream
  (0.93, 0.89, 0.83) to accent orange (0.93, 0.36, 0.20) by the mesh attribute `work` (0–1).
- Equipment: `metal()` dark grey metallic, plus "Dark" (0.07) and "Steel" (0.55) variants.
- Stage: a shadow-catcher floor, transparent film, Cycles with denoising.
- View: AgX with "Medium High Contrast" (Standard blew the clay out to white).
- Lights: three area lights, key 120 W, fill 25 W (cool), rim 140 W; world grey at 0.25.
- Camera: aims with `to_track_quat('-Z','Y')`.

**Posing (`rigkit.py`).** Never set local rotations by hand (no bone has a meaningful roll). Pose in armature space:
- `aim(rig, bone, dir)` points a bone along a world direction (the minimal rotation, about its head).
- `twist_to(rig, bone, from_bone, to_bone, want)` spins a bone about its own axis until the vector between two
  later heads points along `want`. Use it for forearm pronation and supination: pinky root → index root.
- `rotate_about(rig, bone, axis, angle, pivot)` is a general rotation.
- `curl_finger(rig, side, n, (a1, a2, a3), lateral, palm)` curls a finger toward the palm.

Call `rest_pose` first each frame, then go from the root out (spine, then clavicle, upper arm, forearm, wrist,
fingers). Each call updates the view layer, so later bones see their parents posed.

**One exercise (`curl.py`, the template).**
1. **Timing:** frame counts for each phase, eased with smoothstep. Up is faster than down, with a pause at the
   bottom. 67 frames at 24 fps for the curl.
2. **Highlight:** the `work` attribute is computed at rest. For the biceps that's the vertices weighted to the
   upper-arm bones, on the arm's front (radial direction −Y in the A-pose), between 15% and 95% of the shoulder to
   elbow, with smooth falloff. Every exercise needs its own region (glutes, quads, lats, delts, pecs, core…).
3. **Equipment:** built from bevelled boxes and cylinders. The cable column: two 2.15 m posts, a base, guide rods,
   12 plates; the top 4 plates, the top plate and the selector rise on a 2:1 pulley. Low and top pulleys. The cable
   is a 4-point poly curve redrawn each frame from the bar's centre to the low pulley, up, over and down to the
   stack.
4. **Props follow the body:** the bar's centre is the midpoint of both grips (each the midpoint of the `finger2-1`
   and `finger5-1` heads), pushed 2.8 cm toward the palm, its axis from right grip to left. The grips are parented
   with `matrix_parent_inverse = Matrix()` and placed along the bar's local Z.
5. **Camera:** right-front three-quarter, `target=(0, -0.36, 1.0)`, `cam_from=(3.1, -1.75, 1.35)`, lens 48,
   540 × 720, 20 samples.

## The app side (Swift)

- `ExerciseDemos.all` is keyed by the exercise's name, lowercased and trimmed, as the plans write it.
- `ExerciseDemoPlayer`:
  - runs a `TimelineView(.animation(minimumInterval: 1/24))` and picks the frame from the clock;
  - decodes one frame at a time with `CGImageSourceCreateImageAtIndex` (never the whole loop in memory);
  - pauses off screen, and shows a still at a third of the way through under Reduce Motion.
- `ExerciseDemoSheet` is the card: the name in `Typography.heading`, a close button, the demo 380 pt tall,
  "Works biceps · forearms" with an orange dot, then a "How to" eyebrow and numbered steps (cream circles with deep
  numerals). It uses `.photoSheet(photoTheme)`.
- **Still to do:** a play or info button on each exercise row in `WorkoutSessionView.section(...)` (and in
  `WorkoutPlanView` if fitting), shown only when `ExerciseDemos.demo(for: exercise.name)` exists, presenting
  `ExerciseDemoSheet` with `.photoSheet`. Remember that a sheet or a nested destination doesn't inherit
  `photoTheme`: pass it with `.environment(\.photoTheme, photoTheme)`.

## Next: the plans' own exercises

From `Models/WorkoutPlan.swift` (`Move(name:pattern:equipment:...)`); `any` means no equipment, `.basic` dumbbells or
bands, `.gym` machines:

- Squat: Bodyweight squat; Box squat to a bench; Goblet squat; Leg press (gym)
- Hinge: Glute bridge; Romanian deadlift; Hip thrust
- Push: Incline push-up; Push-up; Dumbbell floor press; Chest press machine (gym)
- Pull: Prone Y-T raise; Band pull-apart; One-arm dumbbell row; Seated cable row (gym); Lat pulldown (gym)
- Single leg: Reverse lunge; Step-up onto a low step
- Core: Standing side bend; Plank; Bird dog; Dead bug; Pallof press
- Shoulders: Wall angel; Lateral raise; Dumbbell shoulder press

The demo key must match these names exactly (lowercased). Suggested order: the bodyweight ones first, as they
need no equipment and every plan has them (squat, push-up, glute bridge, plank, reverse lunge, bird dog, dead bug).
Then the dumbbell ones (goblet squat, RDL, row, lateral raise, shoulder press), then the gym machines. Floor
exercises need the figure lying or kneeling: pose the `root` bone (rotate and translate) and lower the shadow
floor's role, so check stills first. Each exercise needs its How-to steps and muscle list in plain, honest words.

## Known issues to fix in the next round

- **Framing:** the cable column's top (top pulley) is cut off and the dark machine is low-contrast on brown. Pull
  the camera back, or frame each exercise to its equipment, and lift the metal a touch.
- **The cable is hard to see** (bevel 4.5 mm at 450 px). Make it thicker or lighter.
- **The figure is smooth:** no cut muscle detail, simple face and hands. This was stated to the person as the
  trade-off. Possible upgrades: a normal or bump map for muscle definition, or the person licensing a sculpted
  model later.
- **The motion is even:** keyframed, no mocap. Adding tiny secondary motion (a breath, a little torso sway,
  follow-through at the wrists) would help.
- **Size:** ~3 MB a loop is fine for a handful bundled in the app, not for 30 or more. Crop to the content, render
  fewer frames, or host them and download on first view.

## House rules for this project (all still apply)

- **Copy:** never share the person's email address. Copy must be honest: no made-up figures; the demo cards state
  only what the exercise is and does.
- **Text:** all text goes through the `Typography` tokens. No `.fontWeight`, `.bold()` or `.italic()`.
- **On the photograph:** screens stand on photographs. Read `@Environment(\.photoTheme)`; words use the cream or
  soft light; the selected state is cream with deep words. No glows and no coloured blocks on the photo, unless
  the person asks.
- **Editing:** re-read a file right before editing it, because another session can change files. Edit on the
  device with `device_bash` and Python read-modify-write, never by retyping a file.
- **Build check:** the person runs `make watch`. Read the latest result with `bash $HOME/errs.sh`, which prints
  the build time and status and greps `.build/Logs/Build/*.xcactivitylog`. Make sure the build happened after your
  edit, and grep the log for your file.
- **Sync:** after changes, stage the changed files (`device_stage_files`, at most 50 a call) and copy them from
  `/mnt/user-data/uploads/VeyaWell/` into `/mnt/user-data/outputs/veyawell/`.
- **DESIGN.md:** document every UI change in it.
- **Construct designs:** keep their motion and physics as they are; a ported design states its source and keeps
  its timings.
