import subprocess,re,html
def get(u):
    r=subprocess.run(['curl','-4','-sL','--compressed','-m','40','-A','Centinela/1.0 (app de preparacion ante crisis)','-w','\n@@%{http_code} %{url_effective}',u],capture_output=True).stdout.decode('utf-8','replace')
    b,_,m=r.rpartition('\n@@'); print('\n#####',m); return b
def txt(h):
    h=re.sub(r'(?is)<(script|style|noscript|svg).*?</\1>',' ',h); return re.sub(r'\s+',' ',html.unescape(re.sub(r'<[^>]+>',' ',h)))
P='licen|copyright|auteursrecht|droits? d.auteur|r[ée]utilis|hergebruik|reproduc|open ?data|CC0|commerc|telerad'
for u in ['https://fanc.fgov.be/nl','https://afcn.fgov.be/fr/disclaimer','https://afcn.fgov.be/fr/conditions-dutilisation','https://fanc.fgov.be/nl/gebruiksvoorwaarden','https://fanc.fgov.be/en/legal-notice','https://afcn.fgov.be/fr/dossiers/radioactivite-dans-lenvironnement/philosophie/le-reseau-telerad-surveillance-radiologique-en-continu','https://data.gov.be/en/search?keyword=telerad','https://data.gov.be/en/dataset?q=telerad','https://data.gov.be/en/datasets?search=telerad','https://www.telerad.be/pageFR.html']:
    h=get(u); t=txt(h); print(t[:150]); 
    for m in list(re.finditer(P,t,re.I))[:7]: print('  ..',t[max(0,m.start()-90):m.end()+150])
    print('  LINKS',[l for l in re.findall(r'href="([^"]+)"',h) if re.search('disclaim|voorwaard|condition|legal|copyright|licen|telerad',l,re.I)][:8])
