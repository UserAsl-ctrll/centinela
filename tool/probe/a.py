from cbrn2 import *
B='https://opendata.nederlandwereldwijd.nl/v2/sources/nederlandwereldwijd/infotypes/traveladvice?output=json&rows=200'
for q in('&lastmodifiedsince=20261216','&lastmodifiedsince=2026-12-16'):
    try: j=json.loads(get(B+q)); print(len(j),sorted(i['lastmodified'] for i in j)[:3],[i['id'] for i in j][:20])
    except Exception as e: print(e)
def lic(u,pat='licen|copyright|reuse|re-use|commercial|hergebruik|CC0|CC-0|auteursrecht|droit|reproduc',n=8):
    t=txt(get(u)); print('  TITLE',t[:120]); 
    for m in list(re.finditer(pat,t,re.I))[:n]: print('   ..',t[max(0,m.start()-110):m.end()+170])
lic('https://www.nederlandwereldwijd.nl/opendata'); lic('https://www.nederlandwereldwijd.nl/copyright')
lic('https://www.iaea.org/about/terms-of-use'); lic('https://www.opcw.org/terms-use'); lic('https://www.who.int/about/policies/publishing/copyright')
lic('https://www.ecdc.europa.eu/en/legal-notice'); lic('https://www.easa.europa.eu/en/legal-notice'); lic('https://diplomatie.belgium.be/en/legal-notice'); lic('https://diplomatie.belgium.be/en/disclaimer')
lic('https://nuclearrisk.be/en/terms-use'); lic('https://open-meteo.com/en/licence'); lic('https://open-meteo.com/en/terms'); lic('https://www.nl-alert.nl/copyright'); lic('https://lmalloyds.com/terms-and-conditions/')
lic('https://travel.state.gov/content/travel/en/copyright-disclaimer.html'); lic('https://www.govdata.de/dl-de/by-2-0')
print(get('https://api.open-meteo.com/v1/forecast?latitude=50.53&longitude=5.27&hourly=precipitation&past_hours=6&forecast_hours=1&timezone=UTC'))
print(get('https://invent.kde.org/webapps/foss-public-alert-server/-/raw/master/README.md')[:3000])
