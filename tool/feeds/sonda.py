#!/usr/bin/env python3
"""Sonda de fuentes: comprueba EN VIVO cada candidata de tool/feeds/candidatas.

Para cada una prueba sus feeds y, si no responden, el que anuncia la propia
web; mira robots.txt, cuenta entradas recientes, mide lo que pesa (comprimido,
como lo baja el móvil) y si admite peticiones condicionales (304).
Solo biblioteca estándar. Se identifica como la app: nada de hacerse pasar por
un navegador; quien no quiera servirnos se queda fuera.

Uso: python3 -I sonda.py CARPETA_CANDIDATAS sanctions.dart CARPETA_SALIDA
"""
import concurrent.futures as cf
import datetime as dt
import email.utils
import gzip
import html
import json
import pathlib
import re
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import urllib.robotparser
import zlib

UA = 'Centinela/1.0 (app de preparacion ante crisis)'
ACCEPT = 'application/rss+xml, application/atom+xml, application/xml;q=0.9, */*;q=0.5'
MAX = 6 * 1024 * 1024
NOW = dt.datetime.now(dt.timezone.utc)


def candidates(folder):
    out, base = [], {}
    for f in sorted(pathlib.Path(folder).glob('*.txt')):
        for line in f.read_text(encoding='utf-8').splitlines():
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            kv = lambda s: dict(p.split('=', 1) for p in s.split() if '=' in p)
            if line.startswith('@'):
                base = kv(line[1:])
                continue
            i, name, feeds, site, over = line.split('|')
            out.append({**base, **kv(over), 'id': i, 'name': name, 'site': site,
                        'feeds': [] if feeds.strip() == '-' else feeds.split()})
    return out


def sanctioned(dart):
    block = re.search(r'domains = <String>\{(.*?)\n  \};', pathlib.Path(dart).read_text(encoding='utf-8'), re.S).group(1)
    doms = re.findall(r"'([a-z0-9.\-]+)'", block)
    return lambda url: any((h := (urllib.parse.urlsplit(url).hostname or '').lower()) == d or h.endswith('.' + d) for d in doms)


def get(url, accept=ACCEPT, extra=None, timeout=15):
    """(estado, url final, cabeceras, bytes por el cable, cuerpo, segundos)"""
    t = time.time()
    url = urllib.parse.quote(url, safe="%/:=&?~#+!$,;'@()*[]|")
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept': accept, 'Accept-Encoding': 'gzip', **(extra or {})})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read(MAX + 1)
            body = raw
            enc = (r.headers.get('Content-Encoding') or '').lower()
            if 'gzip' in enc:
                body = zlib.decompressobj(31).decompress(raw, MAX * 4)
            elif 'deflate' in enc:
                body = zlib.decompress(raw)
            return r.status, r.geturl(), dict((k.lower(), v) for k, v in r.headers.items()), len(raw), body, time.time() - t
    except urllib.error.HTTPError as e:
        return e.code, url, dict((k.lower(), v) for k, v in e.headers.items()), 0, b'', time.time() - t
    except Exception as e:  # noqa: BLE001 - se anota tal cual
        return type(e).__name__, url, {}, 0, str(e).encode()[:200], time.time() - t


_robots, _lock = {}, threading.Lock()


def robots(url):
    p = urllib.parse.urlsplit(url)
    root = f'{p.scheme}://{p.netloc}'
    with _lock:
        if root in _robots:
            return _robots[root]
    st, _, _, _, body, _ = get(root + '/robots.txt', accept='text/plain, */*', timeout=10)
    rp = urllib.robotparser.RobotFileParser()
    text = body.decode('utf-8', 'replace') if st == 200 else ''
    if text.lstrip()[:1] == '<':
        text = ''
    rp.parse(text.splitlines())
    r = (rp, re.findall(r'(?im)^sitemap:\s*(\S+)', text))
    with _lock:
        _robots[root] = r
    return r


def allowed(url):
    try:
        return robots(url)[0].can_fetch('Centinela', url)
    except Exception:  # noqa: BLE001
        return True


def when(s):
    s = html.unescape(s).strip()
    if not s:
        return None
    try:
        d = dt.datetime.fromisoformat(s.replace('Z', '+00:00'))
    except ValueError:
        try:
            d = email.utils.parsedate_to_datetime(s)
        except Exception:  # noqa: BLE001
            m = re.search(r'(\d{4})-(\d\d)-(\d\d)', s)
            if not m:
                return None
            d = dt.datetime(int(m[1]), int(m[2]), int(m[3]))
    if d.tzinfo is None:
        d = d.replace(tzinfo=dt.timezone.utc)
    return d.astimezone(dt.timezone.utc)


def clean(s):
    s = re.sub(r'<!\[CDATA\[(.*?)\]\]>', r'\1', s, flags=re.S)
    s = html.unescape(html.unescape(s))
    return re.sub(r'\s+', ' ', re.sub(r'<[^>]*>', ' ', s)).strip()


