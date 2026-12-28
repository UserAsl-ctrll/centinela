import json,sys,urllib.request,urllib.parse,time,re,xml.etree.ElementTree as ET,os
O=sys.argv[1]; UA={'User-Agent':'CentinelaSaber/1.0 (https://github.com/UserAsl-ctrll/centinela)'}
def get(u,t=60,n=3):
    for k in range(n):
        try: return urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=t).read()
        except Exception as e: err=e; time.sleep(3*(k+1))
    print('ERR',u[:140],err); return b''
def J(u,**k):
    b=get(u,**k)
    try: return json.loads(b)
    except Exception: return {}
def save(n,x): open(f'{O}/{n}','w').write(x if isinstance(x,str) else json.dumps(x,ensure_ascii=False,indent=0))
# 1 kiwix
out=[]
for lang in ['eng','spa']:
    for start in range(0,6000,500):
        b=get(f'https://library.kiwix.org/catalog/v2/entries?lang={lang}&count=500&start={start}')
        if not b: break
        r=ET.fromstring(b); ns={'a':'http://www.w3.org/2005/Atom'}
        es=r.findall('a:entry',ns)
        for e in es:
            t=lambda x:(e.findtext('a:'+x,'',ns) or '').strip()
            l=[x for x in e.findall('a:link',ns) if 'acquisition' in x.get('rel','')]
            out.append([lang,t('name'),t('flavour'),t('title'),t('summary')[:160],t('category'),t('tags')[:120],int(l[0].get('length',0))//2**20 if l else 0,t('updated')[:10]])
        if len(es)<500: break
save('kiwix.tsv','\n'.join('\t'.join(map(str,x)) for x in out)); print('kiwix',len(out))
# 2 commons
qs='''campfire|start fire|fire making|bow drill|ferro rod|fire starting survival|flint and steel|hand drill fire|shelter building|snow cave|igloo building|quinzhee|lean-to shelter|tarp shelter|water purification|water filter|solar still|solar disinfection|boil water|knot tying|bowline|clove hitch|rope|first aid|tourniquet|CPR|bandage|wound|splint|recovery position|hemorrhage control|choking heimlich|burns first aid|hypothermia|frostbite|survival training|SERE|survival school|wilderness survival|fishing|gill net|fishing net making|fish trap|cleaning fish|filleting fish|smoking fish|snare|trapping|compass navigation|land navigation|map reading|signal mirror|compost|composting|vegetable garden|planting potatoes|seed saving|sowing seeds|hydroponics|raised bed|greenhouse|grafting|beekeeping|chicken keeping|canning food|food preservation|sauerkraut|drying food|bread baking|soap making|rocket stove|solar oven|biogas|hand pump|well digging|rainwater harvesting|solar panel installation|axe|wood splitting|knife sharpening|flintknapping|basket weaving|cordage|tanning hide|edible insects|avalanche rescue|river crossing|ice rescue|swimming rescue|latrine|hand washing|emergency kit|earthquake|flood safety|childbirth|suture|dressing wound|chest seal|needle decompression|litter carry|casualty evacuation'''.split('|')
V={}
for q in qs:
    u='https://commons.wikimedia.org/w/api.php?'+urllib.parse.urlencode(dict(action='query',format='json',generator='search',gsrsearch=f'filetype:video {q}',gsrnamespace=6,gsrlimit=25,prop='videoinfo',viprop='url|size|extmetadata|mime|derivatives',viextmetadatafilter='LicenseShortName|Artist|ImageDescription|DateTimeOriginal'))
    d=J(u); time.sleep(1.2)
    for p in (d.get('query',{}).get('pages',{}) or {}).values():
        i=(p.get('videoinfo') or [{}])[0]; m=i.get('extmetadata',{})
        s=lambda k:re.sub('<[^>]+>','',m.get(k,{}).get('value','')).strip().replace('\n',' ').replace('\t',' ')
        v=V.setdefault(p['title'],dict(q=[],dur=round(i.get('duration',0)),mb=i.get('size',0)//2**20,h=i.get('height'),lic=s('LicenseShortName'),by=s('Artist')[:80],d=s('ImageDescription')[:300],url=i.get('url'),der=[(x.get('transcodekey'),x.get('bandwidth')) for x in i.get('derivatives',[]) if x.get('transcodekey')]))
        v['q'].append(q)
save('commons.json',V); print('commons',len(V))
# 3 archive.org
A={}
for q in ['title:("FM 21-76")','title:("FM 3-05.70")','title:(survival manual) AND mediatype:texts AND (army OR "air force" OR navy)','title:("AFR 64-4" OR "AFM 64-4" OR "AFP 64-5")','title:("FM 4-25.11" OR "FM 21-11" OR "TC 4-02.1")','title:("FM 31-70" OR "ATTP 3-97.11" OR "FM 31-71")','title:("FM 5-125" OR "TC 3-97.61")','title:("FM 21-10" OR "FM 4-25.12" OR "TC 4-02.3")','title:("complete guide to home canning")','title:("FM 3-25.26" OR "TC 3-25.26")','title:(survival) AND mediatype:movies AND (army OR "air force" OR navy OR "training film")','title:("first aid") AND mediatype:movies AND (army OR navy OR "training film")','title:("farmers bulletin") AND (garden OR canning OR drying OR storage)','title:("victory garden") AND mediatype:movies','collection:prelinger AND (canning OR gardening OR "first aid" OR camping OR fishing)','collection:usda* AND title:(garden OR storage OR root)','title:("shelter" OR "fallout") AND mediatype:movies AND collection:FedFlix','collection:FedFlix AND (survival OR "first aid" OR water OR fire OR food)']:
    d=J('https://archive.org/advancedsearch.php?'+urllib.parse.urlencode({'q':q,'rows':40,'output':'json','fl[]':['identifier','title','year','creator','licenseurl','downloads','item_size','mediatype','collection'],'sort[]':'downloads desc'},doseq=True))
    A[q]=[{k:(str(v)[:160]) for k,v in x.items()} for x in d.get('response',{}).get('docs',[])]
save('archive.json',A); print('ia',sum(map(len,A.values())))
# 4 GBIF Bélgica (plantas y hongos)
G={}
for kn,k in [('plantas',7707728),('hongos',34)]:
    r=[]
    for off in range(0,2000,1000):
        d=J(f'https://api.gbif.org/v1/occurrence/search?country=BE&taxonKey={k}&year=2015,2026&limit=0&facet=speciesKey&facetLimit=1000&facetOffset={off}',t=120)
        r+= [(int(c['name']),c['count']) for f in d.get('facets',[]) for c in f['counts']]
    G[kn]=r
save('gbif.json',G); print('gbif',{k:len(v) for k,v in G.items()})
from concurrent.futures import ThreadPoolExecutor
keys=[k for k,_ in G['plantas'][:900]]+[k for k,_ in G['hongos'][:250]]
def sp(k):
    d=J(f'https://api.gbif.org/v1/species/{k}'); return k,d.get('canonicalName'),d.get('scientificName'),d.get('family')
with ThreadPoolExecutor(8) as ex: save('especies.json',list(ex.map(sp,keys)))
