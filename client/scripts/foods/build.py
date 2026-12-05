"""Step 2: usda.json + recipes.py + the everyday picks below to Resources/Foods.json.
    python3 sr.py path/to/data/ && python3 build.py
See DESIGN.md › My Fitness › Food data."""
import json,sys,re,os
HERE=os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0,HERE)
from recipes import R
usda=json.load(open(os.path.join(HERE,'usda.json')))
by={x[0]:x for x in usda}
# [ndb,name,grp,kcal,prot,fat,carb,fib,sug,na,sat,servings]
def nut(ndb):
    x=by[ndb]; out=dict(k=x[3],p=x[4],f=x[5],c=x[6],fi=x[7],su=x[8] or 0,na=x[9] or 0,sf=x[10] or 0)
    # Paneer is unsalted: queso blanco's macros with whole-milk ricotta's sodium.
    if ndb==1229: out['na']=84
    return out
foods=[]
def slug(s): return re.sub(r'[^a-z0-9]+','-',s.lower()).strip('-')
# Curated picks: friendly name, aliases, ndb, servings
P=[
('Rice, white, cooked','chawal bhaat rice steamed plain',20045,[(150,'1 katori (150 g)'),(250,'1 plate (250 g)')]),
('Rice, brown, cooked','brown rice',20037,[(150,'1 katori (150 g)')]),
('Chapati (shop-bought)','chapati roti packaged',28306,[(40,'1 chapati')]),
('Naan','naan nan',28307,[(90,'1 naan')]),
('Paratha (frozen, shop-bought)','paratha frozen',28286,[(80,'1 paratha')]),
('Bread, white','bread slice white pav',18069,[(28,'1 slice'),(40,'1 pav')]),
('Bread, brown (wheat)','bread brown wheat',18064,[(28,'1 slice')]),
('Bread, whole wheat','bread whole wheat atta',18075,[(28,'1 slice')]),
('Bread, multigrain','bread multigrain',28397,[(28,'1 slice')]),
('Oats, dry','oats oatmeal porridge',8120,[(40,'40 g (1/2 cup)')]),
('Oats, cooked with water','oats porridge oatmeal',8121,[(234,'1 bowl (234 g)')]),
('Egg, boiled','egg anda boiled hard',1129,[(50,'1 egg')]),
('Egg, fried','egg fried bullseye',1128,[(46,'1 egg')]),
('Egg, scrambled','egg scrambled',1132,[(61,'1 egg')]),
('Egg white','egg white',1124,[(33,'1 white')]),
('Milk, whole','milk doodh full cream',1077,[(250,'1 glass (250 ml)'),(150,'1 cup (150 ml)')]),
('Milk, toned (2%)','milk toned 2% low fat',1079,[(250,'1 glass (250 ml)'),(150,'1 cup (150 ml)')]),
('Milk, skimmed','milk skim double toned',1085,[(250,'1 glass (250 ml)')]),
('Curd / dahi','curd dahi yogurt plain',1116,[(100,'1 katori (100 g)')]),
('Greek yogurt','greek yogurt hung curd',1293,[(150,'1 cup (150 g)')]),
('Greek yogurt, low fat','greek yogurt low fat',1287,[(150,'1 cup (150 g)')]),
('Paneer (estimate)','paneer cottage cheese indian',1229,[(50,'50 g'),(100,'100 g')]),
('Tofu, firm','tofu soya paneer',16426,[(100,'100 g')]),
('Cheese, cheddar','cheese cheddar',1270,[(20,'1 slice (20 g)')]),
('Cheese slice, processed','cheese slice processed',1253,[(20,'1 slice')]),
('Mozzarella','mozzarella cheese pizza',1026,[(28,'28 g')]),
('Ghee','ghee clarified butter',1003,[(5,'1 tsp'),(14,'1 tbsp')]),
('Butter','butter makhan',1001,[(5,'1 tsp'),(14,'1 tbsp')]),
('Cooking oil','oil refined sunflower vegetable',4506,[(5,'1 tsp'),(14,'1 tbsp')]),
('Mustard oil','mustard oil sarson',4583,[(5,'1 tsp'),(14,'1 tbsp')]),
('Olive oil','olive oil',4053,[(5,'1 tsp'),(14,'1 tbsp')]),
('Coconut oil','coconut oil',4047,[(5,'1 tsp'),(14,'1 tbsp')]),
('Chicken breast, cooked','chicken breast grilled',5064,[(100,'100 g'),(150,'150 g')]),
('Chicken thigh, cooked','chicken thigh leg',5098,[(100,'100 g')]),
('Fish, salmon, cooked','salmon fish',15237,[(100,'100 g')]),
('Fish, tilapia, cooked','fish tilapia',15262,[(100,'100 g')]),
('Prawns, cooked','prawns shrimp jhinga',15151,[(100,'100 g')]),
('Tuna, canned in water','tuna',15121,[(100,'100 g')]),
('Mutton / lamb, cooked','mutton lamb gosht',17004,[(100,'100 g')]),
('Chickpeas, boiled','chana chickpeas kabuli boiled',16057,[(100,'1/2 cup (100 g)')]),
('Rajma, boiled','rajma kidney beans boiled',16033,[(100,'1/2 cup (100 g)')]),
('Moong, boiled','moong whole green gram boiled',16081,[(100,'1/2 cup (100 g)')]),
('Moong sprouts','sprouts moong',11043,[(100,'1 cup (100 g)')]),
('Lentils, boiled','lentils dal boiled masoor',16070,[(100,'1/2 cup (100 g)')]),
('Soybeans, boiled','soybean soya',16109,[(100,'1/2 cup (100 g)')]),
('Soya chunks (defatted soy)','soya chunks nutrela',16117,[(30,'30 g dry')]),
('Peanuts','peanuts moongphali groundnut',16087,[(30,'1 handful (30 g)')]),
('Peanuts, roasted','peanuts roasted salted',16089,[(30,'1 handful (30 g)')]),
('Almonds','almonds badam',12061,[(14,'10 almonds')]),
('Cashews','cashew kaju',12087,[(15,'10 cashews')]),
('Walnuts','walnut akhrot',12155,[(14,'7 halves')]),
('Pistachios','pistachio pista',12152,[(15,'1 handful (15 g)')]),
('Peanut butter','peanut butter',16098,[(16,'1 tbsp')]),
('Chia seeds','chia seeds',12006,[(10,'1 tbsp')]),
('Flax seeds','flax alsi',12220,[(10,'1 tbsp')]),
('Pumpkin seeds','pumpkin seeds',12014,[(10,'1 tbsp')]),
('Whey protein','whey protein powder isolate shake',14058,[(30,'1 scoop (30 g)')]),
('Banana','banana kela',9040,[(118,'1 medium banana')]),
('Apple','apple seb',9003,[(182,'1 medium apple')]),
('Orange','orange santra',9200,[(131,'1 orange')]),
('Mango','mango aam',9176,[(165,'1 cup sliced')]),
('Grapes','grapes angoor',9132,[(100,'1 cup (100 g)')]),
('Papaya','papaya papita',9226,[(145,'1 cup')]),
('Watermelon','watermelon tarbooz',9326,[(150,'1 cup')]),
('Muskmelon','muskmelon kharbuja',9181,[(160,'1 cup')]),
('Guava','guava amrood',9139,[(55,'1 guava')]),
('Pomegranate','pomegranate anar',9286,[(87,'1/2 cup arils')]),
('Pineapple','pineapple ananas',9266,[(165,'1 cup')]),
('Strawberries','strawberries',9316,[(150,'1 cup')]),
('Chikoo','chikoo sapota',9313,[(100,'1 chikoo')]),
('Jackfruit','jackfruit kathal',9144,[(100,'100 g')]),
('Litchi','litchi lychee',9164,[(100,'10 litchis')]),
('Kiwi','kiwi',9148,[(75,'1 kiwi')]),
('Pear','pear nashpati',9252,[(178,'1 pear')]),
('Dates','dates khajur',9421,[(24,'1 date')]),
('Raisins','raisins kishmish',9298,[(10,'1 tbsp')]),
('Avocado','avocado',9037,[(100,'1/2 avocado')]),
('Potato, boiled','potato aloo boiled',11367,[(100,'1 medium (100 g)')]),
('Sweet potato, boiled','sweet potato shakarkand',11510,[(100,'100 g')]),
('Broccoli','broccoli',11090,[(91,'1 cup')]),
('Spinach, cooked','spinach palak',11458,[(180,'1 cup')]),
('Cucumber','cucumber kheera',11205,[(100,'1/2 cucumber')]),
('Carrot','carrot gajar',11124,[(61,'1 carrot')]),
('Tomato','tomato tamatar',11529,[(123,'1 tomato')]),
('Onion','onion pyaz',11282,[(110,'1 onion')]),
('Salad greens','lettuce salad',11253,[(36,'1 cup')]),
('Sweet corn','corn bhutta makka',11167,[(145,'1 cup')]),
('Mushrooms','mushroom',11260,[(70,'1 cup')]),
('Hummus','hummus',16158,[(30,'2 tbsp')]),
('Sugar','sugar cheeni',19335,[(4,'1 tsp')]),
('Jaggery (estimate: brown sugar)','jaggery gud gur',19334,[(10,'1 piece (10 g)')]),
('Honey','honey shahad',19296,[(21,'1 tbsp')]),
('Jam','jam',19297,[(20,'1 tbsp')]),
('Tomato ketchup','ketchup sauce',11935,[(17,'1 tbsp')]),
('Dark chocolate','dark chocolate',19904,[(20,'2 squares (20 g)')]),
('Milk chocolate','chocolate milk dairy',19120,[(40,'1 bar (40 g)')]),
('Ice cream, vanilla','ice cream',19089,[(66,'1 scoop')]),
('Biscuits, butter','biscuits cookies',18155,[(10,'1 biscuit')]),
('Biscuits, plain (graham)','marie biscuit digestive',18173,[(7,'1 biscuit')]),
('Cake','cake pound',18121,[(60,'1 slice')]),
('Potato chips','chips wafers',19411,[(28,'1 small pack (28 g)')]),
('Popcorn, air-popped','popcorn',19034,[(8,'1 cup')]),
('Pizza, cheese','pizza',21224,[(107,'1 slice')]),
('Burger','burger hamburger',21107,[(110,'1 burger')]),
('Instant noodles, dry','maggi instant noodles ramen',6583,[(70,'1 pack (70 g)')]),
('Pasta, cooked','pasta spaghetti macaroni',20121,[(140,'1 cup')]),
('Granola bar','granola bar protein cereal bar',19020,[(28,'1 bar')]),
('Puffed rice','murmura puffed rice kurmura',8156,[(14,'1 cup')]),
('Tea, black, no sugar','tea black chai no sugar',14355,[(150,'1 cup')]),
('Coffee, black','coffee black americano',14209,[(240,'1 mug')]),
('Coconut water','coconut water nariyal pani',12119,[(250,'1 glass')]),
('Orange juice','orange juice',9206,[(250,'1 glass')]),
('Apple juice','apple juice',9016,[(250,'1 glass')]),
('Cola','cola soft drink soda coke',14148,[(330,'1 can (330 ml)')]),
('Soy milk','soy milk',16120,[(250,'1 glass')]),
('Almond milk, unsweetened','almond milk',14091,[(250,'1 glass')]),
('Beer','beer',14003,[(330,'1 bottle (330 ml)')]),
('Wine, red','wine red',14096,[(150,'1 glass (150 ml)')]),
('Spirits (whisky, rum, vodka)','whisky whiskey rum vodka gin',14532,[(30,'1 peg (30 ml)')]),
]
# Raw ingredients under Indian names, for My recipes (and anyone logging by weight).
P+=[
('Toor dal (arhar), raw','toor tuvar arhar dal raw ingredient pigeon pea',16101,[(30,'2 tbsp (30 g)'),(100,'1/2 cup (100 g)')]),
('Moong dal, raw','moong mung dal raw ingredient yellow',16080,[(30,'2 tbsp (30 g)'),(100,'1/2 cup (100 g)')]),
('Urad dal, raw','urad dal raw ingredient black gram',16083,[(30,'2 tbsp (30 g)'),(100,'1/2 cup (100 g)')]),
('Masoor dal, raw','masoor dal raw ingredient red lentil',16144,[(30,'2 tbsp (30 g)'),(100,'1/2 cup (100 g)')]),
('Chana dal / kabuli chana, raw','chana dal chole kabuli chickpea raw ingredient',16056,[(30,'2 tbsp (30 g)'),(100,'1/2 cup (100 g)')]),
('Rajma, raw','rajma kidney beans raw ingredient',16032,[(100,'1/2 cup (100 g)')]),
('Atta (whole wheat flour)','atta wheat flour gehun ingredient',20080,[(30,'1 roti\'s worth (30 g)'),(120,'1 cup (120 g)')]),
('Maida (white flour)','maida white flour all purpose ingredient',20081,[(125,'1 cup (125 g)')]),
('Besan (gram flour)','besan gram flour chickpea flour ingredient',16157,[(10,'1 tbsp (10 g)'),(90,'1 cup (90 g)')]),
('Sooji / rava, raw','sooji suji rava semolina ingredient',20466,[(170,'1 cup (170 g)')]),
('Rice, raw','rice chawal raw uncooked ingredient',20444,[(185,'1 cup (185 g)'),(50,'1 portion (50 g)')]),
('Poha (flattened rice), raw','poha aval chivda flattened rice raw ingredient',20444,[(50,'1 cup (50 g)')]),
('Sabudana, raw','sabudana sago tapioca pearls ingredient',20068,[(150,'1 cup (150 g)')]),
('Rice flour','rice flour chawal ka atta ingredient',20061,[(160,'1 cup (160 g)')]),
('Potato, raw','potato aloo raw ingredient',11352,[(150,'1 medium (150 g)')]),
('Cauliflower, raw','cauliflower gobi gobhi raw ingredient',11135,[(100,'1 cup (100 g)')]),
('Spinach, raw','spinach palak raw ingredient',11457,[(30,'1 cup (30 g)')]),
('Green peas, raw','peas matar raw ingredient',11304,[(145,'1 cup (145 g)')]),
('Okra (bhindi), raw','okra bhindi ladyfinger raw ingredient',11278,[(100,'1 cup (100 g)')]),
('Brinjal (baingan), raw','brinjal baingan eggplant raw ingredient',11209,[(80,'1 cup (80 g)')]),
('Capsicum, raw','capsicum shimla mirch bell pepper raw ingredient',11333,[(120,'1 medium (120 g)')]),
('Cabbage, raw','cabbage patta gobhi raw ingredient',11109,[(90,'1 cup (90 g)')]),
('Lauki (bottle gourd), raw','lauki ghiya dudhi bottle gourd raw ingredient',11218,[(120,'1 cup (120 g)')]),
('Green chilli','green chilli hari mirch ingredient',11670,[(5,'1 chilli (5 g)')]),
('Garlic','garlic lahsun ingredient',11215,[(3,'1 clove (3 g)')]),
('Ginger','ginger adrak ingredient',11216,[(6,'1 inch (6 g)')]),
('Coconut, fresh grated','coconut nariyal grated fresh ingredient',12104,[(80,'1 cup (80 g)'),(10,'1 tbsp (10 g)')]),
('Coconut milk','coconut milk ingredient',12118,[(240,'1 cup (240 ml)')]),
('Chicken, raw','chicken murgh raw ingredient',5011,[(100,'100 g')]),
('Mutton / lamb, raw','mutton lamb gosht raw ingredient',17003,[(100,'100 g')]),
('Fish, raw','fish machli meen raw ingredient',15261,[(100,'100 g')]),
('Prawns, raw','prawns shrimp jhinga raw ingredient',15149,[(100,'100 g')]),
('Egg, raw','egg anda raw ingredient',1123,[(50,'1 egg (50 g)')]),
('Fresh cream','cream malai fresh cream ingredient',1053,[(15,'1 tbsp (15 g)')]),
('Salt','salt namak ingredient',2047,[(1,'1/4 tsp (1 g)'),(6,'1 tsp (6 g)')]),
('Tamarind','tamarind imli ingredient',9322,[(10,'1 small ball (10 g)')]),
]
for name,al,ndb,sv in P:
    if ndb not in by: print('MISSING',name,ndb); continue
    foods.append(dict(i='pick:'+slug(name),n=name,a=al,s='usda',t=1,**nut(ndb),v=[[g,l] for g,l in sv]))
