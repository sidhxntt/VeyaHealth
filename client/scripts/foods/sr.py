"""Step 1: USDA SR Legacy (ABBREV.txt + FOOD_DES.txt, public domain) to usda.json.

Get the files from FoodData Central's SR Legacy download, or from the npm package
fda-nutrient-database (`npm pack fda-nutrient-database`, its data/ folder). Then:
    python3 sr.py path/to/data/
"""
import json,re,sys,os
D=os.path.join(sys.argv[1] if len(sys.argv)>1 else 'data','')
def rows(f):
    for line in open(D+f,encoding='latin-1'):
        line=line.rstrip('\r\n')
        yield [x.strip('~') for x in line.split('^')]
des={r[0]:(r[1],r[2]) for r in rows('FOOD_DES.txt')}
out=[]
def num(x):
    try: return float(x)
    except: return None
for r in rows('ABBREV.txt'):
    ndb=r[0]; grp,name=des[ndb]
    if grp in ('0300','3500'): continue
    kcal,prot,fat,carb,fib,sug,na=[num(r[i]) for i in (3,4,5,7,8,9,15)]
    sat=num(r[44])
    if kcal is None: continue
    def s(i): 
        g=num(r[i]); d=r[i+1]
        return [round(g,1),d] if g else None
    servings=[x for x in (s(48),s(50)) if x]
    out.append([int(ndb),name,int(grp)//100,round(kcal),round(prot or 0,1),round(fat or 0,1),round(carb or 0,1),round(fib or 0,1),round(sug or 0,1) if sug is not None else None,round(na) if na is not None else None,round(sat,1) if sat is not None else None,servings])
json.dump(out,open(os.path.join(os.path.dirname(__file__) or '.','usda.json'),'w'),separators=(',',':'))
print(len(out))
