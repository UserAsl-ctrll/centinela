import json,re,sys,time,urllib.request,urllib.parse
O=sys.argv[1]; V={}
Q='''fish trap|trampa pesca|nasse pêche|piège|Falle bauen|snare|bushcraft|survival|supervivencia|survie|shelter|abri forêt|refugio|cabane en bois|log cabin|Blockhaus|yurt|yourte|yurta|Jurte|tipi|nomad|nómadas|nomades|cob house|adobe|terre crue|pisé|torchis|casa de barro|bioconstrucción|éco-construction|Lehmbau|earthbag|superadobe|straw bale|paille maison|toit de chaume|bambou|chaux|poêle de masse|rocket stove|four à pain|horno de barro|potager|huerta|huerto|vegetable garden|permaculture|permacultura|semences|semillas|compost|buttes|greffe|plantes médicinales|plantas medicinales|medicinal plants|Heilpflanzen|herbalisme|herboristerie|tisane|baume calendula|pomada|remedios caseros|teinture mère|filtre à eau|bélier hydraulique|toilettes sèches|low-tech|vannerie|cesteria|poules|gallinas|abeilles|abejas|bokashi|fermentation légumes|conserves|séchoir solaire|savon|tanner peau|forge|feu friction|premiers secours|primeros auxilios|first aid|nœuds|knots|fishing net|filet de pêche|foraging|champignons|canoe building|pan casero|pain au levain|fromage'''.split('|')
for q in Q:
    for a in range(4):
        try:
            u='https://sepiasearch.org/api/v1/search/videos?'+urllib.parse.urlencode(dict(search=q,count=60,start=0,sort='-match',durationMin=60,durationMax=4200,licenceOneOf=[1,2,7]),doseq=True)
            d=json.loads(urllib.request.urlopen(urllib.request.Request(u,headers={'User-Agent':'CentinelaSaber/1.0'}),timeout=60).read()); break
        except Exception as e: print(q,e,flush=True); d={}; time.sleep(5)
    for x in d.get('data',[]):
        v=V.setdefault(x['uuid'],dict(q=[],t=x['name'],url=x['url'],dur=x['duration'],lic=(x.get('licence')or{}).get('label'),lang=(x.get('language')or{}).get('id'),by=(x.get('account')or{}).get('displayName'),host=(x.get('account')or{}).get('host'),ch=(x.get('channel')or{}).get('displayName'),views=x.get('views'),cat=(x.get('category')or{}).get('label'),d=(x.get('description')or'')[:400],nsfw=x.get('nsfw'),date=x.get('publishedAt','')[:10])); v['q'].append(q)
    print(q,d.get('total'),len(V),flush=True); time.sleep(1)
json.dump(V,open(O+'/peertube.json','w'),ensure_ascii=False)