# Recipes
check=[]
for sl,name,al,ing,yld,sv in R:
    tot={k:0.0 for k in ('k','p','f','c','fi','su','na','sf')}
    for ndb,g in ing:
        if ndb not in by: print('MISSING ING',sl,ndb); continue
        n=nut(ndb)
        for k in tot: tot[k]+= (n[k] or 0)*g/100
    per={k:round(v*100/yld,1) for k,v in tot.items()}
    per['k']=round(per['k']); per['na']=round(per['na'])
    # The oil, ghee and butter cooked in (grams per 100 g of the dish) and their saturated share,
    # for the app's "Oil and ghee: none / less / usual / more" (FoodPortionView).
    fats=[(ndb,g) for ndb,g in ing if ndb in (4506,4583,1003,1001,4047,4053,4042)]
    fat_g=sum(g*by[ndb][5]/100 for ndb,g in fats)
    sat_g=sum(g*(by[ndb][10] or 0)/100 for ndb,g in fats)
    extra={}
    if fat_g>0:
        extra=dict(ao=round(fat_g*100/yld,2),asf=round(sat_g/fat_g,3))
    foods.append(dict(i='dish:'+sl,n=name,a=al,s='recipe',t=1,**per,**extra,v=[[g,l] for g,l in sv]))
    check.append((name,sv[0][1],round(per['k']*sv[0][0]/100),round(per['p']*sv[0][0]/100,1),round(per['na']*sv[0][0]/100)))
for c in check: print(c)
# USDA full
for x in usda:
    sv=[[s[0],s[1]] for s in x[11]]
    foods.append(dict(i='usda:%d'%x[0],n=x[1],s='usda',t=2,k=x[3],p=x[4],f=x[5],c=x[6],fi=x[7],su=x[8] or 0,na=x[9] or 0,sf=x[10] or 0,v=sv))
json.dump({'version':1,'foods':foods},open(os.path.join(HERE,'..','..','Sources','Veya Health','Resources','Foods.json'),'w'),separators=(',',':'))
print(len(foods))
