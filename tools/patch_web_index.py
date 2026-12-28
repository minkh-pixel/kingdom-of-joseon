#!/usr/bin/env python3
"""웹 빌드 index.html에 index.pck?v=<size>&h=<sha8> 캐시 버스터 주입."""
import hashlib, os, sys
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
p = os.path.join(ROOT, "build", "web", "index.html")
pck = os.path.join(ROOT, "build", "web", "index.pck")
with open(pck, "rb") as f:
    h = hashlib.sha256(f.read()).hexdigest()[:8]
with open(p, "r", encoding="utf-8") as f:
    s = f.read()
needle = "engine.startGame({\n\t\t\t'onProgress':"
rep = ("engine.startGame({\n\t\t\t'mainPack': 'index.pck?v=' + (GODOT_CONFIG.fileSizes && GODOT_CONFIG.fileSizes['index.pck'] ? GODOT_CONFIG.fileSizes['index.pck'] : Date.now()) + '&h=" + h + "',\n\t\t\t'onProgress':")
if "mainPack" in s:
    # replace existing mainPack line with freshly-hashed one
    lines = s.split("\n")
    out = []
    done = False
    for ln in lines:
        if "'mainPack'" in ln and not done:
            out.append("\t\t\t'mainPack': 'index.pck?v=' + (GODOT_CONFIG.fileSizes && GODOT_CONFIG.fileSizes['index.pck'] ? GODOT_CONFIG.fileSizes['index.pck'] : Date.now()) + '&h=" + h + "',")
            done = True
        else:
            out.append(ln)
    s = "\n".join(out)
    with open(p, "w", encoding="utf-8") as f:
        f.write(s)
    print("CACHE_BUST_UPDATED", h)
elif needle in s:
    s = s.replace(needle, rep, 1)
    with open(p, "w", encoding="utf-8") as f:
        f.write(s)
    print("CACHE_BUST_INJECTED", h)
else:
    print("NEEDLE_NOT_FOUND")
    sys.exit(1)
