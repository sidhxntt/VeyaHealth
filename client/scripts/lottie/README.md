# SVG → Lottie

Turns the CSS-animated SVG illustrations into Lottie JSON for `Resources/Lottie/`.

Chrome does the animation maths: `extract.js` loads the SVG, pauses every CSS
animation and records each element's CTM, opacity and stroke-dashoffset at every
frame. `convert.py` maps the SVG structure to Lottie layers (images, shapes,
gradients, masks as track mattes, Figma drop shadows as pre-blurred images,
pathLength dashes as trim paths) and bakes those samples into reduced keyframes.

Needs Node with `puppeteer-core` and `lottie-web`, Google Chrome, and Python with Pillow.

```sh
npm install puppeteer-core lottie-web
node extract.js bolt-animated.svg bolt.ex.json 60          # sample at 60 fps
python3 convert.py bolt-animated.svg bolt.ex.json Bolt.json
node bbox.js Bolt.json > bboxes.json                       # visible bounds over the loop
python3 crop.py                                            # crop comps in ../Resources/Lottie (edit the glob)
python3 seq.py cycling.webp Cycling.json 0.9 64,4,420,496  # animated WebP → image sequence
```

Check a conversion by rendering both at the same times:
`node render.js svg in.svg out 346 346 0,1,2` and `node render.js lottie Bolt.json out 346 346 0,1,2`.

Images are embedded as WebP (iOS 14+ decodes them in Lottie).
