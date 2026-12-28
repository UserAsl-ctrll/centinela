import json,sys,urllib.request,urllib.parse,time,re,os,html
from concurrent.futures import ThreadPoolExecutor
O=sys.argv[2]; UA={'User-Agent':'CentinelaSaber/1.0 (https://github.com/UserAsl-ctrll/centinela) python-urllib'}
def get(u,t=90,n=3):
    err=None
    for k in range(n):
        try: return urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=t).read()
        except Exception as e:
            err=e
            if getattr(e,'code',0) in (401,403,404,410): break
            time.sleep(4*(k+1))
    print('ERR',u[:150],err,flush=True); return b''
def J(u,**k):
    try: return json.loads(get(u,**k))
    except Exception: return {}
def save(n,x): open(f'{O}/{n}','w').write(json.dumps(x,ensure_ascii=False,indent=0))
def text(b):
    s=b.decode('utf8','replace'); m=re.search(r'<main.*?</main>',s,re.S); s=m[0] if m else s
    s=re.sub(r'<(script|style|nav|svg).*?</\1>',' ',s,flags=re.S); s=re.sub(r'</(p|li|h\d|div|tr)>','\n',s); s=html.unescape(re.sub('<[^>]+>',' ',s))
    return re.sub(r'\n\s*\n+','\n',re.sub(r'[ \t]+',' ',s)).strip()
