from cbrn2 import *
h=get('https://crisiscenter.be/en/risks-belgium'); L=links(h,'risks-belgium/'); print(L)
for u in(l for l,_ in L if re.search('pandem|epidem|health|chemi|tech|cbrn|terror|nuclear',l)): 
    h=get(u if u.startswith('http') else 'https://crisiscenter.be'+u); print(txt(h)[:2500]); print(links(h,'risks-belgium/')[:30])
