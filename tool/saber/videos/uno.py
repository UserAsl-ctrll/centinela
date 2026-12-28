import json, os, subprocess, sys
d = os.path.dirname(os.path.abspath(__file__))
x = json.load(open(d + '/lista.json'))[int(sys.argv[1])]
sys.exit(subprocess.run([sys.executable, d + '/procesar.py', x['id'], x['file'], sys.argv[2], x['key']]).returncode)
