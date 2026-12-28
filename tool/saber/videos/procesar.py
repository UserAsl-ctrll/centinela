#!/usr/bin/env python3
"""Baja un vídeo libre, saca una hoja de fotogramas para revisarlo y lo subtitula
en español (Whisper para oírlo, opus-mt para traducir). Uso: procesar.py ID FICHERO DESTINO"""
import json, os, subprocess, sys, urllib.parse
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'manuales'))
from construir import get, Translator, same_numbers
iid, name, dest = sys.argv[1:4]
key = sys.argv[4]
url = name if name.startswith('http') else f'https://archive.org/download/{iid}/' + urllib.parse.quote(name)
open('/tmp/v.mp4', 'wb').write(get(url))
d = float(subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', '/tmp/v.mp4'], capture_output=True, text=True).stdout or 0)
subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', '/tmp/v.mp4', '-vf', f'fps=20/{max(d,1):.0f},scale=240:-2,tile=5x4', '-frames:v', '1', '-q:v', '5', f'{dest}/{key}.jpg'])
import hashlib
info = dict(key=key, url=url, s=round(d), bytes=os.path.getsize('/tmp/v.mp4'), sha256=hashlib.sha256(open('/tmp/v.mp4', 'rb').read()).hexdigest(),
            streams=subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'stream=codec_name,width,height', '-of', 'csv=p=0', '/tmp/v.mp4'], capture_output=True, text=True).stdout.split())
from faster_whisper import WhisperModel
m = WhisperModel('small', device='cpu', compute_type='int8')
import numpy as np
raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', '/tmp/v.mp4', '-vn', '-ac', '1', '-ar', '16000', '-f', 'f32le', '-'], capture_output=True).stdout
seg, inf = m.transcribe(np.frombuffer(raw, np.float32), vad_filter=True, beam_size=5) if len(raw) > 64000 else ([], type('I', (), {'language': ''})())
S = [(round(x.start, 1), round(x.end, 1), x.text.strip(), round(x.no_speech_prob, 2)) for x in seg]
info['lang'] = inf.language
es = Translator()([x[2] for x in S]) if inf.language == 'en' and S else [x[2] for x in S]
info['subs'] = [[a, b, e, t, int(same_numbers(t, e))] for (a, b, t, _), e in zip(S, es)]
json.dump(info, open(f'{dest}/{key}.json', 'w'), ensure_ascii=False)
print(key, info['s'], len(S), info['lang'])
