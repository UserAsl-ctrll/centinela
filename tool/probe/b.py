from cbrn2 import *
s=get('https://opendata.fmi.fi/wfs?service=WFS&version=2.0.0&request=getFeature&storedquery_id=stuk::observations::external-radiation::latest::multipointcoverage'); 
i=s.find('doubleOrNilReasonTupleList'); print(s[i-60:i+500]); print(re.findall(r'<swe:field name="[^"]*"',s)); j=s.find('<target:Location '); print(s[j:j+900]); print(s.count('<target:Location '))
print(re.findall(r'https://[^"\' ]+|/api/[^"\' ]+',get('https://teleray.asnr.fr/js/app.a1d31dc3.js'))[:60])
h=get('https://www-news.iaea.org/Feed.aspx'); print(h[:2500])
j=json.loads(get('https://api.public-warning.app/api/v1/providers/nl-alert/alerts')); print(len(j['data']),[(a['start_at'],a['stop_at'],a['type'],a['message'][:80]) for a in j['data']], [k for k in j])
print(txt(get('https://api.public-warning.app/'))[:800])
for i in json.loads(get('https://warnung.bund.de/api31/mowas/mapData.json'))[:4]: print(get(f'https://warnung.bund.de/api31/warnings/{i["id"]}.json')[:2500]); print(get(f'https://warnung.bund.de/api31/warnings/{i["id"]}.geojson')[:500])
x=rss('https://www.gov.uk/alerts/feed.atom',6); i=x.find('<entry>'); print(x[i:i+2500])
c=get('https://data.international.gc.ca/travel-voyage/index-alpha-eng.json'); 
try: d=json.loads(c); print(d['metadata']); print(json.dumps(d['data']['UA'])[:1200]); print(json.dumps(d['data']['BE'])[:900])
except Exception as e: print(e)
print(get('https://www.easa.europa.eu/en/domains/air-operations/czibs/feed.xml'))
h=get('https://www.easa.europa.eu/en/domains/air-operations/czibs'); print(txt(h)[:2500]); print(links(h,'czib')[:30])
h=get('https://lmalloyds.com/committee/joint-war-committee/'); print(txt(h)[:2500]); print(links(h,'jw|listed|war|pdf'))
x=get('https://pibs.nats.co.uk/operational/pibs/PIB.xml'); print(x[:1800])
for u in('PHEBAtom','PAAQAtom','PHEBCAP'): print(get(f'https://www.tsunami.gov/events/xml/{u}.xml'))
h=get('https://cat.ingv.it/en/'); print(txt(h)[:1000]); print(links(h,'.')[:60])
rss('https://volcano.si.edu/news/WeeklyVolcanoRSS.xml',20,200); 
h=get('https://vaac.meteo.fr/'); print(txt(h)[:1200]); print(links(h,'adv|volc|xml|vag')[:25])
