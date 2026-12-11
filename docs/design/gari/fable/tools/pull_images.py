"""Pull the image model's outputs straight out of a Codex session record.
Codex's image tool keeps its PNGs inside the session file; on this server the folder it would
normally save them to is not writable, so copying from the record is faster than having the
model retype them. Usage: pull_images.py <session.jsonl> <out-dir>   (read-only on the record)"""
import base64, json, os, sys

def walk(o, path=''):
    if isinstance(o, dict):
        for k, v in o.items():
            yield from walk(v, path + '/' + k)
    elif isinstance(o, list):
        for i, v in enumerate(o):
            yield from walk(v, path + '/' + str(i))
    elif isinstance(o, str) and len(o) > 200000:
        yield path, o

src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
seen, n = set(), 0
for li, l in enumerate(open(src)):
    try:
        d = json.loads(l)
    except Exception:
        continue
    p = d.get('payload', {})
    for path, s in walk(p):
        if s.startswith('data:'):
            s = s.split(',', 1)[1]
        head = s[:16]
        if not (head.startswith('iVBOR') or head.startswith('/9j/') or head.startswith('UklGR')):
            continue
        key = hash(s)
        if key in seen:
            continue
        seen.add(key)
        try:
            raw = base64.b64decode(s)
        except Exception:
            continue
        n += 1
        ext = 'png' if head.startswith('iVBOR') else ('jpg' if head.startswith('/9j/') else 'webp')
        name = f'{n:02d}-line{li}-{p.get("type", "x")}.{ext}'
        open(os.path.join(out, name), 'wb').write(raw)
        print(name, len(raw), path, json.dumps({k: (v if not isinstance(v, (str, list, dict)) or len(str(v)) < 300 else '…') for k, v in p.items()})[:400])
