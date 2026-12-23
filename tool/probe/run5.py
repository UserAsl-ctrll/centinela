from cbrn2 import *
for u in('https://nucleairrisico.be/en','https://risquenucleaire.be/fr','https://www.seveso.be/en','https://crisiscenter.be/en'):
    h=get(u); print(txt(h)[:2500]); print(links(h,'.')[:70])
print(txt(get('https://crisiscentrum.be/en/newsroom/iodine-tablets-not-necessary-context-current-situation'))[:3500])
