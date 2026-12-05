# Challenge and area art

The 3D illustrations for the challenge cards (My Fitness: `LogEveryMeal`, `NoAddedSugar`, `NoFriedFood`,
`KitchenClosed`, `PushUpLadder`; My Health: `QuitSmoking`, `QuitAlcohol`, `DigitalDetox`, `MoveEveryDay`,
`YourOwnChallenge`) and the Goals and Checks area cards (`AreaSleep` … `AreaCardio`), all in
`Resources/Lottie/`, made here rather than taken from an illustration pack.

`scene.py` models each one in Blender (as a Python module) in the challenge art's style: soft glossy
clay, bevelled, blue / yellow / orange / white. It renders each part on its own with Cycles (the other
parts held out, so the layers fit back together exactly). `build.py` packs the layers into a Lottie
file as embedded WebP images and moves them with baked keyframes in a 4 s loop.

```sh
pip install bpy==4.2.0            # needs Python 3.11
for n in meal sugar fried night ladder smoke alcohol detox move own sleep fatigue heart meds symptoms labs mind women men fatloss gain recomp bulk endurance cardio; do SKIPALL=1 python3.11 scene.py $n final 96 800; done
python3 build.py final out [names…] # out/*.json → client/Sources/VeyaHealth/Resources/Lottie/
```

Leave out `SKIPALL=1` to also render `<name>_all.png`, the whole picture, for checking.
