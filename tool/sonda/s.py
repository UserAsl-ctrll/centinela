import json,sys,urllib.request,urllib.parse,time
O=sys.argv[1]; UA={'User-Agent':'CentinelaSaber/1.0 (https://github.com/UserAsl-ctrll/centinela)'}
def J(u):
    for k in range(3):
        try: return json.loads(urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=120).read())
        except Exception as e: err=e; time.sleep(4)
    print('ERR',u[:120],err); return {}
R=[]
for q in ['title:("growing vegetables in the home garden")','title:("storing vegetables and fruits" OR "home storage of vegetables" OR "root cellar")','title:("nuclear war survival skills")','title:("individual water supply systems" OR "small water supplies" OR "hand dug wells" OR "driven wells")','title:(compost*) AND (USDA OR "department of agriculture" OR extension) AND mediatype:texts','title:("saving seed" OR "seed saving" OR "vegetable seeds" OR "home garden") AND (USDA OR "department of agriculture") AND mediatype:texts','title:(rabbits OR poultry OR chickens) AND "department of agriculture" AND (backyard OR small OR home) AND mediatype:texts','title:("home butchering" OR "farm butchering" OR "smoking meat" OR "curing pork" OR "slaughtering, cutting") AND mediatype:texts','title:("peace corps" OR "VITA") AND (garden OR well OR water OR compost OR latrine OR stove) AND mediatype:texts','creator:("peace corps") AND title:(manual OR handbook OR guide) AND title:(gardening OR agriculture OR beekeeping OR fish OR water OR wells OR stove OR soil OR crops)','title:("where there is no") AND mediatype:texts','title:("village technology handbook")','title:(ATP 4-02 OR "TCCC" OR "tactical combat casualty care handbook")','title:("fur trapping" OR "trapping manual" OR "deadfalls and snares")','title:("net making" OR "how to make nets" OR "fish nets")','title:("ropework" OR "knots splices")','title:("bush craft" OR "camp craft" OR woodcraft OR "camping and woodcraft") AND date:[1880-01-01 TO 1928-12-31]']:
    d=J('https://archive.org/advancedsearch.php?'+urllib.parse.urlencode({'q':q,'rows':25,'output':'json','fl[]':['identifier','title','year','licenseurl','downloads','creator','item_size','collection'],'sort[]':'downloads desc'},doseq=True))
    R.append([q,[{k:str(v)[:140] for k,v in x.items()} for x in d.get('response',{}).get('docs',[])]])
V={}
for i in '''gov.faa.survival.1 gov.faa.survival.2 gov.faa.survival.3 gov.faa.survival.4 gov.faa.survival.5 gov.faa.survival.6 gov.faa.survival.7 gov.faa.survival.8
edu.alaska.fnh-01284.1 edu.alaska.fnh-01281.1 edu.alaska.fnh-01281.2 edu.alaska.fnh-01284.3 edu.alaska.fnh-01287.1 edu.alaska.fnh-01287.2 edu.alaska.fnh-01285.1 edu.alaska.fnh-01285.2 edu.alaska.fnh-01285.3 edu.alaska.fnh-01285.4 edu.alaska.fnh-01285.5 edu.alaska.fnh-01283 edu.alaska.fnh-01290
gov.ntis.ava11657vnb1 gov.dod.dimoc.505614 gov.dod.dimoc.29407 gov.dod.dimoc.28925 gov.dod.dimoc.65021 gov.archives.arc.2569762 gov.ntis.ava21190vnb1 gov.archives.arc.36913
survivallivingoffthelandintemperateregions1955usnavy survivalfieldwaterpurificationforindividualsandgroups1943usa survivallandandliveinthedesert1945usarmyairforcestrainingfil survivalhotlandsdesertclimates SurvivalEvas SurvivalEvas_2 victory_garden
edu.uvm.cropping.2 edu.uvm.tillage.2 gov.usda.nrcs.landscape.02 edu.nmsu.fight.2 edu.nmsu.fight.8 edu.nmsu.viga.1 edu.nmsu.soilwho defend-the-soil 111-fb-220 gov.nwcg.nfes.2709'''.split():
    d=J(f'https://archive.org/metadata/{i}'); f=d.get('files',[])
    V[i]=dict(t=d.get('metadata',{}).get('title'),lic=d.get('metadata',{}).get('licenseurl'),desc=str(d.get('metadata',{}).get('description'))[:400],f=[(x['name'],x.get('format'),int(x.get('size',0))//2**20,x.get('length'),x.get('height'),x.get('sha1')) for x in f if x['name'].lower().endswith(('.mp4','.m4v','.ogv','.srt'))])
json.dump(R,open(f'{O}/docs.json','w'),ensure_ascii=False); json.dump(V,open(f'{O}/vid.json','w'),ensure_ascii=False)
