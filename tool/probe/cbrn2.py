import json,re,urllib.request,gzip,collections,html,sys
UA='Centinela/1.0 (app de preparacion ante crisis)'
import subprocess
def get(u,n=None):
    r=subprocess.run(['curl','-4','-sL','--compressed','-m','45','-A',UA,'-D','/tmp/h','-w','\n@@%{http_code} %{size_download} %{url_effective}',u],capture_output=True)
    o=r.stdout.decode('utf-8','replace'); b,_,m=o.rpartition('\n@@')
    try: lm=re.findall(r'(?im)^(?:last-modified|age|cache-control|access-control-allow-origin):.*$',open('/tmp/h').read())
    except Exception: lm=''
    print(f'\n##### {m} rc={r.returncode} {[x.strip() for x in lm][:4]} <- {u}')
    return b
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
