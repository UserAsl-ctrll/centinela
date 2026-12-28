import json,sys,urllib.request,hashlib,time
UA={'User-Agent':'CentinelaSaber/1.0 (https://github.com/UserAsl-ctrll/centinela) python-urllib'}
g=lambda u:urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=60).read()
for i in ['DisinfectYourWaterWell','nanookOfTheNorth1922','Nanook-of-the-North','NanookofTheNorth1922-','silent-nanook-of-the-north']:
    d=json.loads(g('https://archive.org/metadata/'+i)); print(i,d.get('metadata',{}).get('licenseurl'))
    for f in d.get('files',[]):
        if f['name'].lower().endswith(('mp4','webm','ogv','mpeg','mpg')): print('  ',f['name'],int(f.get('size',0))>>20,'MB',f.get('height'),f.get('length'))
import urllib.parse
for t in ['File:Robert J Flaherty - 1922 - Nanook Of The North (Nanuk El Esquimal).ogv','File:Nanook of the North.webm','File:Inuits making igloo.webm','File:Nanook of the North (1922) by Robert J. Flaherty HD.webm']:
    d=json.loads(g('https://commons.wikimedia.org/w/api.php?'+urllib.parse.urlencode(dict(action='query',format='json',titles=t,prop='videoinfo',viprop='derivatives|size')))); 
    for p in d['query']['pages'].values():
        for x in p.get('videoinfo',[{}])[0].get('derivatives',[]): print(t[5:40],x.get('src'),x.get('height'),x.get('bandwidth'))
    time.sleep(2)
