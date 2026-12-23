import json,re,urllib.request,gzip,collections,html,sys
UA='Centinela/1.0 (app de preparacion ante crisis)'
def get(u,n=None):
    try:
        r=urllib.request.Request(u,headers={'User-Agent':UA,'Accept-Encoding':'gzip'})
        with urllib.request.urlopen(r,timeout=45) as f:
            b=f.read(); 
            if f.headers.get('Content-Encoding')=='gzip': b=gzip.decompress(b)
            print(f'\n##### {f.status} {len(b)}B {f.headers.get("Last-Modified")} {f.geturl()}')
            return b.decode('utf-8','replace')
    except Exception as e:
        print(f'\n##### ERROR {u} {e}'); return ''
def txt(h):
    h=re.sub(r'(?is)<(script|style|noscript|svg|nav|header|footer).*?</\1>',' ',h)
    return re.sub(r'\s+',' ',html.unescape(re.sub(r'<[^>]+>',' ',h))).strip()
def links(h,pat):
    s=[]
    for m in re.finditer(r'(?is)<a[^>]+href="([^"]+)"[^>]*>(.*?)</a>',h):
        l=(m[1],txt(m[2])[:90])
        if re.search(pat,l[0]+' '+l[1],re.I) and l not in s: s.append(l)
    return s
def rss(u,n=12,d=160):
    x=get(u)
    for it in re.findall(r'(?s)<(?:item|entry)[ >].*?</(?:item|entry)>',x)[:n]:
        g=lambda t:(re.search(rf'(?s)<{t}[^>]*>(.*?)</{t}>',it) or [0,''])[1]
        print('-',txt(html.unescape(g('title').replace('<![CDATA[','').replace(']]>','')))[:150],'|',g('pubDate') or g('updated') or g('published'),'|',re.sub(r'\s','',g('link'))[:150],'|',txt(html.unescape(g('description') or g('summary')))[:d])
    return x
