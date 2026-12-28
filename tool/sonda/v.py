import json,re,sys,time,html,urllib.request,urllib.parse
sys.argv=[sys.argv[0],sys.argv[1],sys.argv[2]]; W,O=sys.argv[1],sys.argv[2]
UA={'User-Agent':'CentinelaSaber/1.0 (https://github.com/UserAsl-ctrll/centinela) python-urllib'}
def get(u,t=60):
    for k in range(5):
        try: return urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=t).read().decode('utf8','replace')
        except Exception as e:
            err=e
            if getattr(e,'code',0) in(403,404): break
            time.sleep(5*(k+1))
    print('ERR',u[:140],err,flush=True); return ''
def J(u):
    for k in range(8):
        try: d=json.loads(get(u))
        except Exception: d={}
        if 'too-busy' in str(d.get('error','')): time.sleep(6+4*k); continue
        return d
    return d
C='https://commons.wikimedia.org/w/api.php?'
S=lambda m,k:re.sub(r'\s+',' ',html.unescape(re.sub('<[^>]+>','',str(m.get(k,{}).get('value',''))))).strip()
V={}
def add(d,q):
    n=0
    for p in (d.get('query',{}).get('pages',{}) or {}).values():
        i=(p.get('videoinfo') or [{}])[0]; m=i.get('extmetadata',{})
        if not i.get('duration') or (i.get('mime') or '').startswith('audio'): continue
        v=V.setdefault(p['title'],dict(q=[],dur=round(i['duration']),mb=i.get('size',0)//2**20,h=i.get('height'),lic=S(m,'LicenseShortName'),by=S(m,'Artist')[:80],date=S(m,'DateTimeOriginal')[:12],d=S(m,'ImageDescription')[:350],cat=S(m,'Categories')[:200],url=i.get('url')))
        v['q'].append(q); n+=1
    return n
P=dict(prop='videoinfo',viprop='url|size|mime|extmetadata',viextmetadatafilter='LicenseShortName|Artist|ImageDescription|DateTimeOriginal|Categories',format='json',action='query')
if W=='cats':
    seen=set(); Q=[(c,0) for c in '''Videos of agriculture|Videos of fishing|Videos of handicrafts|Videos of crafts|Videos of construction|Videos of horticulture|Videos of gardening|Videos of animal husbandry|Videos of beekeeping|Videos of weaving|Videos of medicinal plants|Videos of tents|Videos of nomads|Videos of buildings|Videos of houses|Videos of hunting|Videos of traps|Videos of survival skills|Videos of forestry|Videos of woodworking|Videos of blacksmithing|Videos of pottery|Videos of food preparation|Videos of food processing|Videos of baking|Videos of cheesemaking|Videos of first aid|Videos of medicine|Videos of ethnography|Videos of traditions|Videos of tools|Videos of boats|Videos of water supply|Videos of fire|Videos of camping|Videos of ropework|Videos of knots|Videos of leather|Videos of textile production|Videos by Institut für den Wissenschaftlichen Film|Videos from Institut für den Wissenschaftlichen Film|Institut für den Wissenschaftlichen Film|Videos from TIB AV-Portal|Videos from the TIB AV-Portal|Media from TIB AV-Portal|Videos of traditional crafts|Videos of thatching|Videos of yurts|Videos of log building|Videos of masonry|Videos of cooking|Videos of mushrooms|Videos of trees|Videos of harvesting|Videos of irrigation|Videos of permaculture|Videos of compost|Instructional videos|Educational videos|Videos of life skills'''.split('|')]
    while Q and len(seen)<900:
        c,dp=Q.pop(0)
        if c in seen: continue
        seen.add(c); cont={}
        for _ in range(4):
            d=J(C+urllib.parse.urlencode(P|dict(generator='categorymembers',gcmtitle='Category:'+c,gcmtype='file',gcmlimit=50)|cont)); n=add(d,'cat:'+c); time.sleep(.3)
            if 'continue' not in d: break
            cont={k:v for k,v in d['continue'].items()}
        if dp<3:
            d=J(C+urllib.parse.urlencode(dict(action='query',format='json',list='categorymembers',cmtitle='Category:'+c,cmtype='subcat',cmlimit=100))); time.sleep(.3)
            for x in d.get('query',{}).get('categorymembers',[]):
                t=x['title'][9:]
                if not re.search(r'sport|football|car|train|rail|music|politic|military|by year|by country of|aircraft|ship|bridge|star|space|dance|festival',t,re.I): Q.append((t,dp+1))
    print('cats',len(seen),'videos',len(V))
elif W.startswith('s'):
    qs='''fish trap|eel trap|basket trap fishing|crab trap|lobster pot|fishing weir|net making|cast net fishing|fishing with nets traditional|ice fishing|snare trap|deadfall|Reusen flechten|Fischfang Reuse|nasse pêche|pièges|trampa pesca|bushcraft|survival shelter|shelter building|wigwam|tipi|yurt|Jurte|yourte|nomads tent|Beduinen Zelt|tente nomade|lavvu|reindeer herders|Nomaden|nomades|transhumance|log cabin building|Blockhaus|timber framing|cob building|adobe making|brique terre crue|Lehmhaus|rammed earth|pisé|wattle daub|thatching roof|Reetdach|chaumier|bamboo house construction|dry stone wall|pierre sèche|lime kiln|Kalkbrennen|brick making|clay oven|four à pain|masonry heater|well digging|creuser un puits|biosand filter|water filter homemade|bow drill fire|fire making traditional|Feuerbohren|charcoal burner|Köhler|tar kiln|blacksmith forging|knife forging|tanning leather|Gerben|spinning wool|weaving loom|basket weaving|Korbflechten|vannerie|rope making|Seiler|goat milking|cheese making traditional|Käse Alp|butter churn|smoking fish|drying fish|stockfish|salting meat|bread baking traditional|Brotbacken|chicken keeping|chicken coop build|beekeeping|Imker|apiculture|honey extraction|potato planting|scythe mowing|faucher à la faux|threshing flail|winnowing grain|hand mill grain|sowing seeds garden|seed saving|pruning fruit trees|grafting|greffe arbre|composting|permaculture garden|raised bed|irrigation traditional|mushroom growing|medicinal plants|plantes médicinales|Heilpflanzen|herbal medicine preparation|herbal salve|calendula|elderberry|tincture|essential oil distillation|dugout canoe|Einbaum|raft building|coracle|bark canoe|snowshoe making|ski making|soap making|candle making|pottery traditional|Töpfer|kiln firing|first aid|bandage|splint|oral rehydration|handwashing|knot tying|axe splitting wood|sharpening knife|sled building|igloo|snow shelter'''.split('|')
    k=int(W[1]); 
    for q in qs[k::3]:
        d=J(C+urllib.parse.urlencode(P|dict(generator='search',gsrsearch=f'filetype:video {q}',gsrnamespace=6,gsrlimit=30))); print(q,add(d,q),str(d.get('error',''))[:80],flush=True); time.sleep(2.5)
elif W=='ia':
    T='trap OR trapping OR fishtrap|"log cabin" OR "log house" OR cabin|cob OR adobe OR earthen OR "rammed earth" OR earthbag OR earthship|yurt OR nomad OR nomads OR tipi|bushcraft OR "survival skills" OR "wilderness survival" OR primitive|shelter|permaculture|"food forest" OR homestead OR homesteading|gardening OR "vegetable garden" OR "seed saving"|compost OR composting|herbal OR herbalism OR "medicinal plants" OR herbs|tincture OR salve OR "herbal medicine"|"rocket stove" OR "solar oven" OR biochar|"rainwater" OR "water filter" OR biosand|beekeeping OR bees|chickens OR goats OR rabbits|fishing|foraging|"fire making" OR "bow drill" OR "friction fire"|blacksmith OR forge|basket OR weaving OR spinning|tanning OR hide OR leather|canning OR fermentation OR "food preservation"|mushrooms OR mushroom|thatch OR "timber frame" OR "straw bale"|canoe OR raft|soap|cheese|bread'.split('|')
    A={}
    for t in T:
        for s in ('downloads desc','date desc'):
            d=J('https://archive.org/advancedsearch.php?'+urllib.parse.urlencode({'q':f'mediatype:movies AND title:({t}) AND licenseurl:*creativecommons* AND NOT licenseurl:*nc*','rows':60,'output':'json','fl[]':['identifier','title','year','creator','licenseurl','downloads','item_size','collection','description','runtime','language'],'sort[]':s},doseq=True)); time.sleep(.5)
            for x in d.get('response',{}).get('docs',[]): A.setdefault(x['identifier'],{k:str(v)[:300] for k,v in x.items()}|{'q':t})
        print(t[:30],len(A),flush=True)
    json.dump(A,open(f'{O}/ia.json','w'),ensure_ascii=False)
elif W=='tib':
    R={}
    for q in 'Jurte|Zelt Nomaden|Hausbau|Lehmbau|Strohdach|Blockhaus|Reuse|Fischfang|Fischerei Netz|Falle Tier|Feuerbohren|Feuer machen|Brotbacken|Käse|Butter|Gerben|Korbflechten|Seilerei|Töpfern|Schmied|Köhler|Kalkbrennen|Ziegel|Heilpflanzen|Medizin traditionell|Imkerei|Dreschen|Mühle|Pflügen|Bootsbau|Einbaum|Iglu|Spinnen|Weben|Brunnen|Schlachten|Räuchern|Trocknen Fisch|Milch Verarbeitung|Backofen'.split('|'):
        h=get('https://av.tib.eu/search?'+urllib.parse.urlencode(dict(q=q)))
        R[q]=h[:200000] if len(R)<2 else sorted(set(re.findall(r'href="(/media/\d+)[^"]*"[^>]*>\s*([^<]{4,120})',h)))
        print(q,len(h),len(R[q]),flush=True); time.sleep(1)
    json.dump(R,open(f'{O}/tib.json','w'),ensure_ascii=False)
if V: json.dump(V,open(f'{O}/com-{W}.json','w'),ensure_ascii=False); print(len(V))
