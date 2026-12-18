# A contact sheet of the 900 x 1200 loops named on the command line (a middle frame of each, from the WebP).
import sys
from PIL import Image
names = sys.argv[2:]; tiles = []
for n in names:
    im = Image.open(f'gym_hd/app/{n}.webp'); im.seek(im.n_frames // 2); tiles.append(im.convert('RGB').resize((450, 600), Image.LANCZOS))
per = min(5, len(tiles)); rows = (len(tiles) + per - 1) // per
sheet = Image.new('RGB', (450 * per, 600 * rows))
for i, t in enumerate(tiles): sheet.paste(t, (450 * (i % per), 600 * (i // per)))
sheet.save(sys.argv[1])
