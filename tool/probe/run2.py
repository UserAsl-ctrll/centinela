from cbrn2 import *
c=get('https://www.imis.bfs.de/ogc/opendata/ows?service=WFS&version=1.1.0&request=GetCapabilities')
print(re.findall(r'<Name>(.*?)</Name>',c)); print(re.findall(r'<ows:(?:Fees|AccessConstraints)>.*?<',c))
print(txt(get('https://www.imis.bfs.de/geoportal/resources/sitepolicy.html')))
b=json.loads(get('https://www.imis.bfs.de/ogc/opendata/ows?service=WFS&version=1.1.0&request=GetFeature&typeName=opendata:odlinfo_odl_1h_latest&outputFormat=application/json'))
F=b['features']; print(len(F)); print(json.dumps(F[0]))
print(collections.Counter(f['properties'].get('end_measure') for f in F).most_common(6))
print(collections.Counter(f['properties'].get('site_status_text') for f in F))
print(collections.Counter(f['properties'].get('validated') for f in F))
v=sorted(f['properties']['value'] for f in F if f['properties'].get('value') is not None); print(len(v),v[0],v[len(v)//2],v[-10:])
near=[f for f in F if f['geometry'] and f['geometry']['coordinates'][0]<6.6 and 50<f['geometry']['coordinates'][1]<51.7]
for f in near: print(f['geometry']['coordinates'],{k:f['properties'].get(k) for k in('kenn','name','value','value_cosmic','value_terrestrial','end_measure','duration','nuclide','unit')})
k=near[0]['properties']['kenn']
for lay in('odlinfo_timeseries_odl_1h','odlinfo_timeseries_odl_24h','odlinfo_timeseries_precipitation_15min'):
    t=get(f'https://www.imis.bfs.de/ogc/opendata/ows?service=WFS&version=1.1.0&request=GetFeature&typeName=opendata:{lay}&outputFormat=application/json&viewparams=kenn:{k}&sortBy=end_measure%2BD&maxFeatures=3'); print(t[:1500])
r=get('https://data.rivm.nl/geo/wfs?service=WFS&request=GetCapabilities'); print([x for x in re.findall(r'<Name>(.*?)</Name>',r) if re.search('stral|nmr|gamma|rad|dos',x,re.I)],len(re.findall('<FeatureType>',r)))
h=get('https://www.telerad.be/'); print(h)
h=get('https://teleray.asnr.fr/'); print(h)
d=get('https://www.data.gouv.fr/api/1/datasets/?q=teleray&page_size=8')
try:
    for x in json.loads(d)['data']: print(x['title'],x['license'],x['last_modified'],[q['url'] for q in x['resources'][:4]])
except Exception as e: print(e)
s=get('https://opendata.fmi.fi/wfs?service=WFS&version=2.0.0&request=getFeature&storedquery_id=stuk::observations::external-radiation::latest::multipointcoverage'); 
print(s[1200:3500]); i=s.find('positions'); print(s[i-100:i+900]); i=s.find('tupleList'); print(s[i-200:i+700])
for u in('https://data.geo.admin.ch/api/stac/v0.9/collections?limit=100',):
    j=json.loads(get(u))
    while 1:
        for x in j['collections']:
            if re.search('radio|nadam|strahl|dose|ensi',x['id']+x['title'],re.I): print(x['id'],x['title'],x.get('license'))
        n=[l for l in j['links'] if l['rel']=='next']
        if not n: break
        j=json.loads(get(n[0]['href']))
