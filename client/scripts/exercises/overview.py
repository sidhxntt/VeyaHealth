import sys
from PIL import Image, ImageDraw
W='/home/claude/work/'
order=[('smith-bench-press','Smith bench press'),('smith-incline-press','Smith incline press'),('pec-deck','Pec deck'),('lat-pulldown','Lat pulldown'),('seated-cable-row','Seated cable row'),('back-extension','Back extension'),
('shoulder-press-machine','Machine shoulder press'),('cable-lateral-raise','Cable lateral raise'),('reverse-pec-deck','Reverse pec deck'),('cable-biceps-curl','Cable biceps curl'),('rope-hammer-curl','Rope hammer curl'),('preacher-curl-machine','Machine preacher curl'),
('cable-triceps-pushdown','Triceps pushdown'),('overhead-cable-triceps-extension','Overhead triceps extension'),('leg-press','Leg press'),('leg-extension','Leg extension'),('smith-romanian-deadlift','Smith Romanian deadlift'),('lying-leg-curl','Lying leg curl'),
('hip-abduction-machine','Hip abduction'),('cable-glute-kickback','Cable glute kickback'),('seated-calf-raise','Seated calf raise'),('cable-crunch','Cable crunch'),('captains-chair-knee-raise',"Captain's chair knee raise")]
g=sys.argv[1]; cols=6; cw,ch=300,400; rows=(len(order)+cols-1)//cols
out=Image.new('RGB',(cols*cw,rows*ch),(0,0,0)); d=ImageDraw.Draw(out)
for k,(slug,name) in enumerate(order):
    im=Image.open(W+f'check_{slug}_{g}.png').crop((450,0,900,600)).resize((cw,ch),Image.LANCZOS)
    x,y=(k%cols)*cw,(k//cols)*ch; out.paste(im,(x,y)); d.text((x+8,y+6),name,fill=(205,205,215))
out.save(f'/mnt/user-data/outputs/Gym_set_23_exercises_{g}.png'); print(out.size)
