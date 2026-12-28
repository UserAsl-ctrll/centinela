import json,sys,urllib.request,urllib.parse,time,re,subprocess,os
O=sys.argv[1]; UA={'User-Agent':'CentinelaSaber/1.0 (https://github.com/UserAsl-ctrll/centinela)'}
def get(u,t=180,n=3):
    for k in range(n):
        try: return urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=t).read()
        except Exception as e: err=e; time.sleep(4*(k+1))
    print('ERR',u[:140],err); return b''
def J(u):
    try: return json.loads(get(u))
    except Exception: return {}
def save(n,x): open(f'{O}/{n}','w').write(x if isinstance(x,str) else json.dumps(x,ensure_ascii=False,indent=0))
M=[]
for q in ['identifier:gov.faa.survival*','identifier:edu.alaska*','collection:FedFlix AND title:(survival)','collection:FedFlix AND title:("first aid" OR bleeding OR burns OR wound OR CPR OR hypothermia)','collection:FedFlix AND title:(cold OR winter OR arctic OR desert OR navigation OR map OR compass)','collection:FedFlix AND title:(garden OR soil OR compost OR farm OR canning OR food)','collection:FedFlix AND title:(water OR sanitation OR shelter OR flood OR earthquake)','title:("aircrew survival")','collection:FedFlix AND title:(chain saw OR axe OR "crosscut" OR knots OR rope)','creator:("University of Alaska") AND mediatype:movies','mediatype:movies AND licenseurl:(*publicdomain*) AND title:(compost OR "root cellar" OR "seed saving" OR "raised bed" OR permaculture OR "solar cooker" OR "rocket stove")','mediatype:movies AND licenseurl:(*creativecommons.org/licenses/by/* OR *licenses/by-sa/*) AND title:(survival OR bushcraft OR "bow drill" OR "fire starting" OR shelter OR foraging)','mediatype:movies AND licenseurl:(*creativecommons.org/licenses/by/* OR *licenses/by-sa/*) AND title:(compost OR garden OR permaculture OR "seed saving" OR canning)']:
    d=J('https://archive.org/advancedsearch.php?'+urllib.parse.urlencode({'q':q,'rows':150,'output':'json','fl[]':['identifier','title','year','licenseurl','downloads','description','runtime','creator'],'sort[]':'downloads desc'},doseq=True))
    M.append([q,[{k:str(v)[:260] for k,v in x.items()} for x in d.get('response',{}).get('docs',[])]])
save('pelis.json',M)
os.makedirs(f'{O}/txt',exist_ok=True)
for i in ['fm-3-05.70-survival-2002','FM4-25.11','fm-31-70-basic-cold-weather-manual-1968','FM3-25x26','field-hygiene-and-sanitation-tc-4-02.3-may-2015','usda-complete-guide-to-home-canning-2015-revision','fm-5-125-rigging-techniques-procedures-and-applications-1995','Fm21-76-1','Afr64-4352-481Survivalmanual','military-mountaineering-tc-3-97.61-november-2025']:
    f=J(f'https://archive.org/metadata/{i}').get('files',[])
    p=sorted([x for x in f if x['name'].lower().endswith('.pdf') and '_text' not in x['name'].lower()],key=lambda x:-int(x.get('size',0)))
    print(i,[(x['name'],int(x.get('size',0))//2**20) for x in p[:4]])
    if not p: continue
    b=get(f'https://archive.org/download/{i}/'+urllib.parse.quote(p[0]['name']),600); open('/tmp/a.pdf','wb').write(b)
    subprocess.run(['pdftotext','-layout','/tmp/a.pdf',f'{O}/txt/{i}.txt']); 
    s=open(f'{O}/txt/{i}.txt',errors='replace').read(); print('  letras',len(s),'pág',s.count('\f'))
    if len(s)<100000:
        t=[x for x in f if x['name'].endswith('_djvu.txt')]
        if t: save(f'txt/{i}.djvu.txt',get(f'https://archive.org/download/{i}/'+urllib.parse.quote(t[0]['name'])).decode('utf8','replace'))
