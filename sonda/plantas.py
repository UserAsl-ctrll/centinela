import json,io,os,requests,numpy as np,time
from PIL import Image,ImageOps
from ai_edge_litert.interpreter import Interpreter
m=json.load(open('/tmp/model.json')); lab=open('/tmp/labels.txt').read().split(); out=set(m['masks']['outdoor'])
it=Interpreter(model_path='/tmp/o/modelo.dat'); it.allocate_tensors(); I=it.get_input_details()[0]; O=it.get_output_details()[0]; print(I,O)
def prep(im):
    im=ImageOps.exif_transpose(im).convert('RGB'); s=min(im.size); l,t=(im.width-s)//2,(im.height-s)//2; im=im.crop((l,t,l+s,t+s))
    if im.width>448: im=im.resize((448,448),Image.BOX)
    im=im.resize((366,366),Image.BILINEAR).crop((23,23,343,343)); return np.asarray(im,dtype=np.float32)[None]
def run(im):
    it.set_tensor(I['index'],prep(im)); it.invoke(); p=it.get_tensor(O['index'])[0].copy()
    for i,l in enumerate(lab):
        if l not in out: p[i]*=.4
    return p/p.sum()
sp='Urtica dioica,Sambucus nigra,Sambucus ebulus,Taraxacum officinale,Digitalis purpurea,Allium ursinum,Convallaria majalis,Colchicum autumnale,Achillea millefolium,Plantago lanceolata,Hypericum perforatum,Heracleum mantegazzianum,Heracleum sphondylium,Anthriscus sylvestris,Taxus baccata,Quercus robur,Fagus sylvatica,Castanea sativa,Aesculus hippocastanum,Rubus fruticosus,Rosa canina,Aconitum napellus,Conium maculatum,Atropa belladonna,Cicuta virosa,Daucus carota,Amanita phalloides,Boletus edulis,Solanum nigrum,Matricaria chamomilla'.split(',')
S=requests.Session(); S.headers['User-Agent']='centinela-prueba/1.0 (github UserAsl-ctrll/centinela)'
os.makedirs('/tmp/o/fotos',exist_ok=True); t1=t3=n=0; f1=f3=0;k=0
for s in sp:
    try:
        r=S.get('https://api.inaturalist.org/v1/observations',params=dict(taxon_name=s,quality_grade='research',photo_license='cc0,cc-by',place_id=7008,per_page=6,order_by='votes')).json()['results'] or S.get('https://api.inaturalist.org/v1/observations',params=dict(taxon_name=s,quality_grade='research',photo_license='cc0,cc-by',per_page=6,order_by='votes')).json()['results']
    except Exception as e: print(s,e); continue
    ps=[]
    for o in r[:6]:
        ph=o['photos'][0]
        try: im=Image.open(io.BytesIO(S.get(ph['url'].replace('square','large')).content))
        except Exception as e: continue
        p=run(im); ps.append(p); top=p.argsort()[::-1][:3]; names=[m['species'][lab[i]] for i in top]
        n+=1; t1+=names[0]==s; t3+=s in names
        print(s,'|',[(a,round(float(p[i]),2)) for a,i in zip(names,top)],ph['id'],ph['license_code'],ph['attribution'])
        if len(ps)==1:
            im.convert('RGB').save(f"/tmp/o/fotos/{s.replace(' ','_')}.jpg",quality=88)
    for a in range(0,len(ps)-1,2):
        q=(ps[a]+ps[a+1])/2; top=q.argsort()[::-1][:3]; names=[m['species'][lab[i]] for i in top]; k+=1; f1+=names[0]==s; f3+=s in names
    time.sleep(1)
print('una foto',t1,t3,n,'dos fotos',f1,f3,k)
