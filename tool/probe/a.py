from cbrn2 import *
# Bélgica
for u in('https://www.telerad.be/pageNL.html','https://www.telerad.be/robots.txt'):
    h=get(u); print(h[:200] if 'robots' in u else re.sub(r'(?is)<(script|style).*?</\1>','',h)[:3500]); print(re.findall(r'(?:src|href)="?([^" >]+)',h)[:40])
rss('https://fanc.fgov.be/nl/rss.xml',10); rss('https://crisiscenter.be/en/rss.xml',14); rss('https://centredecrise.be/fr/rss.xml',5)
x=rss('https://diplomatie.belgium.be/en/rss.xml',20)
x=get('https://diplomatie.belgium.be/sitemap.xml'); L=re.findall(r'<loc>(.*?)</loc>',x); print(len(L),L[:5]); print([l for l in L if re.search('travel|reis|voyage|country|landen',l)][:25]); print([l for l in L if 'krain' in l or 'krai' in l][:10])
h=get('https://diplomatie.belgium.be/en'); print(links(h,'travel|countr|voyage|rss'))
h=get('https://www.be-alert.be/en'); print(txt(h)[:1800]); print(links(h,'.')[:50])
for u in('https://nucleairrisico.be/en','https://nucleairrisico.be/nl','https://www.seveso.be/en','https://crisiscenter.be/en'):
    h=get(u); print(txt(h)[:1500]); print(links(h,'.')[:70])
print(txt(get('https://crisiscentrum.be/en/newsroom/iodine-tablets-not-necessary-context-current-situation'))[:3000])
