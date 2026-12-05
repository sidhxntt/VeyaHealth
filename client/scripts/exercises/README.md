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
  the encode (450 × 600 WebP on black, plus an MP4 preview).
- `ex/<exercise>.py`: one per exercise; `ex/quad.py` and `ex/seated.py` are shared poses.

## Making a loop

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
