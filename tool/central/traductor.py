"""El traductor de la central: MADLAD-400 3B (Google, Apache-2.0), un modelo
abierto que pasa de 400 idiomas al español, servido en la propia máquina.

    POST / {"textos": ["…", "…"]} -> {"es": ["…", "…"]}
"""
import glob
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

import ctranslate2
import sentencepiece as spm

path = sys.argv[1]
sp = spm.SentencePieceProcessor()
sp.load(glob.glob(os.path.join(path, "spiece.model"))[0])
model = ctranslate2.Translator(path, device="cpu", compute_type="int8", inter_threads=1, intra_threads=os.cpu_count())


def translate(texts):
    got = model.translate_batch(
        [sp.encode("<2es> " + " ".join(t.split())[:600], out_type=str) for t in texts],
        beam_size=2,
        max_batch_size=1024,
        batch_type="tokens",
        repetition_penalty=1.1,
        max_decoding_length=200,
    )
    return [sp.decode(g.hypotheses[0]).strip() for g in got]


class Handler(BaseHTTPRequestHandler):
    def _send(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("content-type", "application/json; charset=utf-8")
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self._send(200, {"bien": True})

    def do_POST(self):
        texts = json.loads(self.rfile.read(int(self.headers["content-length"])))["textos"]
        self._send(200, {"es": translate([str(t) for t in texts][:256])})

    def log_message(self, *_):
        pass


HTTPServer(("127.0.0.1", int(sys.argv[2])), Handler).serve_forever()
