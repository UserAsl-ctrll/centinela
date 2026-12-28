"""Tamaño y huella de la versión de 480p (o la que haya) de los vídeos de Commons."""
import hashlib, json, sys, urllib.parse, urllib.request
UA = {'User-Agent': 'CentinelaBuild/0.66 (https://github.com/UserAsl-ctrll/centinela) python-urllib'}
V = {'ceniza-lejia': ('5/54/Ash-leach_through_leach_trough.webm', '480p.vp9.webm'), 'nudo-amarre': ('c/c3/Tying_off_onto_the_middle_of_a_rope.webm', '480p.vp9.webm'),
     'torniquete-sof': ('4/42/SOF_Tactical_Tourniquet_application_ukr.webm', None), 'nasa-embudo': ('7/7e/ARTISANAL_FUNNEL_FISH-TRAP_-_ENGLISH_SUBTITLES.webm', '480p.vp9.webm'),
     'bidon-lluvia': ('5/57/20140530-AMS-LSC-9001_-_Peoples_Garden_-_Rain_Barrel.webm', '480p.vp9.webm'), 'espejo-senales': ('b/bb/Signaling_Mirror_WWII_US_Government_Training_Film.ogv', '240p.vp9.webm')}
out = {}
for k, (p, q) in V.items():
    n = p.rsplit('/', 1)[1]
    u = 'https://upload.wikimedia.org/wikipedia/commons/' + (f'transcoded/{p}/{n}.{q}' if q else p)
    try:
        h = hashlib.sha256(); t = 0
        with urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=120) as r:
            while b := r.read(1 << 20): h.update(b); t += len(b)
        out[k] = dict(url=u, bytes=t, sha256=h.hexdigest())
    except Exception as e: out[k] = dict(url=u, error=str(e))
    print(k, out[k])
json.dump(out, open(sys.argv[1], 'w'), indent=1)
