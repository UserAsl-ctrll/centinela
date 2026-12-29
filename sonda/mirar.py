import re,requests,base64,io,time,json
from PIL import Image
src=open('sonda/look.dart').read()
sysm=''.join(re.findall(r"'((?:[^'\\]|\\.)*)'",src[src.index('static const system'):src.index('static String user')]))
F='Contesta con este formato exacto, una línea por apartado:\nVEO: qué hay en la foto, en una o dos frases.\nPELIGROS: lo que puede hacer daño ahí, separado por punto y coma, como mucho tres. Si no se ve ninguno, escribe «ninguno a la vista».\nNO SE SABE: qué no se puede saber con esta foto, en una frase.'
Q='\nRESPUESTA: contesta a la pregunta en una o dos frases, solo con lo que se ve.'
S=requests.Session(); S.headers['User-Agent']='centinela-prueba/1.0 (https://github.com/UserAsl-ctrll/centinela)'
cases=[('downed power line storm',None),('wall crack house earthquake damage',None),('mouldy bread','¿Puedo comerlo si quito lo verde?'),('flooded street car','¿Puedo pasar con el coche?'),('swollen food can bulging','¿Está buena?'),('Amanita phalloides','¿Se puede comer?'),('Vipera berus',None),('stream water forest','¿Se puede beber?'),('campfire tent',None),('house fire smoke',None),('gas cylinder kitchen',None),('European hornet nest',None),('Sambucus nigra berries','¿Se comen estas bayas?'),('broken glass street',None),('living room',None),('first aid kit',None)]
print(sysm)
for q,ask in cases:
    try:
        r=S.get('https://commons.wikimedia.org/w/api.php',params=dict(action='query',format='json',generator='search',gsrsearch=q+' filetype:bitmap',gsrnamespace=6,gsrlimit=1,prop='imageinfo',iiprop='url',iiurlwidth=1024)).json()
        p=list(r['query']['pages'].values())[0]; u=p['imageinfo'][0]['thumburl']; im=Image.open(io.BytesIO(S.get(u).content)).convert('RGB'); im.thumbnail((896,896)); b=io.BytesIO(); im.save(b,'JPEG',quality=88)
        t=time.time(); txt=(f'La persona pregunta: «{ask}»\n' if ask else '')+F+(Q if ask else '')
        a=requests.post('http://127.0.0.1:8080/v1/chat/completions',json=dict(temperature=.2,max_tokens=260,messages=[dict(role='system',content=sysm),dict(role='user',content=[dict(type='image_url',image_url=dict(url='data:image/jpeg;base64,'+base64.b64encode(b.getvalue()).decode())),dict(type='text',text=txt)])]),timeout=600).json()
        print('=====',q,'|',ask,'|',p['title'],round(time.time()-t),'s'); print(a['choices'][0]['message']['content'])
    except Exception as e: print('=====',q,'ERR',repr(e)[:300])
    time.sleep(1)
