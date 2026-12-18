# The digital twin's dots

The twin (`Views/HealthProfile/DigitalTwinView.swift`, DESIGN.md › Digital twin) draws the user's figure as a cloud of
dots with the organs and joints inside it. These scripts make the two files the app reads,
`Sources/VeyaHealth/Resources/Twin/twin-male.bin` and `twin-female.bin`.

They run where the exercise figures are made (`client/scripts/exercises/`: Blender as a Python module, `figure.blend`
and `figure_female.blend` in `/home/claude/work`), in `/home/claude/work/twin`:

    python3 sample.py male 140000 && python3 sample.py female 140000     # skin candidates and the rig's landmarks
    python3 organs.py male && python3 organs.py female                    # twin-<gender>.bin, and twin_<gender>.json for the web preview

- `sample.py` stands the figure with its arms a little away from the body (arms lowered 28°, elbows straightened) and
  takes random points over the skin by triangle area, with the way each faces, and the rig's bone positions.
- `organs.py` thins the skin to about 15,000 evenly spaced dots (no two closer than a set distance, so they sit like
  a weave and not in clumps), then makes each part as the surface of a simple shape: deformed ellipsoids for the organs,
  tubes for the gut, the airway and the spine, a ball in each joint sized to the limb there. The parts are placed from
  the figure's own landmarks and the width and depth of its skin at each height, so they sit inside either figure; it
  prints how many dots of each trunk organ come within 8 mm of the skin (it should be 0). The shapes are simplified
  and made here: no outside anatomy data is used, so there is nothing to license or credit.
- The part numbers (`IDS`) are `TwinPart`'s raw values in the app: change them together.

The file's layout is in `organs.py` beside the code that writes it, and in `TwinCloud.swift`, which reads it.
