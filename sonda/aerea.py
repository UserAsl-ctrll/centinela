import json,math,requests,time
L=json.load(open('sonda/fuentes.json')); L=L if isinstance(L,list) else next(v for v in L.values() if isinstance(v,list))
P={'be-vl':(50.85,4.35),'be-wal':(50.465,4.865),'lu':(49.61,6.13)}
print([ (x['id'],x['sitio'],x['zoom']) for x in L])
def bbox(lat,lon,z):
    n=2**z; x=int((lon+180)/360*n); r=math.radians(lat); y=int((1-math.log(math.tan(r)+1/math.cos(r))/math.pi)/2*n); R=20037508.342789244; s=2*R/n
    return x,y,z,f"{x*s-R},{R-(y+1)*s},{(x+1)*s-R},{R-y*s}"
for f in L:
    if not f['id'].startswith(('be','lu','nl','fr')): continue
    lat,lon=P.get(f['id'],(50.465,4.865) if 'al' in f['sitio'].lower() else (50.85,4.35))
    if f['id'].startswith('nl'): lat,lon=52.09,5.12
    if f['id'].startswith('fr'): lat,lon=48.85,2.35
    for z in (16,17,18):
        x,y,z,b=bbox(lat,lon,z); u=f['url'].replace('{bbox}',b).replace('{z}',str(z)).replace('{x}',str(x)).replace('{y}',str(y))
        t=time.time()
        try:
            r=requests.get(u,timeout=30,headers={'User-Agent':'Centinela/1.0'}); print(f['id'],z,r.status_code,r.headers.get('content-type'),len(r.content),round(time.time()-t,1),r.content[:120] if len(r.content)<900 else '')
        except Exception as e: print(f['id'],z,'ERR',str(e)[:200],round(time.time()-t,1))
