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
    for k in range(4):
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
    qs='''Gabriel Simons LVR|PacoWarabi|Alltagskulturen im Rheinland|Khmer Survival Skills|Heizmann LVR|fish trap|eel trap|crab trap|fishing weir|net making|animal trap|Reusen|Fischfang|nasse pêche|bushcraft|survival shelter|shelter building|tipi|yurt|Jurte|nomad tent|Beduinen Zelt|Nomaden|reindeer herders|log cabin|Blockhaus|timber framing|cob building|adobe bricks|mud house|Lehmhaus|rammed earth|thatching|Reetdach|dry stone wall|clay oven|well digging|fire drill|Feuerbohren|tanning leather|Gerben|medicinal plants|Heilpflanzen|herbal medicine|pottery'''.split('|')
    k=int(W[1]); 
    for q in qs[k::4]:
        d=J(C+urllib.parse.urlencode(P|dict(generator='search',gsrsearch=f'filetype:video {q}',gsrnamespace=6,gsrlimit=50))); print(q,add(d,q),str(d.get('error',''))[:80],flush=True); json.dump(V,open(f'{O}/com-{W}.json','w'),ensure_ascii=False); time.sleep(2.5)
elif W=='ia':
    T='trap OR trapping OR snare|cabin OR house OR building OR construction|adobe OR earth OR brick|nomad OR nomads OR tent OR herders OR sheep|survival OR shelter|garden OR gardening OR vegetable OR seed|compost OR soil|herbs OR herbal OR medicinal OR plants|first aid OR nursing|well OR water OR sanitation|bees OR beekeeping|poultry OR chickens OR goat OR rabbits OR cow|fish OR fishing OR net|fire OR stove|blacksmith OR forging OR tools OR axe OR saw|basket OR weaving OR spinning OR wool|leather OR hide OR tanning|canning OR preserving OR drying OR butchering OR meat|mushroom|thatch OR roof OR fence|canoe OR boat OR raft OR rope OR knots|soap|cheese OR milk OR butter|bread OR baking'.split('|')
    A={}
    for t in T:
        for s in ('downloads desc','date desc'):
            d=J('https://archive.org/advancedsearch.php?'+urllib.parse.urlencode({'q':f'mediatype:movies AND title:({t}) AND (collection:(FedFlix) OR collection:(prelinger) OR collection:(usnationalarchives) OR collection:(USGovernmentDocuments) OR collection:(nationalarchives) OR collection:(us_national_archives) OR creator:("Department of Agriculture") OR creator:("Peace Corps"))','rows':150,'output':'json','fl[]':['identifier','title','year','creator','licenseurl','downloads','item_size','collection','description','runtime','language'],'sort[]':s},doseq=True)); time.sleep(.5)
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
