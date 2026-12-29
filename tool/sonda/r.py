import json,math,sys,time,urllib.request,os,concurrent.futures as cf
O=sys.argv[1]; S=json.load(open('tool/sonda/mapas.json'))
UA={'User-Agent':'Centinela/1.0 (mapa sin conexion; github.com/UserAsl-ctrll/centinela)'}
def get(u,t=40):
    r=urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=t); return r.status,r.headers,r.read()
W=20037508.342789244
def url(t,z,x,y,w):
    s=2*W/2**z; b=f"{-W+x*s},{W-(y+1)*s},{-W+(x+1)*s},{W-y*s}"
    return t.replace('{z}',str(z)).replace('{x}',str(x)).replace('{-y}',str(2**z-1-y)).replace('{y}',str(y)).replace('{w}',str(w)).replace('{bbox}',b)
def one(k):
    t,ps=S[k]; out=[]
    for i,(la,lo) in enumerate(ps):
        for z in (14,17,18,19,20,21):
            n=2**z; x=int((lo+180)/360*n); r=math.radians(la); y=int((1-math.log(math.tan(r)+1/math.cos(r))/math.pi)/2*n)
            w=512 if '{w}' in t else 256
            if w==512 and z in(14,21): continue
            t0=time.time()
            try:
                st,h,b=get(url(t,z,x,y,w)); ct=h.get('Content-Type'); 
                e={'jpeg':'jpg','jpg':'jpg','png':'png'}.get((ct or '').split('/')[-1].split(';')[0],'txt')
                if z>=17: open(f'{O}/{k}_{i}_{z}.{e}','wb').write(b[:3000] if e=='txt' else b)
                out.append([k,i,z,st,ct,len(b),round(time.time()-t0,2),h.get('Cache-Control')])
            except Exception as ex: out.append([k,i,z,str(ex)[:120],round(time.time()-t0,2)])
    return out
with cf.ThreadPoolExecutor(8) as ex: res=[r for l in ex.map(one,S) for r in l]
open(O+'/res.txt','w').write('\n'.join(map(str,res)))
for n,u in {'vl.xml':'https://geo.api.vlaanderen.be/OMWRGBMRVL/wmts?SERVICE=WMTS&REQUEST=GetCapabilities','wa.json':'https://geoservices.wallonie.be/arcgis/rest/services/IMAGERIE/ORTHO_LAST/MapServer?f=json','nl.xml':'https://service.pdok.nl/hwh/luchtfotorgb/wmts/v1_0?request=GetCapabilities&service=wmts','ofm.json':'https://tiles.openfreemap.org/planet','ofmtos.html':'https://openfreemap.org/tos/','vlic.html':'https://www.vlaanderen.be/digitaal-vlaanderen/onze-diensten-en-platformen/open-data/voorwaarden-voor-het-hergebruik-van-overheidsinformatie/modellicentie-gratis-hergebruik'}.items():
    try: open(f'{O}/{n}','wb').write(get(u)[2])
    except Exception as e: open(f'{O}/{n}','w').write('ERR '+str(e))
try:
    tj=json.load(open(O+'/ofm.json'))['tiles'][0]
    for nm,la,lo,z in [('bru',50.8467,4.3525,14),('bru13',50.8467,4.3525,13),('ard',50.09,5.6,14),('sahara',24.0,5.0,10)]:
        n=2**z; x=int((lo+180)/360*n); r=math.radians(la); y=int((1-math.log(math.tan(r)+1/math.cos(r))/math.pi)/2*n)
        b=get(tj.replace('{z}',str(z)).replace('{x}',str(x)).replace('{y}',str(y)))[2]; open(f'{O}/ofm_{nm}_{z}_{x}_{y}.pbf','wb').write(b)
except Exception as e: open(O+'/ofmerr.txt','w').write(str(e))