def decode(body, headers):
    m = re.search(rb'<\?xml[^>]*encoding=["\']([\w-]+)', body[:200]) or re.search(rb'charset=([\w-]+)', headers.get('content-type', '').encode())
    enc = m.group(1).decode() if m else 'utf-8'
    try:
        return body.decode(enc, 'replace'), enc.lower()
    except LookupError:
        return body.decode('utf-8', 'replace'), enc.lower()


def tag(block, names):
    for n in names:
        m = re.search(rf'<(?:[\w]+:)?{n}(?:\s[^>]*)?>(.*?)</(?:[\w]+:)?{n}>', block, re.S | re.I)
        if m and m.group(1).strip():
            return m.group(1)
    return ''


def parse(text):
    out = []
    if '<urlset' in text[:3000]:
        for m in re.finditer(r'<url>(.*?)</url>', text, re.S):
            b = m.group(1)
            t = clean(tag(b, ['title']))
            if t:
                out.append((t, clean(tag(b, ['loc'])), when(tag(b, ['publication_date']))))
        return out
    for m in re.finditer(r'<(item|entry)(?:\s[^>]*)?>(.*?)</\1>', text, re.S):
        b = m.group(2)
        t = clean(tag(b, ['title']))
        if not t:
            continue
        link = clean(tag(b, ['link']))
        if not link:
            a = re.search(r'<link[^>]*rel=["\']alternate["\'][^>]*href=["\']([^"\']+)', b) or re.search(r'<link[^>]*href=["\']([^"\']+)', b)
            link = html.unescape(a.group(1)) if a else ''
        d = when(clean(tag(b, ['pubDate', 'published', 'updated', 'date'])))
        out.append((t, link, d))
    return out


STOP = {
    'es': 'el la los las de que en y un una por con para del se su', 'en': 'the of to in and for on with as at is from by after',
    'fr': 'le la les des du et en pour dans sur une au est par', 'nl': 'de het een van en in op voor met is naar bij door',
    'de': 'der die das und in den von zu mit im für auf ist ein', 'it': 'il di la per un del che in e con della le dei',
    'pt': 'o a de do da em para os no na com que um', 'sv': 'och i att en på för av till det med är', 'da': 'og i at en på for af til det med er',
    'pl': 'w na z do i się o po od za nie jest', 'ro': 'în de la și a din cu pe pentru că', 'et': 'ja on ei kui et', 'cs': 'v na a se z do pro o ve',
    'no': 'og i på for av til det med er en',
}


def language(titles):
    t = ' '.join(titles).lower()
    if not t:
        return ''
    n = len(t)
    if len(re.findall(r'[іїєґ]', t)) > n * 0.01:
        return 'uk'
    if len(re.findall(r'[а-я]', t)) > n * 0.3:
        return 'ru'
    if len(re.findall(r'[぀-ヿ]', t)) > n * 0.05:
        return 'ja'
    if len(re.findall(r'[一-鿿]', t)) > n * 0.2:
        return 'zh'
    if len(re.findall(r'[؀-ۿ]', t)) > n * 0.3:
        return 'ar'
    ws = re.findall(r'\w+', t)
    s = {k: sum(w in set(v.split()) for w in ws) for k, v in STOP.items()}
    return max(s, key=s.get)


def discover(site):
    st, final, _, _, body, _ = get(site, accept='text/html, */*')
    found = []
    if st == 200:
        text = body.decode('utf-8', 'replace')
        for m in re.finditer(r'<link\b[^>]*>', text, re.I):
            l = m.group(0)
            if re.search(r'application/(rss|atom)\+xml', l, re.I) and (h := re.search(r'href=["\']([^"\']+)', l)):
                u = urllib.parse.urljoin(final, html.unescape(h.group(1)))
                if not re.search(r'comment', u, re.I):
                    found.append(u)
        for m in re.finditer(r'<a\b[^>]*href=["\']([^"\']*(?:rss|feed)[^"\']*)["\']', text, re.I):
            u = urllib.parse.urljoin(final, html.unescape(m.group(1)))
            if u.startswith('http') and not re.search(r'comment|feedback|facebook|podcast', u, re.I):
                found.append(u)
    p = urllib.parse.urlsplit(site)
    root = f'{p.scheme}://{p.netloc}'
    bases = [site.rstrip('/')] + ([root] if p.path.strip('/') else [])
    found = list(dict.fromkeys(found))[:5]
    for b in bases:
        found += [b + x for x in ('/feed/', '/rss.xml', '/rss', '/feed', '/feed.xml', '/atom.xml', '/rss/')]
    return list(dict.fromkeys(found))


