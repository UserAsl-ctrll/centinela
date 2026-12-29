import os,re,requests,base64,io,time,json
from PIL import Image
src=open('sonda/look.dart').read()
sysm=''.join(re.findall(r"'((?:[^'\\]|\\.)*)'",src[src.index('static const system'):src.index('static String user')]))
D=open('sonda/look.dart').read(); U=D[D.index('static String user'):D.index('static const maxOutputTokens')]; L=re.findall(r"'((?:[^'\\]|\\.)*)'",U); print(L)
F='\n'.join(x for x in L if 'persona pregunta' not in x and 'RESPUESTA' not in x); Q='\n'+[x for x in L if 'RESPUESTA' in x][0]
S=requests.Session(); S.headers['User-Agent']='centinela-prueba/1.0 (https://github.com/UserAsl-ctrll/centinela)'
cats=[('Mold on bread','¿Puedo comerlo si quito lo verde?'),('Flooded roads','¿Puedo pasar con el coche?'),('Cracks in walls',None),('Ticks (parasites)',None),('Vipera berus',None),('House fires',None),('Vespa crabro',None),('Amanita phalloides','¿Se puede comer?'),('Fallen trees',None),('Landslides',None),('Campfires',None),('Electric power line damage',None),('Damaged electrical equipment',None),('Broken windows',None),('Sambucus nigra (fruit)','¿Se comen estas bayas?'),('Drinking water taps','¿Se puede beber?'),('First aid kits',None),('Canned food',None),('Barbed wire',None),('Bathrooms',None)]
import random
def pics(c):
    r=S.get('https://commons.wikimedia.org/w/api.php',params=dict(action='query',format='json',generator='categorymembers',gcmtitle='Category:'+c,gcmtype='file',gcmlimit=12,prop='imageinfo',iiprop='url',iiurlwidth=1280)).json()
    if 'query' not in r: print('=====',c,str(r)[:200]); return []
    l=[x for x in r['query']['pages'].values() if x['title'].lower().endswith(('.jpg','.jpeg','.png'))]
    return sorted(l,key=lambda x:x['title'])[2:4] or l[:2]
def b64(im):
    b=io.BytesIO(); im.save(b,'JPEG',quality=88); return 'data:image/jpeg;base64,'+base64.b64encode(b.getvalue()).decode()
os.makedirs('/tmp/o/mirar',exist_ok=True); n=0
for c,ask in cats:
    for p in pics(c):
        try:
            im=Image.open(io.BytesIO(S.get(p['imageinfo'][0]['thumburl']).content)).convert('RGB'); n+=1
            t2=im.copy(); t2.thumbnail((420,420)); t2.save(f'/tmp/o/mirar/{n:02d}.jpg')
            full=im.copy(); full.thumbnail((896,896)); w,h=im.size; z=im.crop((w//4,h//4,w*3//4,h*3//4)); z.thumbnail((896,896))
            print('=====',n,c,'|',ask,'|',p['title'])
            for name,ims,extra in (('una',[full],''),('dos',[full,z],'Son dos imágenes de la misma foto: entera y con el centro ampliado.\n')):
                t=time.time(); txt=extra+(f'La persona pregunta: «{ask}»\n' if ask else '')+F+(Q if ask else '')
                a=requests.post('http://127.0.0.1:8080/v1/chat/completions',json=dict(temperature=.2,max_tokens=260,messages=[dict(role='system',content=sysm),dict(role='user',content=[dict(type='image_url',image_url=dict(url=b64(x))) for x in ims]+[dict(type='text',text=txt)])]),timeout=600).json()
                print('--',name,round(time.time()-t),'s'); print(a['choices'][0]['message']['content'])
        except Exception as e: print('ERR',repr(e)[:300])
        time.sleep(1)
