import json,time,subprocess,urllib.request
from huggingface_hub import list_repo_files, hf_hub_download, HfApi
api=HfApi(); cand=[]
for q in ['gemma-4-E2B-it-GGUF','gemma-4-e2b gguf','gemma-3n-E2B-it-GGUF']:
    cand+=[m.id for m in api.list_models(search=q,sort='downloads',limit=8)]
print(cand); path=None
for r in cand:
    try:
        fs=[f for f in list_repo_files(r) if f.lower().endswith('.gguf') and 'mmproj' not in f.lower() and 'mtp' not in f.lower()]
        f=next((f for f in fs if 'q4_k_m' in f.lower()),None) or next((f for f in fs if 'q4' in f.lower()),None)
        if f: path=hf_hub_download(r,f); used=r+'/'+f; print('MODELO',used); break
    except Exception as e: print(r,e)
srv=subprocess.Popen(['llama/llama-server','-m',path,'-c','4096','-t','4','--port','8099','--jinja','--reasoning-budget','0'],stdout=open('/tmp/srv.log','w'),stderr=subprocess.STDOUT)
for i in range(120):
    try: urllib.request.urlopen('http://127.0.0.1:8099/health'); break
    except Exception: time.sleep(2)
out=[]
for p in json.load(open('/tmp/preg.json')):
    t=time.time()
    b=json.dumps(dict(messages=[dict(role='system',content=p['system']),dict(role='user',content=p['user'])],max_tokens=420,temperature=.2,chat_template_kwargs=dict(enable_thinking=False))).encode()
    try: a=json.loads(urllib.request.urlopen(urllib.request.Request('http://127.0.0.1:8099/v1/chat/completions',data=b,headers={'Content-Type':'application/json'}),timeout=300).read())['choices'][0]['message']['content']
    except Exception as e: a='ERROR '+str(e)
    out.append(dict(q=p['q'],a=a,s=round(time.time()-t))); print(p['q'],'→',a[:80].replace('\n',' '),flush=True)
json.dump(out,open('/tmp/resp.json','w')); open('/tmp/out/modelo.txt','w').write(used)
srv.kill()
