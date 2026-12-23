from cbrn2 import *
S='https://services2.arcgis.com/u7PyKqO7hEPx3GAs/arcgis/rest/services/Station_WebProj2_1_PROD/FeatureServer'
print(get(S+'?f=json')[:1500]); m=get(S+'/0?f=json'); 
try:
    j=json.loads(m); print({k:j.get(k) for k in('name','description','copyrightText','editingInfo','capabilities','maxRecordCount')}); print([(f['name'],f['type'],f.get('alias')) for f in j['fields']])
except Exception as e: print(m[:500],e)
d=get(S+'/0/query?where=1%3D1&outFields=*&outSR=4326&f=json'); 
try:
    F=json.loads(d)['features']; print(len(F)); [print(json.dumps(f)) for f in F[:4]]; 
    ks=F[0]['attributes'].keys(); print({k:collections.Counter(str(f['attributes'][k]) for f in F).most_common(4) for k in ks})
except Exception as e: print(d[:600],e)
for u in('https://fanc.fgov.be/nl/gebruikersovereenkomst','https://fanc.fgov.be/nl/disclaimer','https://fanc.fgov.be/nl/dossiers/radioactiviteit-het-leefmilieu/filosofie/het-telerad-netwerk-continu-radiologisch-toezicht'):
    print(txt(get(u))[:3500])
print(txt(get('https://odlinfo.bfs.de/ODL/EN/topics/what-is-dose-rate/what-is-dose-rate_node.html'))[:2500]); h=get('https://odlinfo.bfs.de/ODL/EN/home/home_node.html'); print(txt(h)[:1200]); print(links(h,'topic|rain|fluct|dose')[:30])
for p in('sheltering','intake-stable-iodine','protection-food-chain','decontamination','evacuation'): print(txt(get('https://nuclearrisk.be/en/what-can-you-do/'+p))[90:2200])
print(txt(get('https://nuclearrisk.be/en/iodine-tablets/when-should-you-take-them'))[:1800])
for p in('technological-risks/nuclear-plant-incident','technological-risks/release-chemical-substances','technological-risks/release-biological-substances','health-risks/infectious-diseases'): print(txt(get('https://crisiscenter.be/en/risks-belgium/'+p))[90:2600])
print(txt(get('https://crisiscenter.be/en/what-can-you-do/right-reflex/seeking-shelter'))[90:4000])
print(txt(get('https://www.seveso.be/en/what-can-you-do/shelter'))[90:2500])
