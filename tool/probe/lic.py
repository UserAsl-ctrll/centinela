import subprocess,re,html
def get(u):
    r=subprocess.run(['curl','-4','-sL','--compressed','-m','40','-A','Centinela/1.0 (app de preparacion ante crisis)','-w','\n@@%{http_code} %{url_effective}',u],capture_output=True).stdout.decode('utf-8','replace')
    b,_,m=r.rpartition('\n@@'); print('\n#####',m); return b
def txt(h):
    h=re.sub(r'(?is)<(script|style|noscript|svg).*?</\1>',' ',h); return re.sub(r'\s+',' ',html.unescape(re.sub(r'<[^>]+>',' ',h)))
P='licen|copyright|auteursrecht|droits? d.auteur|r[ée]utilis|hergebruik|reproduc|open ?data|CC0|commerc|telerad'
print(txt(get('https://afcn.fgov.be/fr/mentions-legales'))[:6000])
h=get('https://data.gov.be/en/search?keyword=telerad'); print([(a,txt(b)[:100]) for a,b in re.findall(r'(?is)<a[^>]+href="([^"]*/datasets?/[^"]+)"[^>]*>(.*?)</a>',h)][:12])
h=get('https://data.gov.be/en/datasets?search=telerad'); print([(a,txt(b)[:100]) for a,b in re.findall(r'(?is)<a[^>]+href="([^"]*/datasets?/[^"]+)"[^>]*>(.*?)</a>',h)][:12])