def commons():
    qs='''fish trap|fish weir|fishing weir|eel trap|crab trap|crab pot|lobster trap|lobster pot|trotline|longline fishing|hand line fishing|cast net|throwing net|fishing net making|net mending|basket trap|stake net|tidal trap|shellfish gathering|clam digging|spear fishing traditional|ice fishing|crayfish trap|snare|deadfall trap|animal trap|rabbit trap|mouse trap homemade|pit trap|bird trap|bushcraft|primitive technology|survival shelter|debris hut|lean-to|wikiup|tipi|teepee|yurt|ger mongolia|nomad tent|bedouin tent|black tent|goat hair tent|nomads|nomadic herders|reindeer herders|sami lavvu|chum nenets|migration herders|log cabin|log house building|timber framing|cob house|cob building|adobe|adobe brick|rammed earth|earthbag|straw bale house|wattle and daub|thatching|thatched roof|mud hut|stone house building|dry stone wall|bamboo house|house construction traditional|roof shingles|froe splitting|lime mortar|lime kiln|brick making|clay plaster|traditional building|igloo|snow house|sod house|earthen floor|rocket mass heater|clay oven|masonry stove|well digging|hand pump installation|spring water|biosand filter|ceramic water filter|slow sand filter|bow drill|fire drill|fire piston|charcoal making|tar making|blacksmith|bellows|knife making|bow making|hide tanning|leather tanning|sheep shearing|spinning wool|weaving loom|basket making|rope making|milking goat|cheese making|butter churning|yogurt|smoking fish|salting fish|drying meat|pemmican|slaughter|butchering|chicken coop|hatching eggs|beehive|honey harvest|potato planting|potato harvest|wheat harvest scythe|threshing|winnowing|quern|grinding grain|milling flour|bread oven|sowing|seedlings|transplanting|pruning|grafting tree|compost|vermicompost|permaculture|food forest|terrace farming|drip irrigation|irrigation|chinampa|mushroom cultivation|sprouting|microgreens|herbal medicine|medicinal plants|herbal tea|tincture|salve|ointment herbal|herbalist|traditional medicine plants|apothecary|distillation essential oil|syrup elderberry|willow bark|chamomile|calendula|oral rehydration|wound cleaning|bandaging|fever child|raft building|canoe building|dugout canoe|coracle'''.split('|')
    V={}
    for q in qs:
        d=J('https://commons.wikimedia.org/w/api.php?'+urllib.parse.urlencode(dict(action='query',format='json',generator='search',gsrsearch=f'filetype:video {q}',gsrnamespace=6,gsrlimit=30,prop='videoinfo',viprop='url|size|extmetadata|derivatives',viextmetadatafilter='LicenseShortName|Artist|ImageDescription|DateTimeOriginal'))); time.sleep(1.5)
        if 'query' not in d: print('VACIO',q,str(d)[:200],flush=True)
        for p in (d.get('query',{}).get('pages',{}) or {}).values():
            i=(p.get('videoinfo') or [{}])[0]; m=i.get('extmetadata',{})
            s=lambda k:re.sub(r'\s+',' ',html.unescape(re.sub('<[^>]+>','',m.get(k,{}).get('value','')))).strip()
            v=V.setdefault(p['title'],dict(q=[],dur=round(i.get('duration',0)),mb=i.get('size',0)//2**20,h=i.get('height'),lic=s('LicenseShortName'),by=s('Artist')[:80],date=s('DateTimeOriginal')[:12],d=s('ImageDescription')[:300],url=i.get('url')))
            v['q'].append(q)
    save('commons.json',V); print('commons',len(V))
def archive():
    T='''trapping|"fish trap"|snare|deadfall|bushcraft|"log cabin"|"log house"|adobe|"rammed earth"|"earth house"|"mud house"|thatch|"cob house"|"straw bale"|yurt|nomads|nomad|tipi|"dry stone"|"house building"|"build a house"|"home building"|carpentry|blacksmith|"well drilling"|"hand pump"|"rural water"|gardening|garden|composting|"soil"|"seed"|grafting|pruning|potatoes|poultry|chickens|goats|rabbits|bees|beekeeping|"fish farming"|aquaculture|butchering|smokehouse|milk|cheese|"medicinal plants"|"herbal medicine"|herbs|"first aid"|"wilderness"|"shelter"|camping|woodcraft|canoe|fishing|"commercial fishing"|crab|shellfish|nets|weaving|basket|pottery|tanning|soap|"wood stove"|"solar cooker"|"appropriate technology"|"village"|eskimo|"life in"'''.split('|')
    A={}
    for t in T:
        for scope,c in [('gob','collection:(FedFlix OR usda OR peacecorps OR nara OR us_national_archives) '),('pre','collection:prelinger '),('cc','licenseurl:(*creativecommons.org/licenses/by/* OR *creativecommons.org/licenses/by-sa/* OR *publicdomain*) ')]:
            d=J('https://archive.org/advancedsearch.php?'+urllib.parse.urlencode({'q':f'mediatype:movies AND {c} AND title:({t})','rows':25,'output':'json','fl[]':['identifier','title','year','creator','licenseurl','downloads','item_size','collection','description','runtime'],'sort[]':'downloads desc'},doseq=True)); time.sleep(.4)
            for x in d.get('response',{}).get('docs',[]): A.setdefault(x['identifier'],{k:str(v)[:260] for k,v in x.items()}|{'q':t,'s':scope})
    save('archive.json',A); print('archive',len(A))
def ema():
    b=get('https://www.ema.europa.eu/en/documents/report/medicines-output-herbal_medicines-report_en.xlsx'); open(f'{O}/ema.xlsx','wb').write(b); print('xlsx',len(b))
    slugs='''pelargonii-radix echinaceae-purpureae-herba echinaceae-purpureae-radix echinaceae-pallidae-radix echinaceae-angustifoliae-radix hederae-helicis-folium allii-sativi-bulbus eucalypti-folium eucalypti-aetheroleum menthae-piperitae-aetheroleum caryophylli-floris-aetheroleum melaleucae-aetheroleum lini-semen plantaginis-ovatae-semen plantaginis-ovatae-seminis-tegumentum psyllii-semen sennae-folium sennae-fructus frangulae-cortex rhamni-purshianae-cortex rhei-radix aloes zingiberis-rhizoma curcumae-longae-rhizoma curcumae-xanthorrhizae-rhizoma harpagophyti-radix hyperici-herba tanaceti-parthenii-herba arnicae-flos symphyti-radix capsici-fructus urticae-folium urticae-herba urticae-radix solidaginis-virgaureae-herba betulae-folium ononidis-radix taraxaci-folium taraxaci-radix-cum-herba juniperi-pseudo-fructus-galbulus equiseti-herba levistici-radix orthosiphonis-folium vaccinii-macrocarpi-fructus myrtilli-fructus-siccus myrtilli-fructus-recens agrimoniae-herba verbasci-flos lichen-islandicus sisymbrii-officinalis-herba marrubii-herba origani-majoranae-herba thymi-aetheroleum primulae-flos anisi-fructus anisi-aetheroleum carvi-fructus carvi-aetheroleum trigonellae-foenugraeci-semen gentianae-radix centaurii-herba absinthii-herba cynarae-folium cinnamomi-corticis lupuli-flos avenae-fructus avenae-herba juglandis-folium myrrha violae-tricoloris-herba-cum-flore vitis-agni-casti-fructus cimicifugae-rhizoma bursae-pastoris-herba lamii-albi-flos hamamelidis-cortex hamamelidis-folium-et-cortex rusci-rhizoma hippocastani-semen hippocastani-cortex camelliae-sinensis-non-fermentatae-folium ribis-nigri-folium fraxini-folium salicis-cortex grindeliae-herba eschscholziae-herba leonuri-cardiacae-herba crataegi-folium-cum-flore rosmarini-folium rosmarini-aetheroleum rosae-flos sambuci-flos fumariae-herba polypodii-rhizoma ricini-oleum species-diureticae species-digestivae species-pectorales species-sedativae species-diaphoreticae malvae-sylvestris-flos malvae-folium salviae-officinalis-folium thymi-herba plantaginis-lanceolatae-folium althaeae-radix liquiritiae-radix pini-aetheroleum bistortae-rhizoma quercus-cortex tormentillae-rhizoma fragariae-folium uvae-ursi-folium herniariae-herba phaseoli-fructus cucurbitae-semen sabalis-serrulatae-fructus oleae-folium meliloti-herba filipendulae-ulmariae-herba tiliae-flos millefolii-herba millefolii-flos matricariae-flos calendulae-flos foeniculi-amari-fructus melissae-folium lavandulae-flos lavandulae-aetheroleum valerianae-radix passiflorae-herba boldi-folium chamomillae-romanae-flos soiae-oleum zingiberis andrographidis-paniculatae-folium boswellia'''.split()
    R={}
    def one(s):
        p=get('https://www.ema.europa.eu/en/medicines/herbal/'+s).decode('utf8','replace')
        l=sorted(set(re.findall(r'href="([^"]*herbal-monograph[^"]*_en\.pdf)"',p)))
        l=[x if x.startswith('http') else 'https://www.ema.europa.eu'+x for x in l]
        l=[x for x in l if 'draft' not in x and 'overview' not in x and 'call' not in x] or l
        out=[]
        for k,u in enumerate(l[:4]):
            b=get(u)
            if b[:4]!=b'%PDF': continue
            open('/tmp/%s%d.pdf'%(s,k),'wb').write(b); t=os.popen('pdftotext -layout /tmp/%s%d.pdf -'%(s,k)).read(); out.append((u,t))
        return s,dict(ok=bool(p),links=l,docs=out)
    with ThreadPoolExecutor(3) as ex:
        for s,r in ex.map(one,slugs): R[s]=r
    save('ema.json',R); print('ema',sum(bool(r['docs']) for r in R.values()),'de',len(R),[s for s,r in R.items() if not r['docs']])
def dolencias():
    N='''common-cold flu high-temperature-fever cough bronchitis sore-throat sinusitis-sinus-infection headaches tension-headaches migraine cluster-headaches diarrhoea-and-vomiting food-poisoning dehydration constipation indigestion heartburn-and-acid-reflux stomach-ache flatulence urinary-tract-infections-utis cuts-and-grazes infected-wounds cellulitis boils-and-carbuncles burns-and-scalds sprains-and-strains bruises back-pain osteoarthritis joint-pain toothache dental-abscess mouth-ulcers earache ear-infections itchy-skin atopic-eczema contact-dermatitis insect-bites-and-stings athletes-foot ringworm fungal-nail-infection thrush insomnia generalised-anxiety-disorder period-pain conjunctivitis head-lice-and-nits scabies piles-haemorrhoids sepsis meningitis pneumonia appendicitis kidney-infection tetanus tonsillitis laryngitis gout muscle-cramps nausea vomiting-in-adults vomiting-bug fever-in-children fever-in-adults norovirus chickenpox threadworms sinusitis rosacea hives cold-sores'''.split()
    R={}
    def one(s):
        for base in ('https://www.nhs.uk/conditions/%s/','https://www.nhs.uk/symptoms/%s/'):
            b=get(base%s,n=2)
            if b: return s,(base%s,text(b))
        return s,None
    with ThreadPoolExecutor(3) as ex: R=dict(ex.map(one,N))
    save('nhs.json',R); print('nhs',sum(bool(v) for v in R.values()),len(R),[k for k,v in R.items() if not v])
    M='''acute-diarrhoea|dehydration|fever|acute-otitis-media-aom|sinusitis|common-cold-rhinopharyngitis|bronchitis|cystitis|burns|wounds|furuncles-and-carbuncles|scabies-23942433|dental-infections-23442505|pain'''.split('|')
    P={}
    for q in ['acute diarrhoea','dehydration','fever','otitis','sinusitis','rhinitis and rhinopharyngitis','pharyngitis','cystitis','pyelonephritis','burns','furuncles carbuncles','erysipelas cellulitis','dental infections','constipation','dyspepsia','fungal infections','simple wound','abscess','anxiety insomnia','eczema']:
        P[q]=text(get('https://medicalguidelines.msf.org/en/search?'+urllib.parse.urlencode({'search_api_fulltext':q}),n=1))[:3000]
    save('msf.json',P)
def pubmed():
    H={'resfriado':'(common cold OR "upper respiratory")','gripe':'influenza','fiebre':'fever','tos':'(cough OR bronchitis)','garganta':'("sore throat" OR pharyngitis OR tonsillitis)','sinusitis':'(sinusitis OR rhinosinusitis)','cabeza':'(headache OR migraine)','diarrea':'diarrhea','nauseas':'(nausea OR vomiting)','estrenimiento':'constipation','indigestion':'(dyspepsia OR "irritable bowel" OR flatulence)','ardor':'("gastroesophageal reflux" OR heartburn)','orina':'"urinary tract infection*"','herida':'(wound* AND healing)','piel_infectada':'("skin infection*" OR furuncle OR impetigo)','quemadura':'burns','golpes':'(sprain* OR bruis* OR contusion* OR "soft tissue injur*")','espalda':'("low back pain" OR "muscle soreness")','articulaciones':'osteoarthritis','muelas':'(toothache OR "dental pain" OR "dry socket" OR gingivitis)','oido':'(otitis OR earache)','piel_picor':'(eczema OR dermatitis OR pruritus OR "insect bites")','hongos':'("tinea pedis" OR dermatophyt* OR onychomycosis OR candidiasis)','insomnio':'(insomnia OR anxiety)','regla':'dysmenorrhea'}
    B='https://eutils.ncbi.nlm.nih.gov/entrez/eutils/'; R={}
    for k,c in H.items():
        q=f'({c}[tiab]) AND (herbal*[tiab] OR "medicinal plant*"[tiab] OR phytotherap*[tiab] OR "plant extract*"[tiab] OR honey[tiab] OR ginger[tiab] OR peppermint[tiab] OR turmeric[tiab] OR curcumin[tiab] OR garlic[tiab] OR "aloe vera"[tiab] OR "tea tree"[tiab] OR clove[tiab] OR chamomile[tiab] OR pelargonium[tiab] OR echinacea[tiab] OR andrographis[tiab] OR elderberry[tiab] OR psyllium[tiab] OR cranberry[tiab] OR capsaicin[tiab] OR comfrey[tiab] OR arnica[tiab] OR feverfew[tiab] OR lavender[tiab] OR valerian[tiab] OR fennel[tiab]) AND ("systematic review"[pt] OR "meta-analysis"[pt] OR "Cochrane Database Syst Rev"[ta]) AND humans[mh] AND 2008:2026[dp]'
        ids=J(B+'esearch.fcgi?'+urllib.parse.urlencode(dict(db='pubmed',term=q,retmax=40,retmode='json',sort='relevance'))).get('esearchresult',{}).get('idlist',[]); time.sleep(.5)
        c2=J(B+'esearch.fcgi?'+urllib.parse.urlencode(dict(db='pubmed',term=q+' AND "Cochrane Database Syst Rev"[ta]',retmax=25,retmode='json'))).get('esearchresult',{}).get('idlist',[]); time.sleep(.5)
        ids=list(dict.fromkeys(c2+ids))
        x=get(B+'efetch.fcgi?'+urllib.parse.urlencode(dict(db='pubmed',id=','.join(ids),rettype='abstract',retmode='xml'))).decode('utf8','replace') if ids else ''; time.sleep(.5)
        L=[]
        for a in re.findall(r'<PubmedArticle>.*?</PubmedArticle>',x,re.S):
            g=lambda p:html.unescape(re.sub('<[^>]+>','',' '.join(re.findall(p,a,re.S))))
            L.append(dict(pmid=re.search(r'<PMID[^>]*>(\d+)',a)[1],t=g(r'<ArticleTitle.*?>(.*?)</ArticleTitle>'),j=g(r'<ISOAbbreviation>(.*?)</ISOAbbreviation>'),y=(re.search(r'<PubDate>.*?<Year>(\d+)',a,re.S) or [0,''])[1],doi=(re.search(r'<ArticleId IdType="doi">(.*?)<',a) or [0,''])[1],ret='Retracted Publication' in a,a=g(r'<AbstractText.*?>(.*?)</AbstractText>')[:2600]))
        R[k]=L; print(k,len(L),flush=True)
    save('pubmed.json',R)
def libros():
    Q=['"homes of earth"','"rammed earth" OR adobe OR "earth wall*"','"log cabin*" OR "building with logs" OR "log building*" OR "log structures"','"shelters, shacks" OR shanties','"stone masonry" OR "dry stone" OR "stone house"','"thatch*" OR "roofing" AND (village OR rural)','"construction handbook" OR "self-help construction" OR "low cost housing" OR "rural construction"','"fishing gear" OR "crab pot*" OR "eel" AND (fishery OR trap* OR pot*)','"fish traps" OR "fish weir*" OR "traps and pots" OR "small-scale fishing" OR "artisanal fish*"','"fishery leaflet" AND (gear OR trap OR pot OR net)','deadfalls OR "steel traps" OR "trapper"','"wood stove*" OR "lorena" OR "mud stove*" OR "masonry heater"','"basket*" AND (how OR making OR bulletin)','"home tanning" OR "tanning hides"','"farm carpentry" OR "timber framing" OR "farm buildings" OR "handbook of carpentry"','"goat*" AND (milk OR dairy) AND (bulletin OR "peace corps")','"cheese" AND (home OR farm) AND bulletin','"medicinal plants" AND (cultivation OR drying OR collection OR bulletin)','"drug plants" OR "weeds used in medicine" OR "american medicinal"','"fireplaces and chimneys"','"well drilling" OR "hand dug wells" OR "spring development"','"village technology" OR "appropriate technology" OR "handy farm devices"','"potato*" AND (growing OR culture) AND "farmers bulletin"','"wheat" OR "grain" AND ("small farm" OR threshing) AND "farmers bulletin"','"mushroom growing"','yurt OR nomad* AND (tent OR dwelling)','bushcraft OR "camp craft" OR woodcraft OR "outdoor handy book"']
    R={}
    for q in Q:
        d=J('https://archive.org/advancedsearch.php?'+urllib.parse.urlencode({'q':f'mediatype:texts AND title:({q})','rows':40,'output':'json','fl[]':['identifier','title','year','licenseurl','creator','publisher','downloads','collection','imagecount','access-restricted-item'],'sort[]':'downloads desc'},doseq=True)); time.sleep(.5)
        R[q]=[{k:str(v)[:150] for k,v in x.items()} for x in d.get('response',{}).get('docs',[]) if not x.get('access-restricted-item')]
        print(q[:50],len(R[q]))
    save('libros.json',R)
{'libros':libros,'commons':commons,'archive':archive,'ema':ema,'dolencias':dolencias,'pubmed':pubmed}[sys.argv[1]]()
