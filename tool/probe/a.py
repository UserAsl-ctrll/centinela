from cbrn2 import *
h=get('https://alerts.kde.org/sources/status')
F={}
for r in re.findall(r'(?s)<tr.*?</tr>',h):
    t=txt(r); 
    if re.match(r'(be|nl|de|fr|gb|uk|lu|ie)-',t): print(t[:260],re.findall(r'href="([^"]+)"',r)); F[t.split()[0]]=re.findall(r'href="(http[^"]+)"',r)
for k in F:
    if 'bealert' in k:
        for u in F[k][:2]: 
            x=get(u); print(x[:3500])
            for l in re.findall(r'https?://[^<"\s]+\.(?:xml|cap)[^<"\s]*|https?://[^<"\s]*(?:cap|CAP|alert)[^<"\s]*',x)[:3]: print(get(l)[:3500])
ids=json.loads(get('https://alerts.kde.org/alert/area?min_lat=49.4&max_lat=51.6&min_lon=2.4&max_lon=6.5')); print(ids)
for i in ids[:6]:
    x=get('https://alerts.kde.org/alert/'+i); print(x[:700] if 'bealert' not in x and 'crisis' not in x.lower() else x[:4000])