def probe(c, bad):
    tried = []

    def attempt(url):
        if bad(url):
            tried.append((url, 'sancionada'))
            return None
        if not allowed(url):
            tried.append((url, 'robots'))
            return None
        st, final, h, wire, body, sec = get(url)
        if st != 200:
            tried.append((url, str(st)))
            return None
        if bad(final):
            tried.append((url, 'sancionada'))
            return None
        text, enc = decode(body, h)
        ents = parse(text)
        if not ents:
            tried.append((url, 'sin entradas'))
            return None
        age = [(NOW - e[2]).total_seconds() / 86400 for e in ents if e[2]]
        r = {
            'feed': url, 'final': final, 'wire': wire, 'raw': len(body), 'sec': round(sec, 2), 'enc': enc,
            'ctype': h.get('content-type', ''), 'etag': h.get('etag'), 'lastmod': h.get('last-modified'),
            'gzip': 'gzip' in h.get('content-encoding', ''),
            'n': len(ents), 'dated': len(age), 'd2': sum(a <= 2 for a in age), 'd14': sum(a <= 14 for a in age),
            'd45': sum(a <= 45 for a in age), 'newest': round(min(age), 2) if age else None,
            'lang_seen': language([e[0] for e in ents[:40]]),
        }
        # ¿Va de lo más nuevo a lo más viejo? Entonces se puede dejar de leer al
        # llegar a lo ya visto.
        ds = [e[2] for e in ents if e[2]]
        falls = sum(a >= b for a, b in zip(ds, ds[1:]))
        r['sorted'] = len(ds) > 3 and max(ds) in ds[:2] and falls >= 0.95 * (len(ds) - 1)
        r['titles'] = [
            {'t': e[0][:240], 'u': e[1], 'd': e[2].strftime('%Y-%m-%dT%H:%MZ') if e[2] else None}
            for e in sorted(ents, key=lambda e: e[2] or dt.datetime(1970, 1, 1, tzinfo=dt.timezone.utc), reverse=True)[:40]
        ]
        tried.append((url, 'ok' if r['d14'] else 'viejo'))
        return r

    best = None
    for u in c['feeds']:
        r = attempt(u)
        if r and (best is None or r['d14'] > best['d14']):
            best = r
        if best and best['d14']:
            break
    if not best or not best['d14']:
        t0 = time.time()
        for u in discover(c['site']):
            if u in [x[0] for x in tried] or time.time() - t0 > 90:
                continue
            r = attempt(u)
            if r and (best is None or r['d14'] > best['d14']):
                best = r
            if best and best['d14']:
                break
    if not best or not best['d14']:
        for u in [urllib.parse.urljoin(c['site'], s) for s in robots(c['site'])[1] if 'news' in s.lower()][:2]:
            r = attempt(u)
            if r and r['d14'] and r['wire'] < 400_000 and (best is None or r['d14'] > best['d14']):
                best = r
                break
    return {**{k: v for k, v in c.items() if k != 'feeds'}, 'tried': tried, **({'ok': True, **best} if best else {'ok': False})}


def safe_probe(c, bad):
    try:
        return probe(c, bad)
    except Exception as e:  # noqa: BLE001 - una rara no tumba la sonda
        return {**{k: v for k, v in c.items() if k != 'feeds'}, 'ok': False, 'tried': [('', repr(e))]}


def conditional(r):
    if not r.get('ok') or not (r.get('etag') or r.get('lastmod')):
        return
    extra = {}
    if r['etag']:
        extra['If-None-Match'] = r['etag']
    if r['lastmod']:
        extra['If-Modified-Since'] = r['lastmod']
    st, _, _, wire, body, _ = get(r['feed'], extra=extra)
    r['cond'] = st
    r['cond_wire'] = wire


def main():
    cands, bad, out = candidates(sys.argv[1]), sanctioned(sys.argv[2]), pathlib.Path(sys.argv[3])
    out.mkdir(parents=True, exist_ok=True)
    t = time.time()
    with cf.ThreadPoolExecutor(40) as ex:
        res = list(ex.map(lambda c: safe_probe(c, bad), cands))
        print(f'primera pasada: {time.time() - t:.0f} s')
        time.sleep(60)
        list(ex.map(conditional, res))
    titles = {r['id']: r.pop('titles') for r in res if 'titles' in r}
    (out / 'resultado.json').write_text(json.dumps({'at': NOW.isoformat(), 'items': res}, ensure_ascii=False, indent=0))
    (out / 'titulares.json').write_text(json.dumps(titles, ensure_ascii=False, indent=0))
    live = [r for r in res if r.get('d14')]
    print(f'{len(cands)} candidatas, {sum(bool(r.get("ok")) for r in res)} con entradas, {len(live)} con algo de los últimos 14 días')
    print(f'condicionales 304: {sum(r.get("cond") == 304 for r in live)}; peso total {sum(r["wire"] for r in live) / 1e6:.1f} MB')


if __name__ == '__main__':
    main()
