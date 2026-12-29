import json,io,os,requests,numpy as np,time
from PIL import Image,ImageOps
from ai_edge_litert.interpreter import Interpreter
m=json.load(open('/tmp/model.json')); lab=open('/tmp/labels.txt').read().split(); out=set(m['masks']['outdoor'])
it=Interpreter(model_path='/tmp/o/modelo.dat'); it.allocate_tensors(); I=it.get_input_details()[0]; O=it.get_output_details()[0]; print(I,O)
def prep(im):
    im=ImageOps.exif_transpose(im).convert('RGB'); s=min(im.size); l,t=(im.width-s)//2,(im.height-s)//2; im=im.crop((l,t,l+s,t+s))
    if im.width>448: im=im.resize((448,448),Image.BOX)
    im=im.resize((366,366),Image.BILINEAR).crop((23,23,343,343)); return np.asarray(im,dtype=np.float32)[None]
def views(im):
    im=ImageOps.exif_transpose(im).convert('RGB'); w,h=im.size; m=min(w,h); c=int(m*.62); l,t=(w-c)//2,(h-c)//2
    a=[run(im)]; a.append(run(ImageOps.mirror(im))); a.append(run(im.crop((l,t,l+c,t+c))))
    # los dos extremos del lado largo
    if w!=h:
        a.append(run(im.crop((0,0,m,m)))); a.append(run(im.crop((w-m,h-m,w,h))))
    else: a+= [a[0],a[0]]
    return a
def run(im):
    it.set_tensor(I['index'],prep(im)); it.invoke(); p=it.get_tensor(O['index'])[0].copy()
    for i,l in enumerate(lab):
        if l not in out: p[i]*=.4
    return p/p.sum()
sp='Urtica dioica,Sambucus nigra,Sambucus ebulus,Taraxacum officinale,Digitalis purpurea,Allium ursinum,Convallaria majalis,Colchicum autumnale,Achillea millefolium,Plantago lanceolata,Hypericum perforatum,Heracleum mantegazzianum,Heracleum sphondylium,Anthriscus sylvestris,Taxus baccata,Quercus robur,Fagus sylvatica,Castanea sativa,Aesculus hippocastanum,Rubus fruticosus,Rosa canina,Aconitum napellus,Conium maculatum,Atropa belladonna,Cicuta virosa,Daucus carota,Amanita phalloides,Boletus edulis,Solanum nigrum,Matricaria chamomilla'.split(',')
S=requests.Session(); S.headers['User-Agent']='centinela-prueba/1.0 (github UserAsl-ctrll/centinela)'
os.makedirs('/tmp/o/fotos',exist_ok=True); V=[]; t1=t3=n=0; f1=f3=0;k=0
for s in sp:
    try:
        r=S.get('https://api.inaturalist.org/v1/observations',params=dict(taxon_name=s,quality_grade='research',photo_license='cc0,cc-by',place_id=7008,per_page=6,order_by='votes')).json()['results'] or S.get('https://api.inaturalist.org/v1/observations',params=dict(taxon_name=s,quality_grade='research',photo_license='cc0,cc-by',per_page=6,order_by='votes')).json()['results']
    except Exception as e: print(s,e); continue
    ps=[]
    for o in r[:6]:
        ph=o['photos'][0]
        try: im=Image.open(io.BytesIO(S.get(ph['url'].replace('square','large')).content))
        except Exception as e: continue
        v=views(im); V.append((s,ph['id'],v)); p=v[0]; ps.append(p); top=p.argsort()[::-1][:3]; names=[m['species'][lab[i]] for i in top]
        n+=1; t1+=names[0]==s; t3+=s in names
        print(s,'|',[(a,round(float(p[i]),2)) for a,i in zip(names,top)],ph['id'],ph['license_code'],ph['attribution'])
        if len(ps)==1:
            im.convert('RGB').save(f"/tmp/o/fotos/{s.replace(' ','_')}.jpg",quality=88)
    for a in range(0,len(ps)-1,2):
        q=(ps[a]+ps[a+1])/2; top=q.argsort()[::-1][:3]; names=[m['species'][lab[i]] for i in top]; k+=1; f1+=names[0]==s; f3+=s in names
    time.sleep(1)
print('una foto',t1,t3,n,'dos fotos',f1,f3,k)

import itertools
known=set(m['species'].values()); fix={'Atropa belladonna':'Atropa bella-donna'}
def score(sel,name):
    a=b=n=c=ck=0
    for s,i,v in V:
        s=fix.get(s,s); q=sum(v[k] for k in sel)/len(sel); o=q.argsort()[::-1]; nm=[m['species'][lab[j]] for j in o[:3]]
        if s in known: n+=1; a+=nm[0]==s; b+=s in nm
        if q[o[0]]>=.7 and q[o[0]]-q[o[1]]>=.25: c+=1; ck+=nm[0]==s
    print(name,'top1',a,'top3',b,'de',n,'| claras',ck,'de',c)
for name,sel in dict(normal=[0],espejo=[0,1],centro=[0,2],espejo_centro=[0,1,2],extremos=[0,3,4],todo=[0,1,2,3,4]).items(): score(sel,name)
