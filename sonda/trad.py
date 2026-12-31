import json,time,sys,re
from huggingface_hub import snapshot_download, HfApi
import ctranslate2, sentencepiece as spm, glob, os
api=HfApi()
for q in ['madlad400 ct2','madlad ctranslate2','opus-mt-en-es ctranslate2','translategemma gguf']:
    try: print('==',q,[ (m.id,m.downloads) for m in api.list_models(search=q,limit=8)])
    except Exception as e: print(e)
tit=json.load(open('sonda/titulos.json'))
for repo in ['Nextcloud-AI/madlad400-3b-mt-ct2-int8_float32','avans06/madlad400-3b-mt-ct2-int8','santhosh/madlad400-3b-ct2']:
    try:
        t=time.time(); p=snapshot_download(repo); print('BAJADO',repo,round(time.time()-t),'s',sum(os.path.getsize(f) for f in glob.glob(p+'/**',recursive=True) if os.path.isfile(f))>>20,'MB',os.listdir(p)); break
    except Exception as e: print('no',repo,str(e)[:200])
sp=spm.SentencePieceProcessor(); sp.load(glob.glob(p+'/*sentencepiece*.model')[0] if glob.glob(p+'/*sentencepiece*.model') else glob.glob(p+'/spiece.model')[0])
t=time.time(); tr=ctranslate2.Translator(p,device='cpu',compute_type='int8',inter_threads=1,intra_threads=4); print('cargado',round(time.time()-t,1))
for beam in (1,2):
    t=time.time()
    r=tr.translate_batch([sp.encode('<2es> '+x[1],out_type=str) for x in tit],beam_size=beam,max_batch_size=1024,batch_type='tokens',repetition_penalty=1.1,max_decoding_length=160)
    dt=time.time()-t
    print(f'BEAM {beam}: {len(tit)} en {dt:.1f}s = {len(tit)/dt:.1f}/s')
    if beam==2 or True:
        for (l,s),o in zip(tit,r):
            print(f'{beam} {l} | {s[:150]} => {sp.decode(o.hypotheses[0])}')
