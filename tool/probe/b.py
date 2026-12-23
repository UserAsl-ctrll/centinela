from cbrn2 import *
C=dict(UA='oekraine',RU='rusland',BY='belarus',MD='moldavie',PL='polen',LT='litouwen',LV='letland',EE='estland',FI='finland',RO='roemenie',GE='georgie',IL='israel',IR='iran',TR='turkije',TW='taiwan',LB='libanon',RS='servie',AM='armenie',FR='frankrijk',AE='verenigde-arabische-emiraten')
x=get('https://diplomatie.belgium.be/sitemap.xml'); L=[(a,b) for a,b in re.findall(r'(?s)<loc>(https://diplomatie.belgium.be/nl/landen/[^<]*/laatste-update[^<]*)</loc>.*?<lastmod>(.*?)</lastmod>',x)]; print(len(L)); 
for k,s in C.items():
    m=[l for l in L if f'/landen/{s}/' in l[0]]; print('\n>>',k,m or [l for l in re.findall(r'<loc>([^<]*)</loc>',x) if s[:6] in l][:4])
    if m and k in('UA','RU','BY','PL','EE','IL','IR','TR','LB','RS','MD','GE','AM'): 
        t=txt(get(m[0][0])); i=t.find('Laatst bijgewerkt'); print(t[i:i+700])
h=get('https://lmalloyds.com/specialist-areas/underwriting/listed-areas/'); print(txt(h)[:2500]); print(links(h,'jwla|listed'))
print(txt(get('https://lmalloyds.com/note-for-software-developers/'))[:2500])
h=get('https://alerts.kde.org/sources/status'); print(txt(h)[:6000])
print(get('https://publicalerts.be/')[:800])
h=get('https://data.overheid.nl/data/api/3/action/package_search?q=gammastraling&rows=5'); print([ (r['title'],r.get('license_id'),r.get('modified'),[q['url'] for q in r['resources']][:3]) for r in json.loads(h)['result']['results']] if h.startswith('{') else h[:200])
h=get('https://cat.ingv.it/en/'); print(links(h,'tsunami-alert|event|bullet|rss|atom')[10:60])
h=get('https://vaac.meteo.fr/'); print(re.findall(r'(?i)(?:href|src|url)[=:"\' ]+([^"\' >]+(?:xml|json|vaa|txt|php|advis)[^"\' >]*)',h)[:30]); print(txt(h)[:600])
print(re.findall(r'href="([^"]+)"',get('https://api.vedur.is/'))); print(txt(get('https://en.vedur.is/volcanoes/'))[:800])
x=get('https://www.gov.uk/alerts/feed.atom'); print(re.findall(r'<title>(.*?)</title>\s*<updated>(.*?)<',x)[-6:]); i=x.rfind('<entry>'); print(x[i:i+1600])
a=[]; o=0
while o<400:
    p=json.loads(get(f'https://opendata.nederlandwereldwijd.nl/v2/sources/nederlandwereldwijd/infotypes/traveladvice?output=json&rows=200&offset={o}')); a+=p; o+=200
    if len(p)<200: break
print(len(a),len(set(i['id'] for i in a))); col=lambda s:re.findall(r'(?i)\b(groen|geel|oranje|rood)\w*',txt(s)); print(collections.Counter(tuple(col(i['introduction'])) for i in a).most_common(30)); print([(i['id'],txt(i['introduction'])[:260],i['lastmodified']) for i in a if i['id'] in('ISR','RUS','BLR','TUR','UKR','POL','MDA','GEO','LBN','SRB')]); print([(i['id'],txt(i['introduction'])[:200]) for i in a if not col(i['introduction'])][:5])
