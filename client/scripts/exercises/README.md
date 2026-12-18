# Exercise demos: how they're made

Every loop in `Sources/VeyaHealth/Resources/Exercises/` (`<slug>-male.webp`, `<slug>-female.webp`) comes from these
scripts. They run in a Linux workspace with Blender as a Python module, not on the Mac.

## Setup

```bash
pip install --break-system-packages bpy scipy pillow       # Blender 5.x as a module; Cycles on CPU
mkdir -p /home/claude/mh && cd /home/claude/mh
for p in makehuman/data/3dobjs/base.obj makehuman/data/rigs/default.mhskel makehuman/data/rigs/default_weights.mhw LICENSE.md; do
  curl -sL -o $(basename $p) https://raw.githubusercontent.com/makehumancommunity/makehuman/master/$p; done
cd /home/claude && git clone --depth 1 --filter=blob:none --sparse https://github.com/makehumancommunity/makehuman.git mhrepo
cd mhrepo && git sparse-checkout set makehuman/data/targets/macrodetails makehuman/data/targets/torso \
  makehuman/data/targets/armslegs makehuman/data/targets/breast
```

Copy this folder to `/home/claude/work` (the scripts use that path), then build both figures and their muscle maps:

```bash
cd /home/claude/work
python3 build_figure.py && python3 build_figure.py --female        # figure.blend, figure_female.blend, rest*.npz
python3 uvraster.py 4096 && FIG=_female python3 uvraster.py 4096    # each texel's rest position
python3 musclemap.py 4096 && FIG=_female python3 musclemap.py 4096  # muscles_4096*.{png,json}: the sculpt
```

## The parts

- `build_figure.py`: MakeHuman's CC0 base mesh shaped to an athletic man or (`--female`) a toned woman, skinned to its
  skeleton, with its UVs.
- `atlas.py`: the muscle atlas, about 45 muscles a side, each swept between lines from origin to insertion, written in
  limb- and torso-relative coordinates. Torso heights map through the spine joints, so one atlas fits both figures.
  Each muscle carries `soft` (how gentle its grooves are), tendon ends and a `group` that exercises highlight.
- `musclemap.py`: bakes the atlas into the UVs: height (bellies, grooves), micro (fibres), tendon, cavity and a
  muscle id map.
- `look.py`: the house look. The sculpt (subdivision and displacement before the rig), the lavender clay with its
  purple gradient, the red working muscle (`work_mask`: a group, a muscle name, either with `:L`/`:R`), and the stage
  (black, side key, two rims).
- `rigkit.py`: posing by direction in armature space (`aim`, `twist_split`, `rotate_about`, `curl_finger`).
- `exlib.py`: the engine. `Exercise(slug, groups)`, two-bone IK (`leg`, `arm`), hands (`hand`, `hand_flat`,
  `in_hand`), whole-body moves (`move_root`, `bend_spine`), `keys`/`rep` timing, an equipment kit (bench, step, mat,
  wall, dumbbell, band, cable, weight stack, pulley), a camera that frames the whole movement, the render loop and
  the encode (WebP on black, 450 × 600 times `RES`, plus an MP4 preview).
- `ex/<exercise>.py`: one per exercise; `ex/quad.py` and `ex/seated.py` are shared poses.

## The gym set (6 Dec): what is in the app now

The app's demos are the 23 gym exercises, each built from a reference video of its form: `ex/smith_bench_press.py`,
`smith_incline_press`, `pec_deck`, `lat_pulldown`, `seated_cable_row`, `back_extension`, `shoulder_press_machine`,
`cable_lateral_raise`, `reverse_pec_deck`, `cable_biceps_curl`, `rope_hammer_curl`, `preacher_curl_machine`,
`cable_triceps_pushdown`, `overhead_cable_triceps_extension`, `leg_press`, `leg_extension`,
`smith_romanian_deadlift`, `lying_leg_curl`, `hip_abduction_machine`, `cable_glute_kickback`, `seated_calf_raise`,
`cable_crunch`, `captains_chair_knee_raise`. The other scripts in `ex/` are the first set (bodyweight, dumbbell and
mobility moves), no longer in the app.

