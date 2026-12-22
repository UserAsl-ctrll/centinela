import sys, json, threading
sys.path.insert(0,'.')
from rangefile import RangeFile
import pyarrow.parquet as pq, pyarrow.compute as pc
from concurrent.futures import ThreadPoolExecutor
URL='https://overturemaps-us-west-2.s3.us-west-2.amazonaws.com/release/2026-12-16.0/theme=divisions/type=division/part-00000-bae4b817-420b-5b7b-9954-a59edf2cdea3-c000.zstd.parquet'
C={'UA','RU','BY','MD','IL','PS','LB','SY','IQ','IR','YE','JO','ES','SD','ML','BF','NE','TR','GE','AM','AZ','PL','RO','LT','LV','EE','FI'}
LANGS=['uk','ru','en','ar','he','fa','es','tr','pl','ro']
meta=pq.ParquetFile(RangeFile(URL)).metadata
out=[]; lock=threading.Lock()
def rg(i):
    p=pq.ParquetFile(RangeFile(URL))
    t=p.read_row_group(i,columns=['country','subtype'])
    m=pc.and_(pc.is_in(t['country'],value_set=__import__('pyarrow').array(sorted(C))), pc.equal(t['subtype'],'locality'))
    if not pc.any(m).as_py(): return 0
    t=p.read_row_group(i,columns=['id','country','subtype','class','names','bbox','population','wikidata','cartography']).filter(m)
    rows=[]
    for r in t.to_pylist():
        b=r['bbox']; lon=(b['xmin']+b['xmax'])/2; lat=(b['ymin']+b['ymax'])/2
        if r['country']=='RU' and not (30<=lon<=50 and 43<=lat<=57): continue
        n=r['names'] or {}; common=dict(n.get('common') or [])
        rows.append({'c':r['country'],'k':r['class'],'lat':round(lat,4),'lon':round(lon,4),'pop':r['population'],'wd':r['wikidata'],
          'p':n.get('primary'),'n':{l:common[l] for l in LANGS if l in common},'z':(r['cartography'] or {}).get('min_zoom')})
    with lock: out.extend(rows)
    return len(rows)
with ThreadPoolExecutor(8) as ex:
    tot=sum(ex.map(rg, range(meta.num_row_groups)))
print(tot)
json.dump(out, open('places.json','w'), ensure_ascii=False)
