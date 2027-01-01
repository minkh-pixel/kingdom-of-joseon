#!/bin/bash
set -e
cd "$(dirname "$0")/.."
BAK=/workspace/kingdom-of-joseon-workflows-backup
cp build/web/index.js "$BAK/index.js.keep"
/workspace/tools/godot/godot4 --headless --path . --export-release "Web" build/web/index.html > export.log 2>&1
echo "EXPORT_EXIT=$?"
cp "$BAK/index.js.keep" build/web/index.js
python3 - <<'PY'
import re, hashlib, os, json
p='build/web/index.html'
s=open(p,encoding='utf-8').read()
pck='build/web/index.pck'
h=hashlib.sha256(open(pck,'rb').read()).hexdigest()[:8]
psize=os.path.getsize(pck)
gzsize=os.path.getsize('build/web/index.wasm.gz'); wsize=os.path.getsize('build/web/index.wasm')
s=s.replace('<script src="index.js"></script>', '<script src="index.js?v=7"></script>')
m=re.search(r'const GODOT_CONFIG = (\{.*?\});', s)
cfg=json.loads(m.group(1))
cfg['fileSizes'].update({'index.pck':psize,'index.wasm':wsize,'index.wasm.gz':gzsize})
cfg['wasmGzSize']=gzsize
cfg['wasmGzMirrors']=['https://cdn.jsdelivr.net/gh/minkh-pixel/kingdom-of-joseon@9b97ddd/index.wasm.gz','https://fastly.jsdelivr.net/gh/minkh-pixel/kingdom-of-joseon@9b97ddd/index.wasm.gz','https://gcore.jsdelivr.net/gh/minkh-pixel/kingdom-of-joseon@9b97ddd/index.wasm.gz','https://raw.githubusercontent.com/minkh-pixel/kingdom-of-joseon/9b97ddd/index.wasm.gz']
cfg['pckMirrors']=[]
s=s[:m.start()]+'const GODOT_CONFIG = '+json.dumps(cfg,ensure_ascii=False,separators=(',',':'))+';'+s[m.end():]
lines=[]
for ln in s.split('\n'):
    if "'mainPack'" in ln:
        lines.append("\t\t\t'mainPack': 'index.pck?v=%d&h=%s'," % (psize, h))
    else:
        if ln.strip() == "'onProgress': function (current, total) {" and not any("'mainPack'" in x for x in lines):
            lines.append("\t\t\t'mainPack': 'index.pck?v=%d&h=%s'," % (psize, h))
        lines.append(ln)
open(p,'w',encoding='utf-8').write('\n'.join(lines))
print('PCK',psize,h,'GZ',gzsize)
PY
git add build/web scripts data/balance.json export_presets.cfg
git -c user.name="minkh-pixel" -c user.email="minkh-pixel@users.noreply.github.com" commit -q -m "${1:-Web deploy}: web build pck $(stat -c%s build/web/index.pck)B h=$(sha256sum build/web/index.pck | cut -c1-8)"
git push origin main 2>&1 | tail -1
git branch -D gh-pages 2>/dev/null || true
git subtree split --prefix=build/web -b gh-pages >/dev/null 2>&1
git push -f origin gh-pages 2>&1 | tail -1
X=$(git rev-parse --short gh-pages)
echo "GH_SHA=$X"
sleep 6
echo "RAW_PCK_HASH=$(curl -sL "https://raw.githubusercontent.com/minkh-pixel/kingdom-of-joseon/$X/index.pck" | sha256sum | cut -c1-8)"
python3 - "$X" <<'PY'
import json, re, sys
sha=sys.argv[1]
p='build/web/index.html'
s=open(p,encoding='utf-8').read()
m=re.search(r'const GODOT_CONFIG = (\{.*?\});', s)
cfg=json.loads(m.group(1))
cfg['pckMirrors']=['https://cdn.jsdelivr.net/gh/minkh-pixel/kingdom-of-joseon@%s/index.pck'%sha,'https://fastly.jsdelivr.net/gh/minkh-pixel/kingdom-of-joseon@%s/index.pck'%sha,'https://raw.githubusercontent.com/minkh-pixel/kingdom-of-joseon/%s/index.pck'%sha]
s=s[:m.start()]+'const GODOT_CONFIG = '+json.dumps(cfg,ensure_ascii=False,separators=(',',':'))+';'+s[m.end():]
open(p,'w',encoding='utf-8').write(s)
print('pinned',sha)
PY
git add build/web/index.html
git -c user.name="minkh-pixel" -c user.email="minkh-pixel@users.noreply.github.com" commit -q -m "Web: pin pck mirrors to immutable gh-pages commit $X"
git push origin main 2>&1 | tail -1
git branch -D gh-pages 2>/dev/null || true
git subtree split --prefix=build/web -b gh-pages >/dev/null 2>&1
git push -f origin gh-pages 2>&1 | tail -1
echo "FINAL main=$(git rev-parse --short main) gh-pages=$(git rev-parse --short gh-pages) pck=$(stat -c%s build/web/index.pck)B h=$(sha256sum build/web/index.pck | cut -c1-8)"
H=$(sha256sum build/web/index.pck | cut -c1-8)
for i in 1 2 3 4 5 6 7 8 9 10; do
  P=$(curl -sL "https://minkh-pixel.github.io/kingdom-of-joseon/index.pck?ts=$i" | sha256sum | cut -c1-8)
  echo "pages try $i: $P"
  if [ "$P" = "$H" ]; then break; fi
  sleep 10
done