Contact is exact, and measured:

- `grip.py`: a grip is solved once on the hand's own skin for a handle of a given radius (the handle seated in the
  palm's crease, each finger closed joint by joint until its skin touches, the thumb wrapped from the other side).
  `ex.grip_for(radius)` then `ex.hold(side, G, centre, axis, elbow_dir)` puts the hand on a fixed handle; a free
  handle (rope, stirrup) is drawn from where the hand is (`ex.hands[side].handle(G[side])`).
- `ex.press(pad, direction, depth, only=…/skip=…)` slides a pad onto the body until it sits a few mm in, measured on
  the pad's real surface; `seated.sit_on` rests the figure on a seat; footplates and bars are fitted over the whole
  rep. Sizes follow the figure (`H = ex.height / 1.91` or measured from the skin), so one script fits both figures.
- `ex/kit.py`: shared parts (the Smith machine, a cable column that faces any way, the stirrup handle, the two-ended
  rope, seat and back pad, tilted boxes) and measures (`clearance` of a cable from the body, `apart` for hands near
  the head).
- `./check.sh <script> [--female] [--lite]`: stills across the rep, an audit of every frame (how deep the skin sits
  in each part) and a close-up of every contact, on one sheet `check_<slug>_<gender>.png` with its numbers in
  `.txt`. Pass: hard parts 2 mm or less, pads 10 mm or less, the hands within 1 mm of their handles.
  `./both.sh <script>` runs both figures; `chkq.sh` runs `chk_queue.txt` one at a time (each Blender process takes
  about 1 GB; more than four at once and the kernel kills one).
- `./gymq.sh`: renders the lines of `gym_queue.txt` (`<script> <male|female>`) into `gym/app/` and `gym/preview/`;
  it can be stopped and restarted, finished frames are kept (`--resume`). `promote.sh` queues whatever has passed.

Note: `ex.box` bakes its position into the mesh (the object's own location stays at zero), so a part that moves
after it is built (weight plates) is moved by its offset, not to an absolute height.

## Making a loop (first set)

```bash
./stills.sh push_up 0,0.45            # check a few moments first: check_push_up_male.png
python3 ex/push_up.py                  # the loop, male -> out/app/push-up-male.webp
python3 ex/push_up.py --female         # and female
./queue.sh &                           # or: lines "<script> <male|female>" in queue.txt, rendered in turn
```

About 7–10 seconds a frame on two cores; most loops are 50–110 frames. The cool-down pairs are two loops joined:
`exlib.encode('cat-cow-and-childs-pose', g, dirs=['cat-cow_<g>', 'childs-pose_<g>'])`.

A new exercise needs a catalogue entry in `Design/ExerciseDemo.swift`, keyed by the plan's exact name, lowercased:
its slug, what it works, and its How to steps.

## The loops at 900 × 1200 (7 Dec)

The app's loops are rendered at twice the first size, because the drawer's panel is 945 × 1260 pixels on a 3x phone.
`gymq_hd.sh` is `gymq.sh` with `RES=2` (900 × 1200), the denoiser in its fast mode (`DQ=FAST DPRE=FAST`: at this size
its result matched the slow one and each frame takes about a third less time) and its own queue files
(`gym_hd_queue.txt`, `gym_hd_done.txt`), rendering into `gym_hd/`. About 20 seconds a frame on two cores, 3,040 frames,
about 15 hours for the 46 loops. The WebP quality is 85 at this size (`exlib.QUALITY`; 72 left blocks along the
figure's edges). `reencode_hd.sh <slug> <male|female>` encodes a loop again from its frames, `hd_verify.py` checks
every new loop against the one it replaces (size, frame count, frame times), and `hd_sheet.py` makes a contact sheet.
