from cbrn2 import *
A='https://www.arcgis.com/sharing/rest/content/items/79611c03e49b47c3bcafe508e372536b'
m=get(A+'?f=json'); print(m[:1500]); d=get(A+'/data?f=json'); print(len(d)); U=sorted(set(re.findall(r'https?://[^"\\ ]+',d))); print(U[:60]); I=sorted(set(re.findall(r'(?:itemId|portalItem|webMap)[^0-9a-f]{1,40}([0-9a-f]{32})',d))); print(I)
for i in I[:4]:
    print(get(f'https://www.arcgis.com/sharing/rest/content/items/{i}?f=json')[:1500]); e=get(f'https://www.arcgis.com/sharing/rest/content/items/{i}/data?f=json'); print(sorted(set(re.findall(r'https?://[^"\\ ]+',e)))[:40])
h=get('https://publicalerts.be/CapGateway/'); print(h[:3000]); print(re.findall(r'(?:src|href)="?([^" >]+)',h))
h=get('https://diplomatie.belgium.be/en/travel-advice'); print(txt(h)[:2500]); print(links(h,'countr|map|pays|color|colour')[:20])
for u in('oekraine/reizen-naar-oekraine-reisadvies/laatste-update-oekraine','oekraine/reizen-naar-oekraine-reisadvies','polen/reizen-naar-polen-reisadvies','litouwen/reizen-naar-litouwen-reisadvies/laatste-update-litouwen'):
    h=get('https://diplomatie.belgium.be/nl/landen/'+u); t=txt(h); i=t.find('Laatste update'); print(t[max(0,i-300):i+1200]); print(set(re.findall(r'class="([^"]*(?:advice|color|colour|level|alert|status)[^"]*)"',h)))
x=get('https://diplomatie.belgium.be/sitemap.xml'); i=x.find('laatste-update-oekraine'); print(x[i-200:i+900])
for u in('https://nuclearrisk.be/en/what-can-you-do','https://nuclearrisk.be/en/iodine-tablets','https://nuclearrisk.be/en/nuclear-emergency-planning-zones','https://www.seveso.be/en/what-can-you-do','https://crisiscenter.be/en/risks-belgium','https://crisiscenter.be/en/campaign-prepared-together/sub-campaign-2-safe-inside-danger-outside','https://crisiscenter.be/en/what-can-you-do'):
    h=get(u); t=txt(h); print(t[:4500]); print([l for l in links(h,'/en/') ][:60])
